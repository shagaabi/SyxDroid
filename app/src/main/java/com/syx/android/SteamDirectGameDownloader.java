package com.syx.android;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.util.Base64;
import com.github.luben.zstd.ZstdInputStream;
import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.EOFException;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.math.BigInteger;
import java.net.HttpURLConnection;
import java.net.InetSocketAddress;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.KeyFactory;
import java.security.PublicKey;
import java.security.SecureRandom;
import java.security.spec.RSAPublicKeySpec;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.zip.GZIPInputStream;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import java.util.zip.ZipOutputStream;
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;
import org.json.JSONArray;
import org.json.JSONObject;
import org.tukaani.xz.LZMAInputStream;

public final class SteamDirectGameDownloader {
    public static final int SONGS_OF_SYX_APP_ID = 1162750;
    public static final int DEPOT_LINUX = 1162755;
    public static final int DEPOT_WINDOWS = 1162754;

    private static final int PROTO_MASK = 0x80000000;
    private static final int EMSG_MULTI = 1;
    private static final int EMSG_SERVICE_METHOD_RESPONSE = 147;
    private static final int EMSG_SERVICE_METHOD_CALL_FROM_CLIENT = 151;
    private static final int EMSG_CLIENT_LOGON_RESPONSE = 751;
    private static final int EMSG_CLIENT_GET_DEPOT_KEY = 5438;
    private static final int EMSG_CLIENT_GET_DEPOT_KEY_RESPONSE = 5439;
    private static final int EMSG_CLIENT_LOGON = 5514;
    private static final int EMSG_PICS_PRODUCT_INFO_REQUEST = 8903;
    private static final int EMSG_PICS_PRODUCT_INFO_RESPONSE = 8904;
    private static final int EMSG_PICS_ACCESS_TOKENS_REQUEST = 8905;
    private static final int EMSG_PICS_ACCESS_TOKENS_RESPONSE = 8906;

    private static final int PROTOBUF_PAYLOAD_MAGIC = 0x71F617D0;
    private static final int PROTOBUF_METADATA_MAGIC = 0x1F4812BE;
    private static final int DOWNLOAD_THREADS = 10;
    private static final int PREFETCH_WINDOW = 20;

    private static final ThreadLocal<Cipher> TL_AES_ECB = ThreadLocal.withInitial(() -> {
        try { return Cipher.getInstance("AES/ECB/NoPadding"); } catch (Exception e) { throw new RuntimeException(e); }
    });
    private static final ThreadLocal<Cipher> TL_AES_CBC = ThreadLocal.withInitial(() -> {
        try { return Cipher.getInstance("AES/CBC/PKCS5Padding"); } catch (Exception e) { throw new RuntimeException(e); }
    });

    public interface GuardCodeSubmitter {
        void submitCode(String code, int codeType); // 3 = Steam Guard Mobile Code, 2 = Email Code
        void cancel();
    }

    public interface Callback {
        void onStatus(String message);
        void onGuardRequired(boolean allowMobileApproval, boolean allowDeviceCode, boolean allowEmailCode, String hint, GuardCodeSubmitter submitter);
        void onGuardResolved();
    }

    public static final class GameDownloadResult {
        public final String fileName;
        public final String savedLocation;
        public final File localCopy;
        public final long sizeBytes;
        public final String branchName;
        public final String manifestGid;

        public GameDownloadResult(String fileName, String savedLocation, File localCopy, long sizeBytes, String branchName, String manifestGid) {
            this.fileName = fileName;
            this.savedLocation = savedLocation;
            this.localCopy = localCopy;
            this.sizeBytes = sizeBytes;
            this.branchName = branchName;
            this.manifestGid = manifestGid;
        }
    }

    private static final class AuthSessionResult {
        long steamId;
        String accountName;
        String refreshToken;
    }

    private static final class DepotSessionResult {
        int depotId;
        String manifestGid;
        byte[] depotKey;
        long manifestRequestCode;
        int cellId;
    }

    private static final class ChunkData {
        byte[] sha;
        long offset;
        int cbOriginal;
    }

    private static final class FileMapping {
        String filename;
        long size;
        int flags;
        final List<ChunkData> chunks = new ArrayList<>();
    }

    private static final class ParsedManifest {
        final List<FileMapping> files = new ArrayList<>();
        boolean filenamesEncrypted = false;
    }

    private static final class CdnCandidate {
        final String host;
        final int preferred;
        final double load;
        CdnCandidate(String host, int preferred, double load) {
            this.host = host;
            this.preferred = preferred;
            this.load = load;
        }
    }

    public static GameDownloadResult downloadGameOneTime(
        Context ctx,
        String username,
        String password,
        String branchName,
        String customManifestId,
        AtomicBoolean cancelFlag,
        Callback cb
    ) throws Exception {
        System.setProperty("http.keepAlive", "true");
        System.setProperty("http.maxConnections", "24");

        String cleanUser = username != null ? username.trim() : "";
        String cleanBranch = (branchName == null || branchName.trim().isEmpty()) ? "public" : branchName.trim();
        String cleanManifest = customManifestId != null ? customManifestId.trim() : "";
        if (cleanUser.isEmpty() || password == null || password.isEmpty()) {
            throw new Exception("Enter your Steam username and password.");
        }
        if (!cleanManifest.isEmpty() && !cleanManifest.matches("^\\d{6,25}$")) {
            throw new Exception("Manifest ID must be numbers only (or leave blank for latest).");
        }

        AuthSessionResult auth = null;
        DepotSessionResult depot = null;
        File tmpZip = new File(ctx.getCacheDir(), "syx_game_dl_" + System.currentTimeMillis() + ".zip");

        try {
            // Step 1: One-time ephemeral authentication with Valve Steam
            auth = authenticateOneTime(cleanUser, password, cancelFlag, cb);
            checkCancelled(cancelFlag);

            // Step 2: Connect to Steam CM using one-time refresh token, resolve manifest & depot decryption key
            emit(cb, "Signing into Steam content servers (one-time session)...");
            depot = fetchDepotKeyAndManifest(auth, cleanBranch, cleanManifest, cancelFlag, cb);
            checkCancelled(cancelFlag);

            // Wipe token immediately now that we have the depot key & manifest request code
            auth.refreshToken = null;

            emit(cb, "Selecting fastest regional Steam CDN servers...");
            final List<String> cdnHosts = fetchSteamCdnHosts(depot.cellId);

            emit(cb, "Downloading Songs of Syx manifest (" + depot.manifestGid + ")...");
            byte[] manifestBytes = downloadManifest(cdnHosts, depot.depotId, depot.manifestGid, depot.manifestRequestCode);
            ParsedManifest manifest = parseManifest(manifestBytes, depot.depotKey);

            // Filter out PC-only runtime bloat (jre/, .exe, .dll, .so) while keeping all base/ game data intact
            List<FileMapping> validFiles = new ArrayList<>();
            List<String> validPaths = new ArrayList<>();
            List<ChunkData> flatChunks = new ArrayList<>();
            int skippedBloat = 0;

            for (FileMapping fm : manifest.files) {
                if ((fm.flags & 0x40) != 0) continue;
                String cleanPath = sanitizeEntryPath(fm.filename);
                if (cleanPath.isEmpty()) continue;
                String lower = cleanPath.toLowerCase(Locale.ROOT);
                if (lower.startsWith("jre/") || lower.startsWith("jdk/") || lower.startsWith("info/")
                        || lower.endsWith(".exe") || lower.endsWith(".dll") || lower.endsWith(".so")
                        || lower.endsWith(".dylib") || lower.equals("songsofsyx.jar")) {
                    skippedBloat++;
                    continue;
                }
                Collections.sort(fm.chunks, Comparator.comparingLong(a -> a.offset));
                validFiles.add(fm);
                validPaths.add(cleanPath);
                flatChunks.addAll(fm.chunks);
            }

            if (validFiles.isEmpty()) {
                throw new Exception("No Songs of Syx game data files found in depot manifest " + depot.manifestGid + ".");
            }

            int totalChunks = flatChunks.size();
            emit(cb, "Downloading " + validFiles.size() + " game files (" + totalChunks + " chunks, skipped " + skippedBloat + " PC bloat files)...");

            final SecretKeySpec keySpec = new SecretKeySpec(depot.depotKey, "AES");
            final int depotIdFinal = depot.depotId;
            final int primaryHostSpread = Math.max(1, Math.min(3, cdnHosts.size()));
            final AtomicInteger rrCounter = new AtomicInteger(0);
            ExecutorService pool = Executors.newFixedThreadPool(DOWNLOAD_THREADS);
            ArrayDeque<Future<byte[]>> window = new ArrayDeque<>(PREFETCH_WINDOW + 2);

            int nextSubmit = 0;
            int doneChunks = 0;
            long totalWrittenBytes = 0L;
            long startTimeMs = System.currentTimeMillis();
            long lastUiMs = 0L;

            try (ZipOutputStream zos = new ZipOutputStream(new BufferedOutputStream(new FileOutputStream(tmpZip), 131072))) {
                zos.setLevel(1);
                for (int fIdx = 0; fIdx < validFiles.size(); fIdx++) {
                    checkCancelled(cancelFlag);
                    FileMapping fm = validFiles.get(fIdx);
                    String cleanPath = validPaths.get(fIdx);

                    boolean contiguous = true;
                    long expectedOff = 0L;
                    for (ChunkData ch : fm.chunks) {
                        if (ch.offset != expectedOff) { contiguous = false; break; }
                        expectedOff += ch.cbOriginal;
                    }

                    zos.putNextEntry(new ZipEntry(cleanPath));
                    if (contiguous) {
                        for (int cIdx = 0; cIdx < fm.chunks.size(); cIdx++) {
                            checkCancelled(cancelFlag);
                            while (window.size() < PREFETCH_WINDOW && nextSubmit < totalChunks) {
                                final ChunkData targetCh = flatChunks.get(nextSubmit++);
                                final int startHost = Math.abs(rrCounter.getAndIncrement()) % primaryHostSpread;
                                window.addLast(pool.submit(() -> downloadAndDecompressChunk(cdnHosts, depotIdFinal, targetCh, keySpec, startHost)));
                            }
                            byte[] raw = unwrapFuture(window.pollFirst());
                            zos.write(raw);
                            totalWrittenBytes += raw.length;
                            doneChunks++;
                            long now = System.currentTimeMillis();
                            if (now - lastUiMs > 250L || doneChunks == totalChunks) {
                                lastUiMs = now;
                                emitSpeedProgress(cb, doneChunks, totalChunks, totalWrittenBytes, startTimeMs);
                            }
                        }
                    } else {
                        File tmpAsm = new File(ctx.getCacheDir(), "syx_gasm_" + System.nanoTime() + ".tmp");
                        try {
                            try (RandomAccessFile raf = new RandomAccessFile(tmpAsm, "rw")) {
                                if (fm.size > 0) raf.setLength(fm.size);
                                for (int cIdx = 0; cIdx < fm.chunks.size(); cIdx++) {
                                    checkCancelled(cancelFlag);
                                    while (window.size() < PREFETCH_WINDOW && nextSubmit < totalChunks) {
                                        final ChunkData targetCh = flatChunks.get(nextSubmit++);
                                        final int startHost = Math.abs(rrCounter.getAndIncrement()) % primaryHostSpread;
                                        window.addLast(pool.submit(() -> downloadAndDecompressChunk(cdnHosts, depotIdFinal, targetCh, keySpec, startHost)));
                                    }
                                    ChunkData ch = fm.chunks.get(cIdx);
                                    byte[] raw = unwrapFuture(window.pollFirst());
                                    raf.seek(ch.offset);
                                    raf.write(raw);
                                    totalWrittenBytes += raw.length;
                                    doneChunks++;
                                    long now = System.currentTimeMillis();
                                    if (now - lastUiMs > 250L || doneChunks == totalChunks) {
                                        lastUiMs = now;
                                        emitSpeedProgress(cb, doneChunks, totalChunks, totalWrittenBytes, startTimeMs);
                                    }
                                }
                            }
                            try (InputStream fis = new BufferedInputStream(new FileInputStream(tmpAsm), 131072)) {
                                byte[] buf = new byte[65536];
                                int n;
                                while ((n = fis.read(buf)) > 0) zos.write(buf, 0, n);
                            }
                        } finally {
                            tmpAsm.delete();
                        }
                    }
                    zos.closeEntry();
                }
            } finally {
                pool.shutdownNow();
            }

            checkCancelled(cancelFlag);

            String safeBranch = cleanBranch.replaceAll("[^a-zA-Z0-9._-]+", "_");
            String fileName = "SongsOfSyx_" + safeBranch + "_" + depot.manifestGid + ".zip";
            emit(cb, "Saving to Download/SyxDroid/" + fileName + "...");

            File localGameDir = getLocalDownloadedGamesDir(ctx);
            File mirrorFile = new File(localGameDir, fileName);
            copyFile(tmpZip, mirrorFile);
            String savedLoc = saveToPublicDownloadSyxDroid(ctx, tmpZip, fileName);
            long finalSize = mirrorFile.length();
            tmpZip.delete();

            emit(cb, "Download complete! Saved to " + savedLoc + " (login cleared).");
            return new GameDownloadResult(fileName, savedLoc, mirrorFile, finalSize, cleanBranch, depot.manifestGid);
        } finally {
            if (tmpZip.exists()) tmpZip.delete();
            if (auth != null) auth.refreshToken = null;
            if (depot != null && depot.depotKey != null) {
                for (int i = 0; i < depot.depotKey.length; i++) depot.depotKey[i] = 0;
            }
        }
    }

    public static File getLocalDownloadedGamesDir(Context ctx) {
        File d = new File(ctx.getFilesDir(), "steam-games");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    public static List<File> listDownloadedGameZips(Context ctx) {
        List<File> out = new ArrayList<>();
        File[] files = getLocalDownloadedGamesDir(ctx).listFiles();
        if (files != null) {
            for (File f : files) {
                if (f.isFile() && f.getName().toLowerCase(Locale.ROOT).endsWith(".zip")) {
                    out.add(f);
                }
            }
        }
        Collections.sort(out, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        return out;
    }

    // ===================== ONE-TIME STEAM AUTHENTICATION =====================
    private static AuthSessionResult authenticateOneTime(
        String username,
        String password,
        AtomicBoolean cancelFlag,
        Callback cb
    ) throws Exception {
        emit(cb, "Fetching Steam RSA encryption key...");
        PbWriter rsaReq = new PbWriter();
        rsaReq.writeStringField(1, username);
        String rsaB64 = URLEncoder.encode(Base64.encodeToString(rsaReq.toByteArray(), Base64.NO_WRAP), "UTF-8");
        JSONObject rsaRoot = steamApiGetJson("https://api.steampowered.com/IAuthenticationService/GetPasswordRSAPublicKey/v1/?input_protobuf_encoded=" + rsaB64);
        JSONObject rsaResp = rsaRoot.optJSONObject("response");
        if (rsaResp == null || rsaResp.optString("publickey_mod", "").isEmpty()) {
            throw new Exception("Steam could not find account or refused RSA key.");
        }
        String modHex = rsaResp.getString("publickey_mod");
        String expHex = rsaResp.getString("publickey_exp");
        long rsaTs = Long.parseUnsignedLong(rsaResp.getString("timestamp"));

        emit(cb, "Encrypting credentials & starting one-time Steam session...");
        String encPassB64 = rsaEncryptPassword(password, modHex, expHex);

        PbWriter devDetails = new PbWriter();
        devDetails.writeStringField(1, "SyxDroid");
        devDetails.writeVarintField(2, 1L); // k_EAuthTokenPlatformType_SteamClient
        devDetails.writeVarintField(3, 16L); // Windows 10

        PbWriter beginReq = new PbWriter();
        beginReq.writeStringField(2, username);
        beginReq.writeStringField(3, encPassB64);
        beginReq.writeVarintField(4, rsaTs);
        beginReq.writeVarintField(5, 0L); // remember_login = false
        beginReq.writeVarintField(6, 1L); // platform_type = SteamClient
        beginReq.writeVarintField(7, 0L); // persistence = Ephemeral (one-time)
        beginReq.writeStringField(8, "Client");
        beginReq.writeBytesField(9, devDetails.toByteArray());

        JSONObject beginRoot = steamApiPostProto(
            "https://api.steampowered.com/IAuthenticationService/BeginAuthSessionViaCredentials/v1/",
            beginReq.toByteArray()
        );
        JSONObject beginResp = beginRoot.optJSONObject("response");
        if (beginResp == null || beginResp.optString("client_id", "").isEmpty()) {
            throw new Exception("Steam sign-in rejected. Check your username and password.");
        }

        final long[] clientIdBox = new long[]{ Long.parseUnsignedLong(beginResp.getString("client_id")) };
        final byte[] requestId = Base64.decode(beginResp.getString("request_id"), Base64.DEFAULT);
        final long steamId = Long.parseUnsignedLong(beginResp.getString("steamid"));
        double intervalSec = beginResp.optDouble("interval", 3.0);
        long pollMs = Math.max(2000L, Math.min(5000L, Math.round(intervalSec * 1000.0)));

        boolean allowMobileApproval = false;
        boolean allowDeviceCode = false;
        boolean allowEmailCode = false;
        String emailHint = "";

        JSONArray confs = beginResp.optJSONArray("allowed_confirmations");
        if (confs != null) {
            for (int i = 0; i < confs.length(); i++) {
                JSONObject c = confs.getJSONObject(i);
                int type = c.optInt("confirmation_type", 0);
                if (type == 4) allowMobileApproval = true;
                else if (type == 3) allowDeviceCode = true;
                else if (type == 2) {
                    allowEmailCode = true;
                    String msg = c.optString("associated_message", "");
                    if (!msg.isEmpty()) emailHint = msg;
                }
            }
        }

        final Object codeLock = new Object();
        final String[] pendingCode = new String[]{null};
        final int[] pendingCodeType = new int[]{3};
        boolean guardPrompted = false;

        if (allowMobileApproval || allowDeviceCode || allowEmailCode) {
            guardPrompted = true;
            emit(cb, allowMobileApproval
                ? "Waiting for Steam Mobile App approval or Steam Guard code..."
                : "Waiting for Steam Guard verification code...");
            if (cb != null) {
                cb.onGuardRequired(allowMobileApproval, allowDeviceCode, allowEmailCode, emailHint, new GuardCodeSubmitter() {
                    @Override
                    public void submitCode(String code, int codeType) {
                        synchronized (codeLock) {
                            pendingCode[0] = code != null ? code.trim().toUpperCase(Locale.ROOT) : "";
                            pendingCodeType[0] = codeType;
                            codeLock.notifyAll();
                        }
                    }

                    @Override
                    public void cancel() {
                        cancelFlag.set(true);
                        synchronized (codeLock) {
                            codeLock.notifyAll();
                        }
                    }
                });
            }
        }

        long deadline = System.currentTimeMillis() + 180000L; // 3 minutes max to approve/enter code
        try {
            while (System.currentTimeMillis() < deadline) {
                checkCancelled(cancelFlag);

                // Submit Steam Guard code if the user typed one
                String codeToSend = null;
                int typeToSend = 3;
                synchronized (codeLock) {
                    if (pendingCode[0] != null) {
                        codeToSend = pendingCode[0];
                        typeToSend = pendingCodeType[0];
                        pendingCode[0] = null;
                    }
                }
                if (codeToSend != null && !codeToSend.isEmpty()) {
                    emit(cb, "Verifying Steam Guard code with Valve...");
                    PbWriter upd = new PbWriter();
                    upd.writeVarintField(1, clientIdBox[0]);
                    upd.writeFixed64Field(2, steamId);
                    upd.writeStringField(3, codeToSend);
                    upd.writeVarintField(4, typeToSend);
                    steamApiPostProto(
                        "https://api.steampowered.com/IAuthenticationService/UpdateAuthSessionWithSteamGuardCode/v1/",
                        upd.toByteArray()
                    );
                }

                // Poll session status
                PbWriter pollReq = new PbWriter();
                pollReq.writeVarintField(1, clientIdBox[0]);
                pollReq.writeBytesField(2, requestId);
                JSONObject pollRoot = steamApiPostProto(
                    "https://api.steampowered.com/IAuthenticationService/PollAuthSessionStatus/v1/",
                    pollReq.toByteArray()
                );
                JSONObject pollResp = pollRoot.optJSONObject("response");
                if (pollResp != null) {
                    String newCid = pollResp.optString("new_client_id", "");
                    if (!newCid.isEmpty() && !"0".equals(newCid)) {
                        try { clientIdBox[0] = Long.parseUnsignedLong(newCid); } catch (Exception ignored) {}
                    }
                    String refTok = pollResp.optString("refresh_token", "").trim();
                    if (!refTok.isEmpty()) {
                        AuthSessionResult out = new AuthSessionResult();
                        out.steamId = steamId;
                        out.refreshToken = refTok;
                        String acc = pollResp.optString("account_name", "").trim();
                        out.accountName = acc.isEmpty() ? username : acc;
                        return out;
                    }
                }

                synchronized (codeLock) {
                    if (pendingCode[0] == null && !cancelFlag.get()) {
                        codeLock.wait(pollMs);
                    }
                }
            }
            throw new Exception("Steam Guard confirmation timed out. Please try again.");
        } finally {
            if (guardPrompted && cb != null) {
                cb.onGuardResolved();
            }
        }
    }

    private static String rsaEncryptPassword(String password, String modHex, String expHex) throws Exception {
        BigInteger mod = new BigInteger(modHex, 16);
        BigInteger exp = new BigInteger(expHex, 16);
        RSAPublicKeySpec spec = new RSAPublicKeySpec(mod, exp);
        PublicKey pubKey = KeyFactory.getInstance("RSA").generatePublic(spec);
        Cipher rsa = Cipher.getInstance("RSA/ECB/PKCS1Padding");
        rsa.init(Cipher.ENCRYPT_MODE, pubKey);
        byte[] enc = rsa.doFinal(password.getBytes(StandardCharsets.UTF_8));
        return Base64.encodeToString(enc, Base64.NO_WRAP);
    }

    // ===================== STEAM CM AUTHENTICATED SESSION =====================
    private static DepotSessionResult fetchDepotKeyAndManifest(
        AuthSessionResult auth,
        String branchName,
        String customManifestId,
        AtomicBoolean cancelFlag,
        Callback cb
    ) throws Exception {
        List<String> cmEndpoints = fetchSteamCmWebSocketEndpoints();
        Exception lastErr = null;
        int maxTries = Math.min(5, cmEndpoints.size());

        for (int i = 0; i < maxTries; i++) {
            checkCancelled(cancelFlag);
            String ep = cmEndpoints.get(i);
            SteamWebSocket ws = null;
            try {
                ws = SteamWebSocket.connect(ep);

                // 1. Authenticated ClientLogon using one-time refresh_token in field 108
                PbWriter logonBody = new PbWriter();
                logonBody.writeVarintField(1, 65580L);
                logonBody.writeVarintField(6, 1771L);
                logonBody.writeStringField(7, "english");
                logonBody.writeVarintField(8, 16L);
                logonBody.writeStringField(50, auth.accountName);
                logonBody.writeStringField(108, auth.refreshToken);

                PbWriter logonHdr = new PbWriter();
                logonHdr.writeFixed64Field(1, auth.steamId);
                logonHdr.writeVarintField(2, 0L);
                ws.sendFrame(buildSteamPacket(EMSG_CLIENT_LOGON, logonHdr.toByteArray(), logonBody.toByteArray()));

                long assignedSteamId = auth.steamId;
                int assignedSessionId = 0;
                int cellId = 0;
                boolean loggedIn = false;

                long deadline = System.currentTimeMillis() + 18000L;
                while (!loggedIn && System.currentTimeMillis() < deadline) {
                    checkCancelled(cancelFlag);
                    byte[] frame = ws.readFrame();
                    for (SteamMsg msg : unpackSteamPackets(frame)) {
                        if (msg.emsg == EMSG_CLIENT_LOGON_RESPONSE) {
                            PbReader br = new PbReader(msg.body);
                            int eresult = 0;
                            while (br.hasMore()) {
                                int tag = br.readTag();
                                int fn = tag >>> 3;
                                int wt = tag & 7;
                                if (fn == 1 && wt == 0) eresult = (int) br.readVarint();
                                else if (fn == 6 && wt == 0) cellId = (int) br.readVarint();
                                else br.skipField(wt);
                            }
                            if (eresult != 1) {
                                throw new Exception("Steam CM sign-in failed (" + explainSteamEResult(eresult) + ")");
                            }
                            if (msg.hdrSteamId != 0) assignedSteamId = msg.hdrSteamId;
                            assignedSessionId = msg.hdrSessionId;
                            loggedIn = true;
                            break;
                        }
                    }
                }
                if (!loggedIn) throw new Exception("Timed out signing into Steam CM server.");

                // 2. Resolve Depot ID & Manifest ID (from PICS ProductInfo if user left Manifest ID blank)
                int chosenDepotId = DEPOT_LINUX;
                String chosenManifestGid = customManifestId;

                if (chosenManifestGid.isEmpty()) {
                    emit(cb, "Looking up latest Songs of Syx (" + branchName + ") build on Steam...");
                    String vdfText = fetchAppInfoVdf(ws, assignedSteamId, assignedSessionId, SONGS_OF_SYX_APP_ID, cancelFlag);
                    String linuxGid = extractManifestGidFromVdf(vdfText, String.valueOf(DEPOT_LINUX), branchName);
                    String winGid = extractManifestGidFromVdf(vdfText, String.valueOf(DEPOT_WINDOWS), branchName);
                    if (linuxGid != null && !linuxGid.isEmpty()) {
                        chosenDepotId = DEPOT_LINUX;
                        chosenManifestGid = linuxGid;
                    } else if (winGid != null && !winGid.isEmpty()) {
                        chosenDepotId = DEPOT_WINDOWS;
                        chosenManifestGid = winGid;
                    } else {
                        throw new Exception("Branch '" + branchName + "' was not found in Songs of Syx Steam metadata.");
                    }
                }

                long manifestIdLong = Long.parseUnsignedLong(chosenManifestGid);
                emit(cb, "Requesting depot decryption key for Songs of Syx...");

                // 3. Request Depot Decryption Key + Manifest Request Code
                PbWriter keyHdr = new PbWriter();
                keyHdr.writeFixed64Field(1, assignedSteamId);
                keyHdr.writeVarintField(2, assignedSessionId);
                keyHdr.writeFixed64Field(10, 2001L);

                PbWriter keyBody = new PbWriter();
                keyBody.writeVarintField(1, chosenDepotId & 0xFFFFFFFFL);
                keyBody.writeVarintField(2, SONGS_OF_SYX_APP_ID & 0xFFFFFFFFL);
                ws.sendFrame(buildSteamPacket(EMSG_CLIENT_GET_DEPOT_KEY, keyHdr.toByteArray(), keyBody.toByteArray()));

                PbWriter mrcHdr = new PbWriter();
                mrcHdr.writeFixed64Field(1, assignedSteamId);
                mrcHdr.writeVarintField(2, assignedSessionId);
                mrcHdr.writeFixed64Field(10, 2002L);
                mrcHdr.writeStringField(12, "ContentServerDirectory.GetManifestRequestCode#1");

                PbWriter mrcBody = new PbWriter();
                mrcBody.writeVarintField(1, SONGS_OF_SYX_APP_ID & 0xFFFFFFFFL);
                mrcBody.writeVarintField(2, chosenDepotId & 0xFFFFFFFFL);
                mrcBody.writeVarintField(3, manifestIdLong);
                if (!branchName.isEmpty() && !"public".equalsIgnoreCase(branchName)) {
                    mrcBody.writeStringField(4, branchName);
                }
                ws.sendFrame(buildSteamPacket(EMSG_SERVICE_METHOD_CALL_FROM_CLIENT, mrcHdr.toByteArray(), mrcBody.toByteArray()));

                DepotSessionResult res = new DepotSessionResult();
                res.depotId = chosenDepotId;
                res.manifestGid = chosenManifestGid;
                res.cellId = cellId;
                boolean gotKey = false;
                boolean gotMrc = false;

                deadline = System.currentTimeMillis() + 18000L;
                while ((!gotKey || !gotMrc) && System.currentTimeMillis() < deadline) {
                    checkCancelled(cancelFlag);
                    byte[] frame = ws.readFrame();
                    for (SteamMsg msg : unpackSteamPackets(frame)) {
                        if (msg.emsg == EMSG_CLIENT_GET_DEPOT_KEY_RESPONSE) {
                            PbReader br = new PbReader(msg.body);
                            int eresult = 0;
                            while (br.hasMore()) {
                                int tag = br.readTag();
                                int fn = tag >>> 3;
                                int wt = tag & 7;
                                if (fn == 1 && wt == 0) eresult = (int) br.readVarint();
                                else if (fn == 3 && wt == 2) res.depotKey = br.readBytes();
                                else br.skipField(wt);
                            }
                            if (eresult == 15) {
                                throw new Exception("Access Denied: Your Steam account does not own Songs of Syx (AppID 1162750).");
                            }
                            if (eresult != 1 || res.depotKey == null || res.depotKey.length == 0) {
                                throw new Exception("Steam refused depot key (" + explainSteamEResult(eresult) + ").");
                            }
                            gotKey = true;
                        } else if (msg.emsg == EMSG_SERVICE_METHOD_RESPONSE && msg.hdrJobTarget == 2002L) {
                            PbReader br = new PbReader(msg.body);
                            while (br.hasMore()) {
                                int tag = br.readTag();
                                int fn = tag >>> 3;
                                int wt = tag & 7;
                                if (fn == 1 && wt == 0) res.manifestRequestCode = br.readVarint();
                                else br.skipField(wt);
                            }
                            gotMrc = true;
                        }
                    }
                }
                if (!gotKey) throw new Exception("Timed out receiving Songs of Syx depot decryption key.");
                return res;
            } catch (Exception e) {
                lastErr = e;
                String em = e.getMessage() != null ? e.getMessage() : "";
                if (em.contains("Access Denied") || em.contains("does not own") || em.contains("Cancelled") || em.contains("Branch '")) {
                    throw e;
                }
            } finally {
                if (ws != null) ws.closeQuietly();
            }
        }
        throw new Exception("Could not complete Steam game session: " + (lastErr != null ? lastErr.getMessage() : "connection error"));
    }

    private static String fetchAppInfoVdf(SteamWebSocket ws, long steamId, int sessionId, int appId, AtomicBoolean cancelFlag) throws Exception {
        long accessToken = 0L;
        for (int pass = 0; pass < 2; pass++) {
            PbWriter appEntry = new PbWriter();
            appEntry.writeVarintField(1, appId & 0xFFFFFFFFL);
            if (accessToken != 0L) appEntry.writeVarintField(2, accessToken);

            PbWriter reqBody = new PbWriter();
            reqBody.writeBytesField(2, appEntry.toByteArray()); // repeated AppInfo apps = 2
            reqBody.writeVarintField(3, 0L); // meta_data_only = false

            PbWriter hdr = new PbWriter();
            hdr.writeFixed64Field(1, steamId);
            hdr.writeVarintField(2, sessionId);
            hdr.writeFixed64Field(10, 3001L + pass);
            ws.sendFrame(buildSteamPacket(EMSG_PICS_PRODUCT_INFO_REQUEST, hdr.toByteArray(), reqBody.toByteArray()));

            boolean missingToken = false;
            String vdf = null;
            long deadline = System.currentTimeMillis() + 15000L;
            while (vdf == null && !missingToken && System.currentTimeMillis() < deadline) {
                checkCancelled(cancelFlag);
                byte[] frame = ws.readFrame();
                for (SteamMsg msg : unpackSteamPackets(frame)) {
                    if (msg.emsg == EMSG_PICS_PRODUCT_INFO_RESPONSE) {
                        PbReader pr = new PbReader(msg.body);
                        while (pr.hasMore()) {
                            int tag = pr.readTag();
                            int fn = tag >>> 3;
                            int wt = tag & 7;
                            if (fn == 1 && wt == 2) { // repeated AppInfo apps = 1
                                byte[] appBytes = pr.readBytes();
                                PbReader ar = new PbReader(appBytes);
                                while (ar.hasMore()) {
                                    int atag = ar.readTag();
                                    int afn = atag >>> 3;
                                    int awt = atag & 7;
                                    if (afn == 3 && awt == 0) {
                                        if (ar.readVarint() != 0L) missingToken = true;
                                    } else if ((afn == 5 || afn == 4) && awt == 2) {
                                        byte[] buf = ar.readBytes();
                                        if (buf.length > 64) {
                                            String candidate = new String(buf, StandardCharsets.UTF_8);
                                            if (candidate.contains("\"depots\"") || candidate.contains("\"appinfo\"")) {
                                                vdf = candidate;
                                            }
                                        }
                                    } else {
                                        ar.skipField(awt);
                                    }
                                }
                            } else {
                                pr.skipField(wt);
                            }
                        }
                    }
                }
            }
            if (vdf != null) return vdf;
            if (missingToken && pass == 0) {
                accessToken = fetchPicsAccessToken(ws, steamId, sessionId, appId, cancelFlag);
                continue;
            }
            break;
        }
        throw new Exception("Timed out reading Songs of Syx app metadata from Steam.");
    }

    private static long fetchPicsAccessToken(SteamWebSocket ws, long steamId, int sessionId, int appId, AtomicBoolean cancelFlag) throws Exception {
        PbWriter req = new PbWriter();
        req.writeVarintField(2, appId & 0xFFFFFFFFL); // repeated uint32 appids = 2
        PbWriter hdr = new PbWriter();
        hdr.writeFixed64Field(1, steamId);
        hdr.writeVarintField(2, sessionId);
        hdr.writeFixed64Field(10, 3010L);
        ws.sendFrame(buildSteamPacket(EMSG_PICS_ACCESS_TOKENS_REQUEST, hdr.toByteArray(), req.toByteArray()));

        long deadline = System.currentTimeMillis() + 10000L;
        while (System.currentTimeMillis() < deadline) {
            checkCancelled(cancelFlag);
            byte[] frame = ws.readFrame();
            for (SteamMsg msg : unpackSteamPackets(frame)) {
                if (msg.emsg == EMSG_PICS_ACCESS_TOKENS_RESPONSE) {
                    PbReader r = new PbReader(msg.body);
                    while (r.hasMore()) {
                        int tag = r.readTag();
                        int fn = tag >>> 3;
                        int wt = tag & 7;
                        if (fn == 2 && wt == 2) {
                            PbReader tr = new PbReader(r.readBytes());
                            int aid = 0;
                            long tok = 0L;
                            while (tr.hasMore()) {
                                int ttag = tr.readTag();
                                int tfn = ttag >>> 3;
                                int twt = ttag & 7;
                                if (tfn == 1 && twt == 0) aid = (int) tr.readVarint();
                                else if (tfn == 2 && twt == 0) tok = tr.readVarint();
                                else tr.skipField(twt);
                            }
                            if (aid == appId) return tok;
                        } else {
                            r.skipField(wt);
                        }
                    }
                }
            }
        }
        return 0L;
    }

    // ===================== TINY TEXT VDF PARSER =====================
    @SuppressWarnings("unchecked")
    private static String extractManifestGidFromVdf(String vdfText, String depotIdStr, String branchName) {
        if (vdfText == null || vdfText.isEmpty()) return null;
        Map<String, Object> root = parseVdf(vdfText);
        Map<String, Object> appInfo = asMap(root.get("appinfo"));
        if (appInfo == null) appInfo = root;
        Map<String, Object> depots = asMap(appInfo.get("depots"));
        if (depots == null) return null;
        Map<String, Object> depot = asMap(depots.get(depotIdStr));
        if (depot == null) return null;
        Map<String, Object> manifests = asMap(depot.get("manifests"));
        if (manifests == null) return null;
        Object branchObj = manifests.get(branchName.toLowerCase(Locale.ROOT));
        if (branchObj == null) branchObj = manifests.get(branchName);
        if (branchObj instanceof String) return ((String) branchObj).trim();
        Map<String, Object> branchMap = asMap(branchObj);
        if (branchMap != null) {
            Object gid = branchMap.get("gid");
            if (gid instanceof String) return ((String) gid).trim();
        }
        return null;
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Object> asMap(Object o) {
        return (o instanceof Map) ? (Map<String, Object>) o : null;
    }

    private static Map<String, Object> parseVdf(String text) {
        int[] idx = new int[]{0};
        return parseVdfObject(text, idx);
    }

    private static Map<String, Object> parseVdfObject(String s, int[] idx) {
        Map<String, Object> map = new LinkedHashMap<>();
        int n = s.length();
        while (idx[0] < n) {
            skipVdfWs(s, idx);
            if (idx[0] >= n) break;
            char c = s.charAt(idx[0]);
            if (c == '}') {
                idx[0]++;
                break;
            }
            String key = readVdfToken(s, idx);
            if (key == null) break;
            skipVdfWs(s, idx);
            if (idx[0] >= n) break;
            if (s.charAt(idx[0]) == '{') {
                idx[0]++;
                map.put(key.toLowerCase(Locale.ROOT), parseVdfObject(s, idx));
            } else {
                String val = readVdfToken(s, idx);
                if (val != null) map.put(key.toLowerCase(Locale.ROOT), val);
            }
        }
        return map;
    }

    private static void skipVdfWs(String s, int[] idx) {
        int n = s.length();
        while (idx[0] < n) {
            char c = s.charAt(idx[0]);
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\0') {
                idx[0]++;
            } else if (c == '/' && idx[0] + 1 < n && s.charAt(idx[0] + 1) == '/') {
                idx[0] += 2;
                while (idx[0] < n && s.charAt(idx[0]) != '\n') idx[0]++;
            } else {
                break;
            }
        }
    }

    private static String readVdfToken(String s, int[] idx) {
        skipVdfWs(s, idx);
        int n = s.length();
        if (idx[0] >= n) return null;
        if (s.charAt(idx[0]) == '"') {
            idx[0]++;
            StringBuilder sb = new StringBuilder();
            while (idx[0] < n) {
                char c = s.charAt(idx[0]++);
                if (c == '\\' && idx[0] < n) {
                    sb.append(s.charAt(idx[0]++));
                } else if (c == '"') {
                    break;
                } else {
                    sb.append(c);
                }
            }
            return sb.toString();
        }
        StringBuilder sb = new StringBuilder();
        while (idx[0] < n) {
            char c = s.charAt(idx[0]);
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '{' || c == '}') break;
            sb.append(c);
            idx[0]++;
        }
        return sb.length() > 0 ? sb.toString() : null;
    }

    // ===================== STEAM CDN + CHUNK DECRYPTION =====================
    private static List<String> fetchSteamCmWebSocketEndpoints() throws Exception {
        String jsonStr = httpGetString("https://api.steampowered.com/ISteamDirectory/GetCMListForConnect/v1/?cellid=0&cmtype=websockets");
        JSONObject root = new JSONObject(jsonStr);
        JSONArray list = root.getJSONObject("response").getJSONArray("serverlist");
        List<String> endpoints = new ArrayList<>();
        for (int i = 0; i < list.length(); i++) {
            String ep = list.getJSONObject(i).optString("endpoint", "").trim();
            if (!ep.isEmpty() && ep.contains(":")) endpoints.add(ep);
        }
        if (endpoints.isEmpty()) throw new Exception("Steam CM directory returned no WebSocket servers.");
        return endpoints;
    }

    private static List<String> fetchSteamCdnHosts(int cellId) {
        List<CdnCandidate> candidates = new ArrayList<>();
        try {
            String jsonStr = httpGetString("https://api.steampowered.com/IContentServerDirectoryService/GetServersForSteamPipe/v1/?cell_id=" + Math.max(0, cellId) + "&max_servers=16");
            JSONObject root = new JSONObject(jsonStr);
            JSONArray servers = root.getJSONObject("response").getJSONArray("servers");
            for (int i = 0; i < servers.length(); i++) {
                JSONObject s = servers.getJSONObject(i);
                String type = s.optString("type", "");
                String https = s.optString("https_support", "");
                if ("unavailable".equalsIgnoreCase(https)) continue;
                if (!"SteamCache".equalsIgnoreCase(type) && !"CDN".equalsIgnoreCase(type)) continue;
                String vhost = s.optString("vhost", "").trim();
                String host = vhost.isEmpty() ? s.optString("host", "").trim() : vhost;
                if (host.isEmpty()) continue;
                candidates.add(new CdnCandidate(host, s.optInt("preferred_server", 0), s.optDouble("weighted_load", 100.0)));
            }
        } catch (Throwable ignored) {}
        Collections.sort(candidates, (a, b) -> {
            if (b.preferred != a.preferred) return Integer.compare(b.preferred, a.preferred);
            return Double.compare(a.load, b.load);
        });
        List<String> hosts = new ArrayList<>();
        for (CdnCandidate c : candidates) {
            if (!hosts.contains(c.host)) hosts.add(c.host);
        }
        if (!hosts.contains("fastly.cdn.steampipe.steamcontent.com")) hosts.add("fastly.cdn.steampipe.steamcontent.com");
        if (!hosts.contains("akamai.cdn.steampipe.steamcontent.com")) hosts.add("akamai.cdn.steampipe.steamcontent.com");
        return hosts;
    }

    private static byte[] downloadManifest(List<String> cdnHosts, int depotId, String manifestGid, long requestCode) throws Exception {
        String suffix = (requestCode != 0L)
            ? ("/depot/" + depotId + "/manifest/" + manifestGid + "/5/" + Long.toUnsignedString(requestCode))
            : ("/depot/" + depotId + "/manifest/" + manifestGid + "/5");
        Exception lastErr = null;
        for (int i = 0; i < Math.min(6, cdnHosts.size()); i++) {
            try {
                byte[] raw = httpGetBytes("https://" + cdnHosts.get(i) + suffix);
                if (raw.length >= 2 && raw[0] == 0x50 && raw[1] == 0x4B) {
                    try (ZipInputStream zis = new ZipInputStream(new ByteArrayInputStream(raw))) {
                        ZipEntry e = zis.getNextEntry();
                        if (e != null) return readStreamBytes(zis);
                    }
                }
                return raw;
            } catch (Exception e) {
                lastErr = e;
            }
        }
        throw new Exception("Failed to download depot manifest: " + (lastErr != null ? lastErr.getMessage() : "network error"));
    }

    private static ParsedManifest parseManifest(byte[] data, byte[] depotKey) throws Exception {
        ParsedManifest pm = new ParsedManifest();
        int pos = 0;
        while (pos + 8 <= data.length) {
            int magic = readIntLE(data, pos);
            int len = readIntLE(data, pos + 4);
            pos += 8;
            if (len < 0 || pos + len > data.length) break;
            if (magic == PROTOBUF_PAYLOAD_MAGIC) {
                PbReader pr = new PbReader(data, pos, pos + len);
                while (pr.hasMore()) {
                    int tag = pr.readTag();
                    int fn = tag >>> 3;
                    int wt = tag & 7;
                    if (fn == 1 && wt == 2) pm.files.add(parseFileMapping(pr.readBytes()));
                    else pr.skipField(wt);
                }
            } else if (magic == PROTOBUF_METADATA_MAGIC) {
                PbReader mr = new PbReader(data, pos, pos + len);
                while (mr.hasMore()) {
                    int tag = mr.readTag();
                    int fn = tag >>> 3;
                    int wt = tag & 7;
                    if (fn == 5 && wt == 0) pm.filenamesEncrypted = mr.readVarint() != 0L;
                    else mr.skipField(wt);
                }
            }
            pos += len;
        }
        if (pm.filenamesEncrypted && depotKey != null) {
            SecretKeySpec ks = new SecretKeySpec(depotKey, "AES");
            for (FileMapping fm : pm.files) {
                if (fm.filename != null && !fm.filename.isEmpty()) {
                    try {
                        byte[] enc = Base64.decode(fm.filename, Base64.DEFAULT);
                        byte[] dec = steamSymmetricDecrypt(enc, ks);
                        int strLen = dec.length;
                        while (strLen > 0 && dec[strLen - 1] == 0) strLen--;
                        fm.filename = new String(dec, 0, strLen, StandardCharsets.UTF_8);
                    } catch (Throwable ignored) {}
                }
            }
        }
        return pm;
    }

    private static FileMapping parseFileMapping(byte[] bytes) {
        FileMapping fm = new FileMapping();
        PbReader r = new PbReader(bytes);
        while (r.hasMore()) {
            int tag = r.readTag();
            int fn = tag >>> 3;
            int wt = tag & 7;
            if (fn == 1 && wt == 2) fm.filename = r.readString();
            else if (fn == 2 && wt == 0) fm.size = r.readVarint();
            else if (fn == 3 && wt == 0) fm.flags = (int) r.readVarint();
            else if (fn == 6 && wt == 2) fm.chunks.add(parseChunkData(r.readBytes()));
            else r.skipField(wt);
        }
        return fm;
    }

    private static ChunkData parseChunkData(byte[] bytes) {
        ChunkData ch = new ChunkData();
        PbReader r = new PbReader(bytes);
        while (r.hasMore()) {
            int tag = r.readTag();
            int fn = tag >>> 3;
            int wt = tag & 7;
            if (fn == 1 && wt == 2) ch.sha = r.readBytes();
            else if (fn == 3 && wt == 0) ch.offset = r.readVarint();
            else if (fn == 4 && wt == 0) ch.cbOriginal = (int) r.readVarint();
            else r.skipField(wt);
        }
        return ch;
    }

    private static byte[] downloadAndDecompressChunk(List<String> cdnHosts, int depotId, ChunkData ch, SecretKeySpec keySpec, int startHostIdx) throws Exception {
        String shaHex = toHexLower(ch.sha);
        String path = "/depot/" + depotId + "/chunk/" + shaHex;
        Exception lastErr = null;
        int hostCount = cdnHosts.size();
        int maxAttempts = Math.min(6, Math.max(3, hostCount));
        for (int attempt = 0; attempt < maxAttempts; attempt++) {
            String host = cdnHosts.get((startHostIdx + attempt) % hostCount);
            try {
                byte[] enc = httpGetBytes("https://" + host + path);
                byte[] dec = steamSymmetricDecrypt(enc, keySpec);
                return decompressSteamChunk(dec, ch.cbOriginal);
            } catch (Exception e) {
                lastErr = e;
            }
        }
        throw new Exception("Chunk download failed (" + shaHex + "): " + (lastErr != null ? lastErr.getMessage() : "network error"));
    }

    private static byte[] decompressSteamChunk(byte[] data, int expectedOrigSize) throws Exception {
        if (data.length >= 23 && data[0] == 'V' && data[1] == 'S' && data[2] == 'Z' && data[3] == 'a') {
            int zstdStart = 8;
            for (int off = 4; off <= Math.min(32, data.length - 4); off++) {
                if (data[off] == 0x28 && data[off + 1] == (byte) 0xB5 && data[off + 2] == 0x2F && data[off + 3] == (byte) 0xFD) {
                    zstdStart = off;
                    break;
                }
            }
            int zstdEnd = data.length;
            if (data.length >= zstdStart + 15 && data[data.length - 3] == 'z' && data[data.length - 2] == 's' && data[data.length - 1] == 'v') {
                zstdEnd = data.length - 15;
            }
            try (ZstdInputStream zis = new ZstdInputStream(new ByteArrayInputStream(data, zstdStart, zstdEnd - zstdStart))) {
                return readStreamBytes(zis);
            }
        }
        if (data.length >= 22 && data[0] == 'V' && data[1] == 'Z') {
            int streamLen = data.length - 12 - 10;
            int origSize = readIntLE(data, data.length - 6);
            byte[] lzma = new byte[13 + streamLen];
            lzma[0] = data[7];
            System.arraycopy(data, 8, lzma, 1, 4);
            long uSize = origSize & 0xFFFFFFFFL;
            for (int i = 0; i < 8; i++) lzma[5 + i] = (byte) ((uSize >>> (8 * i)) & 0xFF);
            System.arraycopy(data, 12, lzma, 13, streamLen);
            try (LZMAInputStream lis = new LZMAInputStream(new ByteArrayInputStream(lzma))) {
                return readStreamBytes(lis);
            }
        }
        if (data.length >= 2 && data[0] == 0x50 && data[1] == 0x4B) {
            try (ZipInputStream zis = new ZipInputStream(new ByteArrayInputStream(data))) {
                ZipEntry e = zis.getNextEntry();
                if (e != null) return readStreamBytes(zis);
            }
        }
        if (expectedOrigSize <= 0 || data.length == expectedOrigSize) return data;
        throw new Exception("Unknown Steam chunk format");
    }

    private static byte[] steamSymmetricDecrypt(byte[] input, SecretKeySpec ks) throws Exception {
        if (input.length <= 16) throw new Exception("Encrypted Steam payload too short");
        Cipher ecb = TL_AES_ECB.get();
        ecb.init(Cipher.DECRYPT_MODE, ks);
        byte[] iv = ecb.doFinal(input, 0, 16);
        Cipher cbc = TL_AES_CBC.get();
        cbc.init(Cipher.DECRYPT_MODE, ks, new IvParameterSpec(iv));
        return cbc.doFinal(input, 16, input.length - 16);
    }

    // ===================== STEAM PACKETS, WEBSOCKET & PROTOBUF =====================
    private static final class SteamMsg {
        int emsg;
        long hdrSteamId;
        int hdrSessionId;
        long hdrJobTarget;
        byte[] body;
    }

    private static byte[] buildSteamPacket(int emsg, byte[] headerBytes, byte[] bodyBytes) {
        byte[] out = new byte[8 + headerBytes.length + bodyBytes.length];
        writeIntLE(out, 0, emsg | PROTO_MASK);
        writeIntLE(out, 4, headerBytes.length);
        System.arraycopy(headerBytes, 0, out, 8, headerBytes.length);
        System.arraycopy(bodyBytes, 0, out, 8 + headerBytes.length, bodyBytes.length);
        return out;
    }

    private static List<SteamMsg> unpackSteamPackets(byte[] frame) throws Exception {
        List<SteamMsg> out = new ArrayList<>();
        if (frame == null || frame.length < 8) return out;
        int rawEmsg = readIntLE(frame, 0);
        if ((rawEmsg & PROTO_MASK) == 0) return out;
        int emsg = rawEmsg & ~PROTO_MASK;
        int hdrLen = readIntLE(frame, 4);
        if (hdrLen < 0 || 8 + hdrLen > frame.length) return out;

        SteamMsg msg = new SteamMsg();
        msg.emsg = emsg;
        PbReader hr = new PbReader(frame, 8, 8 + hdrLen);
        while (hr.hasMore()) {
            int tag = hr.readTag();
            int fn = tag >>> 3;
            int wt = tag & 7;
            if (fn == 1 && wt == 1) msg.hdrSteamId = hr.readFixed64();
            else if (fn == 2 && wt == 0) msg.hdrSessionId = (int) hr.readVarint();
            else if (fn == 11 && wt == 1) msg.hdrJobTarget = hr.readFixed64();
            else hr.skipField(wt);
        }
        int bodyLen = frame.length - (8 + hdrLen);
        msg.body = new byte[bodyLen];
        System.arraycopy(frame, 8 + hdrLen, msg.body, 0, bodyLen);

        if (emsg == EMSG_MULTI) {
            int sizeUnzipped = 0;
            byte[] multiBody = null;
            PbReader mr = new PbReader(msg.body);
            while (mr.hasMore()) {
                int tag = mr.readTag();
                int fn = tag >>> 3;
                int wt = tag & 7;
                if (fn == 1 && wt == 0) sizeUnzipped = (int) mr.readVarint();
                else if (fn == 2 && wt == 2) multiBody = mr.readBytes();
                else mr.skipField(wt);
            }
            if (multiBody != null) {
                byte[] subAll = multiBody;
                if (sizeUnzipped > 0) {
                    try (GZIPInputStream gis = new GZIPInputStream(new ByteArrayInputStream(multiBody))) {
                        subAll = readStreamBytes(gis);
                    }
                }
                int off = 0;
                while (off + 4 <= subAll.length) {
                    int subLen = readIntLE(subAll, off);
                    off += 4;
                    if (subLen <= 0 || off + subLen > subAll.length) break;
                    byte[] sub = new byte[subLen];
                    System.arraycopy(subAll, off, sub, 0, subLen);
                    out.addAll(unpackSteamPackets(sub));
                    off += subLen;
                }
            }
            return out;
        }
        out.add(msg);
        return out;
    }

    private static final class SteamWebSocket {
        private final SSLSocket socket;
        private final DataInputStream in;
        private final OutputStream out;
        private final SecureRandom rng = new SecureRandom();

        private SteamWebSocket(SSLSocket socket) throws IOException {
            this.socket = socket;
            this.in = new DataInputStream(new BufferedInputStream(socket.getInputStream()));
            this.out = socket.getOutputStream();
        }

        static SteamWebSocket connect(String endpoint) throws Exception {
            int colon = endpoint.lastIndexOf(':');
            String host = endpoint.substring(0, colon);
            int port = Integer.parseInt(endpoint.substring(colon + 1));
            SSLSocketFactory factory = (SSLSocketFactory) SSLSocketFactory.getDefault();
            SSLSocket sock = (SSLSocket) factory.createSocket();
            sock.connect(new InetSocketAddress(host, port), 10000);
            sock.setSoTimeout(12000);
            sock.startHandshake();

            byte[] keyBytes = new byte[16];
            new SecureRandom().nextBytes(keyBytes);
            String wsKey = Base64.encodeToString(keyBytes, Base64.NO_WRAP);
            String req = "GET /cmsocket/ HTTP/1.1\r\n"
                + "Host: " + endpoint + "\r\n"
                + "Upgrade: websocket\r\n"
                + "Connection: Upgrade\r\n"
                + "Sec-WebSocket-Key: " + wsKey + "\r\n"
                + "Sec-WebSocket-Version: 13\r\n\r\n";
            OutputStream os = sock.getOutputStream();
            os.write(req.getBytes(StandardCharsets.US_ASCII));
            os.flush();

            SteamWebSocket ws = new SteamWebSocket(sock);
            StringBuilder hdr = new StringBuilder();
            int state = 0;
            while (state < 4) {
                int b = ws.in.read();
                if (b == -1) throw new EOFException("Steam WebSocket closed during handshake");
                char ch = (char) b;
                hdr.append(ch);
                if (state == 0 && ch == '\r') state = 1;
                else if (state == 1 && ch == '\n') state = 2;
                else if (state == 2 && ch == '\r') state = 3;
                else if (state == 3 && ch == '\n') state = 4;
                else state = (ch == '\r') ? 1 : 0;
            }
            if (!hdr.toString().startsWith("HTTP/1.1 101")) {
                ws.closeQuietly();
                throw new IOException("WebSocket handshake rejected");
            }
            return ws;
        }

        void sendFrame(byte[] payload) throws IOException { sendRawFrame(0x02, payload); }

        private void sendRawFrame(int opcode, byte[] payload) throws IOException {
            ByteArrayOutputStream frame = new ByteArrayOutputStream(payload.length + 14);
            frame.write(0x80 | (opcode & 0x0F));
            int len = payload.length;
            if (len < 126) frame.write(0x80 | len);
            else if (len <= 65535) { frame.write(0x80 | 126); frame.write((len >>> 8) & 0xFF); frame.write(len & 0xFF); }
            else { frame.write(0x80 | 127); for (int i = 7; i >= 0; i--) frame.write((int) (((long) len >>> (8 * i)) & 0xFF)); }
            byte[] mask = new byte[4];
            rng.nextBytes(mask);
            frame.write(mask);
            for (int i = 0; i < len; i++) frame.write(payload[i] ^ mask[i & 3]);
            out.write(frame.toByteArray());
            out.flush();
        }

        byte[] readFrame() throws IOException {
            ByteArrayOutputStream assembled = new ByteArrayOutputStream();
            while (true) {
                int b0 = in.readUnsignedByte();
                int b1 = in.readUnsignedByte();
                boolean fin = (b0 & 0x80) != 0;
                int opcode = b0 & 0x0F;
                boolean masked = (b1 & 0x80) != 0;
                long len = b1 & 0x7F;
                if (len == 126) len = in.readUnsignedShort();
                else if (len == 127) len = in.readLong();
                byte[] mask = null;
                if (masked) { mask = new byte[4]; in.readFully(mask); }
                byte[] payload = new byte[(int) len];
                in.readFully(payload);
                if (masked) { for (int i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3]; }
                if (opcode == 0x09) { sendRawFrame(0x0A, payload); continue; }
                if (opcode == 0x08) throw new EOFException("Steam CM closed connection");
                if (opcode == 0x0A) continue;
                assembled.write(payload);
                if (fin) return assembled.toByteArray();
            }
        }

        void closeQuietly() { try { socket.close(); } catch (Throwable ignored) {} }
    }

    private static final class PbWriter {
        private final ByteArrayOutputStream out = new ByteArrayOutputStream();
        void writeVarint(long v) {
            while ((v & ~0x7FL) != 0L) { out.write((int) ((v & 0x7FL) | 0x80L)); v >>>= 7; }
            out.write((int) v);
        }
        void writeVarintField(int fieldNum, long v) { writeVarint(((long) fieldNum << 3) | 0L); writeVarint(v); }
        void writeFixed64Field(int fieldNum, long v) {
            writeVarint(((long) fieldNum << 3) | 1L);
            for (int i = 0; i < 8; i++) out.write((int) ((v >>> (8 * i)) & 0xFF));
        }
        void writeBytesField(int fieldNum, byte[] b) {
            writeVarint(((long) fieldNum << 3) | 2L);
            writeVarint(b.length);
            out.write(b, 0, b.length);
        }
        void writeStringField(int fieldNum, String s) { writeBytesField(fieldNum, s.getBytes(StandardCharsets.UTF_8)); }
        byte[] toByteArray() { return out.toByteArray(); }
    }

    private static final class PbReader {
        private final byte[] data;
        private int pos;
        private final int end;
        PbReader(byte[] data) { this(data, 0, data.length); }
        PbReader(byte[] data, int start, int end) { this.data = data; this.pos = start; this.end = end; }
        boolean hasMore() { return pos < end; }
        int readTag() { return (int) readVarint(); }
        long readVarint() {
            long res = 0L; int shift = 0;
            while (pos < end) {
                int b = data[pos++] & 0xFF;
                res |= (long) (b & 0x7F) << shift;
                if ((b & 0x80) == 0) return res;
                shift += 7;
                if (shift >= 64) break;
            }
            return res;
        }
        long readFixed64() {
            long v = 0L;
            for (int i = 0; i < 8 && pos < end; i++) v |= ((long) (data[pos++] & 0xFF)) << (8 * i);
            return v;
        }
        byte[] readBytes() {
            int len = (int) readVarint();
            if (len < 0 || pos + len > end) { pos = end; return new byte[0]; }
            byte[] b = new byte[len];
            System.arraycopy(data, pos, b, 0, len);
            pos += len;
            return b;
        }
        String readString() { return new String(readBytes(), StandardCharsets.UTF_8); }
        void skipField(int wireType) {
            if (wireType == 0) readVarint();
            else if (wireType == 1) pos = Math.min(end, pos + 8);
            else if (wireType == 2) { int len = (int) readVarint(); pos = Math.min(end, pos + Math.max(0, len)); }
            else if (wireType == 5) pos = Math.min(end, pos + 4);
            else pos = end;
        }
    }

    // ===================== HTTP & FILE HELPERS =====================
    private static JSONObject steamApiGetJson(String urlStr) throws Exception {
        HttpURLConnection conn = (HttpURLConnection) new URL(urlStr).openConnection();
        conn.setConnectTimeout(15000);
        conn.setReadTimeout(20000);
        conn.setRequestProperty("User-Agent", "Valve/Steam HTTP Client 1.0");
        int code = conn.getResponseCode();
        String eresultHdr = conn.getHeaderField("X-eresult");
        String body = new String(readStreamBytes(code >= 400 ? conn.getErrorStream() : conn.getInputStream()), StandardCharsets.UTF_8);
        conn.disconnect();
        checkSteamHeaderEResult(eresultHdr);
        if (code != 200) throw new Exception("Steam API error (HTTP " + code + ")");
        return new JSONObject(body);
    }

    private static JSONObject steamApiPostProto(String urlStr, byte[] protoBytes) throws Exception {
        String form = "input_protobuf_encoded=" + URLEncoder.encode(Base64.encodeToString(protoBytes, Base64.NO_WRAP), "UTF-8");
        HttpURLConnection conn = (HttpURLConnection) new URL(urlStr).openConnection();
        conn.setRequestMethod("POST");
        conn.setConnectTimeout(15000);
        conn.setReadTimeout(20000);
        conn.setRequestProperty("User-Agent", "Valve/Steam HTTP Client 1.0");
        conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded");
        conn.setDoOutput(true);
        try (OutputStream os = conn.getOutputStream()) {
            os.write(form.getBytes(StandardCharsets.UTF_8));
        }
        int code = conn.getResponseCode();
        String eresultHdr = conn.getHeaderField("X-eresult");
        String body = new String(readStreamBytes(code >= 400 ? conn.getErrorStream() : conn.getInputStream()), StandardCharsets.UTF_8);
        conn.disconnect();
        checkSteamHeaderEResult(eresultHdr);
        if (code != 200) throw new Exception("Steam Auth API error (HTTP " + code + ")");
        return new JSONObject(body);
    }

    private static void checkSteamHeaderEResult(String hdr) throws Exception {
        if (hdr == null || hdr.trim().isEmpty()) return;
        try {
            int er = Integer.parseInt(hdr.trim());
            if (er != 1) throw new Exception(explainSteamEResult(er));
        } catch (NumberFormatException ignored) {}
    }

    private static String explainSteamEResult(int er) {
        switch (er) {
            case 5: return "Invalid Steam username or password.";
            case 15: return "Access denied — make sure your Steam account owns Songs of Syx.";
            case 20: return "Steam service temporarily unavailable. Try again in a moment.";
            case 65:
            case 88: return "Invalid or expired Steam Guard code. Please try again.";
            case 84: return "Steam rate limit reached (too many login attempts). Wait a few minutes.";
            default: return "Steam returned EResult=" + er;
        }
    }

    private static String httpGetString(String urlStr) throws Exception {
        return new String(httpGetBytes(urlStr), StandardCharsets.UTF_8);
    }

    private static byte[] httpGetBytes(String urlStr) throws Exception {
        HttpURLConnection conn = (HttpURLConnection) new URL(urlStr).openConnection();
        conn.setConnectTimeout(12000);
        conn.setReadTimeout(25000);
        conn.setRequestProperty("User-Agent", "Valve/Steam HTTP Client 1.0");
        conn.setRequestProperty("Connection", "keep-alive");
        int code = conn.getResponseCode();
        if (code != 200) {
            try (InputStream err = conn.getErrorStream()) { readStreamBytes(err); } finally { conn.disconnect(); }
            throw new IOException("HTTP " + code + " for " + urlStr);
        }
        try (InputStream is = conn.getInputStream()) { return readStreamBytes(is); }
    }

    private static byte[] readStreamBytes(InputStream is) throws IOException {
        if (is == null) return new byte[0];
        ByteArrayOutputStream bos = new ByteArrayOutputStream(32768);
        byte[] buf = new byte[32768];
        int n;
        while ((n = is.read(buf)) > 0) bos.write(buf, 0, n);
        return bos.toByteArray();
    }

    private static String saveToPublicDownloadSyxDroid(Context ctx, File srcFile, String fileName) {
        if (Build.VERSION.SDK_INT >= 29) {
            try {
                ContentResolver cr = ctx.getContentResolver();
                ContentValues cv = new ContentValues();
                cv.put(MediaStore.Downloads.DISPLAY_NAME, fileName);
                cv.put(MediaStore.Downloads.MIME_TYPE, "application/zip");
                cv.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/SyxDroid");
                Uri uri = cr.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv);
                if (uri != null) {
                    try (InputStream is = new FileInputStream(srcFile);
                         OutputStream os = cr.openOutputStream(uri)) {
                        if (os != null) {
                            byte[] buf = new byte[65536];
                            int n;
                            while ((n = is.read(buf)) > 0) os.write(buf, 0, n);
                        }
                    }
                    return "Download/SyxDroid/" + fileName;
                }
            } catch (Throwable ignored) {}
        }
        try {
            File pubDir = ModManager.getPublicSyxDroidDownloadsDir();
            if (!pubDir.exists()) pubDir.mkdirs();
            copyFile(srcFile, new File(pubDir, fileName));
            return "Download/SyxDroid/" + fileName;
        } catch (Throwable ignored) {}
        return "SyxDroid App Storage/" + fileName;
    }

    private static void copyFile(File src, File dst) throws IOException {
        File parent = dst.getParentFile();
        if (parent != null && !parent.exists()) parent.mkdirs();
        try (InputStream is = new FileInputStream(src); OutputStream os = new FileOutputStream(dst)) {
            byte[] buf = new byte[65536];
            int n;
            while ((n = is.read(buf)) > 0) os.write(buf, 0, n);
        }
    }

    private static byte[] unwrapFuture(Future<byte[]> f) throws Exception {
        try { return f.get(); }
        catch (ExecutionException ee) {
            Throwable cause = ee.getCause();
            if (cause instanceof Exception) throw (Exception) cause;
            throw new Exception(cause != null ? cause.getMessage() : "Chunk worker failed");
        }
    }

    private static void emitSpeedProgress(Callback cb, int doneChunks, int totalChunks, long bytes, long startTimeMs) {
        int pct = totalChunks > 0 ? Math.min(100, (doneChunks * 100) / totalChunks) : 100;
        double elapsedSec = Math.max(0.2, (System.currentTimeMillis() - startTimeMs) / 1000.0);
        double bps = bytes / elapsedSec;
        String speedStr = bps >= (1024.0 * 1024.0)
            ? String.format(Locale.US, "%.1f MB/s", bps / (1024.0 * 1024.0))
            : String.format(Locale.US, "%.0f KB/s", bps / 1024.0);
        emit(cb, "Downloading game... " + pct + "% • " + speedStr + " (" + doneChunks + "/" + totalChunks + " chunks • " + ModManager.formatSize(bytes) + ")");
    }

    private static void checkCancelled(AtomicBoolean cancelFlag) throws Exception {
        if (cancelFlag != null && cancelFlag.get()) throw new Exception("Cancelled by user.");
    }

    private static int readIntLE(byte[] b, int off) {
        return (b[off] & 0xFF) | ((b[off + 1] & 0xFF) << 8) | ((b[off + 2] & 0xFF) << 16) | ((b[off + 3] & 0xFF) << 24);
    }

    private static void writeIntLE(byte[] b, int off, int v) {
        b[off] = (byte) (v & 0xFF);
        b[off + 1] = (byte) ((v >>> 8) & 0xFF);
        b[off + 2] = (byte) ((v >>> 16) & 0xFF);
        b[off + 3] = (byte) ((v >>> 24) & 0xFF);
    }

    private static String toHexLower(byte[] bytes) {
        if (bytes == null) return "";
        char[] hex = "0123456789abcdef".toCharArray();
        char[] out = new char[bytes.length * 2];
        for (int i = 0; i < bytes.length; i++) {
            int v = bytes[i] & 0xFF;
            out[i * 2] = hex[v >>> 4];
            out[i * 2 + 1] = hex[v & 0x0F];
        }
        return new String(out);
    }

    private static String sanitizeEntryPath(String raw) {
        if (raw == null) return "";
        String s = raw.replace('\\', '/');
        while (s.startsWith("/")) s = s.substring(1);
        if (s.contains("..")) return "";
        return s;
    }

    private static void emit(Callback cb, String msg) {
        if (cb != null) cb.onStatus(msg);
    }
}

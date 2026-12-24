#!/usr/bin/env bash
set -e

# 1. Create SteamDirectGameDownloader.java (One-time Steam auth + Steam Guard Mobile/Code + VDF manifest lookup + 10-thread CDN depot download)
cat << 'EOF' > app/src/main/java/com/syx/android/SteamDirectGameDownloader.java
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
EOF
echo "1. Created SteamDirectGameDownloader.java!"

# 2. Create WhatsNewHelper.java (SyxDroid-styled dark emerald What's New dialog for v1.0.5)
cat << 'EOF' > app/src/main/java/com/syx/android/WhatsNewHelper.java
package com.syx.android;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.Window;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

public final class WhatsNewHelper {
    private static final int WHATS_NEW_VERSION = 25; // SyxDroid v1.0.5
    private static final int COL_CARD = 0xFF131B17;
    private static final int COL_STROKE = 0xFF283D32;
    private static final int COL_ACCENT = 0xFF5CE67C;
    private static final int COL_TEXT = 0xFFE8F0EC;
    private static final int COL_MUTED = 0xFF93A89D;

    private WhatsNewHelper() {}

    public static void showIfFirstLaunchForVersion(Activity act) {
        SharedPreferences sp = act.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE);
        if (sp.getInt("whats_new_seen_ver", 0) < WHATS_NEW_VERSION) {
            sp.edit().putInt("whats_new_seen_ver", WHATS_NEW_VERSION).apply();
            show(act);
        }
    }

    public static void show(Activity act) {
        final Dialog dlg = new Dialog(act);
        dlg.requestWindowFeature(Window.FEATURE_NO_TITLE);

        LinearLayout card = new LinearLayout(act);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(act, 20), dp(act, 18), dp(act, 20), dp(act, 16));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(COL_CARD);
        bg.setCornerRadius(dp(act, 18));
        bg.setStroke(dp(act, 1), COL_STROKE);
        card.setBackground(bg);

        // Header badge + Title
        TextView badge = new TextView(act);
        badge.setText("SYXDROID UPDATE");
        badge.setTextColor(COL_ACCENT);
        badge.setTextSize(10);
        badge.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(badge);

        TextView title = new TextView(act);
        title.setText("What's New in v1.0.5");
        title.setTextColor(COL_TEXT);
        title.setTextSize(20);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setPadding(0, dp(act, 2), 0, dp(act, 12));
        card.addView(title);

        ScrollView scroll = new ScrollView(act);
        LinearLayout list = new LinearLayout(act);
        list.setOrientation(LinearLayout.VERTICAL);

        addItem(act, list, "Direct Steam Game Download (One-Time Login)",
            "Open the new Steam tab to sign in once, verify with Steam Mobile App or Steam Guard code, and download Songs of Syx V71 directly as a .ZIP — no PC needed. Login data is never saved.");
        addItem(act, list, "Physical Controller & Handheld Support",
            "Play on Retroid Pocket, handhelds, or USB/Bluetooth gamepads: Left Stick pans the camera, Right Stick moves the cursor, triggers zoom, and all 16 buttons are remappable in Settings or Quick Menu.");
        addItem(act, list, "Optional Screen Touch Gestures & Smooth Pinch Zoom",
            "Toggle ON/OFF in Settings or Quick Menu: choose 1-Finger or 2-Finger map drag, adjust scroll sensitivity, zoom smoothly with custom pinch tracking, silent 2-finger tap to pause, and long-press to right-click.");
        addItem(act, list, "Latest Steam Build (26265220) Compatibility",
            "Added compatibility for updated V71 military barracks configs (STAT/TRAINING) so newer Steam builds start cleanly.");

        // Backup tip box
        LinearLayout tipBox = new LinearLayout(act);
        tipBox.setOrientation(LinearLayout.VERTICAL);
        tipBox.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        GradientDrawable tipBg = new GradientDrawable();
        tipBg.setColor(0xFF19241E);
        tipBg.setCornerRadius(dp(act, 12));
        tipBg.setStroke(dp(act, 1), 0xFF283830);
        tipBox.setBackground(tipBg);
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(-1, -2);
        tLp.topMargin = dp(act, 6);
        tipBox.setLayoutParams(tLp);

        TextView tipTv = new TextView(act);
        tipTv.setText("Tip: Back up your cities before updating via Saves → Export All Saves as Backup (.ZIP).");
        tipTv.setTextColor(COL_MUTED);
        tipTv.setTextSize(11);
        tipBox.addView(tipTv);
        list.addView(tipBox);

        scroll.addView(list);
        LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(-1, 0, 1.0f);
        card.addView(scroll, sLp);

        // Action row
        LinearLayout footer = new LinearLayout(act);
        footer.setOrientation(LinearLayout.HORIZONTAL);
        footer.setGravity(Gravity.END);
        footer.setPadding(0, dp(act, 14), 0, 0);

        Button okBtn = new Button(act);
        okBtn.setText("Got it");
        okBtn.setAllCaps(false);
        okBtn.setTextSize(13);
        okBtn.setTypeface(Typeface.DEFAULT_BOLD);
        okBtn.setTextColor(0xFF0A2912);
        GradientDrawable btnBg = new GradientDrawable();
        btnBg.setColor(COL_ACCENT);
        btnBg.setCornerRadius(dp(act, 14));
        okBtn.setBackground(btnBg);
        okBtn.setPadding(dp(act, 24), dp(act, 8), dp(act, 24), dp(act, 8));
        okBtn.setMinimumHeight(0);
        okBtn.setOnClickListener(v -> dlg.dismiss());
        footer.addView(okBtn);
        card.addView(footer);

        dlg.setContentView(card);
        if (dlg.getWindow() != null) {
            dlg.getWindow().setBackgroundDrawable(new ColorDrawable(0x00000000));
            int maxW = Math.min(dp(act, 360), Math.round(act.getResources().getDisplayMetrics().widthPixels * 0.90f));
            int maxH = Math.round(act.getResources().getDisplayMetrics().heightPixels * 0.78f);
            dlg.getWindow().setLayout(maxW, maxH);
        }
        dlg.show();
    }

    private static void addItem(Context ctx, LinearLayout parent, String heading, String body) {
        LinearLayout box = new LinearLayout(ctx);
        box.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(ctx, 12);
        box.setLayoutParams(lp);

        TextView h = new TextView(ctx);
        h.setText("• " + heading);
        h.setTextColor(COL_ACCENT);
        h.setTextSize(13);
        h.setTypeface(Typeface.DEFAULT_BOLD);
        box.addView(h);

        TextView b = new TextView(ctx);
        b.setText(body);
        b.setTextColor(COL_TEXT);
        b.setTextSize(12);
        b.setPadding(dp(ctx, 10), dp(ctx, 3), 0, 0);
        box.addView(b);

        parent.addView(box);
    }

    private static int dp(Context ctx, int v) {
        return Math.round(v * ctx.getResources().getDisplayMetrics().density);
    }
}
EOF
echo "2. Created WhatsNewHelper.java!"

# 3. Add importZipFileToDir(File, File, ProgressListener) overload to SyxGameImporter.java for direct local Steam ZIP import
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/SyxGameImporter.java"
with open(path, "r", encoding="utf-8") as f:
    s = f.read()

if "importZipFileToDir(" not in s:
    anchor = "    public static Report importZipToDir(Context context, Uri zipUri, File targetDir, ProgressListener listener) throws IOException {"
    assert anchor in s, "importZipToDir signature not found in SyxGameImporter.java"
    helper = '''    public static Report importZipFileToDir(File zipFile, File targetDir, ProgressListener listener) throws IOException {
        try (InputStream rawIn = new FileInputStream(zipFile)) {
            return importZipStreamToDir(rawIn, targetDir, listener);
        }
    }

    public static Report importZipToDir(Context context, Uri zipUri, File targetDir, ProgressListener listener) throws IOException {
        try (InputStream rawIn = context.getContentResolver().openInputStream(zipUri)) {
            if (rawIn == null) throw new IOException("Could not open selected ZIP file.");
            return importZipStreamToDir(rawIn, targetDir, listener);
        }
    }

    private static Report importZipStreamToDir(InputStream rawIn, File targetDir, ProgressListener listener) throws IOException {'''

    s = s.replace(anchor, helper, 1)
    old_try = '''        try (InputStream rawIn = context.getContentResolver().openInputStream(zipUri);
             ZipInputStream zis = new ZipInputStream(new BufferedInputStream(rawIn))) {'''
    new_try = '''        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(rawIn))) {'''
    assert old_try in s, "rawIn try-with-resources not found in SyxGameImporter.java"
    s = s.replace(old_try, new_try, 1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(s)
print("3. Added importZipFileToDir() to SyxGameImporter.java!")
PYEOF

# 4. Upgrade ModsScreenHelper.java -> "Steam" screen with 3 SyxDroid tabs: Game Download, Steam Workshop & Instance Mods
cat << 'EOF' > app/src/main/java/com/syx/android/ModsScreenHelper.java
package com.syx.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.atomic.AtomicBoolean;

public final class ModsScreenHelper {
    private static final int COL_BG = 0xFF0E1210;
    private static final int COL_CARD = 0xFF171F1B;
    private static final int COL_CARD_STROKE = 0xFF283830;
    private static final int COL_ACCENT = 0xFF5CE67C;
    private static final int COL_TEXT = 0xFFE8F0EC;
    private static final int COL_MUTED = 0xFF8FA398;

    public interface Host {
        List<MainActivity.GameInstance> getInstances();
        ExecutorService getIoExecutor();
        void onBackHome();
        void requestPickModZip(MainActivity.GameInstance targetInst, Runnable onImported);
        void onSteamGameZipDownloaded(File localZipFile, String displayLabel);
    }

    private static int dp(Context ctx, int v) {
        return Math.round(v * ctx.getResources().getDisplayMetrics().density);
    }

    private static GradientDrawable cardDrawable(int fill, int stroke, int radiusPx) {
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(fill);
        gd.setCornerRadius(radiusPx);
        if (stroke != 0) gd.setStroke(2, stroke);
        return gd;
    }

    // initialTab: 0 = Game (Steam Login), 1 = Steam Workshop, 2 = Instance Mods
    public static void openModsPage(final Activity act, final Host host, final String initialInstId, final int initialTab, int topSafeInset, int bottomSafeInset) {
        final List<MainActivity.GameInstance> instances = host.getInstances();
        MainActivity.GameInstance found = instances.isEmpty() ? null : instances.get(0);
        if (initialInstId != null) {
            for (MainActivity.GameInstance gi : instances) {
                if (initialInstId.equals(gi.id)) {
                    found = gi;
                    break;
                }
            }
        }
        final MainActivity.GameInstance[] currentInst = new MainActivity.GameInstance[]{found};
        final int[] currentTab = new int[]{Math.max(0, Math.min(2, initialTab))};

        LinearLayout page = new LinearLayout(act);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setBackgroundColor(COL_BG);
        page.setPadding(0, topSafeInset, 0, bottomSafeInset);

        // Top Bar
        LinearLayout topBar = new LinearLayout(act);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(act, 14), dp(act, 8), dp(act, 14), dp(act, 10));

        TextView backBtn = new TextView(act);
        backBtn.setText("←");
        backBtn.setTextColor(COL_TEXT);
        backBtn.setTextSize(20);
        backBtn.setGravity(Gravity.CENTER);
        backBtn.setLayoutParams(new LinearLayout.LayoutParams(dp(act, 40), dp(act, 40)));
        backBtn.setBackground(cardDrawable(0xFF1A241E, COL_CARD_STROKE, dp(act, 20)));
        backBtn.setOnClickListener(v -> host.onBackHome());
        topBar.addView(backBtn);

        LinearLayout titleCol = new LinearLayout(act);
        titleCol.setOrientation(LinearLayout.VERTICAL);
        titleCol.setPadding(dp(act, 12), 0, 0, 0);

        TextView titleTv = new TextView(act);
        titleTv.setText("Steam");
        titleTv.setTextColor(COL_TEXT);
        titleTv.setTextSize(19);
        titleTv.setTypeface(Typeface.DEFAULT_BOLD);
        titleCol.addView(titleTv);

        TextView subTv = new TextView(act);
        subTv.setText("Download Songs of Syx, Steam Workshop & Mods");
        subTv.setTextColor(COL_MUTED);
        subTv.setTextSize(11);
        titleCol.addView(subTv);

        topBar.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1.0f));

        TextView helpBtn = new TextView(act);
        helpBtn.setText("?");
        helpBtn.setTextColor(COL_TEXT);
        helpBtn.setTextSize(16);
        helpBtn.setGravity(Gravity.CENTER);
        helpBtn.setLayoutParams(new LinearLayout.LayoutParams(dp(act, 38), dp(act, 38)));
        helpBtn.setBackground(cardDrawable(0xFF1A241E, COL_CARD_STROKE, dp(act, 19)));
        helpBtn.setOnClickListener(v -> new AlertDialog.Builder(act)
            .setTitle("How the Steam Hub Works")
            .setMessage("1. Game Tab (One-Time Steam Login):\nSign into the Steam account that owns Songs of Syx (AppID 1162750). Approve via Steam Mobile App or enter your Steam Guard code to download the supported V71 build as a .ZIP directly into Download/SyxDroid/. Login details are never stored.\n\n"
                + "2. Workshop Tab (Anonymous):\nPaste any Songs of Syx Workshop link or ID to download mods anonymously without logging in.\n\n"
                + "3. Mods Tab:\nImport mod .ZIPs into any game instance, toggle mods ON/OFF, and adjust load order with ▲ / ▼.")
            .setPositiveButton("Got it", null)
            .show());
        topBar.addView(helpBtn);
        page.addView(topBar);

        // Three-Tab Pill Switcher (SyxDroid Dark-Emerald Style)
        LinearLayout tabRow = new LinearLayout(act);
        tabRow.setOrientation(LinearLayout.HORIZONTAL);
        tabRow.setPadding(dp(act, 14), 0, dp(act, 14), dp(act, 10));

        final TextView tabGame = tabPill(act, "⬇ Game", currentTab[0] == 0);
        final TextView tabWs = tabPill(act, "🌐 Workshop", currentTab[0] == 1);
        final TextView tabMods = tabPill(act, "📦 Mods", currentTab[0] == 2);

        LinearLayout.LayoutParams t1Lp = new LinearLayout.LayoutParams(0, dp(act, 38), 1.0f);
        t1Lp.rightMargin = dp(act, 4);
        LinearLayout.LayoutParams t2Lp = new LinearLayout.LayoutParams(0, dp(act, 38), 1.0f);
        t2Lp.leftMargin = dp(act, 4);
        t2Lp.rightMargin = dp(act, 4);
        LinearLayout.LayoutParams t3Lp = new LinearLayout.LayoutParams(0, dp(act, 38), 1.0f);
        t3Lp.leftMargin = dp(act, 4);

        tabRow.addView(tabGame, t1Lp);
        tabRow.addView(tabWs, t2Lp);
        tabRow.addView(tabMods, t3Lp);
        page.addView(tabRow);

        ScrollView scroll = new ScrollView(act);
        scroll.setFillViewport(true);
        final LinearLayout content = new LinearLayout(act);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(act, 14), dp(act, 4), dp(act, 14), dp(act, 24));
        scroll.addView(content, new ScrollView.LayoutParams(-1, -2));
        page.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1.0f));

        final Runnable[] renderRef = new Runnable[1];
        renderRef[0] = () -> {
            styleTabPill(act, tabGame, currentTab[0] == 0);
            styleTabPill(act, tabWs, currentTab[0] == 1);
            styleTabPill(act, tabMods, currentTab[0] == 2);
            content.removeAllViews();
            if (currentTab[0] == 0) {
                buildSteamGameTab(act, host, content, renderRef[0]);
            } else if (currentTab[0] == 1) {
                buildWorkshopTab(act, host, content, instances, currentInst, () -> {
                    currentTab[0] = 2;
                    renderRef[0].run();
                }, renderRef[0]);
            } else {
                buildInstanceModsTab(act, host, content, instances, currentInst, renderRef[0]);
            }
        };

        tabGame.setOnClickListener(v -> { currentTab[0] = 0; renderRef[0].run(); });
        tabWs.setOnClickListener(v -> { currentTab[0] = 1; renderRef[0].run(); });
        tabMods.setOnClickListener(v -> { currentTab[0] = 2; renderRef[0].run(); });

        renderRef[0].run();
        act.setContentView(page);
    }

    // ===================== TAB 0: DIRECT STEAM GAME DOWNLOAD (ONE-TIME LOGIN) =====================
    private static void buildSteamGameTab(
        final Activity act,
        final Host host,
        final LinearLayout content,
        final Runnable refreshPage
    ) {
        LinearLayout card = new LinearLayout(act);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(act, 16), dp(act, 16), dp(act, 16), dp(act, 16));
        card.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 16)));
        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(-1, -2);
        cLp.bottomMargin = dp(act, 14);
        card.setLayoutParams(cLp);

        TextView hdr = new TextView(act);
        hdr.setText("Download Songs of Syx from Steam");
        hdr.setTextColor(COL_ACCENT);
        hdr.setTextSize(15);
        hdr.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(hdr);

        TextView privacyTv = new TextView(act);
        privacyTv.setText("One-time sign-in sent directly to Valve's Steam servers — your login details and tokens are NEVER saved. Approve in the Steam Mobile app or enter your Steam Guard code when prompted.");
        privacyTv.setTextColor(COL_MUTED);
        privacyTv.setTextSize(11);
        privacyTv.setPadding(0, dp(act, 4), 0, dp(act, 12));
        card.addView(privacyTv);

        // Steam Username
        final EditText userInput = new EditText(act);
        userInput.setHint("Steam account username");
        userInput.setTextColor(COL_TEXT);
        userInput.setHintTextColor(COL_MUTED);
        userInput.setTextSize(13);
        userInput.setSingleLine(true);
        userInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD);
        userInput.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        userInput.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams uLp = new LinearLayout.LayoutParams(-1, -2);
        uLp.bottomMargin = dp(act, 8);
        userInput.setLayoutParams(uLp);
        card.addView(userInput);

        // Steam Password + Show/Hide Toggle
        LinearLayout passRow = new LinearLayout(act);
        passRow.setOrientation(LinearLayout.HORIZONTAL);
        passRow.setGravity(Gravity.CENTER_VERTICAL);
        passRow.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams prLp = new LinearLayout.LayoutParams(-1, -2);
        prLp.bottomMargin = dp(act, 12);
        passRow.setLayoutParams(prLp);

        final EditText passInput = new EditText(act);
        passInput.setHint("Steam password (not saved)");
        passInput.setTextColor(COL_TEXT);
        passInput.setHintTextColor(COL_MUTED);
        passInput.setTextSize(13);
        passInput.setSingleLine(true);
        passInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        passInput.setBackgroundColor(0x00000000);
        passInput.setPadding(dp(act, 12), dp(act, 10), dp(act, 8), dp(act, 10));
        passRow.addView(passInput, new LinearLayout.LayoutParams(0, -2, 1.0f));

        final boolean[] showPass = new boolean[]{false};
        final TextView eyeBtn = new TextView(act);
        eyeBtn.setText("👁");
        eyeBtn.setTextColor(COL_MUTED);
        eyeBtn.setTextSize(16);
        eyeBtn.setGravity(Gravity.CENTER);
        eyeBtn.setPadding(dp(act, 10), dp(act, 6), dp(act, 12), dp(act, 6));
        eyeBtn.setOnClickListener(v -> {
            showPass[0] = !showPass[0];
            passInput.setInputType(showPass[0]
                ? (InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD)
                : (InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD));
            passInput.setSelection(passInput.getText().length());
            eyeBtn.setTextColor(showPass[0] ? COL_ACCENT : COL_MUTED);
        });
        passRow.addView(eyeBtn);
        card.addView(passRow);

        // Supported Version Selector
        TextView verHdr = new TextView(act);
        verHdr.setText("Supported Game Version");
        verHdr.setTextColor(COL_TEXT);
        verHdr.setTextSize(12);
        verHdr.setTypeface(Typeface.DEFAULT_BOLD);
        verHdr.setPadding(0, 0, 0, dp(act, 6));
        card.addView(verHdr);

        final String[] selectedBranch = new String[]{"public"};
        LinearLayout branchRow = new LinearLayout(act);
        branchRow.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams brLp = new LinearLayout.LayoutParams(-1, -2);
        brLp.bottomMargin = dp(act, 10);
        branchRow.setLayoutParams(brLp);

        final TextView brPublic = tabPill(act, "V71 Stable (Recommended)", true);
        final TextView brEa = tabPill(act, "V71 EA (eav71)", false);
        brPublic.setTextSize(11);
        brEa.setTextSize(11);
        LinearLayout.LayoutParams b1Lp = new LinearLayout.LayoutParams(0, dp(act, 36), 1.15f);
        b1Lp.rightMargin = dp(act, 5);
        LinearLayout.LayoutParams b2Lp = new LinearLayout.LayoutParams(0, dp(act, 36), 0.85f);
        b2Lp.leftMargin = dp(act, 5);
        branchRow.addView(brPublic, b1Lp);
        branchRow.addView(brEa, b2Lp);
        card.addView(branchRow);

        brPublic.setOnClickListener(v -> {
            selectedBranch[0] = "public";
            styleTabPill(act, brPublic, true);
            styleTabPill(act, brEa, false);
        });
        brEa.setOnClickListener(v -> {
            selectedBranch[0] = "eav71";
            styleTabPill(act, brPublic, false);
            styleTabPill(act, brEa, true);
        });

        // Optional Manifest ID
        final EditText manifestInput = new EditText(act);
        manifestInput.setHint("Advanced: Custom Manifest ID (leave blank for latest)");
        manifestInput.setTextColor(COL_TEXT);
        manifestInput.setHintTextColor(COL_MUTED);
        manifestInput.setTextSize(11);
        manifestInput.setSingleLine(true);
        manifestInput.setInputType(InputType.TYPE_CLASS_NUMBER);
        manifestInput.setPadding(dp(act, 12), dp(act, 9), dp(act, 12), dp(act, 9));
        manifestInput.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams mLp = new LinearLayout.LayoutParams(-1, -2);
        mLp.bottomMargin = dp(act, 10);
        manifestInput.setLayoutParams(mLp);
        card.addView(manifestInput);

        final TextView statusTv = new TextView(act);
        statusTv.setText("Downloads Songs of Syx V71 (AppID 1162750) directly into Download/SyxDroid/ — PC bloat skipped.");
        statusTv.setTextColor(COL_MUTED);
        statusTv.setTextSize(11);
        statusTv.setPadding(0, 0, 0, dp(act, 10));
        card.addView(statusTv);

        LinearLayout actRow = new LinearLayout(act);
        actRow.setOrientation(LinearLayout.HORIZONTAL);

        final Button downloadBtn = pillActionBtn(act, "⬇ Sign In & Download Game", true);
        final Button cancelBtn = pillActionBtn(act, "Cancel", false);
        cancelBtn.setVisibility(View.GONE);
        LinearLayout.LayoutParams canLp = new LinearLayout.LayoutParams(0, dp(act, 42), 0.7f);
        canLp.leftMargin = dp(act, 8);

        actRow.addView(downloadBtn, new LinearLayout.LayoutParams(0, dp(act, 42), 1.6f));
        actRow.addView(cancelBtn, canLp);
        card.addView(actRow);
        content.addView(card);

        final AtomicBoolean[] activeCancel = new AtomicBoolean[]{null};
        final AlertDialog[] guardDialogRef = new AlertDialog[]{null};

        cancelBtn.setOnClickListener(v -> {
            if (activeCancel[0] != null) {
                activeCancel[0].set(true);
                statusTv.setTextColor(0xFFFFB74D);
                statusTv.setText("Cancelling download...");
            }
        });

        downloadBtn.setOnClickListener(v -> {
            final String u = userInput.getText().toString().trim();
            final String p = passInput.getText().toString();
            final String br = selectedBranch[0];
            final String man = manifestInput.getText().toString().trim();
            if (u.isEmpty() || p.isEmpty()) {
                Toast.makeText(act, "Enter your Steam username and password", Toast.LENGTH_SHORT).show();
                return;
            }

            // Clear password box immediately from UI for privacy
            passInput.setText("");

            final AtomicBoolean cancelFlag = new AtomicBoolean(false);
            activeCancel[0] = cancelFlag;
            downloadBtn.setEnabled(false);
            downloadBtn.setText("Working...");
            cancelBtn.setVisibility(View.VISIBLE);
            statusTv.setTextColor(COL_ACCENT);
            statusTv.setText("Connecting to Valve Steam servers...");

            host.getIoExecutor().execute(() -> {
                try {
                    final SteamDirectGameDownloader.GameDownloadResult res = SteamDirectGameDownloader.downloadGameOneTime(
                        act,
                        u,
                        p,
                        br,
                        man,
                        cancelFlag,
                        new SteamDirectGameDownloader.Callback() {
                            @Override
                            public void onStatus(String message) {
                                act.runOnUiThread(() -> statusTv.setText(message));
                            }

                            @Override
                            public void onGuardRequired(boolean allowMobileApproval, boolean allowDeviceCode, boolean allowEmailCode, String hint, SteamDirectGameDownloader.GuardCodeSubmitter submitter) {
                                act.runOnUiThread(() -> {
                                    if (guardDialogRef[0] != null && guardDialogRef[0].isShowing()) {
                                        guardDialogRef[0].dismiss();
                                    }
                                    guardDialogRef[0] = showSteamGuardDialog(act, allowMobileApproval, allowDeviceCode, allowEmailCode, hint, submitter);
                                });
                            }

                            @Override
                            public void onGuardResolved() {
                                act.runOnUiThread(() -> {
                                    if (guardDialogRef[0] != null && guardDialogRef[0].isShowing()) {
                                        guardDialogRef[0].dismiss();
                                    }
                                    guardDialogRef[0] = null;
                                });
                            }
                        }
                    );

                    act.runOnUiThread(() -> {
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Sign In & Download Game");
                        cancelBtn.setVisibility(View.GONE);
                        activeCancel[0] = null;
                        statusTv.setTextColor(COL_ACCENT);
                        statusTv.setText("Saved: " + res.savedLocation + " (" + ModManager.formatSize(res.sizeBytes) + ")");
                        refreshPage.run();

                        new AlertDialog.Builder(act)
                            .setTitle("Songs of Syx Downloaded!")
                            .setMessage("Saved to:\n" + res.savedLocation + "\n(" + ModManager.formatSize(res.sizeBytes) + ")\n\nYour Steam login was cleared and not saved.\n\nImport this build into a game instance now?")
                            .setPositiveButton("Import to Instance", (d, w) -> host.onSteamGameZipDownloaded(res.localCopy, res.fileName))
                            .setNegativeButton("Later", null)
                            .show();
                    });
                } catch (final Exception e) {
                    act.runOnUiThread(() -> {
                        if (guardDialogRef[0] != null && guardDialogRef[0].isShowing()) {
                            guardDialogRef[0].dismiss();
                            guardDialogRef[0] = null;
                        }
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Sign In & Download Game");
                        cancelBtn.setVisibility(View.GONE);
                        activeCancel[0] = null;
                        statusTv.setTextColor(0xFFFF8A80);
                        statusTv.setText("Error: " + e.getMessage());
                    });
                }
            });
        });

        // Downloaded Game Archives Section
        List<File> gameZips = SteamDirectGameDownloader.listDownloadedGameZips(act);
        addSectionLabel(act, content, "Downloaded Game Archives (" + gameZips.size() + ")", COL_ACCENT);
        if (gameZips.isEmpty()) {
            addSubNote(act, content, "No Steam game downloads yet. Sign in above to download your owned Songs of Syx V71 copy directly.");
            return;
        }

        for (final File z : gameZips) {
            LinearLayout row = new LinearLayout(act);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(act, 14), dp(act, 12), dp(act, 10), dp(act, 12));
            row.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 14)));
            LinearLayout.LayoutParams rLp = new LinearLayout.LayoutParams(-1, -2);
            rLp.bottomMargin = dp(act, 8);
            row.setLayoutParams(rLp);

            LinearLayout info = new LinearLayout(act);
            info.setOrientation(LinearLayout.VERTICAL);

            TextView fn = new TextView(act);
            fn.setText(z.getName());
            fn.setTextColor(COL_TEXT);
            fn.setTextSize(12);
            fn.setTypeface(Typeface.DEFAULT_BOLD);
            info.addView(fn);

            TextView meta = new TextView(act);
            meta.setText("Download/SyxDroid • " + ModManager.formatSize(z.length()));
            meta.setTextColor(COL_MUTED);
            meta.setTextSize(11);
            info.addView(meta);

            row.addView(info, new LinearLayout.LayoutParams(0, -2, 1.0f));

            Button impBtn = pillActionBtn(act, "Import", true);
            impBtn.setPadding(dp(act, 12), dp(act, 4), dp(act, 12), dp(act, 4));
            impBtn.setOnClickListener(v -> host.onSteamGameZipDownloaded(z, z.getName()));
            row.addView(impBtn, new LinearLayout.LayoutParams(-2, dp(act, 34)));

            TextView delBtn = smallIconBtn(act, "🗑", 0xFFFF8A80);
            delBtn.setOnClickListener(v -> {
                z.delete();
                refreshPage.run();
            });
            row.addView(delBtn);

            content.addView(row);
        }
    }

    private static AlertDialog showSteamGuardDialog(
        Activity act,
        boolean allowMobileApproval,
        boolean allowDeviceCode,
        boolean allowEmailCode,
        String emailHint,
        final SteamDirectGameDownloader.GuardCodeSubmitter submitter
    ) {
        LinearLayout box = new LinearLayout(act);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(act, 20), dp(act, 14), dp(act, 20), dp(act, 6));

        StringBuilder msg = new StringBuilder();
        if (allowMobileApproval) {
            msg.append("• Open the Steam Mobile app and tap Approve — download will start automatically.\n\n");
        }
        if (allowDeviceCode) {
            msg.append("• Or enter your 5-character Steam Guard mobile code below:");
        } else if (allowEmailCode) {
            msg.append("• Enter the 5-character Steam Guard code sent to your email");
            if (emailHint != null && !emailHint.isEmpty()) msg.append(" (").append(emailHint).append(")");
            msg.append(":");
        }

        TextView tv = new TextView(act);
        tv.setText(msg.toString());
        tv.setTextSize(13);
        box.addView(tv);

        final EditText codeInput = new EditText(act);
        codeInput.setHint("5-character Steam Guard code");
        codeInput.setSingleLine(true);
        codeInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS);
        if (allowDeviceCode || allowEmailCode) {
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
            lp.topMargin = dp(act, 10);
            codeInput.setLayoutParams(lp);
            box.addView(codeInput);
        }

        final int codeType = allowDeviceCode ? 3 : 2;
        AlertDialog.Builder b = new AlertDialog.Builder(act)
            .setTitle("Steam Guard Verification")
            .setView(box)
            .setCancelable(false)
            .setNegativeButton("Cancel", (d, w) -> submitter.cancel());

        if (allowDeviceCode || allowEmailCode) {
            b.setPositiveButton("Verify Code", null);
        }

        final AlertDialog dlg = b.create();
        dlg.show();

        if (allowDeviceCode || allowEmailCode) {
            Button pos = dlg.getButton(AlertDialog.BUTTON_POSITIVE);
            if (pos != null) {
                pos.setOnClickListener(v -> {
                    String c = codeInput.getText().toString().trim();
                    if (c.length() < 4) {
                        Toast.makeText(act, "Enter the 5-character Steam Guard code", Toast.LENGTH_SHORT).show();
                        return;
                    }
                    pos.setEnabled(false);
                    pos.setText("Verifying...");
                    submitter.submitCode(c, codeType);
                });
            }
        }
        return dlg;
    }

    // ===================== TAB 2: INSTANCE MODS MANAGER =====================
    private static void buildInstanceModsTab(
        final Activity act,
        final Host host,
        final LinearLayout content,
        final List<MainActivity.GameInstance> instances,
        final MainActivity.GameInstance[] currentInst,
        final Runnable refreshPage
    ) {
        if (instances.isEmpty() || currentInst[0] == null) {
            addSubNote(act, content, "Create a game instance on the Home tab first to manage mods.");
            return;
        }
        final MainActivity.GameInstance inst = currentInst[0];

        LinearLayout card = new LinearLayout(act);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(act, 14), dp(act, 14), dp(act, 14), dp(act, 14));
        card.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 16)));
        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(-1, -2);
        cLp.bottomMargin = dp(act, 12);
        card.setLayoutParams(cLp);

        TextView instHdr = new TextView(act);
        instHdr.setText("Manage mods for instance");
        instHdr.setTextColor(COL_ACCENT);
        instHdr.setTextSize(12);
        instHdr.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(instHdr);

        LinearLayout pickerRow = new LinearLayout(act);
        pickerRow.setOrientation(LinearLayout.HORIZONTAL);
        pickerRow.setGravity(Gravity.CENTER_VERTICAL);
        pickerRow.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        pickerRow.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 12)));
        LinearLayout.LayoutParams pLp = new LinearLayout.LayoutParams(-1, -2);
        pLp.topMargin = dp(act, 6);
        pLp.bottomMargin = dp(act, 10);
        pickerRow.setLayoutParams(pLp);

        TextView instNameTv = new TextView(act);
        instNameTv.setText(inst.name);
        instNameTv.setTextColor(COL_TEXT);
        instNameTv.setTextSize(15);
        instNameTv.setTypeface(Typeface.DEFAULT_BOLD);
        pickerRow.addView(instNameTv, new LinearLayout.LayoutParams(0, -2, 1.0f));

        TextView arrowTv = new TextView(act);
        arrowTv.setText("▼");
        arrowTv.setTextColor(COL_ACCENT);
        arrowTv.setTextSize(12);
        pickerRow.addView(arrowTv);

        pickerRow.setOnClickListener(v -> {
            String[] names = new String[instances.size()];
            for (int i = 0; i < instances.size(); i++) names[i] = instances.get(i).name;
            new AlertDialog.Builder(act)
                .setTitle("Choose Instance")
                .setItems(names, (d, w) -> {
                    currentInst[0] = instances.get(w);
                    refreshPage.run();
                })
                .show();
        });
        card.addView(pickerRow);

        LinearLayout btnRow = new LinearLayout(act);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);
        btnRow.setGravity(Gravity.CENTER_VERTICAL);

        Button importBtn = pillActionBtn(act, "＋ Import Mod ZIP", true);
        importBtn.setOnClickListener(v -> showImportModSourceDialog(act, host, inst, refreshPage));
        btnRow.addView(importBtn, new LinearLayout.LayoutParams(0, dp(act, 40), 1.4f));

        Button enAllBtn = pillActionBtn(act, "All ON", false);
        LinearLayout.LayoutParams eLp = new LinearLayout.LayoutParams(0, dp(act, 40), 0.8f);
        eLp.leftMargin = dp(act, 6);
        enAllBtn.setLayoutParams(eLp);
        enAllBtn.setOnClickListener(v -> {
            ModManager.setAllModsEnabled(act, inst.id, inst.dir, true);
            refreshPage.run();
        });
        btnRow.addView(enAllBtn);

        Button disAllBtn = pillActionBtn(act, "All OFF", false);
        LinearLayout.LayoutParams dLp = new LinearLayout.LayoutParams(0, dp(act, 40), 0.8f);
        dLp.leftMargin = dp(act, 6);
        disAllBtn.setLayoutParams(dLp);
        disAllBtn.setOnClickListener(v -> {
            ModManager.setAllModsEnabled(act, inst.id, inst.dir, false);
            refreshPage.run();
        });
        btnRow.addView(disAllBtn);

        card.addView(btnRow);

        TextView tipTv = new TextView(act);
        tipTv.setText("Active mods load top-to-bottom. Use ▲ / ▼ to change load order.");
        tipTv.setTextColor(COL_MUTED);
        tipTv.setTextSize(11);
        tipTv.setPadding(0, dp(act, 8), 0, 0);
        card.addView(tipTv);

        content.addView(card);

        final EditText searchInput = new EditText(act);
        searchInput.setHint("Search mods...");
        searchInput.setTextColor(COL_TEXT);
        searchInput.setHintTextColor(COL_MUTED);
        searchInput.setTextSize(13);
        searchInput.setSingleLine(true);
        searchInput.setPadding(dp(act, 14), dp(act, 10), dp(act, 14), dp(act, 10));
        searchInput.setBackground(cardDrawable(0xFF141B17, COL_CARD_STROKE, dp(act, 12)));
        LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(-1, -2);
        sLp.bottomMargin = dp(act, 12);
        searchInput.setLayoutParams(sLp);
        content.addView(searchInput);

        final LinearLayout listContainer = new LinearLayout(act);
        listContainer.setOrientation(LinearLayout.VERTICAL);
        content.addView(listContainer, new LinearLayout.LayoutParams(-1, -2));

        final List<ModManager.InstalledMod> allMods = ModManager.listInstanceMods(act, inst.id, inst.dir);
        final Runnable renderList = () -> {
            listContainer.removeAllViews();
            String q = searchInput.getText().toString().trim().toLowerCase(Locale.ROOT);
            List<ModManager.InstalledMod> activeList = new ArrayList<>();
            List<ModManager.InstalledMod> inactiveList = new ArrayList<>();
            for (ModManager.InstalledMod m : allMods) {
                if (!q.isEmpty()) {
                    boolean hit = m.name.toLowerCase(Locale.ROOT).contains(q)
                        || m.author.toLowerCase(Locale.ROOT).contains(q)
                        || m.folderName.toLowerCase(Locale.ROOT).contains(q);
                    if (!hit) continue;
                }
                if (m.enabled) activeList.add(m);
                else inactiveList.add(m);
            }

            if (allMods.isEmpty()) {
                TextView empty = new TextView(act);
                empty.setText("No mods installed in " + inst.name + " yet.\n\nDownload a Songs of Syx mod in the 🌐 Workshop tab or tap '＋ Import Mod ZIP' above.");
                empty.setTextColor(COL_MUTED);
                empty.setTextSize(13);
                empty.setGravity(Gravity.CENTER);
                empty.setPadding(dp(act, 16), dp(act, 28), dp(act, 16), dp(act, 28));
                listContainer.addView(empty);
                return;
            }

            addSectionLabel(act, listContainer, "Active (" + activeList.size() + ") — in load order", COL_ACCENT);
            if (activeList.isEmpty()) {
                addSubNote(act, listContainer, "No active mods enabled.");
            } else {
                for (int i = 0; i < activeList.size(); i++) {
                    listContainer.addView(buildModRow(act, inst, activeList.get(i), true, i > 0, i < activeList.size() - 1, refreshPage));
                }
            }

            addSectionLabel(act, listContainer, "Disabled (" + inactiveList.size() + ")", COL_MUTED);
            if (inactiveList.isEmpty()) {
                addSubNote(act, listContainer, "No disabled mods.");
            } else {
                for (ModManager.InstalledMod m : inactiveList) {
                    listContainer.addView(buildModRow(act, inst, m, false, false, false, refreshPage));
                }
            }
        };

        searchInput.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) { renderList.run(); }
            @Override public void afterTextChanged(Editable s) {}
        });
        renderList.run();
    }

    private static View buildModRow(
        final Activity act,
        final MainActivity.GameInstance inst,
        final ModManager.InstalledMod mod,
        boolean isActive,
        boolean canMoveUp,
        boolean canMoveDown,
        final Runnable refreshPage
    ) {
        LinearLayout row = new LinearLayout(act);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(act, 14), dp(act, 12), dp(act, 10), dp(act, 12));
        row.setBackground(cardDrawable(COL_CARD, isActive ? 0xFF2D4B38 : COL_CARD_STROKE, dp(act, 14)));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(act, 8);
        row.setLayoutParams(lp);

        LinearLayout info = new LinearLayout(act);
        info.setOrientation(LinearLayout.VERTICAL);

        TextView nameTv = new TextView(act);
        nameTv.setText(mod.name);
        nameTv.setTextColor(COL_TEXT);
        nameTv.setTextSize(14);
        nameTv.setTypeface(Typeface.DEFAULT_BOLD);
        info.addView(nameTv);

        int gameMajor = ModManager.getGameMajorVersion();
        boolean verMismatch = mod.majorVersionNum > 0 && mod.majorVersionNum != gameMajor;
        boolean missingVer = mod.majorVersionNum <= 0;
        String compatTag = missingVer
            ? "⚠ Invalid (No V* folder)"
            : (verMismatch ? ("⚠ " + mod.versionFolder + " (Game is V" + gameMajor + " — may crash)") : (mod.versionFolder + " (Compatible)"));

        TextView metaTv = new TextView(act);
        metaTv.setText(compatTag + " • v" + mod.version + " • " + mod.author + (mod.hasScripts ? " • [PC Script]" : ""));
        metaTv.setTextColor(missingVer ? 0xFFFF8A80 : (verMismatch ? 0xFFFFB74D : (isActive ? COL_ACCENT : COL_MUTED)));
        metaTv.setTextSize(11);
        metaTv.setPadding(0, dp(act, 2), 0, 0);
        info.addView(metaTv);

        info.setOnClickListener(v -> new AlertDialog.Builder(act)
            .setTitle(mod.name)
            .setMessage("Author: " + mod.author
                + "\nVersion: " + mod.version + " (" + mod.versionFolder + ")"
                + "\nFolder: " + mod.folderName
                + (mod.desc.isEmpty() ? "" : "\n\n" + mod.desc))
            .setPositiveButton("Close", null)
            .show());

        row.addView(info, new LinearLayout.LayoutParams(0, -2, 1.0f));

        if (isActive) {
            TextView upBtn = smallIconBtn(act, "▲", canMoveUp ? COL_TEXT : 0xFF45554D);
            if (canMoveUp) {
                upBtn.setOnClickListener(v -> {
                    ModManager.moveActiveMod(act, inst.id, mod.folderName, -1);
                    refreshPage.run();
                });
            }
            row.addView(upBtn);

            TextView dnBtn = smallIconBtn(act, "▼", canMoveDown ? COL_TEXT : 0xFF45554D);
            if (canMoveDown) {
                dnBtn.setOnClickListener(v -> {
                    ModManager.moveActiveMod(act, inst.id, mod.folderName, 1);
                    refreshPage.run();
                });
            }
            row.addView(dnBtn);
        }

        Switch sw = new Switch(act);
        sw.setChecked(isActive);
        sw.setOnCheckedChangeListener((buttonView, checked) -> {
            ModManager.toggleMod(act, inst.id, inst.dir, mod.folderName, checked);
            refreshPage.run();
        });
        row.addView(sw);

        TextView delBtn = smallIconBtn(act, "🗑", 0xFFFF8A80);
        delBtn.setOnClickListener(v -> new AlertDialog.Builder(act)
            .setTitle("Delete Mod?")
            .setMessage("Remove '" + mod.name + "' from " + inst.name + "?")
            .setPositiveButton("Delete", (d, w) -> {
                ModManager.deleteInstalledMod(act, inst.id, inst.dir, mod.folderName);
                refreshPage.run();
            })
            .setNegativeButton("Cancel", null)
            .show());
        row.addView(delBtn);

        return row;
    }

    private static void showImportModSourceDialog(final Activity act, final Host host, final MainActivity.GameInstance inst, final Runnable refreshPage) {
        final List<ModManager.DownloadedZip> dlZips = ModManager.listDownloadedWorkshopZips(act);
        List<String> opts = new ArrayList<>();
        opts.add("📂 Browse Device Storage (.ZIP)...");
        for (ModManager.DownloadedZip z : dlZips) {
            opts.add("📦 Download/SyxDroid: " + z.fileName + " (" + ModManager.formatSize(z.sizeBytes) + ")");
        }

        new AlertDialog.Builder(act)
            .setTitle("Import Mod into " + inst.name)
            .setItems(opts.toArray(new String[0]), (d, which) -> {
                if (which == 0) {
                    host.requestPickModZip(inst, refreshPage);
                } else {
                    final ModManager.DownloadedZip chosen = dlZips.get(which - 1);
                    Toast.makeText(act, "Importing " + chosen.fileName + "...", Toast.LENGTH_SHORT).show();
                    host.getIoExecutor().execute(() -> {
                        try {
                            List<String> names = ModManager.importModZipFromFile(act, inst.id, inst.dir, chosen.file, chosen.fileName);
                            act.runOnUiThread(() -> {
                                Toast.makeText(act, "Imported into " + inst.name + ": " + String.join(", ", names), Toast.LENGTH_LONG).show();
                                refreshPage.run();
                            });
                        } catch (Exception e) {
                            act.runOnUiThread(() -> Toast.makeText(act, "Import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                        }
                    });
                }
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    // ===================== TAB 1: STEAM WORKSHOP ANONYMOUS DOWNLOADER =====================
    private static void buildWorkshopTab(
        final Activity act,
        final Host host,
        final LinearLayout content,
        final List<MainActivity.GameInstance> instances,
        final MainActivity.GameInstance[] currentInst,
        final Runnable switchToInstanceModsTab,
        final Runnable refreshPage
    ) {
        LinearLayout dlCard = new LinearLayout(act);
        dlCard.setOrientation(LinearLayout.VERTICAL);
        dlCard.setPadding(dp(act, 16), dp(act, 16), dp(act, 16), dp(act, 16));
        dlCard.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 16)));
        LinearLayout.LayoutParams dcLp = new LinearLayout.LayoutParams(-1, -2);
        dcLp.bottomMargin = dp(act, 14);
        dlCard.setLayoutParams(dcLp);

        TextView hdr = new TextView(act);
        hdr.setText("Songs of Syx Steam Workshop (Anonymous)");
        hdr.setTextColor(COL_TEXT);
        hdr.setTextSize(15);
        hdr.setTypeface(Typeface.DEFAULT_BOLD);
        dlCard.addView(hdr);

        TextView desc = new TextView(act);
        desc.setText("Paste any Songs of Syx Steam Workshop link or Mod ID. Strictly verified for Songs of Syx (AppID 1162750) and saved as a .ZIP in Download/SyxDroid/.");
        desc.setTextColor(COL_MUTED);
        desc.setTextSize(11);
        desc.setPadding(0, dp(act, 4), 0, dp(act, 12));
        dlCard.addView(desc);

        final EditText urlInput = new EditText(act);
        urlInput.setHint("https://steamcommunity.com/sharedfiles/filedetails/?id=...");
        urlInput.setTextColor(COL_TEXT);
        urlInput.setHintTextColor(COL_MUTED);
        urlInput.setTextSize(12);
        urlInput.setSingleLine(true);
        urlInput.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        urlInput.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams uLp = new LinearLayout.LayoutParams(-1, -2);
        uLp.bottomMargin = dp(act, 10);
        urlInput.setLayoutParams(uLp);
        dlCard.addView(urlInput);

        final TextView statusTv = new TextView(act);
        statusTv.setText("Ready • Saves to Download/SyxDroid/");
        statusTv.setTextColor(COL_MUTED);
        statusTv.setTextSize(12);
        statusTv.setPadding(0, 0, 0, dp(act, 10));
        dlCard.addView(statusTv);

        LinearLayout btnRow = new LinearLayout(act);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);

        Button pasteBtn = pillActionBtn(act, "📋 Paste", false);
        pasteBtn.setOnClickListener(v -> {
            try {
                ClipboardManager cm = (ClipboardManager) act.getSystemService(Context.CLIPBOARD_SERVICE);
                if (cm != null && cm.hasPrimaryClip() && cm.getPrimaryClip() != null && cm.getPrimaryClip().getItemCount() > 0) {
                    CharSequence txt = cm.getPrimaryClip().getItemAt(0).coerceToText(act);
                    if (txt != null) urlInput.setText(txt.toString().trim());
                }
            } catch (Exception ignored) {}
        });
        btnRow.addView(pasteBtn, new LinearLayout.LayoutParams(0, dp(act, 42), 0.75f));

        final Button downloadBtn = pillActionBtn(act, "⬇ Download Mod (.ZIP)", true);
        LinearLayout.LayoutParams dlLp = new LinearLayout.LayoutParams(0, dp(act, 42), 1.65f);
        dlLp.leftMargin = dp(act, 8);
        downloadBtn.setLayoutParams(dlLp);
        downloadBtn.setOnClickListener(v -> {
            final String input = urlInput.getText().toString().trim();
            if (input.isEmpty()) {
                Toast.makeText(act, "Paste a Songs of Syx Workshop link first", Toast.LENGTH_SHORT).show();
                return;
            }
            downloadBtn.setEnabled(false);
            downloadBtn.setText("Downloading...");
            statusTv.setTextColor(COL_ACCENT);
            statusTv.setText("Connecting to Steam Workshop...");

            host.getIoExecutor().execute(() -> {
                try {
                    final WorkshopDownloader.DownloadResult res = WorkshopDownloader.downloadAnonymously(
                        act,
                        input,
                        msg -> act.runOnUiThread(() -> statusTv.setText(msg))
                    );
                    act.runOnUiThread(() -> {
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Download Mod (.ZIP)");
                        statusTv.setTextColor(COL_ACCENT);
                        statusTv.setText("Saved: " + res.savedLocation + " (" + ModManager.formatSize(res.sizeBytes) + ")");
                        urlInput.setText("");
                        refreshPage.run();

                        new AlertDialog.Builder(act)
                            .setTitle("Mod Downloaded!")
                            .setMessage("'" + res.modTitle + "' was saved to:\n" + res.savedLocation + "\n\nWould you like to import it into an instance now?")
                            .setPositiveButton("Import to Instance", (d, w) -> promptImportDownloadedZip(act, host, instances, currentInst,
                                new ModManager.DownloadedZip(res.fileName, res.sizeBytes, System.currentTimeMillis(), res.localCopy),
                                switchToInstanceModsTab))
                            .setNegativeButton("Later", null)
                            .show();
                    });
                } catch (final Exception e) {
                    act.runOnUiThread(() -> {
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Download Mod (.ZIP)");
                        statusTv.setTextColor(0xFFFF8A80);
                        statusTv.setText("Error: " + e.getMessage());
                    });
                }
            });
        });
        btnRow.addView(downloadBtn);
        dlCard.addView(btnRow);
        content.addView(dlCard);

        List<ModManager.DownloadedZip> zips = ModManager.listDownloadedWorkshopZips(act);
        addSectionLabel(act, content, "Downloaded in Download/SyxDroid (" + zips.size() + ")", COL_ACCENT);

        if (zips.isEmpty()) {
            addSubNote(act, content, "No downloaded Workshop .ZIP files yet. Paste a Songs of Syx Workshop link above to download.");
            return;
        }

        for (final ModManager.DownloadedZip z : zips) {
            LinearLayout row = new LinearLayout(act);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(act, 14), dp(act, 12), dp(act, 10), dp(act, 12));
            row.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 14)));
            LinearLayout.LayoutParams rLp = new LinearLayout.LayoutParams(-1, -2);
            rLp.bottomMargin = dp(act, 8);
            row.setLayoutParams(rLp);

            LinearLayout info = new LinearLayout(act);
            info.setOrientation(LinearLayout.VERTICAL);

            TextView fn = new TextView(act);
            fn.setText(z.fileName);
            fn.setTextColor(COL_TEXT);
            fn.setTextSize(13);
            fn.setTypeface(Typeface.DEFAULT_BOLD);
            info.addView(fn);

            TextView meta = new TextView(act);
            meta.setText("Download/SyxDroid • " + ModManager.formatSize(z.sizeBytes));
            meta.setTextColor(COL_MUTED);
            meta.setTextSize(11);
            info.addView(meta);

            row.addView(info, new LinearLayout.LayoutParams(0, -2, 1.0f));

            Button impBtn = pillActionBtn(act, "Import", true);
            impBtn.setPadding(dp(act, 12), dp(act, 4), dp(act, 12), dp(act, 4));
            impBtn.setOnClickListener(v -> promptImportDownloadedZip(act, host, instances, currentInst, z, switchToInstanceModsTab));
            row.addView(impBtn, new LinearLayout.LayoutParams(-2, dp(act, 34)));

            TextView delBtn = smallIconBtn(act, "🗑", 0xFFFF8A80);
            delBtn.setOnClickListener(v -> {
                ModManager.deleteDownloadedZip(act, z);
                refreshPage.run();
            });
            row.addView(delBtn);

            content.addView(row);
        }
    }

    private static void promptImportDownloadedZip(
        final Activity act,
        final Host host,
        final List<MainActivity.GameInstance> instances,
        final MainActivity.GameInstance[] currentInst,
        final ModManager.DownloadedZip zip,
        final Runnable onImportedSuccess
    ) {
        if (instances.isEmpty()) {
            Toast.makeText(act, "Create a game instance first!", Toast.LENGTH_SHORT).show();
            return;
        }
        String[] names = new String[instances.size()];
        for (int i = 0; i < instances.size(); i++) names[i] = instances.get(i).name;
        new AlertDialog.Builder(act)
            .setTitle("Import '" + zip.fileName + "' into:")
            .setItems(names, (d, w) -> {
                final MainActivity.GameInstance target = instances.get(w);
                currentInst[0] = target;
                Toast.makeText(act, "Importing into " + target.name + "...", Toast.LENGTH_SHORT).show();
                host.getIoExecutor().execute(() -> {
                    try {
                        List<String> imported = ModManager.importModZipFromFile(act, target.id, target.dir, zip.file, zip.fileName);
                        act.runOnUiThread(() -> {
                            Toast.makeText(act, "Imported & enabled in " + target.name + ": " + String.join(", ", imported), Toast.LENGTH_LONG).show();
                            if (onImportedSuccess != null) onImportedSuccess.run();
                        });
                    } catch (Exception e) {
                        act.runOnUiThread(() -> Toast.makeText(act, "Import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                    }
                });
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private static TextView tabPill(Context ctx, String text, boolean active) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setGravity(Gravity.CENTER);
        tv.setTextSize(12);
        styleTabPill(ctx, tv, active);
        return tv;
    }

    private static void styleTabPill(Context ctx, TextView tv, boolean active) {
        tv.setTypeface(Typeface.DEFAULT, active ? Typeface.BOLD : Typeface.NORMAL);
        tv.setTextColor(active ? 0xFF0A2912 : COL_TEXT);
        tv.setBackground(cardDrawable(active ? COL_ACCENT : 0xFF171F1B, active ? COL_ACCENT : COL_CARD_STROKE, dp(ctx, 18)));
    }

    private static Button pillActionBtn(Context ctx, String text, boolean primary) {
        Button b = new Button(ctx);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextSize(12);
        b.setTypeface(Typeface.DEFAULT, primary ? Typeface.BOLD : Typeface.NORMAL);
        b.setTextColor(primary ? 0xFF0A2912 : COL_TEXT);
        b.setBackground(cardDrawable(primary ? COL_ACCENT : 0xFF213329, primary ? COL_ACCENT : COL_CARD_STROKE, dp(ctx, 14)));
        b.setMinimumWidth(0);
        b.setMinimumHeight(0);
        return b;
    }

    private static TextView smallIconBtn(Context ctx, String sym, int color) {
        TextView tv = new TextView(ctx);
        tv.setText(sym);
        tv.setTextColor(color);
        tv.setTextSize(15);
        tv.setGravity(Gravity.CENTER);
        tv.setLayoutParams(new LinearLayout.LayoutParams(dp(ctx, 32), dp(ctx, 36)));
        return tv;
    }

    private static void addSectionLabel(Context ctx, LinearLayout parent, String text, int color) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setTextColor(color);
        tv.setTextSize(13);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setPadding(dp(ctx, 4), dp(ctx, 6), dp(ctx, 4), dp(ctx, 8));
        parent.addView(tv);
    }

    private static void addSubNote(Context ctx, LinearLayout parent, String text) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setTextColor(COL_MUTED);
        tv.setTextSize(12);
        tv.setPadding(dp(ctx, 6), dp(ctx, 4), dp(ctx, 6), dp(ctx, 14));
        parent.addView(tv);
    }
}
EOF
echo "4. Updated ModsScreenHelper.java -> Steam Hub (Game Download + Steam Workshop + Instance Mods)!"

# 5. Patch MainActivity.java: rename Mods -> Steam, wire onSteamGameZipDownloaded, add What's New dialog & drawer entry
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(path, "r", encoding="utf-8") as f:
    m = f.read()

# A. Show What's New on first launch of v1.0.5 (only if no crash report dialog is showing)
old_crash = 'if (lastCrash != null) SyxEngineView.showLogsDialog(this, "Last Crash Report (Copy & Share)", lastCrash);'
new_crash = 'if (lastCrash != null) SyxEngineView.showLogsDialog(this, "Last Crash Report (Copy & Share)", lastCrash);\n        else WhatsNewHelper.showIfFirstLaunchForVersion(this);'
if "WhatsNewHelper.showIfFirstLaunchForVersion" not in m:
    assert old_crash in m, "lastCrash line not found in MainActivity.java"
    m = m.replace(old_crash, new_crash, 1)

# B. Rename Mods labels to Steam across Home, Quick Tools, Bottom Nav & Drawer
m = m.replace(
    'statusBanner.setText("Ready • Swipe right from left edge for menu & Mods");',
    'statusBanner.setText("Ready • Swipe right from left edge for menu & Steam");'
)
m = m.replace('qcTitle.setText("Quick Tools & Mods");', 'qcTitle.setText("Quick Tools & Steam");')
m = m.replace('Button modsBtn = actionButton("🧩 Mods & Workshop", 0xFF213329);', 'Button modsBtn = actionButton("☁ Steam & Mods", 0xFF213329);')
m = m.replace(
    'nav.addView(navItem("🧩 Mods", false, () -> openModsScreen(null, 0)), new LinearLayout.LayoutParams(0, -2, 1.0f));',
    'nav.addView(navItem("☁ Steam", false, () -> openModsScreen(null, 0)), new LinearLayout.LayoutParams(0, -2, 1.0f));'
)

# C. Update Slide-Out Drawer rows (Steam Game, Steam Workshop, Instance Mods, What's New)
old_drawer_mods = '''        items.addView(drawerRow("🧩", "Mods", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 0);
        }));'''
new_drawer_steam = '''        items.addView(drawerRow("☁", "Steam (Download Game)", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 0);
        }));
        items.addView(drawerRow("📦", "Instance Mods", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 2);
        }));
        items.addView(drawerRow("✨", "What's New (v1.0.5)", () -> {
            closeNavigationDrawer();
            WhatsNewHelper.show(this);
        }));'''
if "What's New (v1.0.5)" not in m:
    assert old_drawer_mods in m, "Drawer Mods row not found in MainActivity.java"
    m = m.replace(old_drawer_mods, new_drawer_steam, 1)

# Update pendingModRefresh calls so importing a mod returns to Tab 2 (Instance Mods)
m = m.replace("openModsScreen(list.get(0).id, 0)", "openModsScreen(list.get(0).id, 2)")
m = m.replace("openModsScreen(list.get(w).id, 0)", "openModsScreen(list.get(w).id, 2)")

# D. Implement onSteamGameZipDownloaded inside openModsScreen's ModsScreenHelper.Host
if "onSteamGameZipDownloaded(" not in m:
    anchor = "        }, instanceId, initialTab, topSafeInset, bottomSafeInset);"
    assert anchor in m, "openModsPage Host closing anchor not found in MainActivity.java"
    impl = '''            @Override
            public void onSteamGameZipDownloaded(File localZipFile, String displayLabel) {
                promptImportSteamDownloadedGame(localZipFile, displayLabel);
            }
''' + anchor
    m = m.replace(anchor, impl, 1)

    # Add promptImportSteamDownloadedGame right after openModsScreen
    helper_anchor = "    private void openModsScreen(String instanceId, int initialTab) {"
    helper_method = '''    private void promptImportSteamDownloadedGame(final File localZipFile, final String displayLabel) {
        final List<GameInstance> list = loadInstances();
        if (list.isEmpty()) {
            Toast.makeText(this, "Create an instance on the Home tab first.", Toast.LENGTH_SHORT).show();
            buildLauncherHomeUi();
            return;
        }
        String[] names = new String[list.size()];
        for (int i = 0; i < list.size(); i++) {
            names[i] = list.get(i).name + (list.get(i).installed ? " (Replace game files)" : " (Empty — Ready)");
        }
        new AlertDialog.Builder(this)
            .setTitle("Import " + displayLabel + " into:")
            .setItems(names, (d, w) -> {
                final GameInstance target = list.get(w);
                final TextView progTv = new TextView(this);
                progTv.setText("Preparing to unpack Songs of Syx...");
                progTv.setPadding(dp(20), dp(16), dp(20), dp(16));
                final AlertDialog progDlg = new AlertDialog.Builder(this)
                    .setTitle("Importing into " + target.name)
                    .setView(progTv)
                    .setCancelable(false)
                    .show();

                io.execute(() -> {
                    try {
                        final SyxGameImporter.Report rep = SyxGameImporter.importZipFileToDir(
                            localZipFile,
                            target.dir,
                            msg -> runOnUiThread(() -> progTv.setText(msg))
                        );
                        final String v71Warn = SyxGameImporter.checkV71Compatibility(target.dir);
                        runOnUiThread(() -> {
                            progDlg.dismiss();
                            buildLauncherHomeUi();
                            if (statusBanner != null) {
                                statusBanner.setText(v71Warn != null ? "⚠ Version warning: check instance" : rep.summary);
                            }
                            Toast.makeText(this, "Imported into " + target.name + "!", Toast.LENGTH_LONG).show();
                            if (v71Warn != null) {
                                showVersionMismatchDialog(target.dir, v71Warn, null);
                            }
                        });
                    } catch (Exception e) {
                        runOnUiThread(() -> {
                            progDlg.dismiss();
                            Toast.makeText(this, "Import failed: " + e.getMessage(), Toast.LENGTH_LONG).show();
                        });
                    }
                });
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

''' + helper_anchor
    assert helper_anchor in m, "openModsScreen signature not found in MainActivity.java"
    m = m.replace(helper_anchor, helper_method, 1)

with open(path, "w", encoding="utf-8") as f:
    f.write(m)
print("5. Patched MainActivity.java (Steam tab rename, one-tap Steam game import & What's New dialog)!")
PYEOF

# 6. Verify ROOM_M_TRAINER Build 26265220 fix is compiled into SongsOfSyx-android.jar
if [ ! -f android-path-patch/src/settlement/room/military/training/ROOM_M_TRAINER.java ]; then
    echo "Running ROOM_M_TRAINER Build 26265220 compatibility patch..."
    if [ -f fix_build_26265220_trainer.sh ]; then
        bash fix_build_26265220_trainer.sh
    fi
fi

echo "=== VERIFYING STEAM HUB & WHAT'S NEW ==="
grep -n "SteamDirectGameDownloader\|WhatsNewHelper\|☁ Steam" \
    app/src/main/java/com/syx/android/MainActivity.java \
    app/src/main/java/com/syx/android/ModsScreenHelper.java | head -n 12

git config http.postBuffer 524288000
git checkout --orphan clean-build38
git add -A
git commit -m "SyxDroid v1.0.5: Direct Steam game download (one-time login + Steam Guard), renamed Steam tab, and What's New dialog"
git branch -M main
git push --force origin main
echo "=== SYXDROID v1.0.5 STEAM HUB + WHAT'S NEW PUSHED TO GITHUB ACTIONS ==="

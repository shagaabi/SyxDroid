#!/usr/bin/env bash
set -e

cat << 'EOF' > app/src/main/java/com/syx/android/SteamDirectWorkshopClient.java
package com.syx.android;

import android.content.Context;
import android.util.Base64;
import com.github.luben.zstd.ZstdInputStream;
import java.io.BufferedInputStream;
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
import java.net.HttpURLConnection;
import java.net.InetSocketAddress;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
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

public final class SteamDirectWorkshopClient {
    private static final int PROTO_MASK = 0x80000000;
    private static final int EMSG_MULTI = 1;
    private static final int EMSG_SERVICE_METHOD_RESPONSE = 147;
    private static final int EMSG_SERVICE_METHOD_CALL_FROM_CLIENT = 151;
    private static final int EMSG_CLIENT_LOGON_RESPONSE = 751;
    private static final int EMSG_CLIENT_GET_DEPOT_KEY = 5438;
    private static final int EMSG_CLIENT_GET_DEPOT_KEY_RESPONSE = 5439;
    private static final int EMSG_CLIENT_LOGON = 5514;

    private static final int PROTOBUF_PAYLOAD_MAGIC = 0x71F617D0;
    private static final int PROTOBUF_METADATA_MAGIC = 0x1F4812BE;
    private static final long ANON_STEAM_ID = (1L << 56) | (10L << 52);

    private static final int DOWNLOAD_THREADS = 10;
    private static final int PREFETCH_WINDOW = 20;

    private static final ThreadLocal<Cipher> TL_AES_ECB = ThreadLocal.withInitial(() -> {
        try { return Cipher.getInstance("AES/ECB/NoPadding"); } catch (Exception e) { throw new RuntimeException(e); }
    });
    private static final ThreadLocal<Cipher> TL_AES_CBC = ThreadLocal.withInitial(() -> {
        try { return Cipher.getInstance("AES/CBC/PKCS5Padding"); } catch (Exception e) { throw new RuntimeException(e); }
    });

    private static final class CmSessionResult {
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

    public static long downloadUgcModToZip(
        Context ctx,
        int appId,
        String manifestGidStr,
        File destZipFile,
        WorkshopDownloader.ProgressCallback cb
    ) throws Exception {
        System.setProperty("http.keepAlive", "true");
        System.setProperty("http.maxConnections", "24");

        long manifestId = Long.parseUnsignedLong(manifestGidStr.trim());
        int depotId = appId;

        emit(cb, "Connecting anonymously to Valve Steam servers...");
        CmSessionResult session = fetchDepotKeyAndRequestCode(appId, depotId, manifestId, cb);

        emit(cb, "Selecting fastest regional Steam CDN servers...");
        final List<String> cdnHosts = fetchSteamCdnHosts(session.cellId);

        emit(cb, "Downloading mod manifest from Steam CDN...");
        byte[] manifestBytes = downloadManifest(cdnHosts, depotId, manifestGidStr.trim(), session.manifestRequestCode);
        ParsedManifest manifest = parseManifest(manifestBytes, session.depotKey);

        // Prepare valid files and a flat ordered chunk list for parallel prefetching
        List<FileMapping> validFiles = new ArrayList<>();
        List<String> validPaths = new ArrayList<>();
        List<ChunkData> flatChunks = new ArrayList<>();

        for (FileMapping fm : manifest.files) {
            if ((fm.flags & 0x40) != 0) continue; // Directory flag
            String cleanPath = sanitizeEntryPath(fm.filename);
            if (cleanPath.isEmpty()) continue;
            Collections.sort(fm.chunks, Comparator.comparingLong(a -> a.offset));
            validFiles.add(fm);
            validPaths.add(cleanPath);
            flatChunks.addAll(fm.chunks);
        }

        int totalFiles = validFiles.size();
        int totalChunks = flatChunks.size();
        if (totalFiles == 0) {
            throw new Exception("Steam Workshop manifest contained 0 files.");
        }

        emit(cb, "Downloading " + totalFiles + " files (" + totalChunks + " chunks) using " + DOWNLOAD_THREADS + " parallel streams...");

        final SecretKeySpec keySpec = new SecretKeySpec(session.depotKey, "AES");
        final int primaryHostSpread = Math.max(1, Math.min(3, cdnHosts.size()));
        final AtomicInteger rrCounter = new AtomicInteger(0);
        ExecutorService pool = Executors.newFixedThreadPool(DOWNLOAD_THREADS);
        ArrayDeque<Future<byte[]>> window = new ArrayDeque<>(PREFETCH_WINDOW + 2);

        int nextSubmit = 0;
        int doneChunks = 0;
        long totalWrittenBytes = 0L;
        long startTimeMs = System.currentTimeMillis();
        long lastUiMs = 0L;

        try (ZipOutputStream zos = new ZipOutputStream(new BufferedOutputStream(new FileOutputStream(destZipFile), 131072))) {
            zos.setLevel(1);

            for (int fIdx = 0; fIdx < validFiles.size(); fIdx++) {
                FileMapping fm = validFiles.get(fIdx);
                String cleanPath = validPaths.get(fIdx);

                boolean contiguous = true;
                long expectedOff = 0L;
                for (ChunkData ch : fm.chunks) {
                    if (ch.offset != expectedOff) {
                        contiguous = false;
                        break;
                    }
                    expectedOff += ch.cbOriginal;
                }

                ZipEntry entry = new ZipEntry(cleanPath);
                zos.putNextEntry(entry);

                if (contiguous) {
                    for (int cIdx = 0; cIdx < fm.chunks.size(); cIdx++) {
                        while (window.size() < PREFETCH_WINDOW && nextSubmit < totalChunks) {
                            final ChunkData targetCh = flatChunks.get(nextSubmit++);
                            final int startHost = Math.abs(rrCounter.getAndIncrement()) % primaryHostSpread;
                            window.addLast(pool.submit(() -> downloadAndDecompressChunk(cdnHosts, depotId, targetCh, keySpec, startHost)));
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
                    File tmpAsm = new File(ctx.getCacheDir(), "syx_asm_" + System.nanoTime() + ".tmp");
                    try {
                        try (RandomAccessFile raf = new RandomAccessFile(tmpAsm, "rw")) {
                            if (fm.size > 0) raf.setLength(fm.size);
                            for (int cIdx = 0; cIdx < fm.chunks.size(); cIdx++) {
                                while (window.size() < PREFETCH_WINDOW && nextSubmit < totalChunks) {
                                    final ChunkData targetCh = flatChunks.get(nextSubmit++);
                                    final int startHost = Math.abs(rrCounter.getAndIncrement()) % primaryHostSpread;
                                    window.addLast(pool.submit(() -> downloadAndDecompressChunk(cdnHosts, depotId, targetCh, keySpec, startHost)));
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
        return destZipFile.length();
    }

    private static byte[] unwrapFuture(Future<byte[]> f) throws Exception {
        try {
            return f.get();
        } catch (ExecutionException ee) {
            Throwable cause = ee.getCause();
            if (cause instanceof Exception) throw (Exception) cause;
            throw new Exception(cause != null ? cause.getMessage() : "Chunk worker failed");
        }
    }

    private static void emitSpeedProgress(
        WorkshopDownloader.ProgressCallback cb,
        int doneChunks,
        int totalChunks,
        long bytes,
        long startTimeMs
    ) {
        int pct = totalChunks > 0 ? Math.min(100, (doneChunks * 100) / totalChunks) : 100;
        double elapsedSec = Math.max(0.2, (System.currentTimeMillis() - startTimeMs) / 1000.0);
        double bps = bytes / elapsedSec;
        String speedStr = bps >= (1024.0 * 1024.0)
            ? String.format(Locale.US, "%.1f MB/s", bps / (1024.0 * 1024.0))
            : String.format(Locale.US, "%.0f KB/s", bps / 1024.0);
        emit(cb, "Downloading... " + pct + "% • " + speedStr + " (" + doneChunks + "/" + totalChunks + " chunks • " + ModManager.formatSize(bytes) + ")");
    }

    // ===================== STEAM CM ANONYMOUS SESSION =====================
    private static CmSessionResult fetchDepotKeyAndRequestCode(
        int appId, int depotId, long manifestId, WorkshopDownloader.ProgressCallback cb
    ) throws Exception {
        List<String> cmEndpoints = fetchSteamCmWebSocketEndpoints();
        Exception lastErr = null;
        int maxTries = Math.min(5, cmEndpoints.size());

        for (int i = 0; i < maxTries; i++) {
            String ep = cmEndpoints.get(i);
            SteamWebSocket ws = null;
            try {
                ws = SteamWebSocket.connect(ep);
                PbWriter logonBody = new PbWriter();
                logonBody.writeVarintField(1, 65580L);
                logonBody.writeVarintField(6, 1771L);
                logonBody.writeStringField(7, "english");
                logonBody.writeVarintField(8, 16L);

                PbWriter logonHdr = new PbWriter();
                logonHdr.writeFixed64Field(1, ANON_STEAM_ID);
                logonHdr.writeVarintField(2, 0L);
                ws.sendFrame(buildSteamPacket(EMSG_CLIENT_LOGON, logonHdr.toByteArray(), logonBody.toByteArray()));

                long assignedSteamId = 0L;
                int assignedSessionId = 0;
                int cellId = 0;
                boolean loggedIn = false;

                long deadline = System.currentTimeMillis() + 15000L;
                while (!loggedIn && System.currentTimeMillis() < deadline) {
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
                                throw new Exception("Steam anonymous login failed (EResult=" + eresult + ")");
                            }
                            assignedSteamId = msg.hdrSteamId != 0 ? msg.hdrSteamId : ANON_STEAM_ID;
                            assignedSessionId = msg.hdrSessionId;
                            loggedIn = true;
                            break;
                        }
                    }
                }
                if (!loggedIn) throw new Exception("Timed out waiting for Steam anonymous login");

                emit(cb, "Logged into Steam anonymously. Requesting mod key...");

                PbWriter keyHdr = new PbWriter();
                keyHdr.writeFixed64Field(1, assignedSteamId);
                keyHdr.writeVarintField(2, assignedSessionId);
                keyHdr.writeFixed64Field(10, 1001L);

                PbWriter keyBody = new PbWriter();
                keyBody.writeVarintField(1, depotId & 0xFFFFFFFFL);
                keyBody.writeVarintField(2, appId & 0xFFFFFFFFL);
                ws.sendFrame(buildSteamPacket(EMSG_CLIENT_GET_DEPOT_KEY, keyHdr.toByteArray(), keyBody.toByteArray()));

                PbWriter mrcHdr = new PbWriter();
                mrcHdr.writeFixed64Field(1, assignedSteamId);
                mrcHdr.writeVarintField(2, assignedSessionId);
                mrcHdr.writeFixed64Field(10, 1002L);
                mrcHdr.writeStringField(12, "ContentServerDirectory.GetManifestRequestCode#1");

                PbWriter mrcBody = new PbWriter();
                mrcBody.writeVarintField(1, appId & 0xFFFFFFFFL);
                mrcBody.writeVarintField(2, depotId & 0xFFFFFFFFL);
                mrcBody.writeVarintField(3, manifestId);
                ws.sendFrame(buildSteamPacket(EMSG_SERVICE_METHOD_CALL_FROM_CLIENT, mrcHdr.toByteArray(), mrcBody.toByteArray()));

                CmSessionResult res = new CmSessionResult();
                res.cellId = cellId;
                boolean gotKey = false;
                boolean gotMrc = false;

                deadline = System.currentTimeMillis() + 15000L;
                while ((!gotKey || !gotMrc) && System.currentTimeMillis() < deadline) {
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
                            if (eresult != 1 || res.depotKey == null || res.depotKey.length == 0) {
                                throw new Exception("Steam refused anonymous depot key (EResult=" + eresult + ").");
                            }
                            gotKey = true;
                        } else if (msg.emsg == EMSG_SERVICE_METHOD_RESPONSE && msg.hdrJobTarget == 1002L) {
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
                if (!gotKey) throw new Exception("Timed out receiving Steam depot key");
                return res;
            } catch (Exception e) {
                lastErr = e;
            } finally {
                if (ws != null) ws.closeQuietly();
            }
        }
        throw new Exception("Could not complete Steam anonymous session: " + (lastErr != null ? lastErr.getMessage() : "unknown error"));
    }

    private static List<String> fetchSteamCmWebSocketEndpoints() throws Exception {
        String jsonStr = httpGetString("https://api.steampowered.com/ISteamDirectory/GetCMListForConnect/v1/?cellid=0&cmtype=websockets");
        JSONObject root = new JSONObject(jsonStr);
        JSONArray list = root.getJSONObject("response").getJSONArray("serverlist");
        List<String> endpoints = new ArrayList<>();
        for (int i = 0; i < list.length(); i++) {
            JSONObject s = list.getJSONObject(i);
            String ep = s.optString("endpoint", "").trim();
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
                int pref = s.optInt("preferred_server", 0);
                double load = s.optDouble("weighted_load", 100.0);
                candidates.add(new CdnCandidate(host, pref, load));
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

    // ===================== MANIFEST & CHUNK DOWNLOAD =====================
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
        throw new Exception("Failed to download mod manifest from Steam CDN: " + (lastErr != null ? lastErr.getMessage() : "network error"));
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
                    if (fn == 1 && wt == 2) {
                        byte[] fmBytes = pr.readBytes();
                        pm.files.add(parseFileMapping(fmBytes));
                    } else {
                        pr.skipField(wt);
                    }
                }
            } else if (magic == PROTOBUF_METADATA_MAGIC) {
                PbReader mr = new PbReader(data, pos, pos + len);
                while (mr.hasMore()) {
                    int tag = mr.readTag();
                    int fn = tag >>> 3;
                    int wt = tag & 7;
                    if (fn == 5 && wt == 0) {
                        pm.filenamesEncrypted = mr.readVarint() != 0L;
                    } else {
                        mr.skipField(wt);
                    }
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

    private static byte[] downloadAndDecompressChunk(
        List<String> cdnHosts,
        int depotId,
        ChunkData ch,
        SecretKeySpec keySpec,
        int startHostIdx
    ) throws Exception {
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
            if (data.length >= zstdStart + 15
                    && data[data.length - 3] == 'z'
                    && data[data.length - 2] == 's'
                    && data[data.length - 1] == 'v') {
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
        if (expectedOrigSize <= 0 || data.length == expectedOrigSize) {
            return data;
        }
        throw new Exception("Unknown Steam chunk compression format (magic=0x" + String.format("%02X%02X", data[0], data[1]) + ")");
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

    // ===================== STEAM PACKET FRAMING =====================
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

    // ===================== MINIMAL RFC 6455 TLS WEBSOCKET =====================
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
                throw new IOException("WebSocket handshake rejected: " + hdr.toString().split("\r\n")[0]);
            }
            return ws;
        }

        void sendFrame(byte[] payload) throws IOException {
            sendRawFrame(0x02, payload);
        }

        private void sendRawFrame(int opcode, byte[] payload) throws IOException {
            ByteArrayOutputStream frame = new ByteArrayOutputStream(payload.length + 14);
            frame.write(0x80 | (opcode & 0x0F));
            int len = payload.length;
            if (len < 126) {
                frame.write(0x80 | len);
            } else if (len <= 65535) {
                frame.write(0x80 | 126);
                frame.write((len >>> 8) & 0xFF);
                frame.write(len & 0xFF);
            } else {
                frame.write(0x80 | 127);
                for (int i = 7; i >= 0; i--) frame.write((int) (((long) len >>> (8 * i)) & 0xFF));
            }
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
                if (len == 126) {
                    len = in.readUnsignedShort();
                } else if (len == 127) {
                    len = in.readLong();
                }
                byte[] mask = null;
                if (masked) {
                    mask = new byte[4];
                    in.readFully(mask);
                }
                byte[] payload = new byte[(int) len];
                in.readFully(payload);
                if (masked) {
                    for (int i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3];
                }
                if (opcode == 0x09) {
                    sendRawFrame(0x0A, payload);
                    continue;
                }
                if (opcode == 0x08) {
                    throw new EOFException("Steam CM closed connection");
                }
                if (opcode == 0x0A) continue;
                assembled.write(payload);
                if (fin) return assembled.toByteArray();
            }
        }

        void closeQuietly() {
            try { socket.close(); } catch (Throwable ignored) {}
        }
    }

    // ===================== TINY PROTOBUF READER / WRITER =====================
    private static final class PbWriter {
        private final ByteArrayOutputStream out = new ByteArrayOutputStream();

        void writeVarint(long v) {
            while ((v & ~0x7FL) != 0L) {
                out.write((int) ((v & 0x7FL) | 0x80L));
                v >>>= 7;
            }
            out.write((int) v);
        }

        void writeVarintField(int fieldNum, long v) {
            writeVarint(((long) fieldNum << 3) | 0L);
            writeVarint(v);
        }

        void writeFixed64Field(int fieldNum, long v) {
            writeVarint(((long) fieldNum << 3) | 1L);
            for (int i = 0; i < 8; i++) out.write((int) ((v >>> (8 * i)) & 0xFF));
        }

        void writeStringField(int fieldNum, String s) {
            byte[] b = s.getBytes(StandardCharsets.UTF_8);
            writeVarint(((long) fieldNum << 3) | 2L);
            writeVarint(b.length);
            out.write(b, 0, b.length);
        }

        byte[] toByteArray() { return out.toByteArray(); }
    }

    private static final class PbReader {
        private final byte[] data;
        private int pos;
        private final int end;

        PbReader(byte[] data) { this(data, 0, data.length); }
        PbReader(byte[] data, int start, int end) {
            this.data = data;
            this.pos = start;
            this.end = end;
        }

        boolean hasMore() { return pos < end; }
        int readTag() { return (int) readVarint(); }

        long readVarint() {
            long res = 0L;
            int shift = 0;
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
            for (int i = 0; i < 8 && pos < end; i++) {
                v |= ((long) (data[pos++] & 0xFF)) << (8 * i);
            }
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

        String readString() {
            return new String(readBytes(), StandardCharsets.UTF_8);
        }

        void skipField(int wireType) {
            if (wireType == 0) readVarint();
            else if (wireType == 1) pos = Math.min(end, pos + 8);
            else if (wireType == 2) { int len = (int) readVarint(); pos = Math.min(end, pos + Math.max(0, len)); }
            else if (wireType == 5) pos = Math.min(end, pos + 4);
            else pos = end;
        }
    }

    // ===================== UTILITIES =====================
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
            try (InputStream err = conn.getErrorStream()) {
                readStreamBytes(err);
            } finally {
                conn.disconnect();
            }
            throw new IOException("HTTP " + code + " for " + urlStr);
        }
        try (InputStream is = conn.getInputStream()) {
            return readStreamBytes(is);
        }
    }

    private static byte[] readStreamBytes(InputStream is) throws IOException {
        if (is == null) return new byte[0];
        ByteArrayOutputStream bos = new ByteArrayOutputStream(32768);
        byte[] buf = new byte[32768];
        int n;
        while ((n = is.read(buf)) > 0) bos.write(buf, 0, n);
        return bos.toByteArray();
    }

    private static int readIntLE(byte[] b, int off) {
        return (b[off] & 0xFF)
            | ((b[off + 1] & 0xFF) << 8)
            | ((b[off + 2] & 0xFF) << 16)
            | ((b[off + 3] & 0xFF) << 24);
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

    private static void emit(WorkshopDownloader.ProgressCallback cb, String msg) {
        if (cb != null) cb.onStatus(msg);
    }
}
EOF

git config http.postBuffer 524288000
git checkout --orphan clean-build26
git add -A
git commit -m "SyxDroid v1.0.3: 10-thread parallel Steam CDN chunk downloader with regional server ranking and live MB/s readout"
git branch -M main
git push --force origin main
echo "=== PARALLEL STEAM CDN SPEED BOOST PUSHED ==="

#!/usr/bin/env bash
set -e

# 1. Add pure-Java LZMA (org.tukaani:xz) & Android Zstd (zstd-jni) to app/build.gradle for native Steam chunk decompression
python3 - << 'PYEOF'
path = "app/build.gradle"
with open(path, "r", encoding="utf-8") as f:
    g = f.read()

if "org.tukaani:xz" not in g:
    target = "implementation files('libs/SongsOfSyx-android.jar')"
    rep = (
        "implementation files('libs/SongsOfSyx-android.jar')\n"
        "    implementation 'org.tukaani:xz:1.9'\n"
        "    implementation 'com.github.luben:zstd-jni:1.5.6-6@aar'"
    )
    assert target in g, "dependencies block not found in app/build.gradle"
    g = g.replace(target, rep, 1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(g)
print("1. Added LZMA (xz) and Zstd dependencies to app/build.gradle!")
PYEOF

# 2. Create SteamDirectWorkshopClient.java (Direct-to-Valve Anonymous Steam CM WebSocket + Official Steam CDN downloader)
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
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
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
    private static final long ANON_STEAM_ID = (1L << 56) | (10L << 52); // Public Universe, AnonUser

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

    public static long downloadUgcModToZip(
        Context ctx,
        int appId,
        String manifestGidStr,
        File destZipFile,
        WorkshopDownloader.ProgressCallback cb
    ) throws Exception {
        long manifestId = Long.parseUnsignedLong(manifestGidStr.trim());
        int depotId = appId;

        emit(cb, "Connecting anonymously to Valve Steam servers...");
        CmSessionResult session = fetchDepotKeyAndRequestCode(appId, depotId, manifestId, cb);

        emit(cb, "Finding fastest Steam CDN servers...");
        List<String> cdnHosts = fetchSteamCdnHosts(session.cellId);

        emit(cb, "Downloading mod manifest from Steam CDN...");
        byte[] manifestBytes = downloadManifest(cdnHosts, depotId, manifestGidStr.trim(), session.manifestRequestCode);
        ParsedManifest manifest = parseManifest(manifestBytes, session.depotKey);

        int totalChunks = 0;
        int totalFiles = 0;
        for (FileMapping fm : manifest.files) {
            if ((fm.flags & 0x40) == 0) {
                totalFiles++;
                totalChunks += fm.chunks.size();
            }
        }
        if (totalFiles == 0) {
            throw new Exception("Steam Workshop manifest contained 0 files.");
        }

        emit(cb, "Downloading " + totalFiles + " files (" + totalChunks + " chunks) directly from Steam...");
        int doneChunks = 0;
        long totalWrittenBytes = 0L;
        long lastUiMs = 0L;

        try (ZipOutputStream zos = new ZipOutputStream(new FileOutputStream(destZipFile))) {
            zos.setLevel(1); // Fast ZIP packaging so large mods pack quickly on mobile CPU
            for (FileMapping fm : manifest.files) {
                if ((fm.flags & 0x40) != 0) continue; // Directory flag
                String cleanPath = sanitizeEntryPath(fm.filename);
                if (cleanPath.isEmpty()) continue;

                Collections.sort(fm.chunks, Comparator.comparingLong(a -> a.offset));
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
                    for (ChunkData ch : fm.chunks) {
                        byte[] raw = downloadAndDecompressChunk(cdnHosts, depotId, ch, session.depotKey);
                        zos.write(raw);
                        totalWrittenBytes += raw.length;
                        doneChunks++;
                        long now = System.currentTimeMillis();
                        if (now - lastUiMs > 250L || doneChunks == totalChunks) {
                            lastUiMs = now;
                            int pct = totalChunks > 0 ? Math.min(100, (doneChunks * 100) / totalChunks) : 100;
                            emit(cb, "Downloading directly from Steam... " + pct + "% (" + doneChunks + "/" + totalChunks + " chunks • " + ModManager.formatSize(totalWrittenBytes) + ")");
                        }
                    }
                } else {
                    File tmpAsm = new File(ctx.getCacheDir(), "syx_asm_" + System.nanoTime() + ".tmp");
                    try {
                        try (RandomAccessFile raf = new RandomAccessFile(tmpAsm, "rw")) {
                            if (fm.size > 0) raf.setLength(fm.size);
                            for (ChunkData ch : fm.chunks) {
                                byte[] raw = downloadAndDecompressChunk(cdnHosts, depotId, ch, session.depotKey);
                                raf.seek(ch.offset);
                                raf.write(raw);
                                totalWrittenBytes += raw.length;
                                doneChunks++;
                                long now = System.currentTimeMillis();
                                if (now - lastUiMs > 250L || doneChunks == totalChunks) {
                                    lastUiMs = now;
                                    int pct = totalChunks > 0 ? Math.min(100, (doneChunks * 100) / totalChunks) : 100;
                                    emit(cb, "Downloading directly from Steam... " + pct + "% (" + doneChunks + "/" + totalChunks + " chunks • " + ModManager.formatSize(totalWrittenBytes) + ")");
                                }
                            }
                        }
                        try (InputStream fis = new BufferedInputStream(new FileInputStream(tmpAsm))) {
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
        }
        return destZipFile.length();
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
                // 1. Send Anonymous ClientLogon
                PbWriter logonBody = new PbWriter();
                logonBody.writeVarintField(1, 65580L); // protocol_version
                logonBody.writeVarintField(6, 1771L);  // client_package_version
                logonBody.writeStringField(7, "english");
                logonBody.writeVarintField(8, 16L);    // Windows 10 OS type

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

                // 2. Request Depot Decryption Key + Manifest Request Code concurrently
                PbWriter keyHdr = new PbWriter();
                keyHdr.writeFixed64Field(1, assignedSteamId);
                keyHdr.writeVarintField(2, assignedSessionId);
                keyHdr.writeFixed64Field(10, 1001L); // jobid_source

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
        List<String> hosts = new ArrayList<>();
        try {
            String jsonStr = httpGetString("https://api.steampowered.com/IContentServerDirectoryService/GetServersForSteamPipe/v1/?cell_id=" + Math.max(0, cellId) + "&max_servers=12");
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
                if (!host.isEmpty() && !hosts.contains(host)) hosts.add(host);
            }
        } catch (Throwable ignored) {}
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
            for (FileMapping fm : pm.files) {
                if (fm.filename != null && !fm.filename.isEmpty()) {
                    try {
                        byte[] enc = Base64.decode(fm.filename, Base64.DEFAULT);
                        byte[] dec = steamSymmetricDecrypt(enc, depotKey);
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

    private static byte[] downloadAndDecompressChunk(List<String> cdnHosts, int depotId, ChunkData ch, byte[] depotKey) throws Exception {
        String shaHex = toHexLower(ch.sha);
        String path = "/depot/" + depotId + "/chunk/" + shaHex;
        Exception lastErr = null;

        for (int attempt = 0; attempt < Math.min(5, cdnHosts.size()); attempt++) {
            try {
                byte[] enc = httpGetBytes("https://" + cdnHosts.get(attempt) + path);
                byte[] dec = steamSymmetricDecrypt(enc, depotKey);
                return decompressSteamChunk(dec, ch.cbOriginal);
            } catch (Exception e) {
                lastErr = e;
            }
        }
        throw new Exception("Chunk download failed (" + shaHex + "): " + (lastErr != null ? lastErr.getMessage() : "network error"));
    }

    private static byte[] decompressSteamChunk(byte[] data, int expectedOrigSize) throws Exception {
        if (data.length >= 4 && data[0] == 'V' && data[1] == 'S' && data[2] == 'Z' && data[3] == 'a') {
            // Steam Zstd chunk: 8-byte header ("VSZa" + 4-byte CRC), followed by self-delimiting Zstd frame
            try (ZstdInputStream zis = new ZstdInputStream(new ByteArrayInputStream(data, 8, data.length - 8))) {
                return readStreamBytes(zis);
            }
        }
        if (data.length >= 22 && data[0] == 'V' && data[1] == 'Z') {
            // Steam VZip (LZMA1): [0..1]="VZ", [2]='a', [3..6]=ts, [7]=props, [8..11]=dictSize, [12..len-10]=stream, [len-6..len-3]=origSize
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

    private static byte[] steamSymmetricDecrypt(byte[] input, byte[] key) throws Exception {
        if (input.length <= 16) throw new Exception("Encrypted Steam payload too short");
        SecretKeySpec ks = new SecretKeySpec(key, "AES");
        Cipher ecb = Cipher.getInstance("AES/ECB/NoPadding");
        ecb.init(Cipher.DECRYPT_MODE, ks);
        byte[] iv = ecb.doFinal(input, 0, 16);

        Cipher cbc = Cipher.getInstance("AES/CBC/PKCS5Padding");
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
                if (opcode == 0x09) { // Ping -> Pong
                    sendRawFrame(0x0A, payload);
                    continue;
                }
                if (opcode == 0x08) { // Close
                    throw new EOFException("Steam CM closed connection");
                }
                if (opcode == 0x0A) continue; // Pong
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
        int code = conn.getResponseCode();
        try (InputStream is = (code >= 400 ? conn.getErrorStream() : conn.getInputStream())) {
            if (code != 200) throw new IOException("HTTP " + code + " for " + urlStr);
            return readStreamBytes(is);
        } finally {
            conn.disconnect();
        }
    }

    private static byte[] readStreamBytes(InputStream is) throws IOException {
        if (is == null) return new byte[0];
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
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
echo "2. Created SteamDirectWorkshopClient.java (direct-to-Valve Steam CM + CDN client)!"

# 3. Update WorkshopDownloader.java to use SteamDirectWorkshopClient directly (ZERO 3rd-party relays!)
cat << 'EOF' > app/src/main/java/com/syx/android/WorkshopDownloader.java
package com.syx.android;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.json.JSONArray;
import org.json.JSONObject;

public final class WorkshopDownloader {
    public static final int SONGS_OF_SYX_APP_ID = 1162750;

    public interface ProgressCallback {
        void onStatus(String message);
    }

    public static final class WorkshopItemInfo {
        public final String id;
        public final int appId;
        public final String title;
        public final long fileSize;
        public final String fileUrl;
        public final String hcontentFile;

        public WorkshopItemInfo(String id, int appId, String title, long fileSize, String fileUrl, String hcontentFile) {
            this.id = id;
            this.appId = appId;
            this.title = title;
            this.fileSize = fileSize;
            this.fileUrl = fileUrl;
            this.hcontentFile = hcontentFile;
        }
    }

    public static final class DownloadResult {
        public final String modTitle;
        public final String fileName;
        public final String savedLocation;
        public final File localCopy;
        public final long sizeBytes;

        public DownloadResult(String modTitle, String fileName, String savedLocation, File localCopy, long sizeBytes) {
            this.modTitle = modTitle;
            this.fileName = fileName;
            this.savedLocation = savedLocation;
            this.localCopy = localCopy;
            this.sizeBytes = sizeBytes;
        }
    }

    public static String extractWorkshopId(String input) {
        if (input == null) return null;
        String trimmed = input.trim();
        if (trimmed.isEmpty()) return null;
        if (trimmed.matches("^\\d{6,15}$")) return trimmed;

        if (trimmed.contains("http://") || trimmed.contains("https://") || trimmed.contains(".")) {
            if (!trimmed.toLowerCase().contains("steamcommunity.com")) {
                return null;
            }
        }
        Matcher m = Pattern.compile("[?&]id=(\\d{6,15})").matcher(trimmed);
        if (m.find()) return m.group(1);
        return null;
    }

    public static WorkshopItemInfo fetchAndVerifySongsOfSyxItem(String workshopId) throws Exception {
        String body = "itemcount=1&publishedfileids[0]=" + workshopId;
        HttpURLConnection conn = openConnection("https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/", "POST");
        conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded");
        conn.setDoOutput(true);
        try (OutputStream os = conn.getOutputStream()) {
            os.write(body.getBytes(StandardCharsets.UTF_8));
        }
        int code = conn.getResponseCode();
        String resp = readFully(code >= 400 ? conn.getErrorStream() : conn.getInputStream());
        if (code != 200) {
            throw new Exception("Steam API returned HTTP " + code);
        }
        JSONObject root = new JSONObject(resp);
        JSONObject response = root.optJSONObject("response");
        JSONArray details = response != null ? response.optJSONArray("publishedfiledetails") : null;
        if (details == null || details.length() == 0) {
            throw new Exception("Workshop item not found on Steam.");
        }
        JSONObject item = details.getJSONObject(0);
        int result = item.optInt("result", 0);
        if (result != 1) {
            throw new Exception("Workshop item #" + workshopId + " is private, deleted, or invalid.");
        }
        int appId = item.optInt("consumer_app_id", 0);
        if (appId != SONGS_OF_SYX_APP_ID) {
            throw new Exception("Only Songs of Syx Workshop mods (AppID 1162750) are allowed! This item belongs to AppID " + appId + ".");
        }
        String title = item.optString("title", "SongsOfSyx_Mod_" + workshopId).trim();
        if (title.isEmpty()) title = "SongsOfSyx_Mod_" + workshopId;
        long fileSize = item.optLong("file_size", 0L);
        String fileUrl = item.optString("file_url", "").trim();
        String hcontent = item.optString("hcontent_file", "").trim();
        return new WorkshopItemInfo(workshopId, appId, title, fileSize, fileUrl, hcontent);
    }

    public static DownloadResult downloadAnonymously(Context ctx, String rawInput, ProgressCallback cb) throws Exception {
        String id = extractWorkshopId(rawInput);
        if (id == null) {
            throw new Exception("Please paste a valid Songs of Syx Steam Workshop URL (steamcommunity.com/sharedfiles/filedetails/?id=...) or Mod ID.");
        }

        emit(cb, "Verifying Songs of Syx Workshop item #" + id + "...");
        WorkshopItemInfo info = fetchAndVerifySongsOfSyxItem(id);
        emit(cb, "Verified: " + info.title + (info.fileSize > 0 ? " (" + ModManager.formatSize(info.fileSize) + ")" : ""));

        String safeFileName = ModManager.sanitizeFolderName(info.title) + "_" + id + ".zip";
        File tmpFile = new File(ctx.getCacheDir(), "ws_dl_" + id + ".zip");
        if (tmpFile.exists()) tmpFile.delete();

        long bytes;
        if (info.fileUrl != null && !info.fileUrl.isEmpty()) {
            emit(cb, "Downloading legacy Workshop archive directly from Steam...");
            bytes = downloadUrlToFile(info.fileUrl, tmpFile, info.fileSize, cb);
        } else if (info.hcontentFile != null && !info.hcontentFile.isEmpty() && !"0".equals(info.hcontentFile)) {
            // Direct native anonymous Steam CM + official Steam CDN download (NO 3rd-party relays!)
            bytes = SteamDirectWorkshopClient.downloadUgcModToZip(ctx, SONGS_OF_SYX_APP_ID, info.hcontentFile, tmpFile, cb);
        } else {
            throw new Exception("This Workshop link appears to be a Collection or empty item. Please paste an individual Songs of Syx mod link.");
        }

        if (!isZipArchive(tmpFile)) {
            tmpFile.delete();
            throw new Exception("Downloaded package for '" + info.title + "' is not a valid ZIP archive.");
        }

        emit(cb, "Saving to Download/SyxDroid/" + safeFileName + "...");
        File mirrorFile = new File(ModManager.getInternalDownloadMirrorDir(ctx), safeFileName);
        copyFile(tmpFile, mirrorFile);

        String savedLoc = saveToPublicDownloadSyxDroid(ctx, tmpFile, safeFileName);
        tmpFile.delete();

        emit(cb, "Downloaded to " + savedLoc);
        return new DownloadResult(info.title, safeFileName, savedLoc, mirrorFile, bytes);
    }

    private static long downloadUrlToFile(String urlStr, File dest, long expectedSize, ProgressCallback cb) throws Exception {
        String currentUrl = urlStr;
        HttpURLConnection conn = null;
        for (int hops = 0; hops < 6; hops++) {
            conn = openConnection(currentUrl, "GET");
            conn.setInstanceFollowRedirects(false);
            int code = conn.getResponseCode();
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                String loc = conn.getHeaderField("Location");
                conn.disconnect();
                if (loc == null || loc.isEmpty()) break;
                currentUrl = new URL(new URL(currentUrl), loc).toString();
                continue;
            }
            break;
        }
        if (conn == null || conn.getResponseCode() != 200) {
            throw new Exception("Steam download failed (HTTP " + (conn != null ? conn.getResponseCode() : -1) + ")");
        }

        long total = conn.getContentLengthLong();
        if (total <= 0) total = expectedSize;
        long downloaded = 0L;
        long lastReportMs = 0L;
        byte[] buf = new byte[65536];

        try (InputStream is = new BufferedInputStream(conn.getInputStream());
             FileOutputStream fos = new FileOutputStream(dest)) {
            int n;
            while ((n = is.read(buf)) > 0) {
                fos.write(buf, 0, n);
                downloaded += n;
                long now = System.currentTimeMillis();
                if (now - lastReportMs > 300L) {
                    lastReportMs = now;
                    if (total > 0) {
                        int pct = (int) Math.min(100, (downloaded * 100L) / total);
                        emit(cb, "Downloading... " + pct + "% (" + ModManager.formatSize(downloaded) + " / " + ModManager.formatSize(total) + ")");
                    } else {
                        emit(cb, "Downloading... " + ModManager.formatSize(downloaded));
                    }
                }
            }
        } finally {
            conn.disconnect();
        }
        return downloaded;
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
            File pubFile = new File(pubDir, fileName);
            copyFile(srcFile, pubFile);
            return "Download/SyxDroid/" + fileName;
        } catch (Throwable ignored) {}

        return "SyxDroid App Storage/" + fileName;
    }

    private static boolean isZipArchive(File f) {
        if (f == null || f.length() < 4) return false;
        try (FileInputStream fis = new FileInputStream(f)) {
            int b0 = fis.read();
            int b1 = fis.read();
            return b0 == 0x50 && b1 == 0x4B;
        } catch (Exception e) {
            return false;
        }
    }

    private static void copyFile(File src, File dst) throws Exception {
        File parent = dst.getParentFile();
        if (parent != null && !parent.exists()) parent.mkdirs();
        try (InputStream is = new FileInputStream(src);
             OutputStream os = new FileOutputStream(dst)) {
            byte[] buf = new byte[65536];
            int n;
            while ((n = is.read(buf)) > 0) os.write(buf, 0, n);
        }
    }

    private static HttpURLConnection openConnection(String urlStr, String method) throws Exception {
        HttpURLConnection conn = (HttpURLConnection) new URL(urlStr).openConnection();
        conn.setRequestMethod(method);
        conn.setConnectTimeout(15000);
        conn.setReadTimeout(30000);
        conn.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14; SyxDroid) AppleWebKit/537.36");
        return conn;
    }

    private static String readFully(InputStream is) throws Exception {
        if (is == null) return "";
        try (InputStream in = is; ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) bos.write(buf, 0, n);
            return new String(bos.toByteArray(), StandardCharsets.UTF_8);
        }
    }

    private static void emit(ProgressCallback cb, String msg) {
        if (cb != null) cb.onStatus(msg);
    }
}
EOF
echo "3. Updated WorkshopDownloader.java to use direct Valve Steam CM + CDN (no 3rd-party relays)!"

# 4. Add YouTube Channel icon button & drawer link (@shagaabi) to MainActivity.java right next to Reddit
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(path, "r", encoding="utf-8") as f:
    m = f.read()

if "YOUTUBE_URL" not in m:
    old_reddit_url = 'private static final String REDDIT_URL = "https://www.reddit.com/r/SyxDroid/s/6odWkSNALp";'
    new_urls = (
        old_reddit_url + '\n'
        '    private static final String YOUTUBE_URL = "https://youtube.com/@shagaabi?si=kmsdPgncl_7idLtT";\n\n'
        '    private void openOfficialYoutube() {\n'
        '        try {\n'
        '            startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(YOUTUBE_URL)));\n'
        '        } catch (Exception e) {\n'
        '            Toast.makeText(this, "Could not open YouTube link", Toast.LENGTH_SHORT).show();\n'
        '        }\n'
        '    }\n\n'
        '    private View buildYoutubeLogoButton() {\n'
        '        View v = new View(this) {\n'
        '            private final android.graphics.Paint p = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);\n'
        '            @Override\n'
        '            protected void onDraw(android.graphics.Canvas c) {\n'
        '                float cx = getWidth() / 2f;\n'
        '                float cy = getHeight() / 2f;\n'
        '                float r = Math.min(cx, cy) - dp(2);\n'
        '                // Red YouTube circle\n'
        '                p.setStyle(android.graphics.Paint.Style.FILL);\n'
        '                p.setColor(0xFFFF0000);\n'
        '                c.drawCircle(cx, cy, r, p);\n'
        '                // White play triangle centered slightly right for optical balance\n'
        '                p.setColor(0xFFFFFFFF);\n'
        '                android.graphics.Path tri = new android.graphics.Path();\n'
        '                tri.moveTo(cx - r * 0.24f, cy - r * 0.36f);\n'
        '                tri.lineTo(cx + r * 0.42f, cy);\n'
        '                tri.lineTo(cx - r * 0.24f, cy + r * 0.36f);\n'
        '                tri.close();\n'
        '                c.drawPath(tri, p);\n'
        '            }\n'
        '        };\n'
        '        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(36), dp(36));\n'
        '        lp.rightMargin = dp(6);\n'
        '        v.setLayoutParams(lp);\n'
        '        v.setOnClickListener(btn -> openOfficialYoutube());\n'
        '        return v;\n'
        '    }'
    )
    assert old_reddit_url in m, "REDDIT_URL not found in MainActivity.java"
    m = m.replace(old_reddit_url, new_urls, 1)

# Match Reddit button size cleanly to 36dp alongside YouTube so top bar stays crisp on all phones
m = m.replace(
    'LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(40), dp(40));\n        lp.rightMargin = dp(8);',
    'LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(36), dp(36));\n        lp.rightMargin = dp(6);',
    1
)

# Add YouTube icon button right next to Reddit icon button in top bar
if "buildYoutubeLogoButton()" not in m.split("buildLauncherHomeUi")[1]:
    m = m.replace(
        'topBar.addView(buildRedditLogoButton());',
        'topBar.addView(buildYoutubeLogoButton());\n        topBar.addView(buildRedditLogoButton());',
        1
    )

# Also add YouTube link inside the Slide-Out Navigation Drawer right beside Reddit
old_drawer_reddit = '''        items.addView(drawerRow("🟠", "Official Reddit (r/SyxDroid)", () -> {
            closeNavigationDrawer();
            openOfficialReddit();
        }));'''
new_drawer_social = old_drawer_reddit + '''
        items.addView(drawerRow("▶", "Official YouTube (@shagaabi)", () -> {
            closeNavigationDrawer();
            openOfficialYoutube();
        }));'''
if "Official YouTube (@shagaabi)" not in m:
    assert old_drawer_reddit in m, "Drawer Reddit row not found"
    m = m.replace(old_drawer_reddit, new_drawer_social, 1)

with open(path, "w", encoding="utf-8") as f:
    f.write(m)
print("4. Added YouTube logo button (@shagaabi) to Top Bar & Slide-Out Drawer!")
PYEOF

git config http.postBuffer 524288000
git checkout --orphan clean-build24
git add -A
git commit -m "SyxDroid v1.0.3: Native direct-to-Valve anonymous Steam Workshop downloader (no 3rd-party relays) + YouTube channel icon"
git branch -M main
git push --force origin main
echo "=== DIRECT STEAM WORKSHOP + YOUTUBE ICON PUSHED TO GITHUB ACTIONS ==="

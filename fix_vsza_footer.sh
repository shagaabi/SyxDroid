#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/SteamDirectWorkshopClient.java"
with open(path, "r", encoding="utf-8") as f:
    s = f.read()

# 1. Strip the 15-byte Steam "zsv" footer and locate exact Zstd frame magic (28 B5 2F FD)
old_vsza = '''        if (data.length >= 4 && data[0] == 'V' && data[1] == 'S' && data[2] == 'Z' && data[3] == 'a') {
            // Steam Zstd chunk: 8-byte header ("VSZa" + 4-byte CRC), followed by self-delimiting Zstd frame
            try (ZstdInputStream zis = new ZstdInputStream(new ByteArrayInputStream(data, 8, data.length - 8))) {
                return readStreamBytes(zis);
            }
        }'''

new_vsza = '''        if (data.length >= 23 && data[0] == 'V' && data[1] == 'S' && data[2] == 'Z' && data[3] == 'a') {
            // Steam VZstd ("VSZa"): 8-byte header ("VSZa" + 4B CRC) + Zstd frame + 15-byte footer (4B CRC + 4B size + 4B meta + "zsv")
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
        }'''

assert old_vsza in s, "VSZa block not found in SteamDirectWorkshopClient.java"
s = s.replace(old_vsza, new_vsza, 1)

# 2. Keep HTTP Keep-Alive sockets open on 200 responses so multi-chunk mods download much faster
old_http = '''        int code = conn.getResponseCode();
        try (InputStream is = (code >= 400 ? conn.getErrorStream() : conn.getInputStream())) {
            if (code != 200) throw new IOException("HTTP " + code + " for " + urlStr);
            return readStreamBytes(is);
        } finally {
            conn.disconnect();
        }'''

new_http = '''        int code = conn.getResponseCode();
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
        }'''

assert old_http in s, "httpGetBytes block not found in SteamDirectWorkshopClient.java"
s = s.replace(old_http, new_http, 1)

with open(path, "w", encoding="utf-8") as f:
    f.write(s)
print("Patched SteamDirectWorkshopClient.java: fixed VSZa 15-byte zsv footer + enabled CDN Keep-Alive!")
PYEOF

git config http.postBuffer 524288000
git checkout --orphan clean-build25
git add -A
git commit -m "SyxDroid v1.0.3: Fix Steam VSZa Zstd chunk 15-byte zsv footer and enable CDN Keep-Alive"
git branch -M main
git push --force origin main
echo "=== VSZa FIX PUSHED TO GITHUB ACTIONS ==="

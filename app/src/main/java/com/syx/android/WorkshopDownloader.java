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

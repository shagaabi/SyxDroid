#!/usr/bin/env bash
set -e

# 1. Add INTERNET & storage permissions to AndroidManifest.xml (required for Workshop downloads & Download/SyxDroid)
cat << 'EOF' > app/src/main/AndroidManifest.xml
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">

    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28" />
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32" />

    <application
        android:allowBackup="true"
        android:icon="@mipmap/ic_launcher"
        android:roundIcon="@mipmap/ic_launcher_round"
        android:label="SyxDroid"
        android:largeHeap="true"
        android:extractNativeLibs="true"
        android:usesCleartextTraffic="true"
        android:theme="@android:style/Theme.DeviceDefault.NoActionBar">
        <activity
            android:name=".MainActivity"
            android:configChanges="orientation|screenSize|keyboardHidden|keyboard"
            android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>

</manifest>
EOF
echo "1. Updated AndroidManifest.xml with INTERNET & Download/SyxDroid permissions!"

# 2. Patch PATHS.java & ScriptLoad.java so per-instance active mods load cleanly in Songs of Syx
python3 - << 'PYEOF'
# A. PATHS.java: read syx.mods property, reset static local per-instance, log loaded mods, fix lang typo
p_path = "android-path-patch/src/init/paths/PATHS.java"
with open(p_path, "r", encoding="utf-8") as f:
    s = f.read()

if "syx.mods" not in s:
    old_init = """    public static void init(String[] mods, String lang, boolean easy) {
        new PATHS(mods, lang, easy);
    }"""
    new_init = """    public static void init(String[] mods, String lang, boolean easy) {
        String androidMods = System.getProperty("syx.mods", null);
        if (androidMods != null) {
            if (androidMods.trim().isEmpty()) {
                mods = new String[0];
            } else {
                String[] raw = androidMods.split("\\\\|");
                java.util.ArrayList<String> clean = new java.util.ArrayList<>();
                for (String r : raw) {
                    String t = r.trim();
                    if (!t.isEmpty()) clean.add(t);
                }
                mods = clean.toArray(new String[0]);
            }
        }
        new PATHS(mods, lang, easy);
    }"""
    assert old_init in s, "PATHS.init() not matched"
    s = s.replace(old_init, new_init, 1)

s = s.replace("        i = this;", "        local = null;\n        i = this;", 1)
s = s.replace(
    'paths.add(info.getModFolder());',
    'LOG.ln("MOD LOADED: " + info.name + " (V" + info.majorVersion + ") [" + m + "]");\n                paths.add(info.getModFolder());',
    1
)
s = s.replace('paths.add(path.getFolder("lang").get());', 'paths.add(path.getFolder(lang).get());')

with open(p_path, "w", encoding="utf-8") as f:
    f.write(s)

# B. ScriptLoad.java: safely skip PC-only .jar script classes instead of crashing on Android
sl_path = "android-path-patch/src/script/ScriptLoad.java"
with open(sl_path, "r", encoding="utf-8") as f:
    sl = f.read()

old_load = """                                try {
                                        s = loader.loadClass(className);
                                } catch (ClassNotFoundException e1) {
                                        throw new RuntimeException(e1);
                                }"""
new_load = """                                try {
                                        s = loader.loadClass(className);
                                } catch (Throwable e1) {
                                        LOG.err("Skipping PC-only mod script class on Android: " + className);
                                        continue;
                                }"""
if old_load in sl:
    sl = sl.replace(old_load, new_load, 1)
    with open(sl_path, "w", encoding="utf-8") as f:
        f.write(sl)

print("2. Patched PATHS.java & ScriptLoad.java for Android mod loading!")
PYEOF

# 3. Create ModManager.java (per-instance mod storage, _Info.txt parser, smart ZIP importer, load order, Download/SyxDroid library)
cat << 'EOF' > app/src/main/java/com/syx/android/ModManager.java
package com.syx.android;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Environment;
import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import org.json.JSONArray;

public final class ModManager {
    private static final String PREF_NAME = "syxdroid_mods_v1";

    public static final class InstalledMod {
        public final String folderName;
        public final String name;
        public final String author;
        public final String version;
        public final String desc;
        public final String versionFolder;
        public final boolean hasScripts;
        public boolean enabled;

        public InstalledMod(String folderName, String name, String author, String version, String desc, String versionFolder, boolean hasScripts, boolean enabled) {
            this.folderName = folderName;
            this.name = name;
            this.author = author;
            this.version = version;
            this.desc = desc;
            this.versionFolder = versionFolder;
            this.hasScripts = hasScripts;
            this.enabled = enabled;
        }
    }

    public static final class DownloadedZip {
        public final String fileName;
        public final long sizeBytes;
        public final long lastModified;
        public final File file;

        public DownloadedZip(String fileName, long sizeBytes, long lastModified, File file) {
            this.fileName = fileName;
            this.sizeBytes = sizeBytes;
            this.lastModified = lastModified;
            this.file = file;
        }
    }

    public static File getInstanceModsDir(File instanceDir) {
        File dir = new File(new File(instanceDir, "local"), "mods");
        if (!dir.exists()) dir.mkdirs();
        return dir;
    }

    public static File getInternalDownloadMirrorDir(Context ctx) {
        File dir = new File(ctx.getFilesDir(), "downloaded-mods");
        if (!dir.exists()) dir.mkdirs();
        return dir;
    }

    public static File getPublicSyxDroidDownloadsDir() {
        File dl = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS);
        return new File(dl, "SyxDroid");
    }

    public static List<String> getActiveModFolders(Context ctx, String instId) {
        SharedPreferences prefs = ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE);
        String raw = prefs.getString("active_" + instId, "[]");
        List<String> out = new ArrayList<>();
        try {
            JSONArray arr = new JSONArray(raw);
            for (int i = 0; i < arr.length(); i++) {
                String s = arr.optString(i, "").trim();
                if (!s.isEmpty() && !out.contains(s)) out.add(s);
            }
        } catch (Exception ignored) {}
        return out;
    }

    public static void saveActiveModFolders(Context ctx, String instId, List<String> folders) {
        JSONArray arr = new JSONArray();
        Set<String> seen = new HashSet<>();
        for (String f : folders) {
            if (f != null && !f.trim().isEmpty() && seen.add(f)) {
                arr.put(f);
            }
        }
        ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString("active_" + instId, arr.toString())
            .apply();
    }

    public static String getActiveModsProperty(Context ctx, String instId, File instanceDir) {
        File modsDir = getInstanceModsDir(instanceDir);
        List<String> active = getActiveModFolders(ctx, instId);
        StringBuilder sb = new StringBuilder();
        for (String folder : active) {
            File modDir = new File(modsDir, folder);
            if (modDir.isDirectory() && isValidModFolder(modDir)) {
                if (sb.length() > 0) sb.append("|");
                sb.append(folder);
            }
        }
        return sb.toString();
    }

    public static int countActiveMods(Context ctx, String instId, File instanceDir) {
        String prop = getActiveModsProperty(ctx, instId, instanceDir);
        if (prop.isEmpty()) return 0;
        return prop.split("\\|").length;
    }

    public static List<InstalledMod> listInstanceMods(Context ctx, String instId, File instanceDir) {
        File modsDir = getInstanceModsDir(instanceDir);
        List<String> activeOrder = getActiveModFolders(ctx, instId);
        Map<String, InstalledMod> byFolder = new HashMap<>();

        File[] children = modsDir.listFiles();
        if (children != null) {
            for (File child : children) {
                if (child.isDirectory() && isValidModFolder(child)) {
                    InstalledMod m = parseModFolder(child, activeOrder.contains(child.getName()));
                    byFolder.put(child.getName(), m);
                }
            }
        }

        // Clean out deleted folders from activeOrder
        List<String> cleanedActive = new ArrayList<>();
        List<InstalledMod> result = new ArrayList<>();
        for (String folder : activeOrder) {
            InstalledMod m = byFolder.remove(folder);
            if (m != null) {
                m.enabled = true;
                result.add(m);
                cleanedActive.add(folder);
            }
        }
        if (cleanedActive.size() != activeOrder.size()) {
            saveActiveModFolders(ctx, instId, cleanedActive);
        }

        List<InstalledMod> inactive = new ArrayList<>(byFolder.values());
        Collections.sort(inactive, Comparator.comparing(a -> a.name.toLowerCase(Locale.ROOT)));
        for (InstalledMod m : inactive) {
            m.enabled = false;
            result.add(m);
        }
        return result;
    }

    public static void toggleMod(Context ctx, String instId, File instanceDir, String folderName, boolean enable) {
        List<String> active = getActiveModFolders(ctx, instId);
        active.remove(folderName);
        if (enable) {
            active.add(folderName);
        }
        saveActiveModFolders(ctx, instId, active);
    }

    public static void moveActiveMod(Context ctx, String instId, String folderName, int delta) {
        List<String> active = getActiveModFolders(ctx, instId);
        int idx = active.indexOf(folderName);
        if (idx < 0) return;
        int next = idx + delta;
        if (next < 0 || next >= active.size()) return;
        Collections.swap(active, idx, next);
        saveActiveModFolders(ctx, instId, active);
    }

    public static void setAllModsEnabled(Context ctx, String instId, File instanceDir, boolean enable) {
        if (!enable) {
            saveActiveModFolders(ctx, instId, new ArrayList<>());
            return;
        }
        List<InstalledMod> all = listInstanceMods(ctx, instId, instanceDir);
        List<String> active = new ArrayList<>();
        for (InstalledMod m : all) active.add(m.folderName);
        saveActiveModFolders(ctx, instId, active);
    }

    public static boolean deleteInstalledMod(Context ctx, String instId, File instanceDir, String folderName) {
        List<String> active = getActiveModFolders(ctx, instId);
        active.remove(folderName);
        saveActiveModFolders(ctx, instId, active);
        File target = new File(getInstanceModsDir(instanceDir), folderName);
        return deleteRecursive(target);
    }

    public static List<DownloadedZip> listDownloadedWorkshopZips(Context ctx) {
        Map<String, DownloadedZip> map = new LinkedHashMap<>();

        // 1. Check public Download/SyxDroid folder if readable
        try {
            File pubDir = getPublicSyxDroidDownloadsDir();
            if (pubDir.isDirectory()) {
                File[] files = pubDir.listFiles();
                if (files != null) {
                    for (File f : files) {
                        if (f.isFile() && f.getName().toLowerCase(Locale.ROOT).endsWith(".zip") && f.canRead()) {
                            map.put(f.getName(), new DownloadedZip(f.getName(), f.length(), f.lastModified(), f));
                        }
                    }
                }
            }
        } catch (Throwable ignored) {}

        // 2. Also include SyxDroid's mirror of downloaded zips (guaranteed readable on Android 11-16 scoped storage)
        File mirrorDir = getInternalDownloadMirrorDir(ctx);
        File[] mFiles = mirrorDir.listFiles();
        if (mFiles != null) {
            for (File f : mFiles) {
                if (f.isFile() && f.getName().toLowerCase(Locale.ROOT).endsWith(".zip")) {
                    if (!map.containsKey(f.getName())) {
                        map.put(f.getName(), new DownloadedZip(f.getName(), f.length(), f.lastModified(), f));
                    }
                }
            }
        }

        List<DownloadedZip> out = new ArrayList<>(map.values());
        Collections.sort(out, (a, b) -> Long.compare(b.lastModified, a.lastModified));
        return out;
    }

    public static void deleteDownloadedZip(Context ctx, DownloadedZip zip) {
        if (zip == null) return;
        try {
            if (zip.file != null && zip.file.exists()) zip.file.delete();
        } catch (Throwable ignored) {}
        try {
            File mirror = new File(getInternalDownloadMirrorDir(ctx), zip.fileName);
            if (mirror.exists()) mirror.delete();
        } catch (Throwable ignored) {}
        try {
            File pub = new File(getPublicSyxDroidDownloadsDir(), zip.fileName);
            if (pub.exists()) pub.delete();
        } catch (Throwable ignored) {}
    }

    public static List<String> importModZipFromUri(Context ctx, String instId, File instanceDir, Uri uri, String zipName) throws Exception {
        File tmp = new File(ctx.getCacheDir(), "mod_import_" + System.currentTimeMillis() + ".zip");
        try (InputStream is = ctx.getContentResolver().openInputStream(uri);
             FileOutputStream fos = new FileOutputStream(tmp)) {
            if (is == null) throw new Exception("Could not open selected ZIP file");
            byte[] buf = new byte[65536];
            int n;
            while ((n = is.read(buf)) > 0) fos.write(buf, 0, n);
        }
        try {
            return importModZipFromFile(ctx, instId, instanceDir, tmp, zipName);
        } finally {
            tmp.delete();
        }
    }

    public static List<String> importModZipFromFile(Context ctx, String instId, File instanceDir, File zipFile, String displayName) throws Exception {
        if (zipFile == null || !zipFile.isFile()) {
            throw new Exception("ZIP file not found");
        }
        // Pass 1: locate all _Info.txt directories inside the ZIP
        List<String> infoPrefixes = new ArrayList<>();
        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(zipFile)))) {
            ZipEntry e;
            while ((e = zis.getNextEntry()) != null) {
                if (e.isDirectory()) continue;
                String name = normalizePath(e.getName());
                if (name.isEmpty()) continue;
                String lower = name.toLowerCase(Locale.ROOT);
                if (lower.equals("_info.txt") || lower.endsWith("/_info.txt")) {
                    int slash = name.lastIndexOf('/');
                    String prefix = slash >= 0 ? name.substring(0, slash + 1) : "";
                    if (!infoPrefixes.contains(prefix)) {
                        infoPrefixes.add(prefix);
                    }
                }
            }
        }

        if (infoPrefixes.isEmpty()) {
            throw new Exception("Not a valid Songs of Syx mod ZIP (missing _Info.txt)");
        }

        // Map each prefix to a target folder name inside <instance>/local/mods/
        String baseFallback = sanitizeFolderName(stripZipExtension(displayName != null ? displayName : zipFile.getName()));
        File modsDir = getInstanceModsDir(instanceDir);
        Map<String, File> prefixToDest = new LinkedHashMap<>();
        List<String> importedFolders = new ArrayList<>();

        for (int i = 0; i < infoPrefixes.size(); i++) {
            String pref = infoPrefixes.get(i);
            String folderName;
            if (!pref.isEmpty()) {
                String trimmed = pref.substring(0, pref.length() - 1);
                int lastSlash = trimmed.lastIndexOf('/');
                folderName = sanitizeFolderName(lastSlash >= 0 ? trimmed.substring(lastSlash + 1) : trimmed);
            } else {
                folderName = baseFallback;
            }
            if (folderName.isEmpty()) folderName = "syx_mod_" + System.currentTimeMillis() + "_" + i;
            File dest = new File(modsDir, folderName);
            if (dest.exists()) deleteRecursive(dest);
            dest.mkdirs();
            prefixToDest.put(pref, dest);
            importedFolders.add(folderName);
        }

        // Pass 2: extract matching entries into each mod folder
        byte[] buf = new byte[65536];
        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(zipFile)))) {
            ZipEntry e;
            while ((e = zis.getNextEntry()) != null) {
                String name = normalizePath(e.getName());
                if (name.isEmpty() || name.contains("..")) continue;

                // Find longest matching prefix
                String matchedPrefix = null;
                for (String pref : prefixToDest.keySet()) {
                    if (pref.isEmpty() || name.startsWith(pref)) {
                        if (matchedPrefix == null || pref.length() > matchedPrefix.length()) {
                            matchedPrefix = pref;
                        }
                    }
                }
                if (matchedPrefix == null) continue;

                String rel = name.substring(matchedPrefix.length());
                if (rel.isEmpty()) continue;

                File destRoot = prefixToDest.get(matchedPrefix);
                File out = new File(destRoot, rel);
                if (e.isDirectory()) {
                    out.mkdirs();
                } else {
                    File parent = out.getParentFile();
                    if (parent != null && !parent.exists()) parent.mkdirs();
                    try (FileOutputStream fos = new FileOutputStream(out)) {
                        int n;
                        while ((n = zis.read(buf)) > 0) fos.write(buf, 0, n);
                    }
                }
            }
        }

        // Validate & auto-enable imported mods
        List<String> active = getActiveModFolders(ctx, instId);
        List<String> importedNames = new ArrayList<>();
        for (String folder : importedFolders) {
            File modDir = new File(modsDir, folder);
            ensureVersionFolderIfNeeded(modDir);
            InstalledMod parsed = parseModFolder(modDir, true);
            if (!active.contains(folder)) active.add(folder);
            importedNames.add(parsed.name);
        }
        saveActiveModFolders(ctx, instId, active);
        return importedNames;
    }

    private static void ensureVersionFolderIfNeeded(File modDir) {
        // Songs of Syx ModInfo requires a V<major> folder (e.g. V71).
        // If a mod author zipped assets/ directly at root without a V* folder, wrap assets/ into V71/.
        if (findBestVersionFolder(modDir) != null) return;
        File assetsDir = new File(modDir, "assets");
        if (assetsDir.isDirectory()) {
            File v71 = new File(modDir, "V71");
            v71.mkdirs();
            assetsDir.renameTo(new File(v71, "assets"));
        }
    }

    private static boolean isValidModFolder(File dir) {
        if (dir == null || !dir.isDirectory()) return false;
        File[] files = dir.listFiles();
        if (files == null) return false;
        for (File f : files) {
            if (f.isFile() && f.getName().equalsIgnoreCase("_Info.txt")) return true;
        }
        return false;
    }

    private static InstalledMod parseModFolder(File dir, boolean enabled) {
        File infoFile = null;
        File[] files = dir.listFiles();
        if (files != null) {
            for (File f : files) {
                if (f.isFile() && f.getName().equalsIgnoreCase("_Info.txt")) {
                    infoFile = f;
                    break;
                }
            }
        }
        String raw = infoFile != null ? readText(infoFile) : "";
        String name = extractSyxField(raw, "NAME");
        if (name == null || name.isEmpty()) name = dir.getName();
        String author = extractSyxField(raw, "AUTHOR");
        if (author == null || author.isEmpty()) author = "Unknown";
        String version = extractSyxField(raw, "VERSION");
        if (version == null || version.isEmpty()) version = "1.0";
        String desc = extractSyxField(raw, "DESC");
        if (desc == null) desc = "";
        String vFolder = findBestVersionFolder(dir);
        if (vFolder == null) vFolder = "No V*";
        boolean hasScripts = checkHasJarScripts(dir);
        return new InstalledMod(dir.getName(), name, author, version, desc, vFolder, hasScripts, enabled);
    }

    private static boolean checkHasJarScripts(File dir) {
        File[] children = dir.listFiles();
        if (children == null) return false;
        for (File c : children) {
            if (c.isDirectory() && c.getName().startsWith("V")) {
                File scriptDir = new File(c, "script");
                if (scriptDir.isDirectory()) {
                    File[] jars = scriptDir.listFiles();
                    if (jars != null) {
                        for (File j : jars) {
                            if (j.isFile() && j.getName().toLowerCase(Locale.ROOT).endsWith(".jar")) return true;
                        }
                    }
                }
            }
        }
        return false;
    }

    private static String findBestVersionFolder(File dir) {
        File[] children = dir.listFiles();
        if (children == null) return null;
        String best = null;
        int bestNum = -1;
        for (File c : children) {
            if (c.isDirectory() && c.getName().length() >= 2 && c.getName().charAt(0) == 'V') {
                try {
                    int n = Integer.parseInt(c.getName().substring(1));
                    if (n > bestNum) {
                        bestNum = n;
                        best = c.getName();
                    }
                } catch (Exception ignored) {}
            }
        }
        return best;
    }

    private static String extractSyxField(String text, String key) {
        if (text == null || text.isEmpty()) return null;
        Pattern p = Pattern.compile("(?i)(?:^|\\n)\\s*\"?" + Pattern.quote(key) + "\"?\\s*:\\s*\"([^\"]*)\"");
        Matcher m = p.matcher(text);
        if (m.find()) return m.group(1).trim();
        return null;
    }

    private static String readText(File f) {
        try (FileInputStream fis = new FileInputStream(f);
             ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = fis.read(buf)) > 0 && bos.size() < 65536) bos.write(buf, 0, n);
            return new String(bos.toByteArray(), StandardCharsets.UTF_8);
        } catch (Exception e) {
            return "";
        }
    }

    private static String normalizePath(String raw) {
        String s = raw.replace('\\', '/');
        while (s.startsWith("/")) s = s.substring(1);
        return s;
    }

    private static String stripZipExtension(String s) {
        if (s == null) return "mod";
        if (s.toLowerCase(Locale.ROOT).endsWith(".zip")) return s.substring(0, s.length() - 4);
        return s;
    }

    public static String sanitizeFolderName(String raw) {
        if (raw == null) return "mod";
        String clean = raw.replaceAll("[^a-zA-Z0-9._\\- ]+", "").trim().replaceAll("\\s+", "_");
        if (clean.length() > 48) clean = clean.substring(0, 48);
        return clean.isEmpty() ? "mod" : clean;
    }

    public static String formatSize(long bytes) {
        if (bytes < 1024) return bytes + " B";
        double kb = bytes / 1024.0;
        if (kb < 1024) return String.format(Locale.US, "%.1f KB", kb);
        return String.format(Locale.US, "%.2f MB", kb / 1024.0);
    }

    private static boolean deleteRecursive(File f) {
        if (f == null || !f.exists()) return false;
        if (f.isDirectory()) {
            File[] children = f.listFiles();
            if (children != null) {
                for (File c : children) deleteRecursive(c);
            }
        }
        return f.delete();
    }
}
EOF
echo "3. Created ModManager.java!"

# 4. Create WorkshopDownloader.java (Strict Songs of Syx AppID 1162750 verifier + anonymous downloader -> Download/SyxDroid/*.zip)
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

        public WorkshopItemInfo(String id, int appId, String title, long fileSize, String fileUrl) {
            this.id = id;
            this.appId = appId;
            this.title = title;
            this.fileSize = fileSize;
            this.fileUrl = fileUrl;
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

        // Require Steam Workshop URL if it's a URL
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
        return new WorkshopItemInfo(workshopId, appId, title, fileSize, fileUrl);
    }

    public static DownloadResult downloadAnonymously(Context ctx, String rawInput, ProgressCallback cb) throws Exception {
        String id = extractWorkshopId(rawInput);
        if (id == null) {
            throw new Exception("Please paste a valid Songs of Syx Steam Workshop URL (steamcommunity.com/sharedfiles/filedetails/?id=...) or Mod ID.");
        }

        emit(cb, "Verifying Songs of Syx Workshop item #" + id + "...");
        WorkshopItemInfo info = fetchAndVerifySongsOfSyxItem(id);
        emit(cb, "Verified: " + info.title + (info.fileSize > 0 ? " (" + ModManager.formatSize(info.fileSize) + ")" : ""));

        String downloadUrl = info.fileUrl;
        if (downloadUrl == null || downloadUrl.isEmpty()) {
            emit(cb, "Requesting anonymous Steam Workshop ZIP package...");
            downloadUrl = resolveAnonymousWorkshopUrl(id, cb);
        }

        if (downloadUrl == null || downloadUrl.isEmpty()) {
            throw new Exception("Anonymous Workshop relay is currently busy for '" + info.title + "'. Please retry in a moment or import a mod .ZIP manually.");
        }

        String safeFileName = ModManager.sanitizeFolderName(info.title) + "_" + id + ".zip";
        File tmpFile = new File(ctx.getCacheDir(), "ws_dl_" + id + ".zip");
        if (tmpFile.exists()) tmpFile.delete();

        emit(cb, "Downloading " + safeFileName + "...");
        long bytes = downloadUrlToFile(downloadUrl, tmpFile, info.fileSize, cb);

        // Verify downloaded payload is a valid ZIP archive (starts with 'P''K')
        if (!isZipArchive(tmpFile)) {
            tmpFile.delete();
            throw new Exception("Server did not return a valid ZIP archive for '" + info.title + "'. Please try again later or import the mod .ZIP manually.");
        }

        emit(cb, "Saving to Download/SyxDroid/" + safeFileName + "...");
        File mirrorFile = new File(ModManager.getInternalDownloadMirrorDir(ctx), safeFileName);
        copyFile(tmpFile, mirrorFile);

        String savedLoc = saveToPublicDownloadSyxDroid(ctx, tmpFile, safeFileName);
        tmpFile.delete();

        emit(cb, "Downloaded to " + savedLoc);
        return new DownloadResult(info.title, safeFileName, savedLoc, mirrorFile, bytes);
    }

    private static String resolveAnonymousWorkshopUrl(String workshopId, ProgressCallback cb) {
        String workshopUrl = "https://steamcommunity.com/sharedfiles/filedetails/?id=" + workshopId;

        // Provider 1: ggntw anonymous SteamCMD workshop relay
        try {
            HttpURLConnection conn = openConnection("https://api.ggntw.com/steam.request", "POST");
            conn.setRequestProperty("Content-Type", "application/json");
            conn.setRequestProperty("Origin", "https://ggntw.com");
            conn.setRequestProperty("Referer", "https://ggntw.com/steam");
            conn.setDoOutput(true);
            JSONObject payload = new JSONObject();
            payload.put("url", workshopUrl);
            try (OutputStream os = conn.getOutputStream()) {
                os.write(payload.toString().getBytes(StandardCharsets.UTF_8));
            }
            if (conn.getResponseCode() == 200) {
                String resp = readFully(conn.getInputStream());
                JSONObject json = new JSONObject(resp);
                String u = json.optString("url", "").trim();
                if (!u.isEmpty() && (u.startsWith("http://") || u.startsWith("https://"))) {
                    return u;
                }
            }
        } catch (Throwable ignored) {}

        // Provider 2: steamworkshopdownloader.io anonymous queue API
        try {
            emit(cb, "Trying backup anonymous Workshop mirror...");
            HttpURLConnection req = openConnection("https://backend-01-prd.steamworkshopdownloader.io/api/download/request", "POST");
            req.setRequestProperty("Content-Type", "application/json");
            req.setDoOutput(true);
            String reqBody = "{\"publishedFileId\":" + workshopId + ",\"collectionId\":null,\"hidden\":false,\"downloadFormat\":\"raw\",\"autodownload\":false}";
            try (OutputStream os = req.getOutputStream()) {
                os.write(reqBody.getBytes(StandardCharsets.UTF_8));
            }
            if (req.getResponseCode() == 200) {
                JSONObject rj = new JSONObject(readFully(req.getInputStream()));
                String uuid = rj.optString("uuid", "").trim();
                if (!uuid.isEmpty()) {
                    for (int attempt = 0; attempt < 15; attempt++) {
                        Thread.sleep(1500);
                        HttpURLConnection st = openConnection("https://backend-01-prd.steamworkshopdownloader.io/api/download/status", "POST");
                        st.setRequestProperty("Content-Type", "application/json");
                        st.setDoOutput(true);
                        try (OutputStream os = st.getOutputStream()) {
                            os.write(("{\"uuids\":[\"" + uuid + "\"]}").getBytes(StandardCharsets.UTF_8));
                        }
                        if (st.getResponseCode() == 200) {
                            JSONObject sj = new JSONObject(readFully(st.getInputStream()));
                            JSONObject entry = sj.optJSONObject(uuid);
                            if (entry != null) {
                                String status = entry.optString("status", "");
                                String prog = entry.optString("progressText", "");
                                if (!prog.isEmpty()) emit(cb, "Steam Workshop: " + prog);
                                if ("prepared".equalsIgnoreCase(status)) {
                                    String node = entry.optString("storageNode", "");
                                    String path = entry.optString("storagePath", "");
                                    if (!node.isEmpty() && !path.isEmpty()) {
                                        return "https://" + node + "/prod//storage/" + path + "?uuid=" + uuid;
                                    }
                                    return "https://backend-01-prd.steamworkshopdownloader.io/api/download/transmit?uuid=" + uuid;
                                }
                                if ("error".equalsIgnoreCase(status)) break;
                            }
                        }
                    }
                }
            }
        } catch (Throwable ignored) {}

        return null;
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
            throw new Exception("Download failed (HTTP " + (conn != null ? conn.getResponseCode() : -1) + ")");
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
echo "4. Created WorkshopDownloader.java (Songs of Syx AppID 1162750 verifier + anonymous Download/SyxDroid/*.zip saver)!"

# 5. Create ModsScreenHelper.java (Complete RimDroid-inspired Mods & Steam Workshop UI page)
cat << 'EOF' > app/src/main/java/com/syx/android/ModsScreenHelper.java
package com.syx.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.Editable;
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

    public static void openModsPage(final Activity act, final Host host, final String initialInstId, final int initialTab, int topSafeInset, int bottomSafeInset) {
        final List<MainActivity.GameInstance> instances = host.getInstances();
        if (instances.isEmpty()) {
            Toast.makeText(act, "Create a game instance first!", Toast.LENGTH_SHORT).show();
            host.onBackHome();
            return;
        }

        MainActivity.GameInstance found = instances.get(0);
        if (initialInstId != null) {
            for (MainActivity.GameInstance gi : instances) {
                if (initialInstId.equals(gi.id)) {
                    found = gi;
                    break;
                }
            }
        }
        final MainActivity.GameInstance[] currentInst = new MainActivity.GameInstance[]{found};
        final int[] currentTab = new int[]{initialTab};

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
        titleTv.setText("Mods");
        titleTv.setTextColor(COL_TEXT);
        titleTv.setTextSize(19);
        titleTv.setTypeface(Typeface.DEFAULT_BOLD);
        titleCol.addView(titleTv);

        TextView subTv = new TextView(act);
        subTv.setText("Songs of Syx Workshop Downloader & Mod Manager");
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
            .setTitle("How Mods Work in SyxDroid")
            .setMessage("1. Steam Workshop Tab:\nPaste any Songs of Syx Workshop link (AppID 1162750 only) to download it anonymously as a .ZIP into Download/SyxDroid/.\n\n"
                + "2. Instance Mods Tab:\nPick any game instance, import the mod .ZIP (from Download/SyxDroid or device storage), toggle mods ON/OFF, and adjust load order with ▲ / ▼.\n\n"
                + "Note: Data, race, sprite, building, balance & sound mods work natively. PC-only Java script (.jar) mods are safely skipped on Android.")
            .setPositiveButton("Got it", null)
            .show());
        topBar.addView(helpBtn);
        page.addView(topBar);

        // Two-Tab Switcher
        LinearLayout tabRow = new LinearLayout(act);
        tabRow.setOrientation(LinearLayout.HORIZONTAL);
        tabRow.setPadding(dp(act, 14), 0, dp(act, 14), dp(act, 10));

        final TextView tabMods = tabPill(act, "📦 Instance Mods", currentTab[0] == 0);
        final TextView tabWs = tabPill(act, "🌐 Steam Workshop", currentTab[0] == 1);
        LinearLayout.LayoutParams t1Lp = new LinearLayout.LayoutParams(0, dp(act, 40), 1.0f);
        t1Lp.rightMargin = dp(act, 6);
        LinearLayout.LayoutParams t2Lp = new LinearLayout.LayoutParams(0, dp(act, 40), 1.0f);
        t2Lp.leftMargin = dp(act, 6);
        tabRow.addView(tabMods, t1Lp);
        tabRow.addView(tabWs, t2Lp);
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
            styleTabPill(act, tabMods, currentTab[0] == 0);
            styleTabPill(act, tabWs, currentTab[0] == 1);
            content.removeAllViews();
            if (currentTab[0] == 0) {
                buildInstanceModsTab(act, host, content, instances, currentInst, renderRef[0]);
            } else {
                buildWorkshopTab(act, host, content, instances, currentInst, () -> {
                    currentTab[0] = 0;
                    renderRef[0].run();
                }, renderRef[0]);
            }
        };

        tabMods.setOnClickListener(v -> {
            currentTab[0] = 0;
            renderRef[0].run();
        });
        tabWs.setOnClickListener(v -> {
            currentTab[0] = 1;
            renderRef[0].run();
        });

        renderRef[0].run();
        act.setContentView(page);
    }

    private static void buildInstanceModsTab(
        final Activity act,
        final Host host,
        final LinearLayout content,
        final List<MainActivity.GameInstance> instances,
        final MainActivity.GameInstance[] currentInst,
        final Runnable refreshPage
    ) {
        final MainActivity.GameInstance inst = currentInst[0];

        // Top Control Card (RimDroid-style Instance selector + Import + Enable/Disable All)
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

        // Instance Selector Row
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

        // Action Buttons Row: Import ZIP (Green), Enable All, Disable All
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

        // Search Box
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
                empty.setText("No mods installed in " + inst.name + " yet.\n\nDownload a Songs of Syx mod in the 🌐 Steam Workshop tab or tap '＋ Import Mod ZIP' above.");
                empty.setTextColor(COL_MUTED);
                empty.setTextSize(13);
                empty.setGravity(Gravity.CENTER);
                empty.setPadding(dp(act, 16), dp(act, 28), dp(act, 16), dp(act, 28));
                listContainer.addView(empty);
                return;
            }

            // Active Section
            addSectionLabel(act, listContainer, "Active (" + activeList.size() + ") — in load order", COL_ACCENT);
            if (activeList.isEmpty()) {
                addSubNote(act, listContainer, "No active mods enabled.");
            } else {
                for (int i = 0; i < activeList.size(); i++) {
                    listContainer.addView(buildModRow(act, inst, activeList.get(i), true, i > 0, i < activeList.size() - 1, refreshPage));
                }
            }

            // Inactive Section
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

        TextView metaTv = new TextView(act);
        metaTv.setText(mod.versionFolder + " • v" + mod.version + " • " + mod.author + (mod.hasScripts ? " • [Has PC Script]" : ""));
        metaTv.setTextColor(isActive ? COL_ACCENT : COL_MUTED);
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

    // ===================== STEAM WORKSHOP ANONYMOUS DOWNLOADER TAB =====================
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

        // Downloaded ZIPs in Download/SyxDroid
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
        tv.setTextSize(13);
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
echo "5. Created ModsScreenHelper.java!"

# 6. Patch MainActivity.java: Slide-Out Navigation Drawer (tap + edge swipe), Mods tab, Mod ZIP import & launch hook
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(path, "r", encoding="utf-8") as f:
    src = f.read()

def replace_method(code, signature, new_body):
    start = code.find(signature)
    assert start != -1, f"Method signature not found: {signature}"
    brace_start = code.find("{", start)
    assert brace_start != -1, f"Opening brace not found for: {signature}"
    depth = 0
    in_str = False
    in_char = False
    escaped = False
    i = brace_start
    n = len(code)
    while i < n:
        ch = code[i]
        if in_str:
            if escaped: escaped = False
            elif ch == "\\": escaped = True
            elif ch == '"': in_str = False
        elif in_char:
            if escaped: escaped = False
            elif ch == "\\": escaped = True
            elif ch == "'": in_char = False
        else:
            if ch == '"': in_str = True
            elif ch == "'": in_char = True
            elif ch == '/' and i + 1 < n and code[i + 1] == '/':
                nl = code.find('\n', i)
                i = n if nl == -1 else nl
            elif ch == '/' and i + 1 < n and code[i + 1] == '*':
                ec = code.find('*/', i + 2)
                i = n if ec == -1 else ec + 1
            elif ch == '{': depth += 1
            elif ch == '}':
                depth -= 1
                if depth == 0:
                    return code[:start] + new_body + code[i + 1:]
        i += 1
    raise RuntimeError(f"Unclosed brace for: {signature}")

# A. Add imports for FrameLayout & MotionEvent if not present
if "import android.widget.FrameLayout;" not in src:
    src = src.replace("import android.widget.EditText;", "import android.widget.EditText;\nimport android.widget.FrameLayout;\nimport android.view.MotionEvent;", 1)

# B. Add REQ_IMPORT_MOD_ZIP + drawer & subpage fields
if "REQ_IMPORT_MOD_ZIP" not in src:
    src = src.replace(
        "private GameInstance pendingInstanceForDriver;",
        "private static final int REQ_IMPORT_MOD_ZIP = 4107;\n"
        "    private GameInstance pendingInstanceForDriver;\n"
        "    private GameInstance pendingInstanceForMod;\n"
        "    private Runnable pendingModRefresh;\n"
        "    private View drawerScrim;\n"
        "    private View drawerPanel;\n"
        "    private int drawerWidthPx;\n"
        "    private boolean drawerOpen = false;\n"
        "    private boolean onLauncherSubPage = false;",
        1
    )

# C. Upgrade buildLauncherHomeUi() with Slide-Out Navigation Drawer (opens via ☰ OR left-to-right swipe)
new_home_ui = '''    private void buildLauncherHomeUi() {
        inGameOrEditor = false;
        onLauncherSubPage = false;
        drawerOpen = false;
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_VISIBLE);
        getWindow().getDecorView().setBackgroundColor(COL_BG);

        int topSafeInset = getSystemBarHeight("status_bar_height", 32) + dp(8);
        int bottomSafeInset = getSystemBarHeight("navigation_bar_height", 48) + dp(10);
        drawerWidthPx = Math.min(dp(292), Math.round(getResources().getDisplayMetrics().widthPixels * 0.80f));

        // Swipe-aware root container supporting left-to-right slide drawer gesture
        FrameLayout rootHost = new FrameLayout(this) {
            private float downX, downY;
            private boolean trackingOpen = false;
            private boolean trackingClose = false;
            private boolean dragging = false;

            @Override
            public boolean onInterceptTouchEvent(MotionEvent ev) {
                int act = ev.getActionMasked();
                if (act == MotionEvent.ACTION_DOWN) {
                    downX = ev.getRawX();
                    downY = ev.getRawY();
                    dragging = false;
                    trackingOpen = !drawerOpen && downX < dp(36);
                    trackingClose = drawerOpen;
                } else if (act == MotionEvent.ACTION_MOVE) {
                    float dx = ev.getRawX() - downX;
                    float dy = Math.abs(ev.getRawY() - downY);
                    if (trackingOpen && dx > dp(16) && dx > dy * 1.4f) {
                        dragging = true;
                        if (drawerScrim != null) drawerScrim.setVisibility(View.VISIBLE);
                        return true;
                    }
                    if (trackingClose && dx < -dp(16) && Math.abs(dx) > dy * 1.4f) {
                        dragging = true;
                        return true;
                    }
                }
                return super.onInterceptTouchEvent(ev);
            }

            @Override
            public boolean onTouchEvent(MotionEvent ev) {
                if (!dragging) return super.onTouchEvent(ev);
                int act = ev.getActionMasked();
                float dx = ev.getRawX() - downX;
                if (act == MotionEvent.ACTION_MOVE) {
                    float tx = trackingOpen
                        ? Math.max(-drawerWidthPx, Math.min(0f, -drawerWidthPx + dx))
                        : Math.max(-drawerWidthPx, Math.min(0f, dx));
                    float progress = 1f + (tx / Math.max(1f, drawerWidthPx));
                    if (drawerPanel != null) drawerPanel.setTranslationX(tx);
                    if (drawerScrim != null) drawerScrim.setAlpha(Math.max(0f, Math.min(1f, progress)));
                } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                    dragging = false;
                    float curTx = drawerPanel != null ? drawerPanel.getTranslationX() : -drawerWidthPx;
                    if (curTx > -drawerWidthPx * 0.55f) openNavigationDrawer();
                    else closeNavigationDrawer();
                }
                return true;
            }
        };
        rootHost.setBackgroundColor(COL_BG);

        LinearLayout master = new LinearLayout(this);
        master.setOrientation(LinearLayout.VERTICAL);
        master.setBackgroundColor(COL_BG);
        master.setPadding(0, topSafeInset, 0, bottomSafeInset);

        // Top App Bar
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(16), dp(10), dp(16), dp(12));

        TextView menuBtn = iconButton("☰", 20);
        menuBtn.setOnClickListener(v -> openNavigationDrawer());
        topBar.addView(menuBtn);

        LinearLayout titleCol = new LinearLayout(this);
        titleCol.setOrientation(LinearLayout.VERTICAL);
        titleCol.setPadding(dp(14), 0, 0, 0);

        TextView appTitle = new TextView(this);
        appTitle.setText("SyxDroid");
        appTitle.setTextColor(COL_TEXT);
        appTitle.setTextSize(21);
        appTitle.setTypeface(Typeface.DEFAULT_BOLD);
        titleCol.addView(appTitle);

        TextView verSub = new TextView(this);
        verSub.setText("v1.0.3 • Created by SHAGAABI");
        verSub.setTextColor(COL_ACCENT);
        verSub.setTextSize(11);
        titleCol.addView(verSub);

        topBar.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1.0f));

        topBar.addView(buildRedditLogoButton());
        TextView helpBtn = iconButton("?", 16);
        helpBtn.setOnClickListener(v -> showCreditsAndAboutDialog());
        topBar.addView(helpBtn);

        TextView addBtn = iconButton("＋", 22);
        LinearLayout.LayoutParams addLp = new LinearLayout.LayoutParams(dp(40), dp(40));
        addLp.leftMargin = dp(8);
        addBtn.setLayoutParams(addLp);
        addBtn.setOnClickListener(v -> showAddInstanceDialog());
        topBar.addView(addBtn);

        master.addView(topBar);

        // Main Scroll Content
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(COL_BG);

        LinearLayout body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setPadding(dp(16), dp(8), dp(16), dp(24));

        statusBanner = new TextView(this);
        statusBanner.setText("Ready • Swipe right from left edge for menu & Mods");
        statusBanner.setTextColor(COL_MUTED);
        statusBanner.setTextSize(12);
        statusBanner.setPadding(dp(4), 0, dp(4), dp(12));
        body.addView(statusBanner);

        instancesContainer = new LinearLayout(this);
        instancesContainer.setOrientation(LinearLayout.VERTICAL);
        body.addView(instancesContainer, new LinearLayout.LayoutParams(-1, -2));

        // Quick Tools Card
        LinearLayout quickCard = new LinearLayout(this);
        quickCard.setOrientation(LinearLayout.VERTICAL);
        quickCard.setPadding(dp(16), dp(16), dp(16), dp(16));
        quickCard.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(14)));
        LinearLayout.LayoutParams qcLp = new LinearLayout.LayoutParams(-1, -2);
        qcLp.topMargin = dp(12);
        quickCard.setLayoutParams(qcLp);

        TextView qcTitle = new TextView(this);
        qcTitle.setText("Quick Tools & Mods");
        qcTitle.setTextColor(COL_TEXT);
        qcTitle.setTextSize(15);
        qcTitle.setTypeface(Typeface.DEFAULT_BOLD);
        quickCard.addView(qcTitle);

        TextView qcSub = new TextView(this);
        qcSub.setText("Download Songs of Syx Workshop mods, customize on-screen controls, or back up your saves.");
        qcSub.setTextColor(COL_MUTED);
        qcSub.setTextSize(12);
        qcSub.setPadding(0, dp(4), 0, dp(12));
        quickCard.addView(qcSub);

        LinearLayout row1 = new LinearLayout(this);
        row1.setOrientation(LinearLayout.HORIZONTAL);

        Button modsBtn = actionButton("🧩 Mods & Workshop", 0xFF213329);
        modsBtn.setOnClickListener(v -> openModsScreen(null, 0));
        row1.addView(modsBtn, new LinearLayout.LayoutParams(0, dp(42), 1.0f));

        Button editCtrlBtn = actionButton("🎛 Edit Controls", 0xFF213329);
        LinearLayout.LayoutParams ecLp = new LinearLayout.LayoutParams(0, dp(42), 1.0f);
        ecLp.leftMargin = dp(8);
        editCtrlBtn.setLayoutParams(ecLp);
        editCtrlBtn.setOnClickListener(v -> openControlsEditor());
        row1.addView(editCtrlBtn);

        quickCard.addView(row1);
        body.addView(quickCard);

        scroll.addView(body, new ScrollView.LayoutParams(-1, -1));
        master.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1.0f));

        // Bottom Navigation Bar
        master.addView(buildBottomNavBar(), new LinearLayout.LayoutParams(-1, -2));

        rootHost.addView(master, new FrameLayout.LayoutParams(-1, -1));

        // Scrim overlay behind slide-out drawer
        drawerScrim = new View(this);
        drawerScrim.setBackgroundColor(0xB3000000);
        drawerScrim.setAlpha(0f);
        drawerScrim.setVisibility(View.GONE);
        drawerScrim.setOnClickListener(v -> closeNavigationDrawer());
        rootHost.addView(drawerScrim, new FrameLayout.LayoutParams(-1, -1));

        // Slide-out Navigation Drawer Panel
        drawerPanel = buildSlideDrawerPanel(topSafeInset, bottomSafeInset);
        drawerPanel.setTranslationX(-drawerWidthPx);
        rootHost.addView(drawerPanel, new FrameLayout.LayoutParams(drawerWidthPx, -1));

        setContentView(rootHost);
        refreshInstancesList();
    }

    private View buildSlideDrawerPanel(int topSafeInset, int bottomSafeInset) {
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setBackgroundColor(0xFF0C120E);
        panel.setPadding(0, topSafeInset, 0, bottomSafeInset);
        panel.setClickable(true);

        // Drawer Header
        LinearLayout hdr = new LinearLayout(this);
        hdr.setOrientation(LinearLayout.VERTICAL);
        hdr.setPadding(dp(20), dp(14), dp(16), dp(14));

        TextView hTitle = new TextView(this);
        hTitle.setText("SyxDroid");
        hTitle.setTextColor(COL_TEXT);
        hTitle.setTextSize(22);
        hTitle.setTypeface(Typeface.DEFAULT_BOLD);
        hdr.addView(hTitle);

        TextView hSub = new TextView(this);
        hSub.setText("v1.0.3 • Songs of Syx Android Port");
        hSub.setTextColor(COL_ACCENT);
        hSub.setTextSize(11);
        hdr.addView(hSub);
        panel.addView(hdr);

        addDrawerDivider(panel);

        ScrollView drawerScroll = new ScrollView(this);
        LinearLayout items = new LinearLayout(this);
        items.setOrientation(LinearLayout.VERTICAL);
        items.setPadding(dp(8), dp(6), dp(8), dp(16));

        items.addView(drawerRow("＋", "Add game instance", () -> {
            closeNavigationDrawer();
            showAddInstanceDialog();
        }));
        items.addView(drawerRow("📦", "Import PC game (.ZIP)", () -> {
            closeNavigationDrawer();
            targetInstanceDirForZip = new File(getFilesDir(), "syx-import");
            openZipPicker(REQ_IMPORT_GAME_ZIP);
        }));
        items.addView(drawerRow("🧩", "Mods", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 0);
        }));
        items.addView(drawerRow("🌐", "Steam Workshop (Anonymous)", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 1);
        }));
        items.addView(drawerRow("⬇", "Install mod (.ZIP)", () -> {
            closeNavigationDrawer();
            promptInstanceForModZipImport();
        }));

        addDrawerDivider(items);

        items.addView(drawerRow("🎛", "Edit on-screen controls", () -> {
            closeNavigationDrawer();
            openControlsEditor();
        }));
        items.addView(drawerRow("⇅", "Import / export saves", () -> {
            closeNavigationDrawer();
            promptInstanceForSaveManage();
        }));

        addDrawerDivider(items);

        items.addView(drawerRow("📜", "Engine console logs", () -> {
            closeNavigationDrawer();
            SyxEngineView.showLogsDialog(this, "Engine Console Logs", SyxEngineView.getLogs());
        }));
        items.addView(drawerRow("🩹", "Last crash report", () -> {
            closeNavigationDrawer();
            SyxEngineView.showLogsDialog(this, "Last Crash Report", CrashDetective.getLastSavedReport(this));
        }));
        items.addView(drawerRow("🟠", "Official Reddit (r/SyxDroid)", () -> {
            closeNavigationDrawer();
            openOfficialReddit();
        }));
        items.addView(drawerRow("👑", "Credits & About", () -> {
            closeNavigationDrawer();
            showCreditsAndAboutDialog();
        }));

        drawerScroll.addView(items, new ScrollView.LayoutParams(-1, -2));
        panel.addView(drawerScroll, new LinearLayout.LayoutParams(-1, 0, 1.0f));
        return panel;
    }

    private View drawerRow(String icon, String label, Runnable action) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(14), dp(13), dp(14), dp(13));
        row.setBackground(cardDrawable(0x00000000, 0, dp(10)));

        TextView ic = new TextView(this);
        ic.setText(icon);
        ic.setTextColor(COL_ACCENT);
        ic.setTextSize(17);
        ic.setGravity(Gravity.CENTER);
        ic.setLayoutParams(new LinearLayout.LayoutParams(dp(30), -2));
        row.addView(ic);

        TextView tv = new TextView(this);
        tv.setText(label);
        tv.setTextColor(COL_TEXT);
        tv.setTextSize(14);
        tv.setPadding(dp(12), 0, 0, 0);
        row.addView(tv, new LinearLayout.LayoutParams(0, -2, 1.0f));

        row.setOnClickListener(v -> action.run());
        return row;
    }

    private void addDrawerDivider(LinearLayout parent) {
        View div = new View(this);
        div.setBackgroundColor(0xFF284834);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, dp(1));
        lp.leftMargin = dp(14);
        lp.rightMargin = dp(14);
        lp.topMargin = dp(6);
        lp.bottomMargin = dp(6);
        div.setLayoutParams(lp);
        parent.addView(div);
    }

    private void openNavigationDrawer() {
        if (drawerPanel == null || drawerScrim == null) return;
        drawerOpen = true;
        drawerScrim.setVisibility(View.VISIBLE);
        drawerScrim.animate().alpha(1f).setDuration(200).start();
        drawerPanel.animate().translationX(0f).setDuration(220).start();
    }

    private void closeNavigationDrawer() {
        if (drawerPanel == null || drawerScrim == null) return;
        drawerOpen = false;
        drawerScrim.animate().alpha(0f).setDuration(180).withEndAction(() -> {
            if (!drawerOpen && drawerScrim != null) drawerScrim.setVisibility(View.GONE);
        }).start();
        drawerPanel.animate().translationX(-drawerWidthPx).setDuration(200).start();
    }

    private void openModsScreen(String instanceId, int initialTab) {
        onLauncherSubPage = true;
        int topSafeInset = getSystemBarHeight("status_bar_height", 32) + dp(8);
        int bottomSafeInset = getSystemBarHeight("navigation_bar_height", 48) + dp(10);
        ModsScreenHelper.openModsPage(this, new ModsScreenHelper.Host() {
            @Override public List<GameInstance> getInstances() { return getAllInstances(); }
            @Override public ExecutorService getIoExecutor() { return io; }
            @Override public void onBackHome() { buildLauncherHomeUi(); }
            @Override public void requestPickModZip(GameInstance targetInst, Runnable onImported) {
                pendingInstanceForMod = targetInst;
                pendingModRefresh = onImported;
                openZipPicker(REQ_IMPORT_MOD_ZIP);
            }
        }, instanceId, initialTab, topSafeInset, bottomSafeInset);
    }

    private void promptInstanceForModZipImport() {
        final List<GameInstance> list = getAllInstances();
        if (list.size() == 1) {
            pendingInstanceForMod = list.get(0);
            pendingModRefresh = () -> openModsScreen(list.get(0).id, 0);
            openZipPicker(REQ_IMPORT_MOD_ZIP);
            return;
        }
        String[] names = new String[list.size()];
        for (int i = 0; i < list.size(); i++) names[i] = list.get(i).name;
        new AlertDialog.Builder(this)
            .setTitle("Install Mod (.ZIP) into:")
            .setItems(names, (d, w) -> {
                pendingInstanceForMod = list.get(w);
                pendingModRefresh = () -> openModsScreen(list.get(w).id, 0);
                openZipPicker(REQ_IMPORT_MOD_ZIP);
            })
            .show();
    }'''

src = replace_method(src, "    private void buildLauncherHomeUi()", new_home_ui)

# D. Update buildBottomNavBar() to include Mods tab cleanly
new_bottom_nav = '''    private View buildBottomNavBar() {
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL);
        nav.setGravity(Gravity.CENTER_VERTICAL);
        nav.setBackground(cardDrawable(0xFF151E19, COL_CARD_STROKE, dp(18)));
        nav.setPadding(dp(8), dp(10), dp(8), dp(10));
        LinearLayout.LayoutParams navLp = new LinearLayout.LayoutParams(-1, -2);
        navLp.leftMargin = dp(12);
        navLp.rightMargin = dp(12);
        navLp.bottomMargin = dp(6);
        nav.setLayoutParams(navLp);

        nav.addView(navItem("🏠 Home", true, this::refreshInstancesList), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("🧩 Mods", false, () -> openModsScreen(null, 0)), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("🎛 Controls", false, this::openControlsEditor), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("⇅ Saves", false, this::promptInstanceForSaveManage), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("🟠 Reddit", false, this::openOfficialReddit), new LinearLayout.LayoutParams(0, -2, 1.0f));
        return nav;
    }'''
src = replace_method(src, "    private View buildBottomNavBar()", new_bottom_nav)

# E. Show active mod count on instance cards
old_meta = '''+ " • Saves: " + inst.saveCount)'''
new_meta = '''+ (ModManager.countActiveMods(this, inst.id, inst.dir) > 0 ? (" • Mods: " + ModManager.countActiveMods(this, inst.id, inst.dir)) : "") + " • Saves: " + inst.saveCount)'''
if old_meta in src:
    src = src.replace(old_meta, new_meta, 1)

# F. Mark onLauncherSubPage = true when opening Instance Settings
src = src.replace(
    "private void openInstanceSettingsPage(final GameInstance inst, final int activeTab) {",
    "private void openInstanceSettingsPage(final GameInstance inst, final int activeTab) {\n        onLauncherSubPage = true;",
    1
)

# G. Pass active mods into Songs of Syx engine in launchInstance()
old_launch_anchor = 'System.setProperty("syx.root", inst.dir.getAbsolutePath());'
new_launch_anchor = old_launch_anchor + '\n        System.setProperty("syx.mods", ModManager.getActiveModsProperty(this, inst.id, inst.dir));'
assert old_launch_anchor in src, "syx.root anchor not found in launchInstance()"
src = src.replace(old_launch_anchor, new_launch_anchor, 1)

# H. Handle REQ_IMPORT_MOD_ZIP in onActivityResult()
old_res_anchor = "if (requestCode == REQ_IMPORT_TURNIP_DRIVER) {"
mod_res_handler = """if (requestCode == REQ_IMPORT_MOD_ZIP) {
            final GameInstance targetInst = pendingInstanceForMod != null ? pendingInstanceForMod : getAllInstances().get(0);
            final Runnable doneCb = pendingModRefresh;
            Toast.makeText(this, "Importing mod " + fileName + "...", Toast.LENGTH_SHORT).show();
            io.execute(() -> {
                try {
                    final List<String> names = ModManager.importModZipFromUri(this, targetInst.id, targetInst.dir, uri, fileName);
                    runOnUiThread(() -> {
                        Toast.makeText(this, "Imported & enabled in " + targetInst.name + ": " + String.join(", ", names), Toast.LENGTH_LONG).show();
                        if (doneCb != null) doneCb.run();
                        else refreshInstancesList();
                    });
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "Mod import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
            return;
        }
        """ + old_res_anchor
assert old_res_anchor in src, "REQ_IMPORT_TURNIP_DRIVER not found in onActivityResult()"
src = src.replace(old_res_anchor, mod_res_handler, 1)

# I. Update onBackPressed() to close drawer or return from sub-pages cleanly
new_back = '''    @Override
    public void onBackPressed() {
        if (inGameOrEditor) return;
        if (drawerOpen) {
            closeNavigationDrawer();
            return;
        }
        if (onLauncherSubPage) {
            buildLauncherHomeUi();
            return;
        }
        super.onBackPressed();
    }'''
src = replace_method(src, "    @Override\n    public void onBackPressed()", new_back)

with open(path, "w", encoding="utf-8") as f:
    f.write(src)
print("6. Patched MainActivity.java with Slide Drawer, Mods tab, Workshop integration & active mod launch hook!")
PYEOF

# 7. Recompile patched engine classes (PATHS.java + ScriptLoad.java) and repack SongsOfSyx-android.jar
rm -rf android-path-patch/classes android-path-patch/jar-work
mkdir -p android-path-patch/classes android-path-patch/jar-work

PC_ZIP="/sdcard/Download/Songs of Syx.zip"
unzip -q "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc.jar" -d android-path-patch/jar-work
unzip -p "$PC_ZIP" "base/script/000_Tutorial.jar" > android-path-patch/t0.jar
unzip -qo android-path-patch/t0.jar -d android-path-patch/jar-work
unzip -p "$PC_ZIP" "base/script/001_Tutorial.jar" > android-path-patch/t1.jar
unzip -qo android-path-patch/t1.jar -d android-path-patch/jar-work
rm -f android-path-patch/t0.jar android-path-patch/t1.jar

rm -rf android-path-patch/jar-work/module-info.class android-path-patch/jar-work/META-INF/versions
find android-path-patch/jar-work -type f \( -name "*.dll" -o -name "*.so" -o -name "*.dylib" -o -name "module-info.class" \) -delete

echo "=== RUNNING JAVAC ON ENGINE PATCH ==="
javac --release 17 -cp android-path-patch/jar-work -d android-path-patch/classes $(find android-path-patch/src -name "*.java")
echo "=== ENGINE JAVAC SUCCEEDED WITH 0 ERRORS ==="

rm -rf android-path-patch/classes/android
cp -r android-path-patch/classes/* android-path-patch/jar-work/

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C android-path-patch/jar-work .
rm -rf android-path-patch/jar-work android-path-patch/classes

echo "=== VERIFYING MOD HOOK IN JAR ==="
javap -cp app/libs/SongsOfSyx-android.jar init.paths.PATHS | grep "init("

git config http.postBuffer 524288000
git checkout --orphan clean-build23
git add -A
git commit -m "SyxDroid v1.0.3: Slide-out Navigation Drawer, Per-Instance Mod Manager, and Anonymous Songs of Syx Steam Workshop Downloader"
git branch -M main
git push --force origin main
echo "=== MODS + SLIDE DRAWER PUSHED TO GITHUB ACTIONS ==="

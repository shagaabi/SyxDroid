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
        public final int majorVersionNum;
        public final boolean hasScripts;
        public boolean enabled;

        public InstalledMod(String folderName, String name, String author, String version, String desc, String versionFolder, int majorVersionNum, boolean hasScripts, boolean enabled) {
            this.folderName = folderName;
            this.name = name;
            this.author = author;
            this.version = version;
            this.desc = desc;
            this.versionFolder = versionFolder;
            this.majorVersionNum = majorVersionNum;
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

    public static int getGameMajorVersion() {
        try { return game.VERSION.VERSION_MAJOR; } catch (Throwable t) { return 71; }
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
        // Pass 1: locate ONLY real mod root _Info.txt files (skip nested _Info.txt inside assets/ or V*/ subfolders)
        List<String> rawPrefixes = new ArrayList<>();
        Pattern verDirPat = Pattern.compile("(^|/)v\\d+/");
        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(zipFile)))) {
            ZipEntry e;
            while ((e = zis.getNextEntry()) != null) {
                if (e.isDirectory()) continue;
                String name = normalizePath(e.getName());
                if (name.isEmpty()) continue;
                String lower = name.toLowerCase(Locale.ROOT);
                if (lower.equals("_info.txt") || lower.endsWith("/_info.txt")) {
                    if (lower.startsWith("assets/") || lower.contains("/assets/") || verDirPat.matcher(lower).find()) {
                        continue;
                    }
                    int slash = name.lastIndexOf('/');
                    String prefix = slash >= 0 ? name.substring(0, slash + 1) : "";
                    if (!rawPrefixes.contains(prefix)) {
                        rawPrefixes.add(prefix);
                    }
                }
            }
        }

        // Keep only top-most mod root prefixes so subfolders are never split into fake mods
        Collections.sort(rawPrefixes, Comparator.comparingInt(String::length));
        List<String> infoPrefixes = new ArrayList<>();
        for (String pref : rawPrefixes) {
            boolean nested = false;
            for (String parent : infoPrefixes) {
                if (parent.isEmpty() || pref.startsWith(parent)) {
                    nested = true;
                    break;
                }
            }
            if (!nested) infoPrefixes.add(pref);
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
        int vNum = -1;
        if (vFolder != null && vFolder.length() >= 2) {
            try { vNum = Integer.parseInt(vFolder.substring(1)); } catch (Exception ignored) {}
        }
        if (vFolder == null) vFolder = "No V*";
        boolean hasScripts = checkHasJarScripts(dir);
        return new InstalledMod(dir.getName(), name, author, version, desc, vFolder, vNum, hasScripts, enabled);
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

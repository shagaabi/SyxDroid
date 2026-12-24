package com.syx.android;

import android.content.Context;
import android.net.Uri;
import java.io.BufferedInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import java.util.zip.ZipOutputStream;

public final class SyxGameImporter {

    public interface ProgressListener {
        void onProgress(String message);
    }

    public static final class Report {
        public final boolean valid;
        public final int fileCount;
        public final String summary;

        public Report(boolean valid, int fileCount, String summary) {
            this.valid = valid;
            this.fileCount = fileCount;
            this.summary = summary;
        }
    }

    public static String checkV71Compatibility(File instanceDir) {
        if (instanceDir == null) return null;
        File dataDir = new File(instanceDir, "zipdata/data");
        if (!dataDir.isDirectory()) return null; // Not unpacked yet
        File generalTxt = new File(dataDir, "assets/init/world/config/General.txt");
        if (!generalTxt.isFile()) {
            return "Missing V71 world config (General.txt). Your imported archive may be incomplete or from an older game version.";
        }
        try (FileInputStream fis = new FileInputStream(generalTxt);
             java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream()) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = fis.read(buf)) > 0 && bos.size() < 131072) {
                bos.write(buf, 0, n);
            }
            String text = new String(bos.toByteArray(), "UTF-8");
            if (!text.contains("POPULATION_CAPACITY_MAX")) {
                return "Missing V71 config data (POPULATION_CAPACITY_MAX in General.txt). The imported files are from an older Songs of Syx version (such as V66-V70 or the older Steam Demo).";
            }
        } catch (Exception ignored) {}
        return null;
    }

    public static void repairLegacyImportIfNeeded(File targetDir) {
        File wrongBase = new File(targetDir, "res/base");
        File rightBase = new File(targetDir, "base");
        if (wrongBase.isDirectory() && !new File(rightBase, "data.zip").isFile()) {
            rightBase.mkdirs();
            moveContents(wrongBase, rightBase);
        }
    }

    private static void moveContents(File srcDir, File dstDir) {
        File[] files = srcDir.listFiles();
        if (files == null) return;
        for (File f : files) {
            File dest = new File(dstDir, f.getName());
            if (f.isDirectory()) {
                dest.mkdirs();
                moveContents(f, dest);
                f.delete();
            } else {
                if (dest.exists()) dest.delete();
                f.renameTo(dest);
            }
        }
    }

    public static boolean cloneSharedBaseFromPrimary(File primaryDir, File newInstanceDir) {
        try {
            if (newInstanceDir.exists()) deleteRecursive(newInstanceDir);
            newInstanceDir.mkdirs();
            new File(newInstanceDir, "local/saves/saves").mkdirs();
            new File(newInstanceDir, "local/settings").mkdirs();

            String[] sharedFolders = {"zipdata", "ziplocale", "base"};
            for (String name : sharedFolders) {
                File src = new File(primaryDir, name);
                File dst = new File(newInstanceDir, name);
                if (src.exists()) {
                    try {
                        Files.createSymbolicLink(dst.toPath(), src.toPath());
                    } catch (Exception e) {
                        copyRecursive(src, dst);
                    }
                }
            }
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private static void copyRecursive(File src, File dst) throws IOException {
        if (src.isDirectory()) {
            dst.mkdirs();
            File[] children = src.listFiles();
            if (children != null) {
                for (File c : children) copyRecursive(c, new File(dst, c.getName()));
            }
        } else {
            File parent = dst.getParentFile();
            if (parent != null) parent.mkdirs();
            try (FileInputStream in = new FileInputStream(src);
                 FileOutputStream out = new FileOutputStream(dst)) {
                byte[] buf = new byte[32768];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            }
        }
    }

    public static File getSavesDir(File instanceDir) {
        File d = new File(instanceDir, "local/saves/saves");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    public static List<File> listSaveFiles(File instanceDir) {
        List<File> result = new ArrayList<>();
        File savesDir = getSavesDir(instanceDir);
        File[] files = savesDir.listFiles();
        if (files != null) {
            for (File f : files) {
                if (f.isFile() && f.getName().endsWith(".save")) {
                    result.add(f);
                }
            }
        }
        return result;
    }

    private static boolean hasZipMagicHeader(File f) {
        if (f == null || f.length() < 4) return false;
        try (FileInputStream fis = new FileInputStream(f)) {
            int b0 = fis.read();
            int b1 = fis.read();
            int b2 = fis.read();
            int b3 = fis.read();
            return b0 == 0x50 && b1 == 0x4B && ((b2 == 0x03 && b3 == 0x04) || (b2 == 0x05 && b3 == 0x06));
        } catch (IOException e) {
            return false;
        }
    }

    public static String importSaveFromUri(Context ctx, Uri uri, String fileName, File instanceDir) throws IOException {
        File savesDir = getSavesDir(instanceDir);
        File campaignDir = new File(instanceDir, "local/saves/campaign");
        if (!campaignDir.exists()) campaignDir.mkdirs();

        String lowerName = fileName != null ? fileName.toLowerCase(Locale.ROOT).trim() : "";
        String mime = ctx.getContentResolver().getType(uri);
        String lowerMime = mime != null ? mime.toLowerCase(Locale.ROOT) : "";

        // Copy to temp file first so we can safely inspect ZIP magic bytes even if picker stripped .zip
        File tmp = new File(ctx.getCacheDir(), "syx_save_in_" + System.nanoTime() + ".tmp");
        byte[] buf = new byte[65536];
        try (InputStream in = ctx.getContentResolver().openInputStream(uri);
             FileOutputStream fos = new FileOutputStream(tmp)) {
            if (in == null) throw new IOException("Could not open selected file");
            int n;
            while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
        }

        try {
            boolean explicitSave = lowerName.endsWith(".save");
            boolean explicitZip = lowerName.endsWith(".zip") || lowerMime.contains("zip");
            boolean looksLikeZip = !explicitSave && (explicitZip || hasZipMagicHeader(tmp));

            if (looksLikeZip) {
                int count = 0;
                try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(tmp)))) {
                    ZipEntry e;
                    while ((e = zis.getNextEntry()) != null) {
                        if (e.isDirectory()) continue;
                        String rawPath = e.getName().replace('\\', '/');
                        String lowerPath = rawPath.toLowerCase(Locale.ROOT);
                        if (lowerPath.contains("__macosx/")) continue;
                        String baseName = rawPath.contains("/") ? rawPath.substring(rawPath.lastIndexOf('/') + 1) : rawPath;
                        if (baseName.isEmpty() || baseName.startsWith("._")) continue;

                        if (baseName.toLowerCase(Locale.ROOT).endsWith(".save")) {
                            boolean isCampaign = lowerPath.startsWith("campaign/") || lowerPath.contains("/campaign/");
                            File outDir = isCampaign ? campaignDir : savesDir;
                            File out = new File(outDir, baseName);
                            try (FileOutputStream fos = new FileOutputStream(out)) {
                                int n;
                                while ((n = zis.read(buf)) > 0) fos.write(buf, 0, n);
                            }
                            count++;
                        }
                    }
                } catch (Exception zipErr) {
                    if (explicitZip) throw new IOException("Invalid or corrupted ZIP archive: " + zipErr.getMessage());
                    count = -1;
                }

                if (count > 0) {
                    return "Imported " + count + " save file(s) from ZIP.";
                }
                if (explicitZip) {
                    throw new IOException("No .save files were found inside this ZIP archive.");
                }
            }

            // Single .save file fallback
            String cleanName = (fileName != null && !fileName.trim().isEmpty() && !"file".equalsIgnoreCase(fileName.trim()))
                ? fileName.trim()
                : ("Imported_" + System.currentTimeMillis() + ".save");
            if (!cleanName.toLowerCase(Locale.ROOT).endsWith(".save")) cleanName += ".save";
            File out = new File(savesDir, cleanName);
            try (FileInputStream fis = new FileInputStream(tmp);
                 FileOutputStream fos = new FileOutputStream(out)) {
                int n;
                while ((n = fis.read(buf)) > 0) fos.write(buf, 0, n);
            }
            return "Imported save: " + cleanName;
        } finally {
            tmp.delete();
        }
    }

    public static void exportSaveToUri(Context ctx, File saveFile, Uri destUri) throws IOException {
        byte[] buf = new byte[32768];
        try (FileInputStream fis = new FileInputStream(saveFile);
             OutputStream out = ctx.getContentResolver().openOutputStream(destUri)) {
            int n;
            while ((n = fis.read(buf)) > 0) out.write(buf, 0, n);
        }
    }

    public static int exportAllSavesZipToUri(Context ctx, File instanceDir, Uri destUri) throws IOException {
        List<File> saves = listSaveFiles(instanceDir);
        byte[] buf = new byte[32768];
        int count = 0;
        try (OutputStream rawOut = ctx.getContentResolver().openOutputStream(destUri);
             ZipOutputStream zos = new ZipOutputStream(rawOut)) {
            for (File f : saves) {
                zos.putNextEntry(new ZipEntry(f.getName()));
                try (FileInputStream fis = new FileInputStream(f)) {
                    int n;
                    while ((n = fis.read(buf)) > 0) zos.write(buf, 0, n);
                }
                zos.closeEntry();
                count++;
            }
        }
        return count;
    }

    public static Report importZipFileToDir(File zipFile, File targetDir, ProgressListener listener) throws IOException {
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

    private static Report importZipStreamToDir(InputStream rawIn, File targetDir, ProgressListener listener) throws IOException {
        if (targetDir.exists()) {
            deleteRecursive(targetDir);
        }
        targetDir.mkdirs();

        int files = 0;
        int skipped = 0;
        boolean unpackedDataZip = false;
        boolean unpackedLocaleZip = false;

        if (listener != null) {
            listener.onProgress("Reading Songs of Syx PC archive...");
        }

        byte[] buffer = new byte[65536];
        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(rawIn))) {

            ZipEntry entry;
            while ((entry = zis.getNextEntry()) != null) {
                String rawName = entry.getName().replace('\\', '/');
                while (rawName.startsWith("/")) rawName = rawName.substring(1);
                if (rawName.isEmpty() || rawName.contains("..") || rawName.startsWith("__MACOSX")) {
                    continue;
                }

                String relPath = normalizePcRelativePath(rawName);
                String lower = relPath.toLowerCase();

                if (lower.startsWith("jre/") || lower.startsWith("jdk/") || lower.startsWith("info/") ||
                    lower.endsWith(".exe") || lower.endsWith(".dll") || lower.endsWith(".so") ||
                    lower.endsWith(".dylib") || lower.equals("songsofsyx.jar")) {
                    skipped++;
                    continue;
                }

                if (lower.equals("base/data.zip")) {
                    if (listener != null) {
                        listener.onProgress("Unpacking base/data.zip into zipdata/ (~15s)...");
                    }
                    files += extractNestedZipStream(zis, new File(targetDir, "zipdata"), buffer, listener, "data.zip");
                    unpackedDataZip = true;
                    continue;
                }

                if (lower.equals("base/locale.zip")) {
                    if (listener != null) {
                        listener.onProgress("Unpacking base/locale.zip into ziplocale/...");
                    }
                    files += extractNestedZipStream(zis, new File(targetDir, "ziplocale"), buffer, listener, "locale.zip");
                    unpackedLocaleZip = true;
                    continue;
                }

                File outFile = new File(targetDir, relPath);
                if (entry.isDirectory()) {
                    outFile.mkdirs();
                    continue;
                }

                File parent = outFile.getParentFile();
                if (parent != null && !parent.exists()) {
                    parent.mkdirs();
                }

                try (FileOutputStream fos = new FileOutputStream(outFile)) {
                    int len;
                    while ((len = zis.read(buffer)) > 0) {
                        fos.write(buffer, 0, len);
                    }
                }
                files++;
            }
        }

        new File(targetDir, "base").mkdirs();
        new File(targetDir, "local/saves/saves").mkdirs();
        boolean valid = unpackedDataZip || new File(targetDir, "zipdata/data").isDirectory() || new File(targetDir, "base/data.zip").isFile();
        String summary = "Import Complete (" + files + " files extracted, " + skipped + " PC runtime bloat files skipped).";
        return new Report(valid, files, summary);
    }

    private static int extractNestedZipStream(InputStream parentStream, File destDir, byte[] buffer, ProgressListener listener, String label) throws IOException {
        destDir.mkdirs();
        int count = 0;
        ZipInputStream nestedZis = new ZipInputStream(parentStream);
        ZipEntry inner;
        while ((inner = nestedZis.getNextEntry()) != null) {
            String name = inner.getName().replace('\\', '/');
            while (name.startsWith("/")) name = name.substring(1);
            if (name.isEmpty() || name.contains("..")) continue;
            File out = new File(destDir, name);
            if (inner.isDirectory()) {
                out.mkdirs();
            } else {
                File parent = out.getParentFile();
                if (parent != null && !parent.exists()) parent.mkdirs();
                try (FileOutputStream fos = new FileOutputStream(out)) {
                    int n;
                    while ((n = nestedZis.read(buffer)) > 0) {
                        fos.write(buffer, 0, n);
                    }
                }
                count++;
                if (listener != null && count % 350 == 0) {
                    listener.onProgress("Unpacking " + label + ": " + count + " files...");
                }
            }
        }
        return count;
    }

    private static String normalizePcRelativePath(String path) {
        String lower = path.toLowerCase();
        String[] roots = {"base/", "info/", "jre/", "zipdata/", "res/"};
        for (String r : roots) {
            if (lower.startsWith(r)) return path;
            int idx = lower.indexOf("/" + r);
            if (idx >= 0) return path.substring(idx + 1);
        }
        return path;
    }

    public static void deleteRecursive(File f) {
        try {
            if (Files.isSymbolicLink(f.toPath())) {
                f.delete();
                return;
            }
        } catch (Exception ignored) {}
        if (f.isDirectory()) {
            File[] children = f.listFiles();
            if (children != null) {
                for (File c : children) deleteRecursive(c);
            }
        }
        f.delete();
    }
}

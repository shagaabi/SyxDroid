package com.syx.android;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.system.Os;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import org.json.JSONObject;

public final class TurnipDriverManager {
    public static final String DRIVER_NONE = "none";
    public static final String DOWNLOAD_URL = "https://github.com/StevenMXZ/Adreno-Tools-Drivers/releases";
    private static final String PREFS_DRIVERS = "syxdroid_turnip_drivers_v1";

    public static final class DriverInfo {
        public final String id;
        public final String name;
        public final String mesaVersion;
        public final File dir;
        public final File soFile;

        DriverInfo(String id, String name, String mesaVersion, File dir, File soFile) {
            this.id = id;
            this.name = name;
            this.mesaVersion = mesaVersion;
            this.dir = dir;
            this.soFile = soFile;
        }

        public String displayTitle() {
            if (mesaVersion != null && !mesaVersion.isEmpty() && !name.contains(mesaVersion)) {
                return name + " (" + mesaVersion + ")";
            }
            return name;
        }
    }

    public static File getDriversRoot(Context ctx) {
        File root = new File(ctx.getFilesDir(), "turnip-drivers");
        if (!root.exists()) root.mkdirs();
        root.setReadable(true, false);
        root.setExecutable(true, false);
        return root;
    }

    public static List<DriverInfo> listInstalledDrivers(Context ctx) {
        SharedPreferences prefs = ctx.getSharedPreferences(PREFS_DRIVERS, Context.MODE_PRIVATE);
        List<DriverInfo> out = new ArrayList<>();
        File[] dirs = getDriversRoot(ctx).listFiles();
        if (dirs == null) return out;
        for (File d : dirs) {
            if (!d.isDirectory()) continue;
            File so = new File(d, "libvulkan_freedreno.so");
            if (!so.isFile()) {
                File[] children = d.listFiles();
                if (children != null) {
                    for (File c : children) {
                        if (c.isFile() && c.getName().endsWith(".so")) {
                            so = c;
                            break;
                        }
                    }
                }
            }
            if (so.isFile()) {
                String id = d.getName();
                String name = prefs.getString("name_" + id, id);
                String mesa = prefs.getString("mesa_" + id, "");
                out.add(new DriverInfo(id, name, mesa, d, so));
            }
        }
        return out;
    }

    public static DriverInfo getDriverById(Context ctx, String id) {
        if (id == null || id.isEmpty() || DRIVER_NONE.equals(id)) return null;
        for (DriverInfo info : listInstalledDrivers(ctx)) {
            if (info.id.equals(id)) return info;
        }
        return null;
    }

    public static String getInstanceDriverLabel(Context ctx, SharedPreferences instPrefs, String instanceId) {
        String driverId = instPrefs.getString("driver_" + instanceId, DRIVER_NONE);
        DriverInfo info = getDriverById(ctx, driverId);
        return info != null ? info.displayTitle() : "None (System Default)";
    }

    public static DriverInfo importDriverFromUri(Context ctx, Uri uri, String originalFileName) throws Exception {
        String id = "turnip_" + (System.currentTimeMillis() / 1000);
        File destDir = new File(getDriversRoot(ctx), id);
        destDir.mkdirs();
        destDir.setReadable(true, false);
        destDir.setExecutable(true, false);

        String lower = originalFileName != null ? originalFileName.toLowerCase() : "";
        String metaName = null;
        String metaVersion = null;
        File primarySo = new File(destDir, "libvulkan_freedreno.so");

        boolean isZip = lower.endsWith(".zip") || lower.endsWith(".adpkg");
        if (!isZip) {
            try (InputStream probe = ctx.getContentResolver().openInputStream(uri)) {
                byte[] magic = new byte[4];
                if (probe != null && probe.read(magic) == 4) {
                    if (magic[0] == 0x50 && magic[1] == 0x4B && magic[2] == 0x03 && magic[3] == 0x04) {
                        isZip = true;
                    }
                }
            }
        }

        if (isZip) {
            File extractedSo = null;
            try (InputStream is = ctx.getContentResolver().openInputStream(uri);
                 ZipInputStream zis = new ZipInputStream(is)) {
                ZipEntry entry;
                byte[] buf = new byte[32768];
                while ((entry = zis.getNextEntry()) != null) {
                    if (entry.isDirectory()) continue;
                    String entryName = new File(entry.getName()).getName();
                    if ("meta.json".equalsIgnoreCase(entryName)) {
                        ByteArrayOutputStream baos = new ByteArrayOutputStream();
                        int r;
                        while ((r = zis.read(buf)) != -1) baos.write(buf, 0, r);
                        try {
                            JSONObject j = new JSONObject(new String(baos.toByteArray(), StandardCharsets.UTF_8));
                            metaName = j.optString("name", null);
                            metaVersion = j.optString("driverVersion", null);
                        } catch (Exception ignored) {}
                    } else if (entryName.endsWith(".so")) {
                        File outSo = new File(destDir, entryName);
                        try (FileOutputStream fos = new FileOutputStream(outSo)) {
                            int r;
                            while ((r = zis.read(buf)) != -1) fos.write(buf, 0, r);
                        }
                        outSo.setReadable(true, false);
                        outSo.setExecutable(true, false);
                        if ("libvulkan_freedreno.so".equals(entryName) || extractedSo == null) {
                            extractedSo = outSo;
                        }
                    }
                }
            }
            if (extractedSo == null) {
                SyxGameImporter.deleteRecursive(destDir);
                throw new IllegalArgumentException("No .so library found inside archive.");
            }
            if (!"libvulkan_freedreno.so".equals(extractedSo.getName())) {
                try (FileInputStream fis = new FileInputStream(extractedSo);
                     FileOutputStream fos = new FileOutputStream(primarySo)) {
                    byte[] buf = new byte[32768];
                    int r;
                    while ((r = fis.read(buf)) != -1) fos.write(buf, 0, r);
                }
                primarySo.setReadable(true, false);
                primarySo.setExecutable(true, false);
            }
        } else {
            try (InputStream is = ctx.getContentResolver().openInputStream(uri);
                 FileOutputStream fos = new FileOutputStream(primarySo)) {
                byte[] buf = new byte[32768];
                int r;
                while ((r = is.read(buf)) != -1) fos.write(buf, 0, r);
            }
            primarySo.setReadable(true, false);
            primarySo.setExecutable(true, false);
        }

        if (!isValidElf64(primarySo)) {
            SyxGameImporter.deleteRecursive(destDir);
            throw new IllegalArgumentException("Invalid binary. Please select a 64-bit libvulkan_freedreno.so or AdrenoTools .zip.");
        }

        String detectedMesa = detectMesaVersion(primarySo);
        if ((detectedMesa == null || detectedMesa.isEmpty()) && metaVersion != null) {
            detectedMesa = metaVersion;
        }

        String finalName;
        if (metaName != null && !metaName.trim().isEmpty()) {
            finalName = metaName.trim();
        } else if (originalFileName != null && !originalFileName.trim().isEmpty()) {
            finalName = originalFileName.replace(".zip", "").replace(".adpkg", "").replace(".so", "");
        } else {
            finalName = "Turnip libvulkan_freedreno";
        }

        writeIcdJson(destDir, primarySo);

        ctx.getSharedPreferences(PREFS_DRIVERS, Context.MODE_PRIVATE)
            .edit()
            .putString("name_" + id, finalName)
            .putString("mesa_" + id, detectedMesa != null ? detectedMesa : "")
            .apply();

        return new DriverInfo(id, finalName, detectedMesa != null ? detectedMesa : "", destDir, primarySo);
    }

    public static void deleteDriver(Context ctx, String driverId) {
        DriverInfo info = getDriverById(ctx, driverId);
        if (info != null) SyxGameImporter.deleteRecursive(info.dir);
        ctx.getSharedPreferences(PREFS_DRIVERS, Context.MODE_PRIVATE)
            .edit()
            .remove("name_" + driverId)
            .remove("mesa_" + driverId)
            .apply();
    }

    public static String activateDriverForInstance(Context ctx, String driverId) {
        DriverInfo info = getDriverById(ctx, driverId);
        if (info == null || !info.soFile.isFile()) {
            System.setProperty("syx.turnip.active", "None (System Default)");
            return "None (System Default)";
        }
        try {
            info.dir.setReadable(true, false);
            info.dir.setExecutable(true, false);
            info.soFile.setReadable(true, false);
            info.soFile.setExecutable(true, false);
            File icd = writeIcdJson(info.dir, info.soFile);
            try {
                Os.setenv("VK_ICD_FILENAMES", icd.getAbsolutePath(), true);
                Os.setenv("VK_DRIVER_FILES", icd.getAbsolutePath(), true);
                Os.setenv("ADRENOTOOLS_DRIVER_PATH", info.dir.getAbsolutePath() + "/", true);
                Os.setenv("ADRENOTOOLS_DRIVER_NAME", info.soFile.getName(), true);
                Os.setenv("TU_DEBUG", "noconform", true);
            } catch (Throwable ignored) {}
            String hwErrMsg = "";
            try { System.loadLibrary("hardware"); } catch (Throwable hwErr) { hwErrMsg = " [hwShim: " + hwErr.getMessage() + "]"; }
            try { System.loadLibrary("vulkan"); } catch (Throwable ignored) {}
            try { System.load(info.soFile.getAbsolutePath()); } catch (Throwable loadErr) { throw new UnsatisfiedLinkError(loadErr.getMessage() + hwErrMsg); }
            String label = info.displayTitle() + " [" + info.soFile.getName() + "]";
            System.setProperty("syx.turnip.active", label);
            return label;
        } catch (Throwable t) {
            String err = "Fallback to System (" + t.getClass().getSimpleName() + ": " + t.getMessage() + ")";
            System.setProperty("syx.turnip.active", err);
            return err;
        }
    }

    private static File writeIcdJson(File dir, File soFile) {
        File icd = new File(dir, "freedreno_icd.json");
        String json = "{\n  \"ICD\": {\n    \"api_version\": \"1.3.280\",\n    \"library_path\": \""
            + soFile.getAbsolutePath() + "\"\n  },\n  \"file_format_version\": \"1.0.0\"\n}\n";
        try (FileOutputStream fos = new FileOutputStream(icd)) {
            fos.write(json.getBytes(StandardCharsets.UTF_8));
        } catch (Exception ignored) {}
        icd.setReadable(true, false);
        return icd;
    }

    private static boolean isValidElf64(File f) {
        if (f == null || !f.isFile() || f.length() < 64) return false;
        try (FileInputStream fis = new FileInputStream(f)) {
            byte[] h = new byte[20];
            if (fis.read(h) < 20) return false;
            return h[0] == 0x7F && h[1] == 'E' && h[2] == 'L' && h[3] == 'F' && h[4] == 2;
        } catch (Exception e) {
            return false;
        }
    }

    private static String detectMesaVersion(File soFile) {
        try (FileInputStream fis = new FileInputStream(soFile)) {
            byte[] buf = new byte[(int) Math.min(soFile.length(), 12L * 1024L * 1024L)];
            int read = fis.read(buf);
            if (read <= 0) return "";
            String raw = new String(buf, 0, read, StandardCharsets.ISO_8859_1);
            Matcher m = Pattern.compile("Mesa\\s+[0-9]+\\.[0-9]+\\.[0-9]+(?:-[A-Za-z0-9._]+)?(?:\\s*\\(git-[0-9a-fA-F]+\\))?").matcher(raw);
            if (m.find()) return m.group(0);
        } catch (Throwable ignored) {}
        return "";
    }
}

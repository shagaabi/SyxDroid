package com.syx.android;

import android.app.ActivityManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Debug;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;

public final class CrashDetective {
    private static final String PREFS = "syxdroid_crash_detective_v1";
    private static volatile boolean handlerInstalled = false;

    public static void installGlobalHandler(final Context ctx) {
        if (handlerInstalled) return;
        handlerInstalled = true;
        final Context appCtx = ctx.getApplicationContext();
        final Thread.UncaughtExceptionHandler prev = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((thread, ex) -> {
            recordCrash(appCtx, "Uncaught on thread: " + thread.getName(), ex);
            if (prev != null) prev.uncaughtException(thread, ex);
        });
    }

    public static void recordCrash(Context ctx, String source, Throwable t) {
        try {
            StringWriter sw = new StringWriter();
            PrintWriter pw = new PrintWriter(sw);
            pw.println("=== SYXDROID v1.0.6 JAVA CRASH ===");
            pw.println("Source: " + source);
            pw.println("Device: " + Build.MANUFACTURER + " " + Build.MODEL + " (Android " + Build.VERSION.RELEASE + ", SDK " + Build.VERSION.SDK_INT + ")");
            pw.println("GPU: " + System.getProperty("syx.gpu.renderer", "Unknown") + " | ABIs: " + Arrays.toString(Build.SUPPORTED_ABIS));
            Runtime rt = Runtime.getRuntime();
            long usedMb = (rt.totalMemory() - rt.freeMemory()) / (1024L * 1024L);
            long maxMb = rt.maxMemory() / (1024L * 1024L);
            long nativeMb = Debug.getNativeHeapAllocatedSize() / (1024L * 1024L);
            pw.println("Java Heap: " + usedMb + "MB / " + maxMb + "MB | Native Heap: " + nativeMb + "MB");
            if (t != null) t.printStackTrace(pw);
            pw.flush();
            File f = new File(ctx.getFilesDir(), "last_crash.txt");
            try (FileOutputStream fos = new FileOutputStream(f)) {
                fos.write(sw.toString().getBytes(StandardCharsets.UTF_8));
            }
        } catch (Throwable ignored) {}
    }

    public static String consumePendingCrashReport(Context ctx) {
        StringBuilder sb = new StringBuilder();
        boolean hasNew = false;

        File crashFile = new File(ctx.getFilesDir(), "last_crash.txt");
        if (crashFile.isFile() && crashFile.length() > 0) {
            sb.append(readTextFile(crashFile, 14000)).append("\n");
            crashFile.delete();
            hasNew = true;
        }

        String osReport = queryAndroidExitReason(ctx, true);
        if (osReport != null && !osReport.isEmpty()) {
            sb.append(osReport).append("\n");
            hasNew = true;
        }

        if (!hasNew) return null;

        appendDeviceAndStepInfo(ctx, sb);
        String full = sb.toString().trim();
        saveLastViewedReport(ctx, full);
        return full;
    }

    public static String getLastSavedReport(Context ctx) {
        StringBuilder sb = new StringBuilder();
        File saved = new File(ctx.getFilesDir(), "last_crash_saved.txt");
        if (saved.isFile() && saved.length() > 0) {
            sb.append(readTextFile(saved, 16000)).append("\n\n");
        }
        String osNow = queryAndroidExitReason(ctx, false);
        if (osNow != null && !osNow.isEmpty()) {
            sb.append("--- Latest Android OS Exit Info ---\n").append(osNow).append("\n");
        }
        appendDeviceAndStepInfo(ctx, sb);
        String res = sb.toString().trim();
        return res.isEmpty() ? "No crashes recorded yet." : res;
    }

    private static void saveLastViewedReport(Context ctx, String text) {
        try (FileOutputStream fos = new FileOutputStream(new File(ctx.getFilesDir(), "last_crash_saved.txt"))) {
            fos.write(text.getBytes(StandardCharsets.UTF_8));
        } catch (Throwable ignored) {}
    }

    private static void appendDeviceAndStepInfo(Context ctx, StringBuilder sb) {
        if (sb.indexOf("Device: ") == -1) {
            sb.append("\n--- Device Info ---\n");
            sb.append("Device: ").append(Build.MANUFACTURER).append(" ").append(Build.MODEL)
              .append(" (Android ").append(Build.VERSION.RELEASE).append(", SDK ").append(Build.VERSION.SDK_INT).append(")\n");
            String gpu = System.getProperty("syx.gpu.renderer", "");
            if (!gpu.isEmpty()) sb.append("GPU: ").append(gpu).append("\n");
        }
        // Find the most recently modified syx_last_step.txt across primary & secondary instances
        File newestStep = null;
        File filesDir = ctx.getFilesDir();
        File primary = new File(new File(filesDir, "syx-import"), "syx_last_step.txt");
        if (primary.isFile()) newestStep = primary;
        File[] children = filesDir.listFiles();
        if (children != null) {
            for (File d : children) {
                if (d.isDirectory() && d.getName().startsWith("syx-")) {
                    File cand = new File(d, "syx_last_step.txt");
                    if (cand.isFile() && (newestStep == null || cand.lastModified() > newestStep.lastModified())) {
                        newestStep = cand;
                    }
                }
            }
        }
        if (newestStep != null) {
            sb.append("\n--- Last Engine Checkpoint (").append(newestStep.getParentFile().getName()).append(") ---\n")
              .append(readTextFile(newestStep, 1024));
        }
    }

    private static boolean isBenignOsExit(int reason, String desc) {
        // 1=EXIT_SELF, 8=PERMISSION_CHANGE, 10=USER_REQUESTED, 11=USER_STOPPED
        if (reason == 1 || reason == 8 || reason == 10 || reason == 11) {
            return true;
        }
        // OEM Recents cleaners (MIUI/HyperOS SwipeUpClean, ColorOS/OneUI task removals, app updates)
        if (reason == 13 || reason == 0) {
            String d = desc != null ? desc.toLowerCase(Locale.ROOT) : "";
            if (d.isEmpty() || "null".equals(d)
                || d.contains("swipeupclean")
                || d.contains("remove task")
                || d.contains("removetask")
                || d.contains("clean")
                || d.contains("stop app")
                || d.contains("force stop")
                || d.contains("install")
                || d.contains("update")
                || d.contains("recent")
                || d.contains("user")
                || d.contains("kill background")) {
                return true;
            }
        }
        return false;
    }

    private static String queryAndroidExitReason(Context ctx, boolean onlyIfNew) {
        if (Build.VERSION.SDK_INT < 30) return null;
        try {
            ActivityManager am = (ActivityManager) ctx.getSystemService(Context.ACTIVITY_SERVICE);
            if (am == null) return null;
            Method getReasons = am.getClass().getMethod("getHistoricalProcessExitReasons", String.class, int.class, int.class);
            // Inspect last 8 exits so a trailing Recents SwipeUpClean never hides an actual native crash right before it
            Object res = getReasons.invoke(am, ctx.getPackageName(), 0, 8);
            if (!(res instanceof List)) return null;
            List<?> list = (List<?>) res;
            if (list.isEmpty()) return null;

            SharedPreferences prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            long lastTs = prefs.getLong("last_exit_ts", 0L);
            long newestTs = 0L;
            Object chosen = null;

            for (int i = 0; i < list.size(); i++) {
                Object item = list.get(i);
                Class<?> c = item.getClass();
                long ts = (Long) c.getMethod("getTimestamp").invoke(item);
                if (ts > newestTs) newestTs = ts;
                if (onlyIfNew && ts <= lastTs) break;

                int reason = (Integer) c.getMethod("getReason").invoke(item);
                String desc = String.valueOf(c.getMethod("getDescription").invoke(item));
                if (!isBenignOsExit(reason, desc)) {
                    chosen = item;
                    break;
                }
            }

            if (onlyIfNew && newestTs > lastTs) {
                prefs.edit().putLong("last_exit_ts", newestTs).apply();
            }

            if (chosen == null) {
                if (onlyIfNew) return null;
                chosen = list.get(0); // Manual "View Last Crash Report" still shows most recent OS exit
            }

            Class<?> c = chosen.getClass();
            int reason = (Integer) c.getMethod("getReason").invoke(chosen);
            int status = (Integer) c.getMethod("getStatus").invoke(chosen);
            long pssKb = (Long) c.getMethod("getPss").invoke(chosen);
            long rssKb = (Long) c.getMethod("getRss").invoke(chosen);
            String desc = String.valueOf(c.getMethod("getDescription").invoke(chosen));

            StringBuilder out = new StringBuilder();
            out.append("=== ANDROID OS KILL / CRASH DIAGNOSTIC ===\n");
            out.append("Reason: ").append(reasonName(reason)).append(" (code=").append(reason).append(", status=").append(status).append(")\n");
            out.append("Memory at death: RSS=").append(rssKb / 1024L).append("MB, PSS=").append(pssKb / 1024L).append("MB\n");
            out.append("Description: ").append(desc).append("\n");

            try {
                Object streamObj = c.getMethod("getTraceInputStream").invoke(chosen);
                if (streamObj instanceof InputStream) {
                    try (InputStream is = (InputStream) streamObj) {
                        ByteArrayOutputStream baos = new ByteArrayOutputStream();
                        byte[] buf = new byte[4096];
                        int total = 0;
                        int r;
                        while ((r = is.read(buf)) != -1 && total < 16384) {
                            baos.write(buf, 0, r);
                            total += r;
                        }
                        if (baos.size() > 0) {
                            out.append("--- Native / OS Trace ---\n");
                            out.append(new String(baos.toByteArray(), StandardCharsets.UTF_8)).append("\n");
                        }
                    }
                }
            } catch (Throwable ignored) {}
            return out.toString();
        } catch (Throwable ignored) {
            return null;
        }
    }

    private static String reasonName(int r) {
        switch (r) {
            case 1: return "EXIT_SELF";
            case 2: return "SIGNALED";
            case 3: return "LOW_MEMORY (Android LMK Out-Of-Memory Kill)";
            case 4: return "CRASH (Java Uncaught Exception)";
            case 5: return "CRASH_NATIVE (Native SIGSEGV / SIGABRT)";
            case 6: return "ANR (App Not Responding)";
            case 7: return "INITIALIZATION_FAILURE";
            case 8: return "PERMISSION_CHANGE";
            case 9: return "EXCESSIVE_RESOURCE_USAGE";
            case 10: return "USER_REQUESTED";
            case 11: return "USER_STOPPED";
            default: return "OTHER (" + r + ")";
        }
    }

    private static String readTextFile(File f, int maxBytes) {
        try (FileInputStream fis = new FileInputStream(f)) {
            byte[] buf = new byte[(int) Math.min(f.length(), maxBytes)];
            int n = fis.read(buf);
            return n > 0 ? new String(buf, 0, n, StandardCharsets.UTF_8) : "";
        } catch (Throwable e) {
            return "";
        }
    }
}

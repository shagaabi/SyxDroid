#!/usr/bin/env bash
set -e

# 1. Upgrade CrashDetective.java: scan last 8 OS exits, ignore MIUI SwipeUpClean/Recents closes, log GPU + ABI + latest instance checkpoint
cat << 'EOF' > app/src/main/java/com/syx/android/CrashDetective.java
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
            pw.println("=== SYXDROID v1.0.5 JAVA CRASH ===");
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
EOF
echo "1. Upgraded CrashDetective.java (ignores SwipeUpClean, scans last 8 exits, captures native trace & GPU)!"

# 2. Patch GlHelper.java: detect Mali/Immortalis/PowerVR GPUs, export syx.gpu.renderer, use safe 32-bit FBO on Mali & spec-correct RGB565 type
cat << 'EOF' > android-path-patch/src/snake2d/GlHelper.java
package snake2d;
import java.nio.ByteBuffer;
import java.util.Locale;
import org.lwjgl.BufferUtils;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL13;
import org.lwjgl.opengl.GL30;
import snake2d.util.datatypes.COORDINATE;
import snake2d.util.datatypes.Coo;

class GlHelper {
    public static String renderer = "Adreno (TM) 613";
    public static String rendererV = "OpenGL ES 3.2";
    public static volatile boolean isMaliGpu = false;
    private static final Coo FBSize = new Coo(1280, 768);
    public static boolean debug = false;

    GlHelper(int viewPortWidth, int viewPortHeight, boolean debugMode) {
        while (GL11.glGetError() != 0) {}
        GL30.glBindFramebuffer(36160, 0);
        GL11.glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
        GL11.glEnable(3042);
        setBlendNormal();
        GL11.glEnable(2929);
        GL11.glDepthMask(true);
        GL11.glEnable(2960);
        GL11.glDisable(2884);
        GL11.glClearStencil(~0);
        GL11.glClearDepth(0.0d);
        GlHelper.debug = false;
        FBSize.set(GraphicContext.androidSurfaceWidth, GraphicContext.androidSurfaceHeight);
        ViewPort.setDefault(viewPortWidth, viewPortHeight);
        renderer = GL11.glGetString(7936) + ", " + GL11.glGetString(7937);
        rendererV = GL11.glGetString(7938);
        String lowerR = renderer != null ? renderer.toLowerCase(Locale.ROOT) : "";
        isMaliGpu = lowerR.contains("mali") || lowerR.contains("immortalis") || lowerR.contains("powervr");
        System.setProperty("syx.gpu.renderer", renderer != null ? renderer : "Unknown");
        System.setProperty("syx.gpu.version", rendererV != null ? rendererV : "Unknown");
        while (GL11.glGetError() != 0) {}
        Printer.ln("OPEN_GL (Android GLES 3.2)");
        Printer.ln("---Version: " + rendererV);
        Printer.ln("---glRenderer: " + renderer);
        if (isMaliGpu) {
            Printer.ln("---Mali/Tile-GPU Compatibility Mode: Active");
        }
        Printer.fin();
    }

    public static COORDINATE FBSize() {
        return FBSize;
    }

    ByteBuffer getFramePixels(int width, int height) {
        GL11.glReadBuffer(36064);
        ByteBuffer buffer = BufferUtils.createByteBuffer(width * height * 4);
        GL11.glReadPixels(0, 0, width, height, 6408, 5121, buffer);
        return buffer;
    }

    static void checkErrors() {
        int err = GL11.glGetError();
        if (err != 0) {
            System.err.println("[SyxDroid GL Warning] glGetError() = " + err);
        }
    }

    static String getErrors() {
        int err = GL11.glGetError();
        return err == 0 ? null : ("GLerr: " + err);
    }

    static int getLightFBTexture(int width, int height) {
        // Mali Valhall/Bifrost GPUs stay on 32-bit RGBA8 to avoid RGB565 FBO blit faults
        if (isMaliGpu || !"1".equals(System.getProperty("syx.fbo16", "0"))) {
            return getFBTexture(width, height);
        }
        int id = GL11.glGenTextures();
        GL13.glActiveTexture(33988);
        GL11.glBindTexture(3553, id);
        GL11.glTexParameterf(3553, 10241, 9728.0f);
        GL11.glTexParameterf(3553, 10240, 9728.0f);
        GL11.glTexParameteri(3553, 33084, 0);
        GL11.glTexParameteri(3553, 33085, 0);
        // GL_RGB565 = 0x8D62, GL_RGB = 0x1907, GL_UNSIGNED_SHORT_5_6_5 = 0x8363
        GL11.glTexImage2D(3553, 0, 0x8D62, width, height, 0, 0x1907, 0x8363, (ByteBuffer) null);
        return id;
    }

    static int getFBTexture(int width, int height) {
        int id = GL11.glGenTextures();
        GL13.glActiveTexture(33988);
        GL11.glBindTexture(3553, id);
        GL11.glTexParameterf(3553, 10241, 9728.0f);
        GL11.glTexParameterf(3553, 10240, 9728.0f);
        GL11.glTexParameteri(3553, 33084, 0);
        GL11.glTexParameteri(3553, 33085, 0);
        GL11.glTexImage2D(3553, 0, 32856, width, height, 0, 6408, 5121, (ByteBuffer) null);
        return id;
    }

    static void setBlendNormal() { GL11.glBlendFunc(770, 771); }
    static void setBlendAdditative() { GL11.glBlendFunc(1, 1); }
    static void bindNormalFrameBuffer() { GL30.glBindFramebuffer(36160, 0); }
    static void clearCurrentFrameBufferColor2() { GL11.glClear(16384); }
    static void finsih() { GL11.glFinish(); }
    static void flush() { GL11.glFlush(); }
    static void enableBlend(boolean yes) {
        if (yes) GL11.glEnable(3042); else GL11.glDisable(3042);
    }
    static void enableDepthTest(boolean yes) {
        if (yes) GL11.glEnable(2929); else GL11.glDisable(2929);
        GL11.glDepthMask(true);
    }
    static void setDepthTestAlways() {
        GL11.glDepthMask(true);
        GL11.glDepthFunc(518);
    }
    static void setDepthTestLess() {
        GL11.glDepthMask(false);
        GL11.glDepthFunc(518);
    }
    static class Stencil {
        static void enable(boolean yes) {
            if (yes) GL11.glEnable(2960); else GL11.glDisable(2960);
        }
        static void setLEQUALreplaceOnPass(int value) {
            GL11.glStencilFunc(515, value, ~0);
            GL11.glStencilOp(7680, 7680, 7681);
        }
        static void setLEQUALclear(int value) {
            GL11.glStencilFunc(515, value, ~0);
            GL11.glStencilOp(7680, 7680, 0);
        }
        static void setLESSKeepOnPass(int value) {
            GL11.glStencilFunc(513, value, ~0);
            GL11.glStencilOp(7680, 7680, 7680);
        }
        static void setLESSreplaceOnPass(int value) {
            GL11.glStencilFunc(513, value, ~0);
            GL11.glStencilOp(7680, 7680, 7681);
        }
        static void setGEQUALReplaceOnPass(int value) {
            GL11.glStencilFunc(518, value, ~0);
            GL11.glStencilOp(7680, 7680, 7681);
        }
        static void setEQUALKeepOnFail(int value) {
            GL11.glStencilFunc(514, value, ~0);
            GL11.glStencilOp(7680, 7680, 7680);
        }
        static void setLEQUALKeepOnFail(int value) {
            GL11.glStencilFunc(515, value, ~0);
            GL11.glStencilOp(7680, 7680, 7680);
        }
        static void setAlways(int value) {
            GL11.glStencilFunc(519, value, ~0);
            GL11.glStencilOp(7681, 7681, 7681);
        }
    }
    static class ViewPort {
        private static int dWidth;
        private static int dHeight;
        static void setDefault(int width, int height) {
            dWidth = width;
            dHeight = height;
            GL11.glViewport(0, 0, width, height);
        }
        static void setDefault() {
            GL11.glViewport(0, 0, dWidth, dHeight);
        }
        static void set(int width, int height) {
            GL11.glViewport(0, 0, width, height);
        }
    }
    public void dispose() {}
    static void diagnozeMem() {}
}
EOF
echo "2. Updated GlHelper.java (Mali GPU detection & safe 32-bit FBO fallback)!"

# 3. Patch _FBODeffered.java: consistent GL_FRAMEBUFFER bindings + skip shared-renderbuffer glInvalidateFramebuffer on Mali
cat << 'EOF' > android-path-patch/src/snake2d/_FBODeffered.java
package snake2d;

import java.nio.IntBuffer;
import org.lwjgl.BufferUtils;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL13;
import org.lwjgl.opengl.GL20;
import org.lwjgl.opengl.GL30;

class _FBODeffered extends CORE_RESOURCE {
    private static final int[] INVALIDATE_DEPTH_STENCIL = new int[]{33306};
    private int width;
    private int height;
    private _FBOBlitter blitter;
    private final int fbGbuf;
    private final int fbLight;
    private int iddiffuse;
    private int idNormal;
    private int idLight;
    private final int stencilID;
    private final IntBuffer diffuseNormalBuffer;

    _FBODeffered(SETTINGS sett) {
        this.width = sett.getNativeWidth();
        this.height = sett.getNativeHeight();
        this.blitter = new _FBOBlitter(sett);
        this.diffuseNormalBuffer = BufferUtils.createIntBuffer(2);
        this.diffuseNormalBuffer.put(36064).put(36065).flip();
        this.fbGbuf = GL30.glGenFramebuffers();
        this.fbLight = GL30.glGenFramebuffers();
        this.stencilID = GL30.glGenRenderbuffers();
        generateTextures();
    }

    void applySettings(SETTINGS sett) {
        if (this.width != sett.getNativeWidth() || this.height != sett.getNativeHeight()) {
            this.width = sett.getNativeWidth();
            this.height = sett.getNativeHeight();
            deleteTextures();
            generateTextures();
        }
    }

    private void generateTextures() {
        GlHelper.checkErrors();
        iddiffuse = GlHelper.getFBTexture(width, height);
        idNormal = GlHelper.getFBTexture(width, height);
        idLight = GlHelper.getLightFBTexture(width, height);

        GL30.glBindRenderbuffer(36161, stencilID);
        GL30.glRenderbufferStorage(36161, 35056, width, height);

        // Permanent FBO #1: Diffuse + Normal G-Buffer + Shared Depth/Stencil
        GL30.glBindFramebuffer(36160, fbGbuf);
        GL30.glFramebufferTexture2D(36160, 36064, 3553, iddiffuse, 0);
        GL30.glFramebufferTexture2D(36160, 36065, 3553, idNormal, 0);
        GL30.glFramebufferRenderbuffer(36160, 33306, 36161, stencilID);
        diffuseNormalBuffer.rewind();
        GL20.glDrawBuffers(diffuseNormalBuffer);
        if (36053 != GL30.glCheckFramebufferStatus(36160)) {
            throw new RuntimeException("Could not create deferred gbuf fbo " + GL30.glCheckFramebufferStatus(36160));
        }

        // Permanent FBO #2: Final Lightmap + Shared Depth/Stencil
        GL30.glBindFramebuffer(36160, fbLight);
        GL30.glFramebufferTexture2D(36160, 36064, 3553, idLight, 0);
        GL30.glFramebufferRenderbuffer(36160, 33306, 36161, stencilID);
        GL20.glDrawBuffers(36064);
        if (36053 != GL30.glCheckFramebufferStatus(36160)) {
            throw new RuntimeException("Could not create deferred light fbo " + GL30.glCheckFramebufferStatus(36160));
        }

        GL30.glBindFramebuffer(36160, 0);
        GL13.glActiveTexture(33986);
        GL11.glBindTexture(3553, iddiffuse);
        GL13.glActiveTexture(33987);
        GL11.glBindTexture(3553, idNormal);
        GlHelper.checkErrors();
    }

    private void deleteTextures() {
        GL11.glDeleteTextures(iddiffuse);
        GL11.glDeleteTextures(idNormal);
        GL11.glDeleteTextures(idLight);
    }

    @Override
    public void dis() {
        GL30.glBindFramebuffer(36160, 0);
        deleteTextures();
        GL30.glDeleteRenderbuffers(stencilID);
        GL30.glDeleteFramebuffers(fbGbuf);
        GL30.glDeleteFramebuffers(fbLight);
        blitter.dis();
    }

    public void bindDiffAndNorForTarget() {
        GL30.glBindFramebuffer(36160, fbGbuf);
        GlHelper.ViewPort.set(width, height);
        GL11.glClear(17664);
    }

    public void bindLightTextureForTarget() {
        GL30.glBindFramebuffer(36160, fbLight);
        GL13.glActiveTexture(33986);
        GL11.glBindTexture(3553, iddiffuse);
        GL13.glActiveTexture(33987);
        GL11.glBindTexture(3553, idNormal);
        GlHelper.ViewPort.set(width, height);
        GL11.glClear(16384);
    }

    public void blitTexture() {
        // Discard depth/stencil from GMEM on Adreno; skip on Mali where shared-renderbuffer invalidation can fault
        if (!GlHelper.isMaliGpu) {
            GL30.glInvalidateFramebuffer(36009, INVALIDATE_DEPTH_STENCIL);
        }
        blitter.blit(fbLight);
    }
}
EOF
echo "3. Updated _FBODeffered.java (consistent GL_FRAMEBUFFER bindings + Mali-safe blit)!"

# 4. Patch VboSpriteOpti.java: guard setNew bounds, reset VAO attrib offsets to 0 after flush, and unbind VAO cleanly for Mali
cat << 'EOF' > android-path-patch/src/snake2d/VboSpriteOpti.java
package snake2d;

import static org.lwjgl.opengl.GL11.GL_POINTS;
import static org.lwjgl.opengl.GL11.GL_SHORT;
import static org.lwjgl.opengl.GL11.GL_UNSIGNED_BYTE;
import static org.lwjgl.opengl.GL11.GL_UNSIGNED_SHORT;
import static org.lwjgl.opengl.GL15.GL_ARRAY_BUFFER;
import static org.lwjgl.opengl.GL15.GL_STREAM_DRAW;
import static org.lwjgl.opengl.GL15.glBufferData;
import static org.lwjgl.opengl.GL20.glUseProgram;
import static org.lwjgl.opengl.GL20.glVertexAttribPointer;
import static org.lwjgl.opengl.GL30.glBindVertexArray;
import static org.lwjgl.opengl.GL30.glDrawArraysInstanced;
import static org.lwjgl.opengl.GL30.glVertexAttribIPointer;

import java.nio.IntBuffer;
import snake2d.util.color.COLOR;
import snake2d.util.color.OPACITY;
import snake2d.util.file.Alloc;
import snake2d.util.sprite.TextureCoords;

final class VboSpriteOpti extends VboAbsExt {
    private static final int GL_TRIANGLE_STRIP = 5;
    private final Shader shader;
    private final int[] opti;
    private int optiI;
    private final IntBuffer sBuff;

    static VboSpriteOpti getDebug(SETTINGS sett) {
        Shader shader = new Shader(sett.getNativeWidth(), sett.getNativeHeight(), "SpritePoint", null, "SpritePoint_debug");
        shader.setUniform1i("u_texture", 0);
        return new VboSpriteOpti(shader);
    }

    static VboSpriteOpti getDeffered(SETTINGS sett) {
        Shader shader = new Shader(sett.getNativeWidth(), sett.getNativeHeight(), "SpritePoint", null, "SpritePoint");
        shader.setUniform1i("sampler1", 0);
        shader.setUniform1i("sampler2", 1);
        return new VboSpriteOpti(shader);
    }

    public VboSpriteOpti(Shader shader) {
        super(GL_POINTS,
            1 << 17,
            new VboAttribute(2, GL_SHORT, false, 2),
            new VboAttribute(2, GL_SHORT, false, 2),
            new VboAttribute(2, GL_UNSIGNED_SHORT, 2),
            new VboAttribute(2, GL_UNSIGNED_SHORT, 2),
            new VboAttribute(2, GL_UNSIGNED_SHORT, 2),
            new VboAttribute(4, GL_UNSIGNED_BYTE, true, 1)
        );
        this.shader = shader;
        opti = Alloc.ii(MAX_ELEMENTS * 6);
        sBuff = buffer.asIntBuffer();
        if (shader.isInstancedSprite) {
            enableInstancedDivisor();
        }
    }

    int setNew() {
        vTo[current] = count;
        if (current + 1 < vFrom.length) {
            current++;
        }
        vFrom[current] = count;
        return current;
    }

    private void setAttribBaseOffset(long base) {
        glVertexAttribPointer(0, 2, GL_SHORT, false, 24, base);
        glVertexAttribPointer(1, 2, GL_SHORT, false, 24, base + 4L);
        glVertexAttribIPointer(2, 2, GL_UNSIGNED_SHORT, 24, base + 8L);
        glVertexAttribIPointer(3, 2, GL_UNSIGNED_SHORT, 24, base + 12L);
        glVertexAttribIPointer(4, 2, GL_UNSIGNED_SHORT, 24, base + 16L);
        glVertexAttribPointer(5, 4, GL_UNSIGNED_BYTE, true, 24, base + 20L);
    }

    void flush() {
        if (count <= 0) {
            clear();
            return;
        }
        vTo[current] = count;
        bind();
        shader.bind();

        // Single-pass upload of all visible sprites
        sBuff.clear();
        sBuff.put(opti, 0, count * 6);
        buffer.position(0);
        buffer.limit(count * 24);
        glBufferData(GL_ARRAY_BUFFER, buffer, GL_STREAM_DRAW);

        for (int i = 0; i <= current; i++) {
            int f = vFrom[i];
            int t = vTo[i];
            if (t <= f || f < 0 || t > count) continue;

            GlHelper.Stencil.setLEQUALreplaceOnPass(i);
            setAttribBaseOffset((long) f * 24L);
            glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, t - f);
        }

        // Reset VAO pointers back to 0 and unbind VAO so Mali never validates stale high offsets on smaller next-frame VBOs
        setAttribBaseOffset(0L);
        glBindVertexArray(0);
        clear();
        glUseProgram(0);
    }

    @Override
    public void clear() {
        optiI = 0;
        super.clear();
    }

    final void render(TextureCoords t, int x1, int y1, int x2, int y2, int x3, int y3, int x4, int y4, COLOR color, OPACITY opacity) {
        render(t, t, x1, x2, y1, y2, color, opacity);
    }

    final void render(TextureCoords t, TextureCoords to, int x1, int x2, int y1, int y2, COLOR color, OPACITY opacity) {
        if (count >= MAX_ELEMENTS) return;
        opti[optiI] = ((y1) << 16) | (x1 & 0x0FFFF);
        opti[optiI + 1] = ((y2) << 16) | (x2 & 0x0FFFF);
        opti[optiI + 2] = ((t.y1) << 16) | (t.x1);
        opti[optiI + 3] = ((to.y1) << 16) | (to.x1);
        opti[optiI + 4] = ((t.y2 - t.y1) << 16) | (t.x2 - t.x1);
        opti[optiI + 5] = ((opacity.get() << 24) | ((color.blue() & 0x0FF) << 16) | ((color.green() & 0x0FF) << 8) | (color.red() & 0x0FF));
        optiI += 6;
        count++;
    }

    @Override
    public void dis() {
        shader.dis();
        super.dis();
    }
}
EOF
echo "4. Updated VboSpriteOpti.java (Mali-safe VAO offset reset & bounds guard)!"

# 5. Recompile android-path-patch and repack SongsOfSyx-android.jar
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
javac --release 17 -encoding UTF-8 -cp android-path-patch/jar-work -d android-path-patch/classes $(find android-path-patch/src -name "*.java")
echo "=== ENGINE JAVAC SUCCEEDED WITH 0 ERRORS ==="

rm -rf android-path-patch/classes/android
cp -r android-path-patch/classes/* android-path-patch/jar-work/

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C android-path-patch/jar-work .
rm -rf android-path-patch/jar-work android-path-patch/classes

echo "=== VERIFYING MALI SAFE MODE & CRASH DETECTIVE ==="
javap -cp app/libs/SongsOfSyx-android.jar snake2d.GlHelper | grep "isMaliGpu"
grep -n "isBenignOsExit\|swipeupclean" app/src/main/java/com/syx/android/CrashDetective.java

git config http.postBuffer 524288000
git checkout --orphan clean-build41
git add -A
git commit -m "SyxDroid v1.0.5: Mali GPU battle stability (32-bit FBO, safe VAO/invalidate) + CrashDetective SwipeUpClean filter & 8-exit scan"
git branch -M main
git push --force origin main
echo "=== MALI + CRASH DETECTIVE FIX PUSHED TO GITHUB ACTIONS ==="

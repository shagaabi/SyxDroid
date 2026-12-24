package org.lwjgl.opengl;

import android.opengl.GLES32;
import java.nio.ByteBuffer;

public class GL11 {
    public static final int GL_RGBA = 0x1908;
    public static final int GL_RGBA8 = 0x8058;
    public static final int GL_NEAREST = 0x2600;
    public static final int GL_LINEAR = 0x2601;
    public static final int GL_COLOR_BUFFER_BIT = 0x00004000;
    public static final int GL_VERSION = 7938;
    public static final int GL_VENDOR = 7936;
    public static final int GL_RENDERER = 7937;
    public static final int GL_NO_ERROR = 0;
    public static final int GL_TRUE = 1;
    public static final int GL_FALSE = 0;
    public static final int GL_POINTS = 0;
    public static final int GL_TRIANGLES = 4;
    public static final int GL_VIEWPORT = 2978;
    public static final int GL_BYTE = 5120;
    public static final int GL_UNSIGNED_BYTE = 5121;
    public static final int GL_SHORT = 5122;
    public static final int GL_UNSIGNED_SHORT = 5123;
    public static final int GL_INT = 5124;
    public static final int GL_UNSIGNED_INT = 5125;
    public static final int GL_FLOAT = 5126;

    private static int mapTarget(int target) {
        return target == 34037 ? 3553 : target;
    }

    public static void glBindTexture(int target, int texture) {
        GLES32.glBindTexture(mapTarget(target), texture);
    }

    public static void glBlendFunc(int sfactor, int dfactor) {
        GLES32.glBlendFunc(sfactor, dfactor);
    }

    public static void glClear(int mask) {
        GLES32.glClear(mask);
    }

    public static void glClearColor(float red, float green, float blue, float alpha) {
        GLES32.glClearColor(red, green, blue, alpha);
    }

    public static void glClearDepth(double depth) {
        GLES32.glClearDepthf((float) depth);
    }

    public static void glClearStencil(int s) {
        GLES32.glClearStencil(s);
    }

    public static void glColorMask(boolean red, boolean green, boolean blue, boolean alpha) {
        GLES32.glColorMask(red, green, blue, alpha);
    }

    public static void glDeleteTextures(int texture) {
        GLES32.glDeleteTextures(1, new int[]{texture}, 0);
    }

    public static void glDepthFunc(int func) {
        GLES32.glDepthFunc(func);
    }

    public static void glDepthMask(boolean flag) {
        GLES32.glDepthMask(flag);
    }

    public static void glDisable(int cap) {
        GLES32.glDisable(cap);
    }

    public static void glDrawElements(int mode, int count, int type, long indices) {
        if (GL20.shouldSkipCurrentShaderDraw()) return;
        GLES32.glDrawElements(mode, count, type, (int) indices);
    }

    public static void glEnable(int cap) {
        GLES32.glEnable(cap);
    }

    public static void glFinish() {
        GLES32.glFinish();
    }

    public static void glFlush() {
        GLES32.glFlush();
    }

    public static int glGenTextures() {
        int[] t = new int[1];
        GLES32.glGenTextures(1, t, 0);
        return t[0];
    }

    public static int glGetError() {
        return 0;
    }

    public static int glGetInteger(int pname) {
        if (pname == 32937) return 0;
        int[] p = new int[1];
        GLES32.glGetIntegerv(pname, p, 0);
        return p[0];
    }

    public static void glGetIntegerv(int pname, int[] params) {
        GLES32.glGetIntegerv(pname, params, 0);
    }

    public static String glGetString(int name) {
        return GLES32.glGetString(name);
    }

    public static void glPointSize(float size) {}

    public static void glReadBuffer(int src) {
        GLES32.glReadBuffer(src);
    }

    public static void glReadPixels(int x, int y, int width, int height, int format, int type, ByteBuffer pixels) {
        GLES32.glReadPixels(x, y, width, height, format, type, pixels);
    }

    public static void glScissor(int x, int y, int width, int height) {
        GLES32.glScissor(x, y, width, height);
    }

    public static void glStencilFunc(int func, int ref, int mask) {
        GLES32.glStencilFunc(func, ref, mask);
    }

    public static void glStencilOp(int fail, int zfail, int zpass) {
        GLES32.glStencilOp(fail, zfail, zpass);
    }

    public static void glTexImage2D(int target, int level, int internalformat, int width, int height, int border, int format, int type, ByteBuffer pixels) {
        int internal = (internalformat == GL_RGBA8 || internalformat == GL_RGBA) ? GL_RGBA8 : internalformat;
        int fmt = (format == GL_RGBA8) ? GL_RGBA : format;
        GLES32.glTexImage2D(mapTarget(target), level, internal, width, height, border, fmt, type, pixels);
    }

    public static void glTexParameterf(int target, int pname, float param) {
        GLES32.glTexParameterf(mapTarget(target), pname, param);
    }

    public static void glTexParameteri(int target, int pname, int param) {
        GLES32.glTexParameteri(mapTarget(target), pname, param);
    }

    public static void glTexSubImage2D(int target, int level, int xoffset, int yoffset, int width, int height, int format, int type, ByteBuffer pixels) {
        GLES32.glPixelStorei(0x0CF5, 1);
        GLES32.glTexSubImage2D(mapTarget(target), level, xoffset, yoffset, width, height, format, type, pixels);
    }

    public static void glViewport(int x, int y, int width, int height) {
        GLES32.glViewport(x, y, width, height);
    }
}

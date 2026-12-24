package org.lwjgl.opengl;
import android.opengl.GLES32;
public class GL30 extends GL20 {
    public static final int GL_FRAMEBUFFER = 0x8D40;
    public static final int GL_READ_FRAMEBUFFER = 0x8CA8;
    public static final int GL_DRAW_FRAMEBUFFER = 0x8CA9;
    private static volatile int lastReadFbo = 0;
    private static volatile int lastSrcX0 = 0, lastSrcY0 = 0, lastSrcX1 = 0, lastSrcY1 = 0;
    private static volatile int lastDstX0 = 0, lastDstY0 = 0, lastDstX1 = 0, lastDstY1 = 0;
    private static volatile int lastFilter = 0x2601;

    public static void reblitLastFboToScreen() {
        if (lastReadFbo > 0 && lastSrcX1 > 0 && lastDstX1 > 0) {
            GLES32.glBindFramebuffer(GL_READ_FRAMEBUFFER, lastReadFbo);
            GLES32.glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
            GLES32.glBlitFramebuffer(lastSrcX0, lastSrcY0, lastSrcX1, lastSrcY1, lastDstX0, lastDstY0, lastDstX1, lastDstY1, 0x00004000, lastFilter);
            GLES32.glBindFramebuffer(GL_FRAMEBUFFER, 0);
        }
    }

    public static void glBindFramebuffer(int target, int framebuffer) {
        if (target == GL_READ_FRAMEBUFFER && framebuffer > 0) {
            lastReadFbo = framebuffer;
        }
        GLES32.glBindFramebuffer(target, framebuffer);
    }
    public static void glBindRenderbuffer(int target, int renderbuffer) {
        GLES32.glBindRenderbuffer(target, renderbuffer);
    }
    public static void glBindVertexArray(int array) {
        GLES32.glBindVertexArray(array);
    }
    public static void glBlitFramebuffer(int srcX0, int srcY0, int srcX1, int srcY1, int dstX0, int dstY0, int dstX1, int dstY1, int mask, int filter) {
        int actualFilter = "nearest".equals(System.getProperty("syx.filter", "linear")) ? 0x2600 : filter;
        if ( dstX1 > srcX1 || dstY1 > srcY1 || (dstX1 >= 800 && srcX1 >= 600) ) {
            lastSrcX0 = srcX0; lastSrcY0 = srcY0; lastSrcX1 = srcX1; lastSrcY1 = srcY1;
            lastDstX0 = dstX0; lastDstY0 = dstY0; lastDstX1 = dstX1; lastDstY1 = dstY1;
            lastFilter = actualFilter;
        }
        GLES32.glBlitFramebuffer(srcX0, srcY0, srcX1, srcY1, dstX0, dstY0, dstX1, dstY1, mask, actualFilter);
    }
    public static int glCheckFramebufferStatus(int target) {
        return GLES32.glCheckFramebufferStatus(target);
    }
    public static void glDeleteFramebuffers(int framebuffer) {
        GLES32.glDeleteFramebuffers(1, new int[]{framebuffer}, 0);
    }
    public static void glDeleteRenderbuffers(int renderbuffer) {
        GLES32.glDeleteRenderbuffers(1, new int[]{renderbuffer}, 0);
    }
    public static void glDeleteVertexArrays(int array) {
        GLES32.glDeleteVertexArrays(1, new int[]{array}, 0);
    }
    public static void glFramebufferRenderbuffer(int target, int attachment, int renderbuffertarget, int renderbuffer) {
        GLES32.glFramebufferRenderbuffer(target, attachment, renderbuffertarget, renderbuffer);
    }
    public static void glFramebufferTexture2D(int target, int attachment, int textarget, int texture, int level) {
        GLES32.glFramebufferTexture2D(target, attachment, textarget == 34037 ? 3553 : textarget, texture, level);
    }
    public static int glGenFramebuffers() {
        int[] f = new int[1];
        GLES32.glGenFramebuffers(1, f, 0);
        return f[0];
    }
    public static int glGenRenderbuffers() {
        int[] r = new int[1];
        GLES32.glGenRenderbuffers(1, r, 0);
        return r[0];
    }
    public static int glGenVertexArrays() {
        int[] a = new int[1];
        GLES32.glGenVertexArrays(1, a, 0);
        return a[0];
    }
    public static int glGetFramebufferAttachmentParameteri(int target, int attachment, int pname) {
        int[] p = new int[1];
        GLES32.glGetFramebufferAttachmentParameteriv(target, attachment, pname, p, 0);
        return p[0];
    }
    public static void glRenderbufferStorage(int target, int internalformat, int width, int height) {
        GLES32.glRenderbufferStorage(target, internalformat, width, height);
    }
    public static void glVertexAttribIPointer(int index, int size, int type, int stride, long pointer) {
        GLES32.glVertexAttribIPointer(index, size, type, stride, (int) pointer);
    }
    public static void glDrawArraysInstanced(int mode, int first, int count, int instanceCount) {
        if (GL20.shouldSkipCurrentShaderDraw()) return;
        GLES32.glDrawArraysInstanced(mode, first, count, instanceCount);
    }
    public static void glVertexAttribDivisor(int index, int divisor) {
        GLES32.glVertexAttribDivisor(index, divisor);
    }
    public static void glInvalidateFramebuffer(int target, int[] attachments) {
        GLES32.glInvalidateFramebuffer(target, attachments.length, attachments, 0);
    }
}

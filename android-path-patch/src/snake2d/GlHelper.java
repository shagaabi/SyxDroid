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

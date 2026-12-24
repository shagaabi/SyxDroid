package snake2d;

import java.io.File;
import java.nio.ByteBuffer;
import snake2d.util.datatypes.Coo;
import snake2d.util.datatypes.DIMENSION;
import snake2d.util.datatypes.Rec;
import snake2d.util.file.FileManager;
import snake2d.util.file.SnakeImage;

public class GraphicContext {
    public final int nativeWidth;
    public final int nativeHeight;
    public final int displayWidth;
    public final int displayHeight;
    private final Rec canvasDimRec = new Rec();
    private final Rec displayDimRec = new Rec();
    public final DIMENSION canvasDim = canvasDimRec;
    public final DIMENSION displayDim = displayDimRec;
    public final Coo blitArea;
    public final Coo frameBuffer;
    private volatile boolean windowIsFocused = true;
    final int refreshRate;
    private final GlHelper gl;
    private final long window = 1L;
    final Renderer renderer;
    final String screenShotPath;
    static boolean diagnosing = false;
    public final Coo mouseWindow = new Coo();
    public final Coo mous1eWindow = mouseWindow;
    private TextureHolder texture;
    int chi = 0;
    public static volatile int androidSurfaceWidth = 1280;
    public static volatile int androidSurfaceHeight = 768;

    GraphicContext(SETTINGS sett) {
        new Displays();
        if (sett.getScreenshotFolder() != null) {
            screenShotPath = sett.getScreenshotFolder();
        } else {
            File f = new File(System.getProperty("syx.root", "."), "screenshots");
            if (!f.exists()) f.mkdirs();
            screenShotPath = f.getAbsolutePath() + File.separator;
        }
        int surfW = androidSurfaceWidth > 0 ? androidSurfaceWidth : 1280;
        int surfH = androidSurfaceHeight > 0 ? androidSurfaceHeight : 768;
        nativeWidth = sett.getCanvasWidth();
        nativeHeight = sett.getCanvasHeight();
        displayWidth = surfW;
        displayHeight = surfH;
        canvasDimRec.set(0, nativeWidth, 0, nativeHeight);
        displayDimRec.set(0, surfW, 0, surfH);
        refreshRate = 60;
        blitArea = new Coo(surfW, surfH);
        frameBuffer = new Coo(surfW, surfH);
        mouseWindow.set(surfW, surfH);
        gl = new GlHelper(nativeWidth, nativeHeight, false);
        int modeOverride = Integer.getInteger("syx.rendermode", sett.getRenderMode());
        if (modeOverride == 0) {
            // Deferred Lite Mode: reduce overdraw without removing lights, shadows, or particles
            if ("full".equals(System.getProperty("syx.light.quality", "full"))) {
                System.setProperty("syx.light.quality", "compact");
            }
            if ("full".equals(System.getProperty("syx.shadow.quality", "full"))) {
                System.setProperty("syx.shadow.quality", "light");
            }
            System.setProperty("syx.fbo16", "1");
        }
        renderer = new RendererDeffered(sett, sett.getPointSize());
        GlHelper.checkErrors();
    }

    public void updateAndroidSurfaceSize(int w, int h) {
        androidSurfaceWidth = w;
        androidSurfaceHeight = h;
        displayDimRec.set(0, w, 0, h);
        blitArea.set(w, h);
        frameBuffer.set(w, h);
        mouseWindow.set(w, h);
    }

    public String render() { return GlHelper.renderer; }
    public String renderV() { return GlHelper.rendererV; }
    void makeVisable() {}
    final void setTexture(TextureHolder t) { this.texture = t; }

    void flushRenderer() {
        renderer.flush();
        if (texture != null) texture.flush();
    }

    boolean swapAndCheckClose() { return true; }
    public boolean focused() { return windowIsFocused; }
    public int fps() { return refreshRate; }
    void pollEvents() {}
    long getWindow() { return window; }

    void dis() {
        if (renderer != null) renderer.dis();
        gl.dispose();
    }

    static void terminate() {}
    boolean isFocused() { return windowIsFocused; }

    void takeScreenShot() {
        String s = FileManager.NAME.timeStampString(screenShotPath + "shot");
        SnakeImage image = new SnakeImage(nativeWidth, nativeHeight);
        copyFB(image, 0, 0);
        image.save(s + ".png");
        System.gc();
    }

    public void makeScreenShot() {
        if (screenShotPath == null) return;
        new CORE.GlJob() {
            @Override protected void doJob() { takeScreenShot(); }
        }.perform();
    }

    void copyFB(SnakeImage image, int startX, int startY) {
        ByteBuffer buff = gl.getFramePixels(nativeWidth, nativeHeight);
        for (int x = 0; x < nativeWidth; x++) {
            int x1 = startX + x;
            if (x1 >= image.width) continue;
            for (int y = 0; y < nativeHeight; y++) {
                int y1 = startY + nativeHeight - (y + 1);
                if (y1 >= image.height) continue;
                int i = (x + (nativeWidth * y)) * 4;
                image.rgb.set(x1, y1, buff.get(i) & 255, buff.get(i + 1) & 255, buff.get(i + 2) & 255, 255);
            }
        }
    }

    void copyFB(SnakeImage image, int startX, int startY, int scale) {
        ByteBuffer buff = gl.getFramePixels(nativeWidth, nativeHeight);
        for (int x = 0; x < nativeWidth / scale; x++) {
            int x1 = startX + x;
            if (x1 >= image.width) continue;
            for (int y = 0; y < nativeHeight / scale; y++) {
                int y1 = startY + nativeHeight / scale - (y + 1);
                if (y1 >= image.height) continue;
                int i = ((x * scale) + (nativeWidth * y * scale)) * 4;
                image.rgb.set(x1, y1, buff.get(i) & 255, buff.get(i + 1) & 255, buff.get(i + 2) & 255, 255);
            }
        }
    }
}

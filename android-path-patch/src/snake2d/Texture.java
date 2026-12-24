package snake2d;

import java.nio.ByteBuffer;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL13;
import snake2d.util.file.SnakeImage;

class Texture {
    private static final int GL_TEXTURE_2D = 3553;
    private static final int GL_TEXTURE_MAG_FILTER = 10240;
    private static final int GL_TEXTURE_MIN_FILTER = 10241;
    private static final int GL_NEAREST = 9728;
    private static final int GL_LINEAR = 9729;
    private static final int GL_TEXTURE0 = 33984;
    private static final int GL_TEXTURE1 = 33985;
    private static final int GL_RGBA = 0x1908;
    private static final int GL_RGBA8 = 0x8058;
    private static final int GL_RGBA4 = 0x8056;
    private static final int GL_UNSIGNED_BYTE = 5121;

    final int id;
    final int width;
    final int height;
    private boolean disposed = false;
    private static int MAX_SIZE = 0x04000;
    private final int ACTIVE_TEXTURE;

    public static Texture normal(SnakeImage i, boolean pixelated) {
        return new Texture(i, pixelated, GL_TEXTURE1);
    }

    Texture(SnakeImage i, boolean pixelated) {
        this(i, pixelated, GL_TEXTURE0);
    }

    Texture(SnakeImage i, boolean pixelated, int ACTIVE_TEXTURE) {
        GlHelper.checkErrors();
        this.ACTIVE_TEXTURE = ACTIVE_TEXTURE;
        width = i.width;
        height = i.height;

        if (width > MAX_SIZE || height > MAX_SIZE)
            throw new RuntimeException();

        id = GL11.glGenTextures();
        GL13.glActiveTexture(ACTIVE_TEXTURE);
        GL11.glBindTexture(GL_TEXTURE_2D, id);

        GL11.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        GL11.glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, pixelated ? GL_NEAREST : GL_LINEAR);

        String tc = System.getProperty("syx.tex.compress", "high");
        int internalFmt = GL_RGBA8;
        if ("low".equals(tc)) {
            internalFmt = GL_RGBA4;
        } else if ("medium".equals(tc) && ACTIVE_TEXTURE == GL_TEXTURE1) {
            internalFmt = GL_RGBA4;
        }

        GL11.glTexImage2D(GL_TEXTURE_2D, 0, internalFmt, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, i.data());

        int e = GL11.glGetError();
        if (e != 0) {
            GlHelper.diagnozeMem();
            throw new RuntimeException("Texture Error " + width + " " + height + " " + e);
        }

        i.dispose();
        GlHelper.checkErrors();
    }

    void bind() {
        if (disposed)
            throw new IllegalStateException("trying to bind a texture that was disposed");
        GL13.glActiveTexture(ACTIVE_TEXTURE);
        GL11.glBindTexture(GL_TEXTURE_2D, id);
    }

    void dis() {
        GlHelper.checkErrors();
        GL13.glActiveTexture(ACTIVE_TEXTURE);
        GL11.glDeleteTextures(id);
        GlHelper.checkErrors();
        disposed = true;
    }

    public void uploadPixels(int px, int width, int py, int height, ByteBuffer pixels) {
        GL13.glActiveTexture(ACTIVE_TEXTURE);
        GL11.glTexSubImage2D(GL_TEXTURE_2D, 0, px, py, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    }

    public void uploadPixel(int px, int py, ByteBuffer pixel) {
        GL13.glActiveTexture(ACTIVE_TEXTURE);
        GL11.glTexSubImage2D(GL_TEXTURE_2D, 0, px, py, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    }

    public int getWidth() { return width; }
    public int getHeight() { return height; }
}

package snake2d;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import org.lwjgl.BufferUtils;
import snake2d.util.color.COLOR;
import snake2d.util.color.ColorImp;
import snake2d.util.file.SnakeImage;

public class TextureHolder extends CORE_RESOURCE {

    public final int pixelWidth;
    public final int pixelHeight;

    private final Texture texture;
    private final Texture normalTexture;
    private TextureHolderChunk chunk;

    private static final class PixelBatch {
        final int x1, y1, width, height;
        final byte[] data;
        PixelBatch(int x1, int y1, int width, int height, byte[] data) {
            this.x1 = x1;
            this.y1 = y1;
            this.width = width;
            this.height = height;
            this.data = data;
        }
    }

    private final Object batchLock = new Object();
    private final ArrayList<PixelBatch> pendingBatches = new ArrayList<>(640);
    private int[] pendingSingleCoords = new int[2048];
    private int[] pendingSingleRgba = new int[2048];
    private int pendingSingleCount = 0;
    private ByteBuffer reusableBatchBuf = ByteBuffer.allocateDirect(65536).order(ByteOrder.nativeOrder());
    private final ByteBuffer singlePixelBuf = ByteBuffer.allocateDirect(4).order(ByteOrder.nativeOrder());

    public TextureHolder(SnakeImage diffuse, SnakeImage normal, int x1, int y1, int w, int h) {
        if (!CORE.isGLThread())
            throw new RuntimeException();
        GlHelper.checkErrors();
        texture = new Texture(diffuse, true);
        if (normal != null)
            normalTexture = Texture.normal(normal, true);
        else
            normalTexture = null;

        pixelWidth = texture.width;
        pixelHeight = texture.height;

        texture.bind();
        if (normalTexture != null)
            normalTexture.bind();

        CORE.addDisposable(this);
        ColorImp.setSPRITE(x1, y1, w, h);
        GlHelper.checkErrors();
    }

    private ByteBuffer ensureBatchBuffer(int bytes) {
        if (reusableBatchBuf.capacity() < bytes) {
            reusableBatchBuf = ByteBuffer.allocateDirect(bytes).order(ByteOrder.nativeOrder());
        }
        reusableBatchBuf.clear();
        return reusableBatchBuf;
    }

    void flush() {
        boolean hasWork;
        synchronized (batchLock) {
            hasWork = !pendingBatches.isEmpty() || pendingSingleCount > 0 || chunk != null;
        }
        if (!hasWork) return;

        // CRITICAL: Always bind diffuse texture BEFORE any glTexSubImage2D upload
        texture.bind();

        synchronized (batchLock) {
            if (!pendingBatches.isEmpty()) {
                for (int i = 0; i < pendingBatches.size(); i++) {
                    PixelBatch b = pendingBatches.get(i);
                    if (b.x1 < 0 || b.y1 < 0 || b.x1 + b.width > pixelWidth || b.y1 + b.height > pixelHeight) {
                        continue;
                    }
                    ByteBuffer buf = ensureBatchBuffer(b.data.length);
                    buf.put(b.data);
                    buf.flip();
                    texture.uploadPixels(b.x1, b.width, b.y1, b.height, buf);
                }
                pendingBatches.clear();
            }
            if (pendingSingleCount > 0) {
                for (int i = 0; i < pendingSingleCount; i++) {
                    int xy = pendingSingleCoords[i];
                    int px = (xy >>> 16) & 0xFFFF;
                    int py = xy & 0xFFFF;
                    if (px >= pixelWidth || py >= pixelHeight) continue;
                    int c = pendingSingleRgba[i];
                    singlePixelBuf.clear();
                    singlePixelBuf.put((byte) ((c >> 24) & 0xFF));
                    singlePixelBuf.put((byte) ((c >> 16) & 0xFF));
                    singlePixelBuf.put((byte) ((c >> 8) & 0xFF));
                    singlePixelBuf.put((byte) 0xFF);
                    singlePixelBuf.flip();
                    texture.uploadPixel(px, py, singlePixelBuf);
                }
                pendingSingleCount = 0;
            }
        }

        if (chunk != null) {
            int ch = chunk.am / chunk.w;
            if (chunk.x1 >= 0 && chunk.y1 >= 0 && chunk.x1 + chunk.w <= pixelWidth && chunk.y1 + ch <= pixelHeight) {
                ByteBuffer drawBuff = chunk.buff;
                drawBuff.flip();
                texture.uploadPixels(chunk.x1, chunk.w, chunk.y1, ch, drawBuff);
            }
            chunk = null;
        }

        texture.bind();
        if (normalTexture != null)
            normalTexture.bind();
    }

    @Override
    void dis() {
        synchronized (batchLock) {
            pendingBatches.clear();
            pendingSingleCount = 0;
        }
        GlHelper.checkErrors();
        texture.dis();
        GlHelper.checkErrors();
        if (normalTexture != null)
            normalTexture.dis();
        GlHelper.checkErrors();
    }

    public void putPixel(int x, int y, byte r, byte g, byte b) {
        if (x < 0 || y < 0 || x >= pixelWidth || y >= pixelHeight) return;
        synchronized (batchLock) {
            if (pendingSingleCount >= pendingSingleCoords.length) {
                int newCap = pendingSingleCoords.length * 2;
                int[] nc = new int[newCap];
                int[] nr = new int[newCap];
                System.arraycopy(pendingSingleCoords, 0, nc, 0, pendingSingleCount);
                System.arraycopy(pendingSingleRgba, 0, nr, 0, pendingSingleCount);
                pendingSingleCoords = nc;
                pendingSingleRgba = nr;
            }
            pendingSingleCoords[pendingSingleCount] = ((x & 0xFFFF) << 16) | (y & 0xFFFF);
            pendingSingleRgba[pendingSingleCount] = ((r & 0xFF) << 24) | ((g & 0xFF) << 16) | ((b & 0xFF) << 8) | 0xFF;
            pendingSingleCount++;
        }
    }

    public void putPixelBatch(int x1, int y1, int width, byte[] pixels) {
        if (pixels == null || width <= 0) return;
        int height = pixels.length / (width * 4);
        if (height <= 0) return;
        byte[] copy = pixels.clone();
        synchronized (batchLock) {
            pendingBatches.add(new PixelBatch(x1, y1, width, height, copy));
        }
    }

    public void addChunk(int x1, int y1, int width, int am, TextureHolderChunk chunk) {
        chunk.x1 = x1;
        chunk.y1 = y1;
        chunk.w = width;
        chunk.am = am;
        this.chunk = chunk;
    }

    public static class TextureHolderChunk {
        public final int width, height;
        private final ByteBuffer buff;
        private int x1, y1, w, am;

        public TextureHolderChunk(int width, int height) {
            this.width = width;
            this.height = height;
            buff = BufferUtils.createByteBuffer(width * height * 4);
        }

        public void put(int i, byte r, byte g, byte b, byte a) {
            buff.position(i * 4);
            buff.put(r).put(g).put(b).put(a);
        }

        public void put(int i, COLOR c) {
            buff.position(i * 4);
            buff.put((byte) (c.red() * 2)).put((byte) (c.green() * 2)).put((byte) (c.blue() * 2)).put((byte) 0xFF);
        }
    }
}

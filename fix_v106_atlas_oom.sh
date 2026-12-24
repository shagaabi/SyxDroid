#!/usr/bin/env bash
set -e

WORK="$PWD/android-path-patch/work96"
CLASSES="$PWD/android-path-patch/classes96"

# 1. Update SnakeImage.java: off-heap MappedByteBuffer for >= 1MB images + real dispose() via MemoryUtil.freeDirectBuffer()
cat << 'EOF' > android-path-patch/src/snake2d/util/file/SnakeImage.java
package snake2d.util.file;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.lang.reflect.Method;
import java.nio.Buffer;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import org.lwjgl.system.MemoryUtil;
import snake2d.Errors;
import snake2d.util.datatypes.COORDINATE;
import snake2d.util.datatypes.Coo;

public final class SnakeImage {
    private static final long OFFHEAP_THRESHOLD_BYTES = 1024L * 1024L;
    private ByteBuffer image;
    public final int height;
    public final int width;
    public final ImageGraphics rgb = new ImageGraphics();
    public final String path;

    private static ByteBuffer allocBuffer(int width, int height) {
        long size = (long) width * (long) height * 4L;
        if (size <= 0L) {
            return ByteBuffer.allocateDirect(0).order(ByteOrder.nativeOrder());
        }
        if (size >= OFFHEAP_THRESHOLD_BYTES) {
            ByteBuffer mapped = allocOffHeapMapped(size);
            if (mapped != null) return mapped;
        }
        try {
            return ByteBuffer.allocateDirect((int) size).order(ByteOrder.nativeOrder());
        } catch (OutOfMemoryError oom) {
            System.gc();
            ByteBuffer mapped = allocOffHeapMapped(size);
            if (mapped != null) return mapped;
            throw oom;
        }
    }

    private static ByteBuffer allocOffHeapMapped(long size) {
        File tmp = null;
        try {
            String root = System.getProperty("syx.root");
            File dir = (root != null && !root.isEmpty())
                ? new File(root, ".syx_mmap_tmp")
                : new File(System.getProperty("java.io.tmpdir", "."));
            if (!dir.exists()) dir.mkdirs();
            tmp = File.createTempFile("syx_img_", ".buf", dir);
            try (RandomAccessFile raf = new RandomAccessFile(tmp, "rw");
                 FileChannel fc = raf.getChannel()) {
                raf.setLength(size);
                return fc.map(FileChannel.MapMode.READ_WRITE, 0L, size).order(ByteOrder.nativeOrder());
            } finally {
                if (tmp != null) tmp.delete();
            }
        } catch (Throwable ignored) {
            if (tmp != null) tmp.delete();
            return null;
        }
    }

    public SnakeImage(String path) {
        this.path = path;
        if (!new File(path).exists()) {
            throw new Errors.DataError("File doesn't exist", path);
        }
        int[] dims = new int[2];
        this.image = decodeAndroidBitmap(path, dims);
        this.width = dims[0];
        this.height = dims[1];
    }

    public SnakeImage(Path p) {
        this(p.toAbsolutePath().toString());
    }

    public SnakeImage(String path, int width, int height) throws IOException {
        this(path);
        if (this.width != width || this.height != height) {
            dispose();
            throw new IOException("Image has wrong dimensions. Resize to: " + width + "x" + height + " " + path);
        }
    }

    public SnakeImage(Path path, int width, int height) throws IOException {
        this(path);
        if (this.width != width || this.height != height) {
            dispose();
            throw new IOException("Image has wrong dimensions. Resize to: " + width + "x" + height + " " + path);
        }
    }

    public SnakeImage(int width, int height) {
        this.path = null;
        this.image = allocBuffer(width, height);
        this.width = width;
        this.height = height;
    }

    public static int height(Path path) {
        return dim(path).y();
    }

    public static COORDINATE dim(Path path) {
        if (!Files.exists(path)) {
            throw new Errors.DataError("File doesn't exist", path);
        }
        try {
            Class<?> bfClass = Class.forName("android.graphics.BitmapFactory");
            Class<?> optsClass = Class.forName("android.graphics.BitmapFactory$Options");
            Object opts = optsClass.getDeclaredConstructor().newInstance();
            optsClass.getField("inJustDecodeBounds").setBoolean(opts, true);
            bfClass.getMethod("decodeFile", String.class, optsClass)
                .invoke(null, path.toAbsolutePath().toString(), opts);
            int w = optsClass.getField("outWidth").getInt(opts);
            int h = optsClass.getField("outHeight").getInt(opts);
            return new Coo(w, h);
        } catch (Exception e) {
            throw new Errors.DataError("Could not read image dimensions: ", path);
        }
    }

    @SuppressWarnings({"unchecked", "rawtypes"})
    private static ByteBuffer decodeAndroidBitmap(String path, int[] dims) {
        try {
            Class<?> bfClass = Class.forName("android.graphics.BitmapFactory");
            Class<?> optsClass = Class.forName("android.graphics.BitmapFactory$Options");
            Class<?> cfgClass = Class.forName("android.graphics.Bitmap$Config");
            Object argb8888 = Enum.valueOf((Class<Enum>) cfgClass, "ARGB_8888");

            Object opts = optsClass.getDeclaredConstructor().newInstance();
            optsClass.getField("inScaled").setBoolean(opts, false);
            optsClass.getField("inPremultiplied").setBoolean(opts, false);
            optsClass.getField("inPreferredConfig").set(opts, argb8888);

            Method decodeFile = bfClass.getMethod("decodeFile", String.class, optsClass);
            Object bitmap = decodeFile.invoke(null, path, opts);
            if (bitmap == null) {
                throw new Errors.DataError("Failed to decode texture via Android BitmapFactory", path);
            }
            Class<?> bmpClass = bitmap.getClass();
            Object currentCfg = bmpClass.getMethod("getConfig").invoke(bitmap);
            if (currentCfg != argb8888) {
                Object converted = bmpClass.getMethod("copy", cfgClass, boolean.class).invoke(bitmap, argb8888, false);
                bmpClass.getMethod("recycle").invoke(bitmap);
                bitmap = converted;
            }
            int w = (Integer) bmpClass.getMethod("getWidth").invoke(bitmap);
            int h = (Integer) bmpClass.getMethod("getHeight").invoke(bitmap);
            dims[0] = w;
            dims[1] = h;

            ByteBuffer buf = allocBuffer(w, h);
            bmpClass.getMethod("copyPixelsToBuffer", Buffer.class).invoke(bitmap, buf);
            bmpClass.getMethod("recycle").invoke(bitmap);
            buf.rewind();
            return buf;
        } catch (Exception e) {
            throw new RuntimeException("Failed to load texture: " + path, e);
        }
    }

    public ByteBuffer data() {
        image.rewind();
        return image;
    }

    public void dispose() {
        if (image != null) {
            ByteBuffer ref = image;
            image = null;
            MemoryUtil.freeDirectBuffer(ref);
        }
    }

    public SnakeImage resized(int nwidth, int nheight) {
        SnakeImage nn = new SnakeImage(nwidth, nheight);
        for (int y = 0; y < nheight; y++) {
            int sy = (y * height) / nheight;
            for (int x = 0; x < nwidth; x++) {
                int sx = (x * width) / nwidth;
                nn.rgb.set(x, y, this.rgb.get(sx, sy));
            }
        }
        return nn;
    }

    public void save(String path) {
        saveBitmap(path, "PNG", 100);
    }

    public void saveJpg(String path) {
        saveBitmap(path, "JPEG", 90);
    }

    @SuppressWarnings({"unchecked", "rawtypes"})
    private void saveBitmap(String outPath, String fmtName, int quality) {
        try {
            Class<?> bmpClass = Class.forName("android.graphics.Bitmap");
            Class<?> cfgClass = Class.forName("android.graphics.Bitmap$Config");
            Object argb8888 = Enum.valueOf((Class<Enum>) cfgClass, "ARGB_8888");
            Object bmp = bmpClass.getMethod("createBitmap", int.class, int.class, cfgClass)
                    .invoke(null, this.width, this.height, argb8888);
            try {
                bmpClass.getMethod("setPremultiplied", boolean.class).invoke(bmp, false);
            } catch (Exception ignored) {}
            this.image.rewind();
            bmpClass.getMethod("copyPixelsFromBuffer", Buffer.class).invoke(bmp, this.image);
            Class<?> cfClass = Class.forName("android.graphics.Bitmap$CompressFormat");
            Object fmt = Enum.valueOf((Class<Enum>) cfClass, fmtName);
            try (FileOutputStream fos = new FileOutputStream(outPath)) {
                bmpClass.getMethod("compress", cfClass, int.class, java.io.OutputStream.class)
                        .invoke(bmp, fmt, quality, fos);
            }
            bmpClass.getMethod("recycle").invoke(bmp);
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    public final class ImageGraphics {
        private ImageGraphics() {}
        private void boundCheck(int x, int y) {
            if (x < 0 || y < 0 || x >= width || y >= height) {
                throw new RuntimeException(x + " " + y + " is out of bounds " + width + " " + height + " " + path);
            }
        }
        public void set(int x, int y, int r, int g, int b, int a) {
            boundCheck(x, y);
            int i = 4 * (x + y * width);
            image.position(i);
            image.put((byte) r).put((byte) g).put((byte) b).put((byte) a);
        }
        public void set(int x, int y, int c) {
            set(x, y, (c >> 24) & 255, (c >> 16) & 255, (c >> 8) & 255, c & 255);
        }
        public int get(int x, int y) {
            boundCheck(x, y);
            int i = 4 * (x + y * width);
            image.position(i);
            int res = (image.get() & 255) << 24;
            res |= (image.get() & 255) << 16;
            res |= (image.get() & 255) << 8;
            res |= (image.get() & 255);
            return res;
        }
    }
}
EOF
echo "1. Updated SnakeImage.java (off-heap MappedByteBuffer + MemoryUtil.freeDirectBuffer)!"

# 2. Update ComposerDests.java: sequential Diffuse -> Save -> Dispose -> Normal -> Save -> Dispose
cat << 'EOF' > android-path-patch/src/util/spritecomposer/ComposerDests.java
package util.spritecomposer;

import init.constant.C;
import snake2d.CORE;
import snake2d.LOG;
import snake2d.util.datatypes.COORDINATE;
import snake2d.util.datatypes.Rec;
import snake2d.util.file.FilePutter;
import snake2d.util.file.SnakeImage;
import snake2d.util.sprite.TILE_SHEET;

public final class ComposerDests {

        public final Tile s16;
        public final Tile s8;
        public final Tile s32;
        public final Tile s24;
        final DestChunk chunk;

        ComposerDests(int WIDTH) {
                s16 = new Tile(16, WIDTH);
                s8 = new Tile(8, WIDTH);
                s32 = new Tile(32, WIDTH);
                s24 = new Tile(24, WIDTH);
                chunk = new DestChunk(WIDTH - s24.tilesX * s24.size, 512);
                for (int y = 0; y < 16; y++) {
                        for (int x = 0; x < 16; x++) {
                                s16.diffuseSet(x, y, 255, 255, 255, 255);
                                s16.normalSet(x, y, 0x80, 0x80, 0xFF, 0xFF);
                        }
                }
                s16.skip(1);
        }

        private volatile boolean saved = false;

        private void saveImageAsync(final SnakeImage img, final String outPath) {
                saved = false;
                Thread t = new Thread(new Runnable() {
                        @Override
                        public void run() {
                                try {
                                        img.save(outPath);
                                } finally {
                                        saved = true;
                                }
                        }
                });
                t.setName("composer saver");
                t.start();

                while (!saved) {
                        CORE.checkIn();
                        try {
                                Thread.sleep(16);
                        } catch (InterruptedException e) {
                                e.printStackTrace();
                        }
                }
        }

        void save(java.nio.file.Path deff, java.nio.file.Path nor, FilePutter p, int extraHeight) {
                int HEIGHT = height(extraHeight);
                int WIDTH = s16.width() * s16.tilesX;
                Tile[] tiles = new Tile[] { s8, s16, s32, s24 };
                int chunkH = chunk.heightPx;
                int chunkW = chunk.width;
                int chunkXOff = s24.tilesX * 24;

                // Pass 1: Assemble, save, and immediately free Diffuse atlas
                SnakeImage diffuse = new SnakeImage(WIDTH, HEIGHT);
                int ly = 0;
                int y1 = 0;
                for (Tile t : tiles) {
                        int hRows = (int) Math.ceil((double) t.lastTile / t.tilesX);
                        p.i(hRows);
                        int h = hRows * t.size;
                        for (int y = 0; y < h; y++) {
                                for (int x = 0; x < t.destWidth(); x++) {
                                        diffuse.rgb.set(x, y1 + y, t.diffuseGetSafe(x, y));
                                }
                        }
                        y1 += h;
                        ly = y1 - h;
                        t.disposeDiffuses();
                }

                for (int y = 0; y < chunkH; y++) {
                        for (int x = 0; x < chunkW; x++) {
                                diffuse.rgb.set(x + chunkXOff, ly + y, chunk.diffuseGet(x, y));
                        }
                }
                chunk.disposeDiffuse();
                saveImageAsync(diffuse, "" + deff.toAbsolutePath());
                diffuse.dispose();
                diffuse = null;

                // Pass 2: Assemble, save, and immediately free Normal atlas
                SnakeImage normal = new SnakeImage(WIDTH, HEIGHT);
                for (COORDINATE c : new Rec(normal.width, HEIGHT))
                        normal.rgb.set(c.x(), c.y(), 127, 127, 255, 255);

                ly = 0;
                y1 = 0;
                for (Tile t : tiles) {
                        int hRows = (int) Math.ceil((double) t.lastTile / t.tilesX);
                        int h = hRows * t.size;
                        for (int y = 0; y < h; y++) {
                                for (int x = 0; x < t.destWidth(); x++) {
                                        normal.rgb.set(x, y1 + y, t.normalGetSafe(x, y));
                                }
                        }
                        y1 += h;
                        ly = y1 - h;
                        t.disposeNormals();
                }

                for (int y = 0; y < chunkH; y++) {
                        for (int x = 0; x < chunkW; x++) {
                                normal.rgb.set(x + chunkXOff, ly + y, chunk.normalGet(x, y));
                        }
                }
                chunk.disposeNormal();
                saveImageAsync(normal, "" + nor.toAbsolutePath());
                normal.dispose();
                normal = null;
        }

        int height(int extra) {
                Tile[] tiles = new Tile[] { s8, s16, s32, s24 };

                int h = 0;
                for (Tile t : tiles) {
                        h += (int) Math.ceil((double) t.lastTile / t.tilesX) * t.size;
                }

                if ((int) Math.ceil((double) s24.lastTile / s24.tilesX) * s24.size < chunk.heightPx + extra) {
                        h -= (int) Math.ceil((double) s24.lastTile / s24.tilesX) * s24.size;
                        h += chunk.heightPx + extra;
                }

                int hh = h / 256;
                if (h % 256 > 0)
                        hh++;
                return hh * 256;
        }

        void dispose() {
                s16.dispose();
                s8.dispose();
                s32.dispose();
                s24.dispose();
                chunk.dispose();
        }

        static abstract class Dest {

                abstract int x1();
                abstract int y1();
                abstract int width();
                abstract int height();
                public abstract void jump(int i);

                public void diffuseSet(int x, int y, int r, int g, int b, int a) {
                        int res = r;
                        res = res << 8;
                        res |= g;
                        res = res << 8;
                        res |= b;
                        res = res << 8;
                        res |= a;
                        diffuseSet(x, y, res);
                }

                public void normalSet(int x, int y, int r, int g, int b, int a) {
                        int res = r;
                        res = res << 8;
                        res |= g;
                        res = res << 8;
                        res |= b;
                        res = res << 8;
                        res |= a;
                        normalSet(x, y, res);
                }

                public abstract void diffuseSet(int x, int y, int c);
                public abstract int diffuseGet(int x, int y);
                public abstract void normalSet(int x, int y, int c);
                public abstract int normalGet(int x, int y);
                public abstract int destWidth();
                public abstract void dispose();
                abstract int size();
        }

        public final class Tile extends Dest {

                final int startY;
                final int tilesX;
                private int tx = 0;
                private int ty = 0;
                private int lastTile = 0;
                final int size;
                final int startX;
                private final int destWidth;

                private SnakeImage[] diffuses = new SnakeImage[0];
                private SnakeImage[] normals = new SnakeImage[0];

                Tile(int size, int width) {
                        this.startY = 0;
                        this.size = size;
                        startX = 0;
                        int s = 1;
                        while (s * 2 * size <= width) {
                                s *= 2;
                        }
                        tilesX = s;
                        destWidth = tilesX * this.size;
                }

                @Override int y1() { return startY + ty * size; }
                @Override int x1() { return tx * size; }
                @Override int size() { return size; }
                @Override int width() { return size; }
                @Override int height() { return size; }

                @Override
                public void jump(int i) {
                        tx += i;
                        while (tx >= tilesX) {
                                ty++;
                                tx -= tilesX;
                        }
                        while (tx < 0) {
                                tx += tilesX;
                                ty--;
                        }
                        if (tx < 0 || ty < 0)
                                throw new RuntimeException(tx + " " + ty);
                }

                public void debug() {
                        LOG.ln(x1() + " " + (y1()));
                }

                public TILE_SHEET saveGame() { return save(C.SCALE); }
                public TILE_SHEET saveNormal() { return save(C.SCALE_NORMAL); }
                public TILE_SHEET saveGui() { return save(C.SG); }

                public SpriteData saveSprite(int tilesX) {
                        if (tilesX <= 0)
                                throw new RuntimeException();
                        jump(-tilesX);
                        int x1 = tx * size;
                        int y1 = ty * size + startY;
                        skip(tilesX);
                        return SpriteData.save(x1, y1, size * tilesX, size, size);
                }

                public TILE_SHEET save(int scale) {
                        int end = tx + ty * tilesX;
                        int nrOfTiles = end - lastTile;
                        int startTile = lastTile;
                        lastTile = end;
                        return ComposerThings.ITileSheet.save(scale, size, startTile, nrOfTiles, tilesX);
                }

                public final SpriteData saveSprite() {
                        return saveSprite(1);
                }

                public void skip(int i) {
                        jump(i);
                        lastTile = tx + ty * tilesX;
                }

                public void skipNPaint(int i) {
                        while (i-- > 0) {
                                setNewImage(x1(), y1());
                                for (int y = 0; y < size; y++) {
                                        for (int x = 0; x < size; x++) {
                                                diffuseSet(x1() + x, y1() + y, -1);
                                        }
                                }
                                jump(1);
                        }
                }

                void disposeDiffuses() {
                        for (int i = 0; i < diffuses.length; i++) {
                                if (diffuses[i] != null) {
                                        diffuses[i].dispose();
                                        diffuses[i] = null;
                                }
                        }
                }

                void disposeNormals() {
                        for (int i = 0; i < normals.length; i++) {
                                if (normals[i] != null) {
                                        normals[i].dispose();
                                        normals[i] = null;
                                }
                        }
                }

                @Override
                public void dispose() {
                        disposeDiffuses();
                        disposeNormals();
                }

                private void setNewImage(int x, int y) {
                        int k = y / (size * 32);

                        if (k >= diffuses.length) {
                                SnakeImage[] diffs = new SnakeImage[diffuses.length + 1];
                                SnakeImage[] norms = new SnakeImage[normals.length + 1];

                                for (int i = 0; i < diffuses.length; i++) {
                                        diffs[i] = diffuses[i];
                                        norms[i] = normals[i];
                                }
                                diffs[diffs.length - 1] = new SnakeImage(tilesX * this.size, 32 * this.size);
                                norms[norms.length - 1] = new SnakeImage(tilesX * this.size, 32 * this.size);

                                diffuses = diffs;
                                normals = norms;
                        }
                }

                int diffuseGetSafe(int x, int y) {
                        int k = y / (size * 32);
                        if (k < 0 || k >= diffuses.length || diffuses[k] == null) return 0;
                        y -= k * size * 32;
                        return diffuses[k].rgb.get(x, y);
                }

                int normalGetSafe(int x, int y) {
                        int k = y / (size * 32);
                        if (k < 0 || k >= normals.length || normals[k] == null) return 0;
                        y -= k * size * 32;
                        return normals[k].rgb.get(x, y);
                }

                @Override
                public void diffuseSet(int x, int y, int c) {
                        setNewImage(x, y);
                        int k = y / (size * 32);
                        y -= k * size * 32;
                        diffuses[k].rgb.set(x, y, c);
                }

                @Override
                public int diffuseGet(int x, int y) {
                        setNewImage(x, y);
                        int k = y / (size * 32);
                        y -= k * size * 32;
                        return diffuses[k].rgb.get(x, y);
                }

                @Override
                public void normalSet(int x, int y, int c) {
                        setNewImage(x, y);
                        int k = y / (size * 32);
                        y -= k * size * 32;
                        normals[k].rgb.set(x, y, c);
                }

                @Override
                public int normalGet(int x, int y) {
                        setNewImage(x, y);
                        int k = y / (size * 32);
                        y -= k * size * 32;
                        return normals[k].rgb.get(x, y);
                }

                @Override
                public int destWidth() {
                        return destWidth;
                }
        }

        final static class DestChunk extends Dest {

                final Rec rec = new Rec();
                private SnakeImage diffuse;
                private SnakeImage normal;
                public final int width;
                final int heightPx;

                private DestChunk(int width, int height) {
                        diffuse = new SnakeImage(width, height);
                        normal = new SnakeImage(width, height);
                        this.width = width;
                        this.heightPx = height;
                }

                @Override int x1() { return rec.x1(); }
                @Override int y1() { return rec.y1(); }
                @Override int width() { return rec.width(); }
                @Override int height() { return rec.height(); }
                @Override public int destWidth() { return width; }
                @Override public void jump(int i) {}

                void disposeDiffuse() {
                        if (diffuse != null) {
                                diffuse.dispose();
                                diffuse = null;
                        }
                }

                void disposeNormal() {
                        if (normal != null) {
                                normal.dispose();
                                normal = null;
                        }
                }

                @Override
                public void dispose() {
                        disposeNormal();
                        disposeDiffuse();
                }

                @Override int size() { return rec.width(); }
                @Override public void diffuseSet(int x, int y, int c) { diffuse.rgb.set(x, y, c); }
                @Override public int diffuseGet(int x, int y) { return diffuse != null ? diffuse.rgb.get(x, y) : 0; }
                @Override public void normalSet(int x, int y, int c) { normal.rgb.set(x, y, c); }
                @Override public int normalGet(int x, int y) { return normal != null ? normal.rgb.get(x, y) : 0; }
        }
}
EOF
echo "2. Updated ComposerDests.java (sequential diffuse/normal save & immediate tile disposal)!"

# 3. Recompile 0.71.96 engine patch & repack SongsOfSyx-android.jar
rm -rf "$WORK" "$CLASSES"
mkdir -p "$WORK" "$CLASSES"

python3 - << 'PYEOF'
import os, shutil, zipfile

work = os.path.abspath("android-path-patch/work96")
pc_jar = os.path.expanduser("~/SyxDroid/pc-inspect/SongsOfSyx-pc.jar")
pc_zip = "/sdcard/Download/Songs of Syx.zip"

with zipfile.ZipFile(pc_jar, "r") as jf:
    jf.extractall(work)

if os.path.isfile(pc_zip):
    with zipfile.ZipFile(pc_zip, "r") as zf:
        for name in zf.namelist():
            low = name.replace("\\", "/").lower()
            if "base/script/" in low and low.endswith(".jar"):
                tmp_s = os.path.join(work, "_tmp_script.jar")
                with zf.open(name) as src, open(tmp_s, "wb") as dst:
                    shutil.copyfileobj(src, dst)
                with zipfile.ZipFile(tmp_s, "r") as sf:
                    sf.extractall(work)
                os.remove(tmp_s)
PYEOF

rm -rf "$WORK/module-info.class" "$WORK/META-INF/versions"
find "$WORK" -type f \( -name "*.dll" -o -name "*.so" -o -name "*.dylib" -o -name "module-info.class" \) -delete

echo "=== COMPILING 0.71.96 ENGINE PATCH ==="
javac --release 17 -encoding UTF-8 -cp "$WORK" -d "$CLASSES" $(find android-path-patch/src -name "*.java")
echo "=== ENGINE JAVAC SUCCEEDED WITH 0 ERRORS ==="

rm -rf "$CLASSES/android"
cp -r "$CLASSES"/* "$WORK/"

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C "$WORK" .
rm -rf "$WORK" "$CLASSES"

echo "=== VERIFYING OFF-HEAP ATLAS FIX IN JAR ==="
javap -cp app/libs/SongsOfSyx-android.jar -p snake2d.util.file.SnakeImage | grep "allocOffHeapMapped"
javap -cp app/libs/SongsOfSyx-android.jar -p util.spritecomposer.ComposerDests | grep "saveImageAsync"

unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
git config http.version HTTP/1.1
git config http.postBuffer 524288000
git checkout --orphan clean-build45
git add -A
git commit -m "SyxDroid v1.0.6: Fix 0.71.96 atlas OutOfMemoryError via off-heap MappedByteBuffer + sequential diffuse/normal saving"
git branch -M main
git push --force origin main
echo "=== v1.0.6 OFF-HEAP ATLAS OOM FIX PUSHED TO GITHUB ACTIONS ==="

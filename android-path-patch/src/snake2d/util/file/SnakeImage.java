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
        } catch (Throwable err) {
            System.err.println("[SyxDroid] SnakeImage off-heap mmap fallback (" + size + "B): " + err);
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

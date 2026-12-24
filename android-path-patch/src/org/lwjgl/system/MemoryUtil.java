package org.lwjgl.system;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.*;

public final class MemoryUtil {
    public static final long NULL = 0L;

    public static ByteBuffer memAlloc(int size) {
        return ByteBuffer.allocateDirect(size).order(ByteOrder.nativeOrder());
    }

    public static IntBuffer memAllocInt(int size) {
        return ByteBuffer.allocateDirect(size << 2).order(ByteOrder.nativeOrder()).asIntBuffer();
    }

    public static ShortBuffer memAllocShort(int size) {
        return ByteBuffer.allocateDirect(size << 1).order(ByteOrder.nativeOrder()).asShortBuffer();
    }

    public static FloatBuffer memAllocFloat(int size) {
        return ByteBuffer.allocateDirect(size << 2).order(ByteOrder.nativeOrder()).asFloatBuffer();
    }

    public static LongBuffer memAllocLong(int size) {
        return ByteBuffer.allocateDirect(size << 3).order(ByteOrder.nativeOrder()).asLongBuffer();
    }

    public static DoubleBuffer memAllocDouble(int size) {
        return ByteBuffer.allocateDirect(size << 3).order(ByteOrder.nativeOrder()).asDoubleBuffer();
    }

    public static void freeDirectBuffer(Buffer ptr) {
        if (ptr == null || !ptr.isDirect()) return;
        try {
            Class<?> c = ptr.getClass();
            while (c != null && c != Object.class) {
                try {
                    Field f = c.getDeclaredField("cleaner");
                    f.setAccessible(true);
                    Object cleaner = f.get(ptr);
                    if (cleaner != null) {
                        Method clean = cleaner.getClass().getDeclaredMethod("clean");
                        clean.setAccessible(true);
                        clean.invoke(cleaner);
                        return;
                    }
                } catch (NoSuchFieldException ignored) {}
                try {
                    Field mf = c.getDeclaredField("memoryRef");
                    mf.setAccessible(true);
                    Object memRef = mf.get(ptr);
                    if (memRef != null) {
                        Method free = memRef.getClass().getDeclaredMethod("free");
                        free.setAccessible(true);
                        free.invoke(memRef);
                        return;
                    }
                } catch (NoSuchFieldException ignored) {}
                try {
                    Method m = c.getDeclaredMethod("cleaner");
                    m.setAccessible(true);
                    Object cleaner = m.invoke(ptr);
                    if (cleaner != null) {
                        Method clean = cleaner.getClass().getDeclaredMethod("clean");
                        clean.setAccessible(true);
                        clean.invoke(cleaner);
                        return;
                    }
                } catch (NoSuchMethodException ignored) {}
                c = c.getSuperclass();
            }
        } catch (Throwable ignored) {}
    }

    public static void memFree(Buffer ptr) { freeDirectBuffer(ptr); }
    public static void memFree(ByteBuffer ptr) { freeDirectBuffer(ptr); }
    public static void memFree(IntBuffer ptr) { freeDirectBuffer(ptr); }
    public static void memFree(ShortBuffer ptr) { freeDirectBuffer(ptr); }
    public static void memFree(FloatBuffer ptr) { freeDirectBuffer(ptr); }
    public static void memFree(LongBuffer ptr) { freeDirectBuffer(ptr); }
    public static void memFree(DoubleBuffer ptr) { freeDirectBuffer(ptr); }
}

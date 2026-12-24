package org.lwjgl.opengl;
import android.opengl.GLES32;
import java.nio.ByteBuffer;
import java.nio.IntBuffer;
public class GL15 extends GL13 {
    public static final int GL_ARRAY_BUFFER = 34962;
    public static final int GL_ELEMENT_ARRAY_BUFFER = 34963;
    public static final int GL_STREAM_DRAW = 35040;
    public static final int GL_STATIC_DRAW = 35044;
    public static final int GL_STATIC_READ = 35045;
    public static void glBindBuffer(int target, int buffer) {
        GLES32.glBindBuffer(target, buffer);
    }
    public static void glBufferData(int target, ByteBuffer data, int usage) {
        int u = (usage == 35045) ? 35044 : usage;
        GLES32.glBufferData(target, data.remaining(), data, u);
    }
    public static void glBufferData(int target, IntBuffer data, int usage) {
        int u = (usage == 35045) ? 35044 : usage;
        GLES32.glBufferData(target, data.remaining() << 2, data, u);
    }
    public static void glBufferSubData(int target, long offset, ByteBuffer data) {
        GLES32.glBufferSubData(target, (int) offset, data.remaining(), data);
    }
    public static void glDeleteBuffers(int buffer) {
        GLES32.glDeleteBuffers(1, new int[]{buffer}, 0);
    }
    public static int glGenBuffers() {
        int[] b = new int[1];
        GLES32.glGenBuffers(1, b, 0);
        return b[0];
    }
}

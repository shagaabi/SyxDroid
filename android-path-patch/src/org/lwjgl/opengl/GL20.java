package org.lwjgl.opengl;
import android.opengl.GLES32;
import java.nio.IntBuffer;
public class GL20 extends GL15 {
    public static volatile int activeProgram = 0;
    public static volatile int shadowProg1 = -1;
    public static volatile int shadowProg2 = -1;
    public static volatile int lightPointProg = -1;
    public static volatile int lightTileProg = -1;
    public static volatile int displaceProg = -1;
    public static volatile boolean skipShadows = false;
    public static volatile boolean skipPointLights = false;
    public static volatile boolean skipDisplace = false;

    public static boolean shouldSkipCurrentShaderDraw() {
        int p = activeProgram;
        if (p <= 0) return false;
        if (skipShadows && (p == shadowProg1 || p == shadowProg2)) return true;
        if (skipDisplace && p == displaceProg) return true;
        return false;
    }

    public static final int GL_UNSIGNED_INT = 5125;
    public static void glAttachShader(int program, int shader) {
        GLES32.glAttachShader(program, shader);
    }
    public static void glBindAttribLocation(int program, int index, CharSequence name) {
        GLES32.glBindAttribLocation(program, index, name.toString());
    }
    public static void glCompileShader(int shader) {
        GLES32.glCompileShader(shader);
    }
    public static int glCreateProgram() {
        return GLES32.glCreateProgram();
    }
    public static int glCreateShader(int type) {
        return GLES32.glCreateShader(type);
    }
    public static void glDeleteProgram(int program) {
        GLES32.glDeleteProgram(program);
    }
    public static void glDeleteShader(int shader) {
        GLES32.glDeleteShader(shader);
    }
    public static void glDetachShader(int program, int shader) {
        GLES32.glDetachShader(program, shader);
    }
    public static void glDisableVertexAttribArray(int index) {
        GLES32.glDisableVertexAttribArray(index);
    }
    public static void glDrawBuffers(int buf) {
        GLES32.glDrawBuffers(1, new int[]{buf}, 0);
    }
    public static void glDrawBuffers(IntBuffer bufs) {
        GLES32.glDrawBuffers(bufs.remaining(), bufs);
    }
    public static void glEnableVertexAttribArray(int index) {
        GLES32.glEnableVertexAttribArray(index);
    }
    public static int glGetProgrami(int program, int pname) {
        int[] p = new int[1];
        GLES32.glGetProgramiv(program, pname, p, 0);
        return p[0];
    }
    public static String glGetShaderInfoLog(int shader, int maxLength) {
        return GLES32.glGetShaderInfoLog(shader);
    }
    public static int glGetShaderi(int shader, int pname) {
        int[] p = new int[1];
        GLES32.glGetShaderiv(shader, pname, p, 0);
        return p[0];
    }
    public static int glGetUniformLocation(int program, CharSequence name) {
        return GLES32.glGetUniformLocation(program, name.toString());
    }
    public static void glLinkProgram(int program) {
        GLES32.glLinkProgram(program);
    }
    public static void glShaderSource(int shader, CharSequence string) {
        GLES32.glShaderSource(shader, string.toString());
    }
    public static void glUniform1f(int location, float v0) {
        GLES32.glUniform1f(location, v0);
    }
    public static void glUniform1i(int location, int v0) {
        GLES32.glUniform1i(location, v0);
    }
    public static void glUniform2f(int location, float v0, float v1) {
        GLES32.glUniform2f(location, v0, v1);
    }
    public static void glUniform3f(int location, float v0, float v1, float v2) {
        GLES32.glUniform3f(location, v0, v1, v2);
    }
    public static void glUseProgram(int program) {
        activeProgram = program;
        GLES32.glUseProgram(program);
    }
    public static void glVertexAttribPointer(int index, int size, int type, boolean normalized, int stride, long pointer) {
        GLES32.glVertexAttribPointer(index, size, type, normalized, stride, (int) pointer);
    }
}

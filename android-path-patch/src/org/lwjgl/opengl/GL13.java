package org.lwjgl.opengl;
import android.opengl.GLES32;
public class GL13 extends GL11 {
    public static void glActiveTexture(int texture) {
        GLES32.glActiveTexture(texture);
    }
}

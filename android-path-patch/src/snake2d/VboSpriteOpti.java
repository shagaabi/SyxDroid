package snake2d;

import static org.lwjgl.opengl.GL11.GL_POINTS;
import static org.lwjgl.opengl.GL11.GL_SHORT;
import static org.lwjgl.opengl.GL11.GL_UNSIGNED_BYTE;
import static org.lwjgl.opengl.GL11.GL_UNSIGNED_SHORT;
import static org.lwjgl.opengl.GL15.GL_ARRAY_BUFFER;
import static org.lwjgl.opengl.GL15.GL_STREAM_DRAW;
import static org.lwjgl.opengl.GL15.glBufferData;
import static org.lwjgl.opengl.GL20.glUseProgram;
import static org.lwjgl.opengl.GL20.glVertexAttribPointer;
import static org.lwjgl.opengl.GL30.glBindVertexArray;
import static org.lwjgl.opengl.GL30.glDrawArraysInstanced;
import static org.lwjgl.opengl.GL30.glVertexAttribIPointer;

import java.nio.IntBuffer;
import snake2d.util.color.COLOR;
import snake2d.util.color.OPACITY;
import snake2d.util.file.Alloc;
import snake2d.util.sprite.TextureCoords;

final class VboSpriteOpti extends VboAbsExt {
    private static final int GL_TRIANGLE_STRIP = 5;
    private final Shader shader;
    private final int[] opti;
    private int optiI;
    private final IntBuffer sBuff;

    static VboSpriteOpti getDebug(SETTINGS sett) {
        Shader shader = new Shader(sett.getCanvasWidth(), sett.getCanvasHeight(), "SpritePoint", null, "SpritePoint_debug");
        shader.setUniform1i("u_texture", 0);
        return new VboSpriteOpti(shader);
    }

    static VboSpriteOpti getDeffered(SETTINGS sett) {
        Shader shader = new Shader(sett.getCanvasWidth(), sett.getCanvasHeight(), "SpritePoint", null, "SpritePoint");
        shader.setUniform1i("sampler1", 0);
        shader.setUniform1i("sampler2", 1);
        return new VboSpriteOpti(shader);
    }

    public VboSpriteOpti(Shader shader) {
        super(GL_POINTS,
            1 << 17,
            new VboAttribute(2, GL_SHORT, false, 2),
            new VboAttribute(2, GL_SHORT, false, 2),
            new VboAttribute(2, GL_UNSIGNED_SHORT, 2),
            new VboAttribute(2, GL_UNSIGNED_SHORT, 2),
            new VboAttribute(2, GL_UNSIGNED_SHORT, 2),
            new VboAttribute(4, GL_UNSIGNED_BYTE, true, 1)
        );
        this.shader = shader;
        opti = Alloc.ii(MAX_ELEMENTS * 6);
        sBuff = buffer.asIntBuffer();
        if (shader.isInstancedSprite) {
            enableInstancedDivisor();
        }
    }

    int setNew() {
        vTo[current] = count;
        if (current + 1 < vFrom.length) {
            current++;
        }
        vFrom[current] = count;
        return current;
    }

    private void setAttribBaseOffset(long base) {
        glVertexAttribPointer(0, 2, GL_SHORT, false, 24, base);
        glVertexAttribPointer(1, 2, GL_SHORT, false, 24, base + 4L);
        glVertexAttribIPointer(2, 2, GL_UNSIGNED_SHORT, 24, base + 8L);
        glVertexAttribIPointer(3, 2, GL_UNSIGNED_SHORT, 24, base + 12L);
        glVertexAttribIPointer(4, 2, GL_UNSIGNED_SHORT, 24, base + 16L);
        glVertexAttribPointer(5, 4, GL_UNSIGNED_BYTE, true, 24, base + 20L);
    }

    void flush() {
        if (count <= 0) {
            clear();
            return;
        }
        vTo[current] = count;
        bind();
        shader.bind();

        // Single-pass upload of all visible sprites
        sBuff.clear();
        sBuff.put(opti, 0, count * 6);
        buffer.position(0);
        buffer.limit(count * 24);
        glBufferData(GL_ARRAY_BUFFER, buffer, GL_STREAM_DRAW);

        for (int i = 0; i <= current; i++) {
            int f = vFrom[i];
            int t = vTo[i];
            if (t <= f || f < 0 || t > count) continue;

            GlHelper.Stencil.setLEQUALreplaceOnPass(i);
            setAttribBaseOffset((long) f * 24L);
            glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, t - f);
        }

        // Reset VAO pointers back to 0 and unbind VAO so Mali never validates stale high offsets on smaller next-frame VBOs
        setAttribBaseOffset(0L);
        glBindVertexArray(0);
        clear();
        glUseProgram(0);
    }

    @Override
    public void clear() {
        optiI = 0;
        super.clear();
    }

    final void render(TextureCoords t, int x1, int y1, int x2, int y2, int x3, int y3, int x4, int y4, COLOR color, OPACITY opacity) {
        render(t, t, x1, x2, y1, y2, color, opacity);
    }

    final void render(TextureCoords t, TextureCoords to, int x1, int x2, int y1, int y2, COLOR color, OPACITY opacity) {
        if (count >= MAX_ELEMENTS) return;
        opti[optiI] = ((y1) << 16) | (x1 & 0x0FFFF);
        opti[optiI + 1] = ((y2) << 16) | (x2 & 0x0FFFF);
        opti[optiI + 2] = ((t.y1) << 16) | (t.x1);
        opti[optiI + 3] = ((to.y1) << 16) | (to.x1);
        opti[optiI + 4] = ((t.y2 - t.y1) << 16) | (t.x2 - t.x1);
        opti[optiI + 5] = ((opacity.get() << 24) | ((color.blue() & 0x0FF) << 16) | ((color.green() & 0x0FF) << 8) | (color.red() & 0x0FF));
        optiI += 6;
        count++;
    }

    @Override
    public void dis() {
        shader.dis();
        super.dis();
    }
}

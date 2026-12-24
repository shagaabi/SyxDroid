package snake2d;

import java.nio.IntBuffer;
import org.lwjgl.BufferUtils;
import org.lwjgl.opengl.GL11;
import org.lwjgl.opengl.GL13;
import org.lwjgl.opengl.GL20;
import org.lwjgl.opengl.GL30;

class _FBODeffered extends CORE_RESOURCE {
    private static final int[] INVALIDATE_DEPTH_STENCIL = new int[]{33306};
    private int width;
    private int height;
    private _FBOBlitter blitter;
    private final int fbGbuf;
    private final int fbLight;
    private int iddiffuse;
    private int idNormal;
    private int idLight;
    private final int stencilID;
    private final IntBuffer diffuseNormalBuffer;

    _FBODeffered(SETTINGS sett) {
        this.width = sett.getCanvasWidth();
        this.height = sett.getCanvasHeight();
        this.blitter = new _FBOBlitter(sett);
        this.diffuseNormalBuffer = BufferUtils.createIntBuffer(2);
        this.diffuseNormalBuffer.put(36064).put(36065).flip();
        this.fbGbuf = GL30.glGenFramebuffers();
        this.fbLight = GL30.glGenFramebuffers();
        this.stencilID = GL30.glGenRenderbuffers();
        generateTextures();
    }

    void applySettings(SETTINGS sett) {
        if (this.width != sett.getCanvasWidth() || this.height != sett.getCanvasHeight()) {
            this.width = sett.getCanvasWidth();
            this.height = sett.getCanvasHeight();
            deleteTextures();
            generateTextures();
        }
    }

    private void generateTextures() {
        GlHelper.checkErrors();
        iddiffuse = GlHelper.getFBTexture(width, height);
        idNormal = GlHelper.getFBTexture(width, height);
        idLight = GlHelper.getLightFBTexture(width, height);

        GL30.glBindRenderbuffer(36161, stencilID);
        GL30.glRenderbufferStorage(36161, 35056, width, height);

        // Permanent FBO #1: Diffuse + Normal G-Buffer + Shared Depth/Stencil
        GL30.glBindFramebuffer(36160, fbGbuf);
        GL30.glFramebufferTexture2D(36160, 36064, 3553, iddiffuse, 0);
        GL30.glFramebufferTexture2D(36160, 36065, 3553, idNormal, 0);
        GL30.glFramebufferRenderbuffer(36160, 33306, 36161, stencilID);
        diffuseNormalBuffer.rewind();
        GL20.glDrawBuffers(diffuseNormalBuffer);
        if (36053 != GL30.glCheckFramebufferStatus(36160)) {
            throw new RuntimeException("Could not create deferred gbuf fbo " + GL30.glCheckFramebufferStatus(36160));
        }

        // Permanent FBO #2: Final Lightmap + Shared Depth/Stencil
        GL30.glBindFramebuffer(36160, fbLight);
        GL30.glFramebufferTexture2D(36160, 36064, 3553, idLight, 0);
        GL30.glFramebufferRenderbuffer(36160, 33306, 36161, stencilID);
        GL20.glDrawBuffers(36064);
        if (36053 != GL30.glCheckFramebufferStatus(36160)) {
            throw new RuntimeException("Could not create deferred light fbo " + GL30.glCheckFramebufferStatus(36160));
        }

        GL30.glBindFramebuffer(36160, 0);
        GL13.glActiveTexture(33986);
        GL11.glBindTexture(3553, iddiffuse);
        GL13.glActiveTexture(33987);
        GL11.glBindTexture(3553, idNormal);
        GlHelper.checkErrors();
    }

    private void deleteTextures() {
        GL11.glDeleteTextures(iddiffuse);
        GL11.glDeleteTextures(idNormal);
        GL11.glDeleteTextures(idLight);
    }

    @Override
    public void dis() {
        GL30.glBindFramebuffer(36160, 0);
        deleteTextures();
        GL30.glDeleteRenderbuffers(stencilID);
        GL30.glDeleteFramebuffers(fbGbuf);
        GL30.glDeleteFramebuffers(fbLight);
        blitter.dis();
    }

    public void bindDiffAndNorForTarget() {
        GL30.glBindFramebuffer(36160, fbGbuf);
        GlHelper.ViewPort.set(width, height);
        GL11.glClear(17664);
    }

    public void bindLightTextureForTarget() {
        GL30.glBindFramebuffer(36160, fbLight);
        GL13.glActiveTexture(33986);
        GL11.glBindTexture(3553, iddiffuse);
        GL13.glActiveTexture(33987);
        GL11.glBindTexture(3553, idNormal);
        GlHelper.ViewPort.set(width, height);
        GL11.glClear(16384);
    }

    public void blitTexture() {
        // Discard depth/stencil from GMEM on Adreno; skip on Mali where shared-renderbuffer invalidation can fault
        if (!GlHelper.isMaliGpu) {
            GL30.glInvalidateFramebuffer(36009, INVALIDATE_DEPTH_STENCIL);
        }
        blitter.blit(fbLight);
    }
}

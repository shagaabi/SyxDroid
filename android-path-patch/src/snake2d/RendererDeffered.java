package snake2d;

import static org.lwjgl.opengl.GL20.glUseProgram;

import snake2d.util.color.COLOR;
import snake2d.util.color.OPACITY;
import snake2d.util.light.LIGHT_AMBIENT;
import snake2d.util.light.LIGHT_POINT;
import snake2d.util.sprite.TextureCoords;

class RendererDeffered extends Renderer {
    private final VboSpriteOpti vboTextured;
    private final VboShadowPoints vboShadows;
    private final VboLightAmbient vboLightAmbient;
    private final VboTileLight vboTileLight;
    private final VboLightPoint vboLightPoint;
    private final VboParticles vboParticles;
    private final _FBODeffered fbo;
    private final VboSpriteDisplace vboDisplace2;
    private final VboLightPointUni vboLightPointUni;
    private final VboStencilMaxSetter depth;

    // Smart reduction parameters (NEVER affect Main Menu; NEVER delete entire visual systems)
    private final float lightRadiusScale;
    private final int shadowMinSpan;
    private final int particleStep;
    private final int displaceMinSpan;
    private int particleCounter = 0;

    public RendererDeffered(SETTINGS sett, int pointSize) {
        super(pointSize);

        String lightQ = System.getProperty("syx.light.quality", "full");
        if ("compact".equals(lightQ)) {
            this.lightRadiusScale = 0.55f;
        } else if ("reduced".equals(lightQ)) {
            this.lightRadiusScale = 0.74f;
        } else {
            this.lightRadiusScale = 1.0f;
        }

        String shadowQ = System.getProperty("syx.shadow.quality", "full");
        if ("light".equals(shadowQ)) {
            this.shadowMinSpan = 22;
        } else if ("reduced".equals(shadowQ)) {
            this.shadowMinSpan = 12;
        } else {
            this.shadowMinSpan = 0;
        }

        int pDensity = Integer.getInteger("syx.particle.density", 100);
        if (pDensity <= 25) {
            this.particleStep = 4;
        } else if (pDensity <= 50) {
            this.particleStep = 2;
        } else {
            this.particleStep = 1;
        }

        String dispQ = System.getProperty("syx.displace.quality", "full");
        this.displaceMinSpan = "reduced".equals(dispQ) ? 16 : 0;

        GlHelper.checkErrors();
        Printer.ln("SHADERS: ");
        vboTextured = VboSpriteOpti.getDeffered(sett);
        vboShadows = new VboShadowPoints(sett);
        vboLightAmbient = new VboLightAmbient(sett);
        vboLightPoint = new VboLightPoint(sett);
        vboParticles = VboParticles.getDeffered(sett);
        vboTileLight = new VboTileLight(sett);
        vboDisplace2 = VboSpriteDisplace.getDeffered(sett);
        vboLightPointUni = new VboLightPointUni(sett);
        depth = new VboStencilMaxSetter(sett);
        fbo = new _FBODeffered(sett);
        GlHelper.Stencil.enable(true);
        GlHelper.checkErrors();
        Printer.fin();
    }

    @Override
    void dis() {
        vboTextured.dis();
        vboShadows.dis();
        fbo.dis();
        vboLightAmbient.dis();
        vboLightPoint.dis();
        vboParticles.dis();
        vboTileLight.dis();
        vboDisplace2.dis();
        vboLightPointUni.dis();
        depth.dis();
        ElementArrays.dispose();
    }

    @Override
    protected int pnewLayer(boolean keepLights, int pointSize) {
        if (keepLights) {
            vboLightAmbient.setNewButKeepLight();
            vboLightPoint.setNewButKeepLight();
            vboTileLight.setNewButKeepLight();
            vboLightPointUni.setNewButKeepLight();
        } else {
            vboLightAmbient.setNew();
            vboLightPoint.setNew();
            vboTileLight.setNew();
            vboLightPointUni.setNew();
        }
        vboParticles.setNew(pointSize);
        int i = vboTextured.setNew();
        vboDisplace2.setNew();
        vboShadows.setNewFinalOverride(i);
        depth.setNewFinalOverride(i);
        return i;
    }

    @Override
    protected int pnewFinalLightLayer(int pointSize) {
        vboLightAmbient.setNewFinal();
        vboLightPoint.setNewFinal();
        vboTileLight.setNewFinal();
        vboLightPointUni.setNewFinal();
        vboParticles.setNew(pointSize);
        int i = vboTextured.setNew();
        vboDisplace2.setNew();
        vboShadows.setNewFinalOverride(i);
        depth.setNewFinalOverride(i);
        return i;
    }

    @Override
    protected void pclear(int pointSize) {
        vboTextured.clear();
        vboShadows.clear();
        vboLightAmbient.clear();
        vboLightPoint.clear();
        vboTileLight.clear();
        vboParticles.clear(pointSize);
        vboDisplace2.clear();
        vboLightPointUni.clear();
        depth.clear();
    }

    @Override
    public final void renderShadow(TextureCoords t, int x1, int y1, int x2, int y2, int x3, int y3, int x4, int y4, byte d, byte depth) {
        if (!CORE.inMainMenu && shadowMinSpan > 0) {
            int spanX = Math.abs(x2 - x1) + Math.abs(x3 - x1);
            int spanY = Math.abs(y3 - y1) + Math.abs(y4 - y1);
            if (spanX < shadowMinSpan && spanY < shadowMinSpan) return;
        }
        vboShadows.render(t, x1, y1, x2, y2, x3, y3, x4, y4, d, depth);
    }

    @Override
    public final void renderSprite(TextureCoords t, TextureCoords to, int x1, int x2, int y1, int y2, COLOR color, OPACITY opacity) {
        vboTextured.render(t, to, x1, x2, y1, y2, color, opacity);
    }

    @Override
    public final void registerLight(LIGHT_POINT l, float x, float y, float z, int radius, int x1, int x2, int y1, int y2, byte ne, byte se, byte sw, byte nw, byte depth) {
        if (!CORE.inMainMenu && lightRadiusScale < 0.99f) {
            int nr = Math.max(24, (int) (radius * lightRadiusScale));
            int nx1 = Math.max(x1, (int) (x - nr));
            int nx2 = Math.min(x2, (int) (x + nr));
            int ny1 = Math.max(y1, (int) (y - nr));
            int ny2 = Math.min(y2, (int) (y + nr));
            if (nx2 <= nx1 || ny2 <= ny1) return;
            vboLightPoint.render(l, x, y, z, nr, nx1, nx2, ny1, ny2, ne, se, sw, nw, depth);
            return;
        }
        vboLightPoint.render(l, x, y, z, radius, x1, x2, y1, y2, ne, se, sw, nw, depth);
    }

    @Override
    public final void registerAmbient(LIGHT_AMBIENT l, int x1, int x2, int y1, int y2, byte depth) {
        vboLightAmbient.render(l, x1, x2, y1, y2, depth);
    }

    @Override
    public final void renderParticle(short x, short y, byte nx, byte ny, byte nz, byte nA, COLOR color, OPACITY opacity) {
        if (!CORE.inMainMenu && particleStep > 1) {
            if ((particleCounter++ % particleStep) != 0) return;
        }
        vboParticles.render(x, y, nx, ny, nz, nA, color, opacity);
    }

    @Override
    public void pflush(int pointSize) {
        fbo.bindDiffAndNorForTarget();
        vboParticles.flush(pointSize);
        vboTextured.flush();
        vboDisplace2.flush();
        depth.flush();
        vboShadows.flush();

        fbo.bindLightTextureForTarget();
        vboLightAmbient.flush();
        vboLightPoint.flush();
        vboLightPointUni.flush();
        vboTileLight.flush();

        fbo.blitTexture();
        glUseProgram(0);
    }

    @Override
    public void renderTilelight(int x1, int y1, int dim, byte nw, byte ne, byte se, byte sw) {
        vboTileLight.render(x1, y1, dim, nw, ne, se, sw);
    }

    @Override
    public void setTileLight(LIGHT_AMBIENT l, byte depth) {
        vboTileLight.setLight((float) l.r(), (float) l.g(), (float) l.b(), l.x(), l.y(), l.z(), depth);
    }

    @Override
    public void renderPointlight(int x, int y, int z, int radius) {
        if (!CORE.inMainMenu && lightRadiusScale < 0.99f) {
            radius = Math.max(20, (int) (radius * lightRadiusScale));
        }
        vboLightPointUni.render((short) x, (short) y, (short) z, (short) radius);
    }

    @Override
    public void setPointLight(LIGHT_POINT l, byte depth) {
        vboLightPointUni.setLight(l.getRadius(), l.getRed(), l.getGreen(), l.getBlue(), l.getFalloff(), depth);
    }

    @Override
    public void renderDisplace(float tx1, float ty1, float dx1, float dy1, int w, int h, double scale, int x1, int x2, int y1, int y2, COLOR color, OPACITY opacity) {
        if (!CORE.inMainMenu && displaceMinSpan > 0) {
            if (Math.abs(x2 - x1) < displaceMinSpan && Math.abs(y2 - y1) < displaceMinSpan) return;
        }
        vboDisplace2.render(tx1, ty1, dx1, dy1, w, h, scale, x1, x2, y1, y2, color, opacity);
    }

    @Override
    public void psetMaxDepth(int x1, int x2, int y1, int y2, TextureCoords stencil, int depth) {
        this.depth.render(stencil, x1, y1, x2, y2, depth);
    }
}

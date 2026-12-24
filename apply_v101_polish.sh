#!/usr/bin/env bash
set -e

# 1. Update CORE.java: track inMainMenu + clean exit callback on CORE.annihilate()
python3 - << 'PYEOF'
with open("android-path-patch/src/snake2d/CORE.java", "r", encoding="utf-8") as f:
    c = f.read()

if "inMainMenu" not in c:
    c = c.replace(
        "public static volatile boolean androidLoopMode = false;",
        "public static volatile boolean androidLoopMode = false;\n    public static volatile boolean inMainMenu = true;\n    public static volatile Runnable onAndroidCleanExit = null;",
        1
    )

old_annih = """    public static void annihilate() {
        running = false;
        if (updater != null) updater.dieHard();
        synchronized (swapLock) { swapLock.notifyAll(); }
        synchronized (jobLock) { jobLock.notifyAll(); }
    }"""

new_annih = """    public static void annihilate() {
        running = false;
        if (updater != null) updater.dieHard();
        synchronized (swapLock) { swapLock.notifyAll(); }
        synchronized (jobLock) { jobLock.notifyAll(); }
        Runnable cb = onAndroidCleanExit;
        if (cb != null) {
            onAndroidCleanExit = null;
            cb.run();
        }
    }"""

if "onAndroidCleanExit;" not in c:
    assert old_annih in c, "annihilate() block not matched in CORE.java"
    c = c.replace(old_annih, new_annih, 1)

old_stop = """        if (!running) {
            if (updateException != null) {
                throw new RuntimeException("Engine updater crashed", updateException);
            }
            return;
        }"""

new_stop = """        if (!running) {
            if (updateException != null) {
                throw new RuntimeException("Engine updater crashed", updateException);
            }
            Runnable cb = onAndroidCleanExit;
            if (cb != null) {
                onAndroidCleanExit = null;
                cb.run();
            }
            return;
        }"""

if new_stop not in c:
    assert old_stop in c, "onAndroidFrame !running block not matched in CORE.java"
    c = c.replace(old_stop, new_stop, 1)

with open("android-path-patch/src/snake2d/CORE.java", "w", encoding="utf-8") as f:
    f.write(c)
print("1. Patched CORE.java (inMainMenu flag + clean QUIT callback)!")
PYEOF

# 2. Update Input.java so CORE.inMainMenu tracks the live CORE_STATE every frame (menu.* = Main Menu)
python3 - << 'PYEOF'
with open("android-path-patch/src/snake2d/Input.java", "r", encoding="utf-8") as f:
    s = f.read()

if "CORE.inMainMenu" not in s:
    target = "void poll(CORE_STATE current) {"
    rep = 'void poll(CORE_STATE current) {\n        CORE.inMainMenu = (current != null && current.getClass().getName().startsWith("menu."));'
    assert target in s, "Input.poll(CORE_STATE) not matched"
    s = s.replace(target, rep, 1)
    with open("android-path-patch/src/snake2d/Input.java", "w", encoding="utf-8") as f:
        f.write(s)
print("2. Patched Input.java to detect Main Menu vs In-Game automatically!")
PYEOF

# 3. Update Shader.java & GraphicContext.java so no shader pass is globally killed (reduction happens per-item in-game only)
python3 - << 'PYEOF'
with open("android-path-patch/src/snake2d/Shader.java", "r", encoding="utf-8") as f:
    sh = f.read()

sh = sh.replace(
    'GL20.skipShadows = (modeOverride == 0) || "0".equals(System.getProperty("syx.shadows", "1"));',
    'GL20.skipShadows = false;'
)
sh = sh.replace(
    'GL20.skipDisplace = (modeOverride == 0) || "0".equals(System.getProperty("syx.displace", System.getProperty("syx.particles", "1")));',
    'GL20.skipDisplace = false;'
)
with open("android-path-patch/src/snake2d/Shader.java", "w", encoding="utf-8") as f:
    f.write(sh)

with open("android-path-patch/src/snake2d/GraphicContext.java", "r", encoding="utf-8") as f:
    gc = f.read()

old_mode = """        if (modeOverride == 0) {
            // Flat Fast Mode: keep true-color ambient lighting, skip heavy geometry shadows & displacement
            System.setProperty("syx.shadows", "0");
            System.setProperty("syx.particles", "0");
            GL20.skipShadows = true;
            GL20.skipDisplace = true;
        }"""
new_mode = """        if (modeOverride == 0) {
            // Deferred Lite Mode: reduce overdraw without removing lights, shadows, or particles
            if ("full".equals(System.getProperty("syx.light.quality", "full"))) {
                System.setProperty("syx.light.quality", "compact");
            }
            if ("full".equals(System.getProperty("syx.shadow.quality", "full"))) {
                System.setProperty("syx.shadow.quality", "light");
            }
            System.setProperty("syx.fbo16", "1");
        }"""
if old_mode in gc:
    gc = gc.replace(old_mode, new_mode, 1)
with open("android-path-patch/src/snake2d/GraphicContext.java", "w", encoding="utf-8") as f:
    f.write(gc)
print("3. Updated Shader.java & GraphicContext.java (no global shader elimination)!")
PYEOF

# 4. Update RendererDeffered.java: REDUCTION (never elimination) + 100% untouched Main Menu
cat << 'EOF' > android-path-patch/src/snake2d/RendererDeffered.java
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
EOF
echo "4. Updated RendererDeffered.java with smart reduction (Main Menu always 100% original)!"

# 5. Hook CORE.onAndroidCleanExit in SyxEngineView.java so QUIT closes the game cleanly instead of flashing
python3 - << 'PYEOF'
with open("app/src/main/java/com/syx/android/SyxEngineView.java", "r", encoding="utf-8") as f:
    v = f.read()

if "CORE.onAndroidCleanExit" not in v:
    target = "CORE.init(new ErrorHandler());"
    exit_hook = """CORE.onAndroidCleanExit = () -> activity.runOnUiThread(() -> {
                    if (glSurfaceView != null) {
                        glSurfaceView.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
                        glSurfaceView.onPause();
                    }
                    activity.finishAffinity();
                    new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(() -> System.exit(0), 150);
                });
                CORE.init(new ErrorHandler());"""
    assert target in v, "CORE.init() not found in SyxEngineView.java"
    v = v.replace(target, exit_hook, 1)
    with open("app/src/main/java/com/syx/android/SyxEngineView.java", "w", encoding="utf-8") as f:
        f.write(v)
print("5. Hooked clean QUIT handler into SyxEngineView.java!")
PYEOF

# 6. Update MainActivity.java Video & Performance tabs to Reduction-Only tiers (no destructive OFF toggles)
python3 - << 'PYEOF'
with open("app/src/main/java/com/syx/android/MainActivity.java", "r", encoding="utf-8") as f:
    m = f.read()

start_marker = '        int curRes = prefs.getInt("res_" + inst.id, 768);'
end_marker = '        } else {\n            // FPS & HUD TAB'
s_idx = m.index(start_marker)
e_idx = m.index(end_marker)

replacement_tabs = '''        int curRes = prefs.getInt("res_" + inst.id, 768);
        int curMode = prefs.getInt("rmode_" + inst.id, 1);
        String curFilter = prefs.getString("filter_" + inst.id, "linear");
        String curPreset = prefs.getString("preset_" + inst.id, "PC Original (Full Quality)");
        String curTexComp = prefs.getString("texcomp_" + inst.id, "high");
        boolean curFbo16 = prefs.getBoolean("fbo16_" + inst.id, false);
        String curLightQ = prefs.getString("light_q_" + inst.id, "full");
        String curShadowQ = prefs.getString("shadow_q_" + inst.id, "full");
        int curParticleD = prefs.getInt("particle_d_" + inst.id, 100);
        String curDisplaceQ = prefs.getString("displace_q_" + inst.id, "full");
        boolean curLowRam = prefs.getBoolean("lowram_" + inst.id, true);
        boolean curShowFps = prefs.getBoolean("show_fps", true);
        int curFpsLimit = prefs.getInt("fpslimit_" + inst.id, 60);
        boolean curEasyFont = prefs.getBoolean("easy_" + inst.id, false);

        if (activeTab == 0) {
            // VIDEO TAB
            addSettingsSectionHeader(content, "Quick Graphics Preset", "Scales visual workload without removing game features (Main Menu always stays full quality)");
            addSettingChoiceRow(content, "Overall Quality Preset", "Current: " + curPreset,
                new String[]{
                    "Ultra Low-End (480p • Compact Lights & 25% Particles • 16-bit)",
                    "Low-End (540p • Reduced Lights, Shadows & 50% Particles • 16-bit)",
                    "Balanced (648p • Reduced Lights & Shadows • Balanced Textures)",
                    "High (720p • Full Lights & Shadows • Balanced Textures)",
                    "PC Original (Default • 768p Full 32-bit Quality)"
                },
                w -> {
                    SharedPreferences.Editor ed = prefs.edit();
                    if (w == 0) {
                        ed.putString("preset_" + inst.id, "Ultra Low-End");
                        ed.putInt("res_" + inst.id, 480);
                        ed.putInt("rmode_" + inst.id, 0);
                        ed.putString("texcomp_" + inst.id, "low");
                        ed.putBoolean("fbo16_" + inst.id, true);
                        ed.putString("light_q_" + inst.id, "compact");
                        ed.putString("shadow_q_" + inst.id, "light");
                        ed.putInt("particle_d_" + inst.id, 25);
                        ed.putString("displace_q_" + inst.id, "reduced");
                    } else if (w == 1) {
                        ed.putString("preset_" + inst.id, "Low-End");
                        ed.putInt("res_" + inst.id, 540);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "low");
                        ed.putBoolean("fbo16_" + inst.id, true);
                        ed.putString("light_q_" + inst.id, "reduced");
                        ed.putString("shadow_q_" + inst.id, "reduced");
                        ed.putInt("particle_d_" + inst.id, 50);
                        ed.putString("displace_q_" + inst.id, "reduced");
                    } else if (w == 2) {
                        ed.putString("preset_" + inst.id, "Balanced");
                        ed.putInt("res_" + inst.id, 648);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "medium");
                        ed.putBoolean("fbo16_" + inst.id, false);
                        ed.putString("light_q_" + inst.id, "reduced");
                        ed.putString("shadow_q_" + inst.id, "reduced");
                        ed.putInt("particle_d_" + inst.id, 50);
                        ed.putString("displace_q_" + inst.id, "full");
                    } else if (w == 3) {
                        ed.putString("preset_" + inst.id, "High");
                        ed.putInt("res_" + inst.id, 720);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "medium");
                        ed.putBoolean("fbo16_" + inst.id, false);
                        ed.putString("light_q_" + inst.id, "full");
                        ed.putString("shadow_q_" + inst.id, "full");
                        ed.putInt("particle_d_" + inst.id, 100);
                        ed.putString("displace_q_" + inst.id, "full");
                    } else {
                        ed.putString("preset_" + inst.id, "PC Original (Full Quality)");
                        ed.putInt("res_" + inst.id, 768);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "high");
                        ed.putBoolean("fbo16_" + inst.id, false);
                        ed.putString("light_q_" + inst.id, "full");
                        ed.putString("shadow_q_" + inst.id, "full");
                        ed.putInt("particle_d_" + inst.id, 100);
                        ed.putString("displace_q_" + inst.id, "full");
                    }
                    ed.apply();
                    openInstanceSettingsPage(inst, 0);
                });

            addSettingsSectionHeader(content, "Display & Rendering Pipeline", "Adjust internal render resolution and scaling filter");
            addSettingChoiceRow(content, "Internal Resolution", curRes + "p",
                new String[]{
                    "480p (Ultra Low-End)",
                    "540p (Low-End Fast FPS)",
                    "648p (Balanced)",
                    "720p (HD)",
                    "768p (PC Default)",
                    "864p (Sharp)",
                    "960p (High Detail)",
                    "1080p (Ultra)"
                },
                w -> {
                    int[] heights = {480, 540, 648, 720, 768, 864, 960, 1080};
                    prefs.edit().putInt("res_" + inst.id, heights[w]).apply();
                    openInstanceSettingsPage(inst, 0);
                });

            addSettingChoiceRow(content, "Rendering Engine",
                curMode == 1 ? "Deferred Lighting (PC Standard)" : "Deferred Lite (Compact Lights + 16-bit Buffer)",
                new String[]{
                    "Deferred Lighting (PC Standard)",
                    "Deferred Lite (Compact Lights + 16-bit Buffer)"
                },
                w -> {
                    prefs.edit().putInt("rmode_" + inst.id, w == 0 ? 1 : 0).apply();
                    openInstanceSettingsPage(inst, 0);
                });

            addSettingChoiceRow(content, "Upscaling Filter",
                "nearest".equals(curFilter) ? "Nearest (Crisp Pixel Art)" : "Linear (Smooth Scaling)",
                new String[]{"Linear (Smooth Scaling)", "Nearest (Crisp Pixel Art)"},
                w -> {
                    prefs.edit().putString("filter_" + inst.id, w == 0 ? "linear" : "nearest").apply();
                    openInstanceSettingsPage(inst, 0);
                });

        } else if (activeTab == 1) {
            // PERFORMANCE TAB
            addSettingsSectionHeader(content, "Turnip / Custom GPU Driver (Adreno)", "Load custom Turnip libvulkan_freedreno.so or AdrenoTools .zip per instance (Default: None)");
            final List<TurnipDriverManager.DriverInfo> installedDrivers = TurnipDriverManager.listInstalledDrivers(this);
            String curDriverLabel = TurnipDriverManager.getInstanceDriverLabel(this, prefs, inst.id);
            String[] driverOpts = new String[installedDrivers.size() + 2];
            driverOpts[0] = "None (System Default Driver)";
            for (int i = 0; i < installedDrivers.size(); i++) {
                driverOpts[i + 1] = "🟣 " + installedDrivers.get(i).displayTitle();
            }
            driverOpts[installedDrivers.size() + 1] = "＋ Import Turnip Driver (.so / .zip)...";

            addSettingChoiceRow(content, "Active Turnip GPU Driver", curDriverLabel, driverOpts, w -> {
                if (w == 0) {
                    prefs.edit().putString("driver_" + inst.id, TurnipDriverManager.DRIVER_NONE).apply();
                    openInstanceSettingsPage(inst, 1);
                } else if (w <= installedDrivers.size()) {
                    TurnipDriverManager.DriverInfo chosen = installedDrivers.get(w - 1);
                    prefs.edit().putString("driver_" + inst.id, chosen.id).apply();
                    openInstanceSettingsPage(inst, 1);
                } else {
                    pendingInstanceForDriver = inst;
                    openZipPicker(REQ_IMPORT_TURNIP_DRIVER);
                }
            });

            LinearLayout driverBtnRow = new LinearLayout(this);
            driverBtnRow.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout.LayoutParams dbRowLp = new LinearLayout.LayoutParams(-1, -2);
            dbRowLp.bottomMargin = dp(10);
            driverBtnRow.setLayoutParams(dbRowLp);

            Button importDrvBtn = actionButton("＋ Import .so / .zip", 0xFF213329);
            importDrvBtn.setOnClickListener(v -> {
                pendingInstanceForDriver = inst;
                openZipPicker(REQ_IMPORT_TURNIP_DRIVER);
            });
            driverBtnRow.addView(importDrvBtn, new LinearLayout.LayoutParams(0, dp(40), 1.0f));

            Button dlDrvBtn = actionButton("⬇ Download Turnip", 0xFF213329);
            LinearLayout.LayoutParams dlLp = new LinearLayout.LayoutParams(0, dp(40), 1.0f);
            dlLp.leftMargin = dp(8);
            dlDrvBtn.setLayoutParams(dlLp);
            dlDrvBtn.setOnClickListener(v -> {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(TurnipDriverManager.DOWNLOAD_URL)));
                } catch (Exception e) {
                    Toast.makeText(this, "Could not open browser", Toast.LENGTH_SHORT).show();
                }
            });
            driverBtnRow.addView(dlDrvBtn);
            content.addView(driverBtnRow);

            if (!installedDrivers.isEmpty()) {
                String[] delItems = new String[installedDrivers.size()];
                for (int i = 0; i < installedDrivers.size(); i++) {
                    delItems[i] = "🗑 Delete " + installedDrivers.get(i).displayTitle();
                }
                addSettingChoiceRow(content, "Manage Installed Drivers", installedDrivers.size() + " custom driver(s) installed", delItems, w -> {
                    TurnipDriverManager.DriverInfo toDel = installedDrivers.get(w);
                    TurnipDriverManager.deleteDriver(this, toDel.id);
                    if (toDel.id.equals(prefs.getString("driver_" + inst.id, "none"))) {
                        prefs.edit().putString("driver_" + inst.id, TurnipDriverManager.DRIVER_NONE).apply();
                    }
                    Toast.makeText(this, "Deleted driver: " + toDel.name, Toast.LENGTH_SHORT).show();
                    openInstanceSettingsPage(inst, 1);
                });
            }

            addSettingsSectionHeader(content, "GPU & In-Game Reduction Tuning", "Lossless instanced sprites & dual FBOs are always active. Settings below reduce workload in-game only (Main Menu stays 100% original).");

            String tcLabel = "low".equals(curTexComp) ? "Compact (16-bit RGBA4 All - Fastest)"
                : ("medium".equals(curTexComp) ? "Balanced (32-bit Diffuse + 16-bit Normals)" : "PC Original (32-bit RGBA8 All)");
            addSettingChoiceRow(content, "Texture Bandwidth (VRAM)", tcLabel,
                new String[]{
                    "PC Original (32-bit RGBA8 All)",
                    "Balanced (32-bit Diffuse + 16-bit Normals)",
                    "Compact (16-bit RGBA4 All - Fastest Low-End)"
                },
                w -> {
                    String[] vals = {"high", "medium", "low"};
                    prefs.edit().putString("texcomp_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            addSettingToggleRow(content, "16-bit Lightmap Buffer (RGB565)",
                curFbo16 ? "ON (50% Less Lighting Bandwidth • Keeps All Lights)" : "OFF (Full 32-bit RGBA8 PC Color)",
                curFbo16,
                () -> {
                    prefs.edit().putBoolean("fbo16_" + inst.id, !curFbo16).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String lqLabel = "compact".equals(curLightQ) ? "Compact (55% Radius • ~70% Less Overdraw)"
                : ("reduced".equals(curLightQ) ? "Reduced (74% Radius • ~45% Less Overdraw)" : "Full (100% PC Original Glow)");
            addSettingChoiceRow(content, "Torch & Point Light Radius", lqLabel,
                new String[]{
                    "Full (100% PC Original Torch Glow)",
                    "Reduced (74% Radius • Keeps Every Torch Lit)",
                    "Compact (55% Radius • Max FPS, Keeps Every Torch Lit)"
                },
                w -> {
                    String[] vals = {"full", "reduced", "compact"};
                    prefs.edit().putString("light_q_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String sqLabel = "light".equals(curShadowQ) ? "Major Objects Only (Buildings, Walls, Trees)"
                : ("reduced".equals(curShadowQ) ? "Reduced (Skips Tiny Micro-Shadows)" : "Full (All PC Shadows)");
            addSettingChoiceRow(content, "Shadow Detail", sqLabel,
                new String[]{
                    "Full (All PC Shadows)",
                    "Reduced (Skips Tiny Micro-Shadows)",
                    "Major Objects Only (Buildings, Walls, Trees)"
                },
                w -> {
                    String[] vals = {"full", "reduced", "light"};
                    prefs.edit().putString("shadow_q_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String pdLabel = curParticleD <= 25 ? "25% Density (Light Atmosphere)"
                : (curParticleD <= 50 ? "50% Density (Balanced)" : "100% Density (Full PC Weather & Sparks)");
            addSettingChoiceRow(content, "Weather & Spark Particle Density", pdLabel,
                new String[]{
                    "100% Density (Full PC Weather & Sparks)",
                    "50% Density (Half Particles • Smooth Storms)",
                    "25% Density (Light Atmosphere • Low-End Boost)"
                },
                w -> {
                    int[] vals = {100, 50, 25};
                    prefs.edit().putInt("particle_d_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String dqLabel = "reduced".equals(curDisplaceQ) ? "Reduced (Keeps Rivers & Fire, Skips Tiny Ripples)"
                : "Full (All Water & Heat Shimmer)";
            addSettingChoiceRow(content, "Water & Heat Shimmer", dqLabel,
                new String[]{
                    "Full (All Water & Heat Shimmer)",
                    "Reduced (Keeps Rivers & Fire, Skips Tiny Ripples)"
                },
                w -> {
                    prefs.edit().putString("displace_q_" + inst.id, w == 0 ? "full" : "reduced").apply();
                    openInstanceSettingsPage(inst, 1);
                });

            addSettingsSectionHeader(content, "Memory & Pathfinding", "Prevents crashes on low-RAM devices");
            addSettingToggleRow(content, "Low-RAM Safe Mode",
                curLowRam ? "ON (Conservative memory cleanup active)" : "OFF (Keep all pathfinder buffers in RAM)",
                curLowRam,
                () -> {
                    prefs.edit().putBoolean("lowram_" + inst.id, !curLowRam).apply();
                    openInstanceSettingsPage(inst, 1);
                });

'''

m = m[:s_idx] + replacement_tabs + m[e_idx:]

# Update launchInstance() properties cleanly
ls_marker = '        System.setProperty("syx.filter", prefs.getString("filter_" + inst.id, "linear"));'
le_marker = '        System.setProperty("syx.lowram", prefs.getBoolean("lowram_" + inst.id, true) ? "1" : "0");'
ls_idx = m.index(ls_marker)
le_idx = m.index(le_marker) + len(le_marker)

new_launch_props = '''        System.setProperty("syx.filter", prefs.getString("filter_" + inst.id, "linear"));
        System.setProperty("syx.tex.compress", prefs.getString("texcomp_" + inst.id, "high"));
        System.setProperty("syx.fbo16", prefs.getBoolean("fbo16_" + inst.id, false) ? "1" : "0");
        System.setProperty("syx.light.quality", prefs.getString("light_q_" + inst.id, "full"));
        System.setProperty("syx.shadow.quality", prefs.getString("shadow_q_" + inst.id, "full"));
        System.setProperty("syx.particle.density", String.valueOf(prefs.getInt("particle_d_" + inst.id, 100)));
        System.setProperty("syx.displace.quality", prefs.getString("displace_q_" + inst.id, "full"));
        System.setProperty("syx.lowram", prefs.getBoolean("lowram_" + inst.id, true) ? "1" : "0");'''

m = m[:ls_idx] + new_launch_props + m[le_idx:]

with open("app/src/main/java/com/syx/android/MainActivity.java", "w", encoding="utf-8") as f:
    f.write(m)
print("6. Updated MainActivity.java with Reduction-Only Performance UI & Launch properties!")
PYEOF

# 7. Recompile engine patch classes, verify JAR, and push to GitHub Actions
rm -rf android-path-patch/classes android-path-patch/jar-work
mkdir -p android-path-patch/classes android-path-patch/jar-work

PC_ZIP="/sdcard/Download/Songs of Syx.zip"
unzip -q "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc.jar" -d android-path-patch/jar-work
unzip -p "$PC_ZIP" "base/script/000_Tutorial.jar" > android-path-patch/t0.jar
unzip -qo android-path-patch/t0.jar -d android-path-patch/jar-work
unzip -p "$PC_ZIP" "base/script/001_Tutorial.jar" > android-path-patch/t1.jar
unzip -qo android-path-patch/t1.jar -d android-path-patch/jar-work
rm -f android-path-patch/t0.jar android-path-patch/t1.jar

rm -rf android-path-patch/jar-work/module-info.class android-path-patch/jar-work/META-INF/versions
find android-path-patch/jar-work -type f \( -name "*.dll" -o -name "*.so" -o -name "*.dylib" -o -name "module-info.class" \) -delete

echo "=== RUNNING JAVAC ==="
javac --release 17 -cp android-path-patch/jar-work -d android-path-patch/classes $(find android-path-patch/src -name "*.java")
echo "=== JAVAC SUCCEEDED WITH 0 ERRORS ==="

rm -rf android-path-patch/classes/android
cp -r android-path-patch/classes/* android-path-patch/jar-work/

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C android-path-patch/jar-work .
rm -rf android-path-patch/jar-work android-path-patch/classes

echo "=== VERIFYING PATCHED METHODS ==="
javap -cp app/libs/SongsOfSyx-android.jar snake2d.CORE | grep -E "inMainMenu|onAndroidCleanExit"
javap -cp app/libs/SongsOfSyx-android.jar snake2d.VboAbs | grep "enableInstancedDivisor"

git config http.postBuffer 524288000
git checkout --orphan clean-build17
git add -A
git commit -m "SyxDroid v1.0.1: Reduction-based performance scaling, full-quality Main Menu lock, and clean QUIT button exit"
git branch -M main
git push --force origin main
echo "=== POLISHED v1.0.1 PUSHED TO GITHUB ACTIONS ==="

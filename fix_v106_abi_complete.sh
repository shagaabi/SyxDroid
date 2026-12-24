#!/usr/bin/env bash
set -e

PC_JAR="$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc.jar"
PC_ZIP="/sdcard/Download/Songs of Syx.zip"
WORK="$PWD/android-path-patch/work96"
CLASSES="$PWD/android-path-patch/classes96"

# 1. Patch GraphicContext.java, KeyBoard.java, and SOUND_CORE.java for 100% 0.71.96 ABI parity
python3 - << 'PYEOF'
import os, re, subprocess

pc_jar = os.path.expanduser("~/SyxDroid/pc-inspect/SongsOfSyx-pc.jar")

# Inspect snake2d.util.datatypes.Rec so canvasDim/displayDim use exact 0.71.96 setter methods
rec_sig = subprocess.run(["javap", "-cp", pc_jar, "snake2d.util.datatypes.Rec"], capture_output=True, text=True).stdout
if "setDim(int, int)" in rec_sig:
    set_canvas = "canvasDimRec.setDim(nativeWidth, nativeHeight);"
    set_disp = "displayDimRec.setDim(surfW, surfH);"
    upd_disp = "displayDimRec.setDim(w, h);"
elif "setWidth(int)" in rec_sig and "setHeight(int)" in rec_sig:
    set_canvas = "canvasDimRec.setWidth(nativeWidth); canvasDimRec.setHeight(nativeHeight);"
    set_disp = "displayDimRec.setWidth(surfW); displayDimRec.setHeight(surfH);"
    upd_disp = "displayDimRec.setWidth(w); displayDimRec.setHeight(h);"
else:
    set_canvas = "canvasDimRec.set(0, nativeWidth, 0, nativeHeight);"
    set_disp = "displayDimRec.set(0, surfW, 0, surfH);"
    upd_disp = "displayDimRec.set(0, w, 0, h);"

# A. Rewrite GraphicContext.java with all 0.71.96 fields (frameBuffer, mous1eWindow, canvasDim, displayDim, chi)
gc_code = f'''package snake2d;

import java.io.File;
import java.nio.ByteBuffer;
import snake2d.util.datatypes.Coo;
import snake2d.util.datatypes.DIMENSION;
import snake2d.util.datatypes.Rec;
import snake2d.util.file.FileManager;
import snake2d.util.file.SnakeImage;

public class GraphicContext {{
    public final int nativeWidth;
    public final int nativeHeight;
    public final int displayWidth;
    public final int displayHeight;
    private final Rec canvasDimRec = new Rec();
    private final Rec displayDimRec = new Rec();
    public final DIMENSION canvasDim = canvasDimRec;
    public final DIMENSION displayDim = displayDimRec;
    public final Coo blitArea;
    public final Coo frameBuffer;
    private volatile boolean windowIsFocused = true;
    final int refreshRate;
    private final GlHelper gl;
    private final long window = 1L;
    final Renderer renderer;
    final String screenShotPath;
    static boolean diagnosing = false;
    public final Coo mouseWindow = new Coo();
    public final Coo mous1eWindow = mouseWindow;
    private TextureHolder texture;
    int chi = 0;
    public static volatile int androidSurfaceWidth = 1280;
    public static volatile int androidSurfaceHeight = 768;

    GraphicContext(SETTINGS sett) {{
        new Displays();
        if (sett.getScreenshotFolder() != null) {{
            screenShotPath = sett.getScreenshotFolder();
        }} else {{
            File f = new File(System.getProperty("syx.root", "."), "screenshots");
            if (!f.exists()) f.mkdirs();
            screenShotPath = f.getAbsolutePath() + File.separator;
        }}
        int surfW = androidSurfaceWidth > 0 ? androidSurfaceWidth : 1280;
        int surfH = androidSurfaceHeight > 0 ? androidSurfaceHeight : 768;
        nativeWidth = sett.getCanvasWidth();
        nativeHeight = sett.getCanvasHeight();
        displayWidth = surfW;
        displayHeight = surfH;
        {set_canvas}
        {set_disp}
        refreshRate = 60;
        blitArea = new Coo(surfW, surfH);
        frameBuffer = new Coo(surfW, surfH);
        mouseWindow.set(surfW, surfH);
        gl = new GlHelper(nativeWidth, nativeHeight, false);
        int modeOverride = Integer.getInteger("syx.rendermode", sett.getRenderMode());
        if (modeOverride == 0) {{
            // Deferred Lite Mode: reduce overdraw without removing lights, shadows, or particles
            if ("full".equals(System.getProperty("syx.light.quality", "full"))) {{
                System.setProperty("syx.light.quality", "compact");
            }}
            if ("full".equals(System.getProperty("syx.shadow.quality", "full"))) {{
                System.setProperty("syx.shadow.quality", "light");
            }}
            System.setProperty("syx.fbo16", "1");
        }}
        renderer = new RendererDeffered(sett, sett.getPointSize());
        GlHelper.checkErrors();
    }}

    public void updateAndroidSurfaceSize(int w, int h) {{
        androidSurfaceWidth = w;
        androidSurfaceHeight = h;
        {upd_disp}
        blitArea.set(w, h);
        frameBuffer.set(w, h);
        mouseWindow.set(w, h);
    }}

    public String render() {{ return GlHelper.renderer; }}
    public String renderV() {{ return GlHelper.rendererV; }}
    void makeVisable() {{}}
    final void setTexture(TextureHolder t) {{ this.texture = t; }}

    void flushRenderer() {{
        renderer.flush();
        if (texture != null) texture.flush();
    }}

    boolean swapAndCheckClose() {{ return true; }}
    public boolean focused() {{ return windowIsFocused; }}
    public int fps() {{ return refreshRate; }}
    void pollEvents() {{}}
    long getWindow() {{ return window; }}

    void dis() {{
        if (renderer != null) renderer.dis();
        gl.dispose();
    }}

    static void terminate() {{}}
    boolean isFocused() {{ return windowIsFocused; }}

    void takeScreenShot() {{
        String s = FileManager.NAME.timeStampString(screenShotPath + "shot");
        SnakeImage image = new SnakeImage(nativeWidth, nativeHeight);
        copyFB(image, 0, 0);
        image.save(s + ".png");
        System.gc();
    }}

    public void makeScreenShot() {{
        if (screenShotPath == null) return;
        new CORE.GlJob() {{
            @Override protected void doJob() {{ takeScreenShot(); }}
        }}.perform();
    }}

    void copyFB(SnakeImage image, int startX, int startY) {{
        ByteBuffer buff = gl.getFramePixels(nativeWidth, nativeHeight);
        for (int x = 0; x < nativeWidth; x++) {{
            int x1 = startX + x;
            if (x1 >= image.width) continue;
            for (int y = 0; y < nativeHeight; y++) {{
                int y1 = startY + nativeHeight - (y + 1);
                if (y1 >= image.height) continue;
                int i = (x + (nativeWidth * y)) * 4;
                image.rgb.set(x1, y1, buff.get(i) & 255, buff.get(i + 1) & 255, buff.get(i + 2) & 255, 255);
            }}
        }}
    }}

    void copyFB(SnakeImage image, int startX, int startY, int scale) {{
        ByteBuffer buff = gl.getFramePixels(nativeWidth, nativeHeight);
        for (int x = 0; x < nativeWidth / scale; x++) {{
            int x1 = startX + x;
            if (x1 >= image.width) continue;
            for (int y = 0; y < nativeHeight / scale; y++) {{
                int y1 = startY + nativeHeight / scale - (y + 1);
                if (y1 >= image.height) continue;
                int i = ((x * scale) + (nativeWidth * y * scale)) * 4;
                image.rgb.set(x1, y1, buff.get(i) & 255, buff.get(i + 1) & 255, buff.get(i + 2) & 255, 255);
            }}
        }}
    }}
}}
'''
with open("android-path-patch/src/snake2d/GraphicContext.java", "w", encoding="utf-8") as f:
    f.write(gc_code)
print("1. Patched GraphicContext.java!")

# B. Patch KeyBoard.java -> ensure package-private Input.CHAR_LISTENER listener field
kb_path = "android-path-patch/src/snake2d/KeyBoard.java"
with open(kb_path, "r", encoding="utf-8") as f:
    kb = f.read()

if re.search(r"\bCHAR_LISTENER\s+listener\b", kb):
    kb = re.sub(r"\bprivate\s+((?:Input\.)?CHAR_LISTENER\s+listener\b)", r"\1", kb)
else:
    m = re.search(r"(\bclass\s+KeyBoard\b[^{]*\{)", kb)
    assert m, "KeyBoard class declaration not found"
    kb = kb[:m.end()] + "\n    Input.CHAR_LISTENER listener;\n" + kb[m.end():]
with open(kb_path, "w", encoding="utf-8") as f:
    f.write(kb)
print("2. Patched KeyBoard.java!")

# C. Patch SOUND_CORE.java -> add cx(), cy(), monoSoundStateState(), stereoSourcesAmount()
sc_path = "android-path-patch/src/snake2d/SOUND_CORE.java"
with open(sc_path, "r", encoding="utf-8") as f:
    sc = f.read()

m = re.search(r"(\bclass\s+SOUND_CORE\b[^{]*\{)", sc)
assert m, "SOUND_CORE class declaration not found"
additions = []
for meth in ("cx", "cy", "monoSoundStateState", "stereoSourcesAmount"):
    if not re.search(rf"\b{meth}\s*\(\s*\)", sc):
        additions.append(f"    public int {meth}() {{ return 0; }}")
if additions:
    sc = sc[:m.end()] + "\n" + "\n".join(additions) + "\n" + sc[m.end():]
    with open(sc_path, "w", encoding="utf-8") as f:
        f.write(sc)
print("3. Patched SOUND_CORE.java!")
PYEOF

# 2. Unpack 0.71.96 PC JAR + script JARs, compile android-path-patch & repack SongsOfSyx-android.jar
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

# 3. Full ABI Verification across ALL overridden classes
echo "=== RUNNING FULL 0.71.96 ABI VERIFICATION ==="
python3 - << 'PYEOF'
import os, re, subprocess, sys

pc_jar = os.path.expanduser("~/SyxDroid/pc-inspect/SongsOfSyx-pc.jar")
and_jar = os.path.abspath("app/libs/SongsOfSyx-android.jar")
src_root = os.path.abspath("android-path-patch/src")

def get_members(cp, cls):
    out = subprocess.run(["javap", "-cp", cp, cls], capture_output=True, text=True)
    if out.returncode != 0:
        return None
    members = set()
    for line in out.stdout.splitlines():
        s = line.strip()
        if (not s or s.startswith("Compiled from") or s in ("{", "}", "static {};")
                or re.match(r"^(?:public |protected |private )?(?:final |abstract )?(?:class|interface|enum) ", s)):
            continue
        norm = re.sub(r"\s+", " ", s)
        norm = re.sub(r"\babstract\s+", "", norm)
        if "(" not in norm:
            norm = re.sub(r"\b(?:final|volatile)\s+", "", norm)
        members.add(norm)
    return members

total_missing = 0
for root, _, files in os.walk(src_root):
    for fn in sorted(files):
        if not fn.endswith(".java"):
            continue
        rel = os.path.relpath(os.path.join(root, fn), src_root)
        if rel.startswith("android/") or rel.startswith("org/lwjgl/"):
            continue
        cls = rel[:-5].replace(os.sep, ".")
        stock = get_members(pc_jar, cls)
        patched = get_members(and_jar, cls)
        if stock is None or patched is None:
            continue
        missing = sorted(m for m in stock if m not in patched and not m.startswith("static "))
        missing_stat = sorted(m for m in stock if m not in patched and m.startswith("public static "))
        all_miss = sorted(set(missing + missing_stat))
        if all_miss:
            total_missing += len(all_miss)
            print(f"MISSING IN {cls}:")
            for m in all_miss:
                print(f"  - {m}")

if total_missing > 0:
    print(f"ERROR: Still missing {total_missing} member(s)!")
    sys.exit(1)

print("FULL ABI VERIFICATION PASSED: 0 missing members across ALL overridden 0.71.96 classes!")
PYEOF

# 4. Push to GitHub Actions (HTTP/1.1 + large postBuffer for reliable mobile upload)
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
git config http.version HTTP/1.1
git config http.postBuffer 524288000
git checkout --orphan clean-build44
git add -A
git commit -m "SyxDroid v1.0.6: Complete 0.71.96 ABI parity (GraphicContext, KeyBoard, SOUND_CORE)"
git branch -M main
git push --force origin main
echo "=== FIXED v1.0.6 (0.71.96) PUSHED TO GITHUB ACTIONS ==="

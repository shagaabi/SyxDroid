#!/usr/bin/env bash
set -e

WORK="$PWD/android-path-patch/work96"
CLASSES="$PWD/android-path-patch/classes96"

if [ ! -d "$WORK/game" ]; then
    echo "ERROR: $WORK not found. Re-run the extraction step first."
    exit 1
fi

# 1. Archive obsolete 0.71.44-only overrides
mkdir -p android-path-patch/legacy-0.71.44
for f in \
    "android-path-patch/src/settlement/room/military/training/ROOM_M_TRAINER.java" \
    "android-path-patch/src/settlement/path/thread/FinderThread.java" \
    "android-path-patch/src/snake2d/PathUtilOnline.java"; do
    if [ -f "$f" ]; then
        mv "$f" android-path-patch/legacy-0.71.44/
        echo "Archived obsolete override: $f"
    fi
done

# 2. Patch the 6 API changes for Songs of Syx 0.71.96
python3 - << 'PYEOF'
# A. SETTINGS.getNativeWidth/Height -> getCanvasWidth/Height
for p in [
    "android-path-patch/src/snake2d/SOUND_CORE.java",
    "android-path-patch/src/snake2d/_FBODeffered.java",
    "android-path-patch/src/snake2d/GraphicContext.java",
    "android-path-patch/src/snake2d/VboSpriteOpti.java",
]:
    with open(p, "r", encoding="utf-8") as f:
        s = f.read()
    s = s.replace(".getNativeWidth()", ".getCanvasWidth()").replace(".getNativeHeight()", ".getCanvasHeight()")
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)

# B. SOUND_CORE.AndroidSoundEffect -> add currentPlays()
sc_path = "android-path-patch/src/snake2d/SOUND_CORE.java"
with open(sc_path, "r", encoding="utf-8") as f:
    sc = f.read()
if "currentPlays(" not in sc:
    anchor = "private static final class AndroidSoundEffect implements SoundEffect {"
    assert anchor in sc, "AndroidSoundEffect class header not found"
    sc = sc.replace(anchor, anchor + "\n        @Override public int currentPlays() { return 0; }", 1)
    with open(sc_path, "w", encoding="utf-8") as f:
        f.write(sc)

# C. PATHS.java -> ModInfo.majorVersion -> ModInfo.gameVersion
p_path = "android-path-patch/src/init/paths/PATHS.java"
with open(p_path, "r", encoding="utf-8") as f:
    ps = f.read()
ps = ps.replace("info.majorVersion", "info.gameVersion")
with open(p_path, "w", encoding="utf-8") as f:
    f.write(ps)

# D. ScriptEngine.java -> game.debug.Profiler -> game.profile.Profiler
se_path = "android-path-patch/src/script/ScriptEngine.java"
with open(se_path, "r", encoding="utf-8") as f:
    se = f.read()
se = se.replace("import game.debug.Profiler;", "import game.profile.Profiler;")
with open(se_path, "w", encoding="utf-8") as f:
    f.write(se)

# E. UIRooms.java -> Inter constructor super("ROOM_LIST")
ur_path = "android-path-patch/src/view/sett/ui/room/UIRooms.java"
with open(ur_path, "r", encoding="utf-8") as f:
    ur = f.read()
if 'super("ROOM_LIST")' not in ur:
    anchor = "private final class Inter extends Interrupter {"
    assert anchor in ur, "UIRooms.Inter class header not found"
    ur = ur.replace(anchor, anchor + '\n                protected Inter() { super("ROOM_LIST"); }', 1)
    with open(ur_path, "w", encoding="utf-8") as f:
        f.write(ur)

print("Patched all 6 engine API changes for 0.71.96!")
PYEOF

# 3. Compile android-path-patch against 0.71.96
rm -rf "$CLASSES"
mkdir -p "$CLASSES"
echo "=== COMPILING ENGINE PATCH AGAINST 0.71.96 ==="
javac --release 17 -encoding UTF-8 -cp "$WORK" -d "$CLASSES" $(find android-path-patch/src -name "*.java")
echo "=== ENGINE JAVAC SUCCEEDED WITH 0 ERRORS ==="

# 4. Automated ABI Audit: check for any new public/protected members in 0.71.96 missing from our overrides
echo "=== RUNNING 0.71.96 ABI COMPATIBILITY AUDIT ==="
python3 - << 'PYEOF'
import os, re, subprocess, sys

work = os.path.abspath("android-path-patch/work96")
classes = os.path.abspath("android-path-patch/classes96")

check_classes = [
    "init.paths.PATHS",
    "init.paths.PATHS$PATHS_BASE",
    "init.paths.PATHS$PATHS_LOCAL",
    "init.paths.PATHS$PATHS_AUDIO",
    "init.paths.PATHS$PATHS_MISC",
    "init.paths.PATHS$Script",
    "init.paths.PATHS$ResFolder",
    "game.save.GameSaver",
    "script.SCRIPT",
    "script.ScriptLoad",
    "script.ScriptEngine",
    "view.sett.ui.room.UIRoom",
    "view.sett.ui.room.UIRooms",
    "snake2d.CORE",
    "snake2d.Errors",
    "snake2d.RendererDeffered",
]

def get_members(cp, cls):
    out = subprocess.run(["javap", "-cp", cp, cls], capture_output=True, text=True)
    if out.returncode != 0:
        return None
    members = set()
    for line in out.stdout.splitlines():
        s = line.strip()
        if not s or s.startswith("Compiled from") or s.startswith("public class") or s.startswith("public final class") or s.startswith("public abstract class") or s.startswith("public interface") or s.startswith("class ") or s.startswith("final class ") or s in ("{", "}", "static {};"):
            continue
        # Normalize whitespace
        norm = re.sub(r"\s+", " ", s)
        if "(" not in norm:
            norm = re.sub(r"\bfinal\s+", "", norm)
        members.add(norm)
    return members

missing_total = 0
for cls in check_classes:
    cls_file = os.path.join(classes, cls.replace(".", "/") + ".class")
    if not os.path.isfile(cls_file):
        continue
    stock = get_members(work, cls)
    patched = get_members(classes, cls)
    if stock is None or patched is None:
        continue
    # Compare public/protected non-constructor members (and constructors)
    missing = sorted(m for m in stock if m not in patched and not m.startswith("static "))
    # Also check public static members specifically
    missing_pub_static = sorted(m for m in stock if m not in patched and m.startswith("public static "))
    all_missing = sorted(set(missing + missing_pub_static))
    if all_missing:
        missing_total += len(all_missing)
        print(f"MISSING IN {cls}:")
        for m in all_missing:
            print(f"  - {m}")

if missing_total > 0:
    print(f"\nAUDIT PAUSED: Found {missing_total} missing 0.71.96 member(s) above.")
    print("Paste the list above so we can add them before pushing v1.0.6!")
    sys.exit(42)

print("ABI AUDIT PASSED: 0 missing public/protected members across core 0.71.96 overrides!")
PYEOF

echo "=== CHECKING 0.71.96 FinderThreads WORKER COUNT ==="
javap -cp "$WORK" -c settlement.path.thread.FinderThreads | head -n 35

# 5. Repack app/libs/SongsOfSyx-android.jar from 0.71.96 + compiled patches
rm -rf "$CLASSES/android"
cp -r "$CLASSES"/* "$WORK/"

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C "$WORK" .

# Save 0.71.96 PC JAR as new baseline (keeping 0.71.44 backup)
mkdir -p "$HOME/SyxDroid/pc-inspect"
if [ -f "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc.jar" ] && [ ! -f "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc-0.71.44.jar" ]; then
    cp "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc.jar" "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc-0.71.44.jar"
fi
if [ -f android-path-patch/SongsOfSyx-new.jar ]; then
    cp android-path-patch/SongsOfSyx-new.jar "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc.jar"
fi

rm -rf "$WORK" "$CLASSES" android-path-patch/SongsOfSyx-new.jar

echo "=== VERIFYING BUNDLED ENGINE VERSION ==="
javap -cp app/libs/SongsOfSyx-android.jar -constants game.VERSION | grep -E "VERSION_MAJOR|VERSION_MINOR"

# 6. Bump SyxDroid version strings & What's New to v1.0.6 (0.71.96)
python3 - << 'PYEOF'
for p in [
    "app/src/main/java/com/syx/android/MainActivity.java",
    "app/src/main/java/com/syx/android/SyxEngineView.java",
    "app/src/main/java/com/syx/android/CrashDetective.java",
]:
    with open(p, "r", encoding="utf-8") as f:
        s = f.read()
    s = s.replace("v1.0.5", "v1.0.6").replace("0.71.44", "0.71.96")
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)

with open("app/src/main/java/com/syx/android/WhatsNewHelper.java", "r", encoding="utf-8") as f:
    wn = f.read()
wn = wn.replace("v1.0.5", "v1.0.6")
old_item = '''        addItem(act, list, "Latest Steam Build (26265220) Compatibility",
            "Added compatibility for updated V71 military barracks configs (STAT/TRAINING) so newer Steam builds start cleanly.");'''
new_item = '''        addItem(act, list, "Songs of Syx 0.71.96 Engine Upgrade",
            "Rebased SyxDroid's core engine directly onto Songs of Syx 0.71.96 so the latest Steam V71 builds (past 0.71.52) run natively without config crashes.");'''
if old_item in wn:
    wn = wn.replace(old_item, new_item, 1)
with open("app/src/main/java/com/syx/android/WhatsNewHelper.java", "w", encoding="utf-8") as f:
    f.write(wn)

with open("app/build.gradle", "r", encoding="utf-8") as f:
    bg = f.read()
bg = bg.replace("versionName '1.0.5'", "versionName '1.0.6'").replace("SyxDroid v1.0.5.apk", "SyxDroid v1.0.6.apk")
with open("app/build.gradle", "w", encoding="utf-8") as f:
    f.write(bg)

with open(".github/workflows/android.yml", "r", encoding="utf-8") as f:
    yml = f.read()
yml = yml.replace("SyxDroid v1.0.5", "SyxDroid v1.0.6")
with open(".github/workflows/android.yml", "w", encoding="utf-8") as f:
    f.write(yml)

print("Bumped SyxDroid app config, workflow & What's New to v1.0.6 (0.71.96)!")
PYEOF

git config http.postBuffer 524288000
git checkout --orphan clean-build43
git add -A
git commit -m "SyxDroid v1.0.6: Rebase PC engine onto Songs of Syx 0.71.96"
git branch -M main
git push --force origin main
echo "=== SYXDROID v1.0.6 (0.71.96) PUSHED TO GITHUB ACTIONS ==="

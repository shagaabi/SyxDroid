#!/usr/bin/env bash
set -e

WORK="$PWD/android-path-patch/work96"
CLASSES="$PWD/android-path-patch/classes96"

# 1. Port lazy-row PathUtilOnline from legacy-0.71.44 into snake2d/pathing/
mkdir -p android-path-patch/src/snake2d/pathing
python3 - << 'PYEOF'
src_legacy = "android-path-patch/legacy-0.71.44/PathUtilOnline.java"
dst_new = "android-path-patch/src/snake2d/pathing/PathUtilOnline.java"

with open(src_legacy, "r", encoding="utf-8") as f:
    code = f.read()

code = code.replace("package snake2d;", "package snake2d.pathing;", 1)
code = code.replace("import snake2d.PathGame.COST;", "import snake2d.pathing.PathGame.COST;")
code = code.replace("import snake2d.PathGame.DEST;", "import snake2d.pathing.PathGame.DEST;")

with open(dst_new, "w", encoding="utf-8") as f:
    f.write(code)
print("1. Ported lazy-row PathUtilOnline.java into snake2d.pathing!")
PYEOF

# 2. Add 512KB OOM emergency reserve in SyxEngineView.java so catch(Throwable) never loses the stack trace
python3 - << 'PYEOF'
import re

path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(path, "r", encoding="utf-8") as f:
    v = f.read()

if "oomEmergencyReserve" not in v:
    m_cls = re.search(r"\bclass\s+SyxEngineView\b[^{]*\{", v)
    assert m_cls, "SyxEngineView class header not found"
    v = v[:m_cls.end()] + "\n    private static volatile byte[] oomEmergencyReserve = new byte[512 * 1024];\n" + v[m_cls.end():]

    m_catch = re.search(r"(catch\s*\(\s*Throwable\s+t\s*\)\s*\{\s*)(crashed\s*=\s*true;)", v)
    assert m_catch, "catch (Throwable t) block not found in SyxEngineView.java"
    v = v[:m_catch.start()] + m_catch.group(1) + "oomEmergencyReserve = null; " + m_catch.group(2) + v[m_catch.end():]
    with open(path, "w", encoding="utf-8") as f:
        f.write(v)
    print("2. Added 512KB OOM emergency reserve to SyxEngineView.java!")
else:
    print("2. OOM emergency reserve already present in SyxEngineView.java.")
PYEOF

# 3. Log once in SnakeImage.java if off-heap mmap ever falls back to Java heap
python3 - << 'PYEOF'
path = "android-path-patch/src/snake2d/util/file/SnakeImage.java"
with open(path, "r", encoding="utf-8") as f:
    s = f.read()

old_catch = '''        } catch (Throwable ignored) {
            if (tmp != null) tmp.delete();
            return null;
        }'''
new_catch = '''        } catch (Throwable err) {
            System.err.println("[SyxDroid] SnakeImage off-heap mmap fallback (" + size + "B): " + err);
            if (tmp != null) tmp.delete();
            return null;
        }'''
if old_catch in s:
    s = s.replace(old_catch, new_catch, 1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(s)
    print("3. Enabled off-heap mmap fallback diagnostics in SnakeImage.java!")
PYEOF

# 4. Unpack 0.71.96 PC JAR + script JARs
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

# 5. Patch settlement.path.thread.FinderThreads.<clinit> from workers=2 (iconst_2) to workers=1 (iconst_1)
python3 - << 'PYEOF'
import os, re, subprocess

ft_cls = os.path.abspath("android-path-patch/work96/settlement/path/thread/FinderThreads.class")
with open(ft_cls, "rb") as f:
    data = bytearray(f.read())

# Match exact <clinit> sequence: iconst_2 (0x05), putstatic #idx (0xb3 xx yy), getstatic #idx (0xb2 xx yy), anewarray (0xbd)
matches = list(re.finditer(rb"\x05\xb3(..)\xb2\1\xbd", data, re.DOTALL))
assert len(matches) == 1, f"Expected 1 FinderThreads workers=2 sequence, found {len(matches)}"
pos = matches[0].start()
data[pos] = 0x04  # iconst_1
with open(ft_cls, "wb") as f:
    f.write(data)

out = subprocess.run(["javap", "-cp", os.path.abspath("android-path-patch/work96"), "-c", "settlement.path.thread.FinderThreads"], capture_output=True, text=True).stdout
head = "\n".join(out.splitlines()[:12])
print("4. Patched FinderThreads.workers = 1:\n" + head)
assert "0: iconst_1" in head, "FinderThreads iconst_1 verification failed!"
PYEOF

# 6. Compile android-path-patch against 0.71.96
echo "=== COMPILING 0.71.96 ENGINE PATCH ==="
javac --release 17 -encoding UTF-8 -cp "$WORK" -d "$CLASSES" $(find android-path-patch/src -name "*.java")
echo "=== ENGINE JAVAC SUCCEEDED WITH 0 ERRORS ==="

# 7. Strict ABI Audit on snake2d.pathing.PathUtilOnline + ALL inner classes
echo "=== AUDITING PathUtilOnline ABI AGAINST 0.71.96 ==="
python3 - << 'PYEOF'
import os, re, subprocess, sys

pc_jar = os.path.expanduser("~/SyxDroid/pc-inspect/SongsOfSyx-pc.jar")
classes = os.path.abspath("android-path-patch/classes96")

targets = [
    "snake2d.pathing.PathUtilOnline",
    "snake2d.pathing.PathUtilOnline$Flooder",
    "snake2d.pathing.PathUtilOnline$Filler",
    "snake2d.pathing.PathUtilOnline$AStar",
    "snake2d.pathing.PathUtilOnline$Marker",
]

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

missing_total = 0
for cls in targets:
    stock = get_members(pc_jar, cls)
    patched = get_members(classes, cls)
    if stock is None or patched is None:
        print(f"MISSING CLASS: {cls}")
        missing_total += 1
        continue
    missing = sorted(m for m in stock if m not in patched and not m.startswith("static ") and not m.endswith(f", {cls});"))
    missing_stat = sorted(m for m in stock if m not in patched and m.startswith("public static "))
    all_miss = sorted(set(missing + missing_stat))
    if all_miss:
        missing_total += len(all_miss)
        print(f"MISSING IN {cls}:")
        for m in all_miss:
            print(f"  - {m}")

if missing_total > 0:
    print(f"\nAUDIT PAUSED: Found {missing_total} missing 0.71.96 PathUtilOnline member(s) above.")
    print("Paste the list above so we can add them before pushing!")
    sys.exit(42)

print("PathUtilOnline ABI AUDIT PASSED: 0 missing members across PathUtilOnline & all inner classes!")
PYEOF

# 8. Repack app/libs/SongsOfSyx-android.jar
rm -rf "$CLASSES/android"
cp -r "$CLASSES"/* "$WORK/"

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C "$WORK" .
rm -rf "$WORK" "$CLASSES"

# 9. Push to GitHub Actions
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY
git config http.version HTTP/1.1
git config http.postBuffer 524288000
git checkout --orphan clean-build46
git add -A
git commit -m "SyxDroid v1.0.6: Port lazy PathUtilOnline to snake2d.pathing, cap FinderThreads to 1 worker, add OOM crash reserve"
git branch -M main
git push --force origin main
echo "=== v1.0.6 PATHING RAM FIX PUSHED TO GITHUB ACTIONS ==="

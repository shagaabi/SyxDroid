#!/usr/bin/env bash
set -e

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

echo "=== VERIFYING PATCHED ANDROID METHODS IN JAR ==="
javap -cp app/libs/SongsOfSyx-android.jar snake2d.Mouse | grep "onAndroidTouch"
javap -cp app/libs/SongsOfSyx-android.jar snake2d.CORE | grep "onAndroidFrame"
javap -cp app/libs/SongsOfSyx-android.jar snake2d.VboAbs | grep "enableInstancedDivisor"

git config http.postBuffer 524288000
git checkout --orphan clean-build16
git add -A
git commit -m "SyxDroid v1.0.1: Instanced SpritePoint, Dual FBO, low-end perf toggles, and fixed Pause + 3-speed controls"
git branch -M main
git push --force origin main
echo "=== CLEAN BUILD PUSHED TO GITHUB ACTIONS ==="

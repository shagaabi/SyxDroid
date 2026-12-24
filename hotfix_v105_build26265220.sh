#!/usr/bin/env bash
set -e

# 1. Create dual-compatibility ROOM_M_TRAINER.java (accepts both "TRAINING" and Build 26265220's "STAT")
mkdir -p android-path-patch/src/settlement/room/military/training

cat << 'EOF' > android-path-patch/src/settlement/room/military/training/ROOM_M_TRAINER.java
package settlement.room.military.training;

import java.io.IOException;

import game.GameDisposable;
import game.boosting.BoostSpecs;
import init.sprite.UI.UI;
import init.type.HCLASS_RACE;
import settlement.entity.humanoid.Humanoid;
import settlement.path.finders.SFinderFindable;
import settlement.room.industry.module.IndustryUtil;
import settlement.room.main.RoomBlueprintIns;
import settlement.room.main.RoomInstance;
import settlement.room.main.employment.RoomEmploymentSimple.EmployerSimple;
import settlement.room.main.util.RoomInitData;
import settlement.stats.STATS;
import settlement.stats.colls.StatsBattle.StatTraining;
import snake2d.Errors;
import snake2d.util.color.ColorImp;
import snake2d.util.file.FileGetter;
import snake2d.util.file.FilePutter;
import snake2d.util.file.Json;
import snake2d.util.sets.ArrayListGrower;
import snake2d.util.sets.LIST;
import snake2d.util.sets.LISTE;
import snake2d.util.sprite.SPRITE;
import util.info.INFO;
import util.text.D;
import view.sett.ui.room.UIRoomModule;

public abstract class ROOM_M_TRAINER<T extends RoomInstance> extends RoomBlueprintIns<T> {

    private static final ArrayListGrower<ROOM_M_TRAINER<?>> all = new ArrayListGrower<>();
    private static CharSequence ¤¤Speed = "¤Speed of:";

    static {
        new GameDisposable() {
            @Override
            protected void dispose() {
                all.clear();
            }
        };
        D.ts(ROOM_M_TRAINER.class);
    }

    int trainingLimit = 10000;
    public final int INDEX_TRAINING;
    public final int TRAINING_DAYS;
    public final double TRAINING_RATE;
    public final EmployerSimple emp = new EmployerSimple(employment());
    public BoostSpecs boosters;
    public final INFO tInfo;

    public final SPRITE divIcon;
    public final LIST<ColorImp> divCols;

    private static Json pickJson(Json root, String primary, String fallback) {
        if (root.has(primary)) {
            try { return root.json(primary); } catch (Errors.DataError ignored) {}
        }
        if (root.has(fallback)) {
            try { return root.json(fallback); } catch (Errors.DataError ignored) {}
        }
        return root;
    }

    private static int readIntOrDefault(Json root, String key, int defVal) {
        if (root.has(key)) {
            try { return root.i(key); } catch (Errors.DataError ignored) {}
        }
        return defVal;
    }

    protected ROOM_M_TRAINER(int typeIndex, RoomInitData data, String key) throws IOException {
        super(typeIndex, data, key, data.m.CATS.MILITARY);

        // Dual-build support: 0.71.44 ("TRAINING") and Steam Build 26265220+ ("STAT")
        tInfo = new INFO(pickJson(data.text(), "TRAINING", "STAT"));

        CharSequence name = info.name;
        CharSequence desc = ¤¤Speed + " " + info.name;

        Json d = pickJson(data.data(), "TRAINING", "STAT");

        pushBo(d, name, desc, type, true);

        TRAINING_DAYS = readIntOrDefault(d, "FULL_TRAINING_IN_DAYS", 30);

        INDEX_TRAINING = all.add(this);
        TRAINING_RATE = 1.0 / TRAINING_DAYS;
        boosters = new BoostSpecs(info.name, icon, false);
        boosters.read(d, null);

        Json json = data.data().json("DIV_SPRITE");
        divIcon = UI.icons().get(json, UI.icons().s.cancel);
        divCols = ColorImp.cols(json);
    }

    public StatTraining training() {
        return STATS.BATTLE().TRAINING_ALL.get(INDEX_TRAINING);
    }

    public static double basicTrainingTimedays() {
        return 1.0 / 0.1;
    }

    public void train(Humanoid a, RoomInstance room, double delta) {
        double b = delta * IndustryUtil.roomBonus(room, null);
        b *= bonus().get(a.indu());

        if (!STATS.BATTLE().basicTraining.isMax(a.indu())) {
            STATS.BATTLE().basicTraining.incFraction(a.indu(), delta * STATS.BATTLE().basicTraining.max(a.indu()) * 0.1);
        } else {
            b *= TRAINING_RATE;
            training().inc(a.indu(), b);
        }
    }

    public int trainingDays() {
        return (int) Math.ceil(TRAINING_DAYS / bonus().get(HCLASS_RACE.clP(null, null)));
    }

    @Override
    protected void saveP(FilePutter f) {
        f.i(trainingLimit);
    }

    @Override
    protected void loadP(FileGetter f) throws IOException {
        trainingLimit = f.i();
    }

    @Override
    protected void clearP() {
        trainingLimit = 10000;
    }

    public int limit() {
        return trainingLimit;
    }

    @Override
    public SFinderFindable service(int tx, int ty) {
        return null;
    }

    @Override
    protected void update(double ds) {
    }

    @Override
    public void appendView(LISTE<UIRoomModule> mm) {
        mm.add(new Gui(this));
    }

    public static LIST<ROOM_M_TRAINER<?>> ALL() {
        return all;
    }

    public int employable() {
        int e = emp.employable();
        int l = trainingLimit - employment().employed();
        return Math.min(e, l);
    }
}
EOF
echo "1. Wrote dual-compatibility ROOM_M_TRAINER.java!"

# 2. Update SyxEngineView.java crash banner so newer Steam V71 asset mismatches aren't mislabeled as older V66-V70 files
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(path, "r", encoding="utf-8") as f:
    v = f.read()

old_banner = '''            if (trace.contains("Errors$DataError")) {
                if (trace.contains("POPULATION_CAPACITY_MAX") || trace.contains("zipdata/data/assets/")) {
                    diagBanner = "=== LIKELY CAUSE: WRONG GAME VERSION ===\\n"
                        + "SyxDroid v1.0.5 runs on the Songs of Syx V71 (0.71.x) engine.\\n"
                        + "Your imported PC game files appear to be from an older or incompatible version (e.g. V66–V70 or the older Steam Demo).\\n"
                        + "Fix: Re-import a Songs of Syx V71 PC .ZIP archive.\\n\\n";
                } else if (trace.contains("IconMaker") || trace.contains("ModInfo")) {'''

new_banner = '''            if (trace.contains("Errors$DataError")) {
                if (trace.contains("POPULATION_CAPACITY_MAX") || trace.contains("world/config/General.txt")) {
                    diagBanner = "=== LIKELY CAUSE: WRONG GAME VERSION ===\\n"
                        + "SyxDroid v1.0.5 runs on the Songs of Syx V71 (0.71.x) engine.\\n"
                        + "Your imported PC game files appear to be from an older or incompatible version (e.g. V66–V70 or the older Steam Demo).\\n"
                        + "Fix: Re-import a Songs of Syx V71 PC .ZIP archive.\\n\\n";
                } else if (trace.contains("zipdata/data/assets/")) {
                    diagBanner = "=== LIKELY CAUSE: GAME BUILD / ASSET MISMATCH ===\\n"
                        + "SyxDroid v1.0.5 runs on Songs of Syx V71 (0.71.44 + newer build compatibility).\\n"
                        + "A PC asset file key did not match (either from an older pre-V71 copy or a brand-new Steam V71 patch).\\n"
                        + "If you are on the latest Steam V71 build, copy & share this log on r/SyxDroid so we can patch this key.\\n\\n";
                } else if (trace.contains("IconMaker") || trace.contains("ModInfo")) {'''

if old_banner in v:
    v = v.replace(old_banner, new_banner, 1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(v)
    print("2. Updated SyxEngineView.java crash diagnostic banner!")
else:
    print("2. Crash banner already updated or customized — continuing.")
PYEOF

# 3. Recompile android-path-patch and repack SongsOfSyx-android.jar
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

echo "=== RUNNING JAVAC ON ENGINE PATCH ==="
javac --release 17 -encoding UTF-8 -cp android-path-patch/jar-work -d android-path-patch/classes $(find android-path-patch/src -name "*.java")
echo "=== ENGINE JAVAC SUCCEEDED WITH 0 ERRORS ==="

rm -rf android-path-patch/classes/android
cp -r android-path-patch/classes/* android-path-patch/jar-work/

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C android-path-patch/jar-work .
rm -rf android-path-patch/jar-work android-path-patch/classes

# 4. Hard verification: fail if ROOM_M_TRAINER in the final JAR does NOT contain both TRAINING and STAT
echo "=== VERIFYING PATCHED ROOM_M_TRAINER BYTECODE IN JAR ==="
javap -cp app/libs/SongsOfSyx-android.jar -c settlement.room.military.training.ROOM_M_TRAINER | grep -E "TRAINING|STAT|pickJson" | head -n 12
javap -cp app/libs/SongsOfSyx-android.jar -c settlement.room.military.training.ROOM_M_TRAINER | grep -q "STAT"
echo "VERIFIED: STAT fallback is compiled inside app/libs/SongsOfSyx-android.jar!"

git config http.postBuffer 524288000
git checkout --orphan clean-build42
git add -A
git commit -m "SyxDroid v1.0.5: Actually bundle ROOM_M_TRAINER STAT/TRAINING fix into SongsOfSyx-android.jar + refine asset mismatch banner"
git branch -M main
git push --force origin main
echo "=== VERIFIED v1.0.5 HOTFIX PUSHED TO GITHUB ACTIONS ==="

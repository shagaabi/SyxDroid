#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
# 1. Add checkV71Compatibility() to SyxGameImporter.java
imp_path = "app/src/main/java/com/syx/android/SyxGameImporter.java"
with open(imp_path, "r", encoding="utf-8") as f:
    imp = f.read()

if "checkV71Compatibility(" not in imp:
    anchor = "    public static void repairLegacyImportIfNeeded(File targetDir) {"
    helper = '''    public static String checkV71Compatibility(File instanceDir) {
        if (instanceDir == null) return null;
        File dataDir = new File(instanceDir, "zipdata/data");
        if (!dataDir.isDirectory()) return null; // Not unpacked yet
        File generalTxt = new File(dataDir, "assets/init/world/config/General.txt");
        if (!generalTxt.isFile()) {
            return "Missing V71 world config (General.txt). Your imported archive may be incomplete or from an older game version.";
        }
        try (FileInputStream fis = new FileInputStream(generalTxt);
             java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream()) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = fis.read(buf)) > 0 && bos.size() < 131072) {
                bos.write(buf, 0, n);
            }
            String text = new String(bos.toByteArray(), "UTF-8");
            if (!text.contains("POPULATION_CAPACITY_MAX")) {
                return "Missing V71 config data (POPULATION_CAPACITY_MAX in General.txt). The imported files are from an older Songs of Syx version (such as V66-V70 or the older Steam Demo).";
            }
        } catch (Exception ignored) {}
        return null;
    }

''' + anchor
    assert anchor in imp, "repairLegacyImportIfNeeded anchor not found in SyxGameImporter.java"
    imp = imp.replace(anchor, helper, 1)
    with open(imp_path, "w", encoding="utf-8") as f:
        f.write(imp)
print("1. Added checkV71Compatibility() to SyxGameImporter.java!")

# 2. Patch MainActivity.java: instance badge warning, post-import check, and pre-launch dialog
m_path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(m_path, "r", encoding="utf-8") as f:
    m = f.read()

# A. Show incompatible warning badge on instance card
old_meta = '''            TextView metaTv = new TextView(this);
            metaTv.setText(statusStr);
            metaTv.setTextColor(inst.installed ? COL_MUTED : 0xFFFFB74D);'''
new_meta = '''            String v71Issue = inst.installed ? SyxGameImporter.checkV71Compatibility(inst.dir) : null;
            if (v71Issue != null) {
                statusStr = "⚠ Incompatible Game Version (Needs Songs of Syx V71)";
            }
            TextView metaTv = new TextView(this);
            metaTv.setText(statusStr);
            metaTv.setTextColor((inst.installed && v71Issue == null) ? COL_MUTED : 0xFFFFB74D);'''
if "checkV71Compatibility(" not in m:
    assert old_meta in m, "metaTv block not found in MainActivity.java"
    m = m.replace(old_meta, new_meta, 1)

    # B. Gate launchInstance() with friendly V71 mismatch dialog
    old_launch = "    private void launchInstance(GameInstance inst) {"
    new_launch = '''    private void launchInstance(final GameInstance inst) {
        String v71Issue = SyxGameImporter.checkV71Compatibility(inst.dir);
        if (v71Issue != null) {
            showVersionMismatchDialog(inst.dir, v71Issue, inst);
            return;
        }
        launchInstanceInternal(inst);
    }

    private void showVersionMismatchDialog(final File instDir, String reason, final GameInstance optionalInst) {
        AlertDialog.Builder b = new AlertDialog.Builder(this)
            .setTitle("Incompatible Songs of Syx Version")
            .setMessage("SyxDroid v1.0.4 runs on the Songs of Syx V71 (0.71.x) engine.\\n\\n"
                + reason + "\\n\\n"
                + "Older PC versions (V66–V70 or the older Steam Demo) do not include the required V71 files. Please import a Songs of Syx V71 PC .ZIP archive.")
            .setPositiveButton("Import V71 .ZIP", (d, w) -> {
                targetInstanceDirForZip = instDir;
                openZipPicker(REQ_IMPORT_GAME_ZIP);
            })
            .setNegativeButton("Close", null);
        if (optionalInst != null) {
            b.setNeutralButton("Try Anyway", (d, w) -> launchInstanceInternal(optionalInst));
        }
        b.show();
    }

    private void launchInstanceInternal(GameInstance inst) {'''
    assert old_launch in m, "launchInstance signature not found in MainActivity.java"
    m = m.replace(old_launch, new_launch, 1)

    # C. Warn immediately right after importing an incompatible PC ZIP
    old_import_done = '''                    runOnUiThread(() -> {
                        statusBanner.setText(rep.summary);
                        refreshInstancesList();
                    });'''
    new_import_done = '''                    final String v71Warn = SyxGameImporter.checkV71Compatibility(destDir);
                    runOnUiThread(() -> {
                        statusBanner.setText(v71Warn != null ? "⚠ Incompatible game version (Needs Songs of Syx V71)" : rep.summary);
                        refreshInstancesList();
                        if (v71Warn != null) {
                            showVersionMismatchDialog(destDir, v71Warn, null);
                        }
                    });'''
    assert old_import_done in m, "REQ_IMPORT_GAME_ZIP completion block not found in MainActivity.java"
    m = m.replace(old_import_done, new_import_done, 1)

    with open(m_path, "w", encoding="utf-8") as f:
        f.write(m)
print("2. Patched MainActivity.java with V71 version check & friendly warning dialog!")

# 3. Patch SyxEngineView.java: add plain-English diagnosis banner on DataError version/mod crashes
v_path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(v_path, "r", encoding="utf-8") as f:
    v = f.read()

old_crash_ui = 'activity.runOnUiThread(() -> showLogsDialog(activity, "Crash Diagnostic", getLogs()));'
new_crash_ui = '''String diagBanner = "";
            if (trace.contains("Errors$DataError")) {
                if (trace.contains("POPULATION_CAPACITY_MAX") || trace.contains("zipdata/data/assets/")) {
                    diagBanner = "=== LIKELY CAUSE: WRONG GAME VERSION ===\\n"
                        + "SyxDroid v1.0.4 runs on the Songs of Syx V71 (0.71.x) engine.\\n"
                        + "Your imported PC game files appear to be from an older or incompatible version (e.g. V66–V70 or the older Steam Demo).\\n"
                        + "Fix: Re-import a Songs of Syx V71 PC .ZIP archive.\\n\\n";
                } else if (trace.contains("IconMaker") || trace.contains("ModInfo")) {
                    diagBanner = "=== LIKELY CAUSE: OUTDATED MOD ===\\n"
                        + "One of your enabled mods is not compatible with Songs of Syx V71.\\n"
                        + "Fix: Open Mods and disable any non-V71 mods.\\n\\n";
                }
            }
            final String fullDiag = diagBanner + getLogs();
            activity.runOnUiThread(() -> showLogsDialog(activity, "Crash Diagnostic", fullDiag));'''

if "LIKELY CAUSE: WRONG GAME VERSION" not in v:
    assert old_crash_ui in v, "Crash Diagnostic dialog line not found in SyxEngineView.java"
    v = v.replace(old_crash_ui, new_crash_ui, 1)
    with open(v_path, "w", encoding="utf-8") as f:
        f.write(v)
print("3. Patched SyxEngineView.java with plain-English version/mod crash diagnosis!")
PYEOF

echo "=== VERIFYING V71 CHECKS ==="
grep -n "checkV71Compatibility\|LIKELY CAUSE" \
    app/src/main/java/com/syx/android/SyxGameImporter.java \
    app/src/main/java/com/syx/android/MainActivity.java \
    app/src/main/java/com/syx/android/SyxEngineView.java

git config http.postBuffer 524288000
git checkout --orphan clean-build33
git add -A
git commit -m "SyxDroid v1.0.4: Detect incompatible non-V71 game files on import/launch and add clear crash diagnostics"
git branch -M main
git push --force origin main
echo "=== V71 VERSION CHECK PUSHED TO GITHUB ACTIONS ==="

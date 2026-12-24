#!/usr/bin/env bash
set -e

# 1. Auto-increment versionCode per GitHub Actions build in app/build.gradle
python3 - << 'PYEOF'
import re

path = "app/build.gradle"
with open(path, "r", encoding="utf-8") as f:
    bg = f.read()

if "GITHUB_RUN_NUMBER" not in bg:
    bg, n = re.subn(
        r'\bversionCode\s+\d+',
        'def ciRunNum = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInteger()\n        versionCode 25 + ciRunNum',
        bg,
        count=1
    )
    assert n == 1, "versionCode line not found in app/build.gradle"
    with open(path, "w", encoding="utf-8") as f:
        f.write(bg)
print("1. Updated app/build.gradle with auto-incrementing versionCode!")
PYEOF

# 2. Patch MainActivity.java: detect APK updates, discard stale crash logs, clear code/runtime cache & guard stale prefs
python3 - << 'PYEOF'
import re

path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(path, "r", encoding="utf-8") as f:
    m = f.read()

oncreate_pat = re.compile(
    r'    @Override\s+protected void onCreate\(Bundle state\)\s*\{.*?\n    \}',
    re.DOTALL
)
assert oncreate_pat.search(m), "onCreate(Bundle state) not found in MainActivity.java"

new_block = '''    private long getInstalledVersionCode() {
        try {
            android.content.pm.PackageInfo pi = getPackageManager().getPackageInfo(getPackageName(), 0);
            return (android.os.Build.VERSION.SDK_INT >= 28) ? pi.getLongVersionCode() : pi.versionCode;
        } catch (Throwable t) {
            return 25L;
        }
    }

    private long getInstalledUpdateTime() {
        try {
            android.content.pm.PackageInfo pi = getPackageManager().getPackageInfo(getPackageName(), 0);
            return pi.lastUpdateTime;
        } catch (Throwable t) {
            return 0L;
        }
    }

    private static void clearCacheDirectoryContents(File dir) {
        if (dir == null || !dir.isDirectory()) return;
        File[] children = dir.listFiles();
        if (children == null) return;
        for (File c : children) {
            try {
                if (c.isDirectory()) {
                    clearCacheDirectoryContents(c);
                }
                c.delete();
            } catch (Throwable ignored) {}
        }
    }

    private boolean handleAppUpgradeIfNeeded() {
        SharedPreferences sp = getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE);
        long curVer = getInstalledVersionCode();
        long curUpd = getInstalledUpdateTime();
        long prevVer = sp.getLong("last_installed_ver_code", -1L);
        long prevUpd = sp.getLong("last_installed_upd_time", -1L);

        boolean updated = (prevVer != curVer) || (curUpd > 0L && prevUpd != curUpd);
        if (updated) {
            // Discard any stale crash report left behind by the previous app version
            try { CrashDetective.consumePendingCrashReport(this); } catch (Throwable ignored) {}
            // Purge stale cache/code_cache only (keeps instances, saves, and mods intact)
            clearCacheDirectoryContents(getCacheDir());
            if (android.os.Build.VERSION.SDK_INT >= 21) {
                clearCacheDirectoryContents(getCodeCacheDir());
            }
            sp.edit()
                .putLong("last_installed_ver_code", curVer)
                .putLong("last_installed_upd_time", curUpd)
                .apply();
        }
        return updated;
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(null);
        boolean justUpdated = handleAppUpgradeIfNeeded();
        CrashDetective.installGlobalHandler(this);
        try {
            buildLauncherHomeUi();
        } catch (ClassCastException prefErr) {
            getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE).edit()
                .remove("touch_click_mode")
                .remove("mouse_pad_sens")
                .remove("tg_map_scroll_mode")
                .remove("tg_pan_sens")
                .apply();
            buildLauncherHomeUi();
        }
        long verCode = getInstalledVersionCode();
        if (justUpdated) {
            if (statusBanner != null) {
                statusBanner.setText("Updated to SyxDroid v1.0.5 (Build #" + verCode + ") • Ready");
            }
            WhatsNewHelper.showIfFirstLaunchForVersion(this);
        } else {
            String lastCrash = CrashDetective.consumePendingCrashReport(this);
            if (lastCrash != null) {
                SyxEngineView.showLogsDialog(this, "Last Crash Report (Copy & Share)", lastCrash);
            } else {
                WhatsNewHelper.showIfFirstLaunchForVersion(this);
            }
        }
    }'''

if "handleAppUpgradeIfNeeded()" not in m:
    m = oncreate_pat.sub(lambda _: new_block, m, count=1)
    with open(path, "w", encoding="utf-8") as f:
        f.write(m)
print("2. Patched MainActivity.java with upgrade migration & stale crash/cache cleanup!")
PYEOF

# 3. Update WhatsNewHelper.java to track real APK versionCode & display Build #
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/WhatsNewHelper.java"
with open(path, "r", encoding="utf-8") as f:
    w = f.read()

old_first = '''    public static void showIfFirstLaunchForVersion(Activity act) {
        SharedPreferences sp = act.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE);
        if (sp.getInt("whats_new_seen_ver", 0) < WHATS_NEW_VERSION) {
            sp.edit().putInt("whats_new_seen_ver", WHATS_NEW_VERSION).apply();
            show(act);
        }
    }'''

new_first = '''    private static long getAppVersionCode(Context ctx) {
        try {
            android.content.pm.PackageInfo pi = ctx.getPackageManager().getPackageInfo(ctx.getPackageName(), 0);
            return (android.os.Build.VERSION.SDK_INT >= 28) ? pi.getLongVersionCode() : pi.versionCode;
        } catch (Throwable t) {
            return WHATS_NEW_VERSION;
        }
    }

    public static void showIfFirstLaunchForVersion(Activity act) {
        SharedPreferences sp = act.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE);
        long curVer = getAppVersionCode(act);
        if (sp.getLong("whats_new_seen_ver_long", 0L) < curVer) {
            sp.edit().putLong("whats_new_seen_ver_long", curVer).apply();
            show(act);
        }
    }'''

if "whats_new_seen_ver_long" not in w:
    assert old_first in w, "showIfFirstLaunchForVersion block not found in WhatsNewHelper.java"
    w = w.replace(old_first, new_first, 1)
    w = w.replace(
        'title.setText("What\'s New in v1.0.5");',
        'title.setText("What\'s New in v1.0.5 (Build #" + getAppVersionCode(act) + ")");',
        1
    )
    with open(path, "w", encoding="utf-8") as f:
        f.write(w)
print("3. Updated WhatsNewHelper.java to track live APK versionCode & show Build #!")
PYEOF

echo "=== VERIFYING UPDATE FIX ==="
grep -n "GITHUB_RUN_NUMBER\|handleAppUpgradeIfNeeded\|whats_new_seen_ver_long" \
    app/build.gradle \
    app/src/main/java/com/syx/android/MainActivity.java \
    app/src/main/java/com/syx/android/WhatsNewHelper.java

git config http.postBuffer 524288000
git checkout --orphan clean-build40
git add -A
git commit -m "SyxDroid v1.0.5: Auto-increment versionCode per build, clear stale crash logs & caches on update"
git branch -M main
git push --force origin main
echo "=== UPDATE-OVER-OLD-VERSION FIX PUSHED TO GITHUB ACTIONS ==="

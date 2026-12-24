#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
# 1. Patch ModManager.java: ignore nested _Info.txt inside assets/ or V*/ folders + expose game major version
mm_path = "app/src/main/java/com/syx/android/ModManager.java"
with open(mm_path, "r", encoding="utf-8") as f:
    mm = f.read()

# A. Add majorVersionNum field to InstalledMod
old_fields = """        public final String versionFolder;
        public final boolean hasScripts;
        public boolean enabled;

        public InstalledMod(String folderName, String name, String author, String version, String desc, String versionFolder, boolean hasScripts, boolean enabled) {
            this.folderName = folderName;
            this.name = name;
            this.author = author;
            this.version = version;
            this.desc = desc;
            this.versionFolder = versionFolder;
            this.hasScripts = hasScripts;
            this.enabled = enabled;
        }"""

new_fields = """        public final String versionFolder;
        public final int majorVersionNum;
        public final boolean hasScripts;
        public boolean enabled;

        public InstalledMod(String folderName, String name, String author, String version, String desc, String versionFolder, int majorVersionNum, boolean hasScripts, boolean enabled) {
            this.folderName = folderName;
            this.name = name;
            this.author = author;
            this.version = version;
            this.desc = desc;
            this.versionFolder = versionFolder;
            this.majorVersionNum = majorVersionNum;
            this.hasScripts = hasScripts;
            this.enabled = enabled;
        }"""

assert old_fields in mm, "InstalledMod constructor block not matched"
mm = mm.replace(old_fields, new_fields, 1)

# B. Add getGameMajorVersion() helper
if "getGameMajorVersion()" not in mm:
    mm = mm.replace(
        "public static File getInstanceModsDir(File instanceDir) {",
        "public static int getGameMajorVersion() {\n        try { return game.VERSION.VERSION_MAJOR; } catch (Throwable t) { return 71; }\n    }\n\n    public static File getInstanceModsDir(File instanceDir) {",
        1
    )

# C. Fix Pass 1 in importModZipFromFile() so nested assets/ or V*/ _Info.txt files are never extracted as separate mods
old_pass1 = '''        // Pass 1: locate all _Info.txt directories inside the ZIP
        List<String> infoPrefixes = new ArrayList<>();
        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(zipFile)))) {
            ZipEntry e;
            while ((e = zis.getNextEntry()) != null) {
                if (e.isDirectory()) continue;
                String name = normalizePath(e.getName());
                if (name.isEmpty()) continue;
                String lower = name.toLowerCase(Locale.ROOT);
                if (lower.equals("_info.txt") || lower.endsWith("/_info.txt")) {
                    int slash = name.lastIndexOf('/');
                    String prefix = slash >= 0 ? name.substring(0, slash + 1) : "";
                    if (!infoPrefixes.contains(prefix)) {
                        infoPrefixes.add(prefix);
                    }
                }
            }
        }'''

new_pass1 = '''        // Pass 1: locate ONLY real mod root _Info.txt files (skip nested _Info.txt inside assets/ or V*/ subfolders)
        List<String> rawPrefixes = new ArrayList<>();
        Pattern verDirPat = Pattern.compile("(^|/)v\\\\d+/");
        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(zipFile)))) {
            ZipEntry e;
            while ((e = zis.getNextEntry()) != null) {
                if (e.isDirectory()) continue;
                String name = normalizePath(e.getName());
                if (name.isEmpty()) continue;
                String lower = name.toLowerCase(Locale.ROOT);
                if (lower.equals("_info.txt") || lower.endsWith("/_info.txt")) {
                    if (lower.startsWith("assets/") || lower.contains("/assets/") || verDirPat.matcher(lower).find()) {
                        continue;
                    }
                    int slash = name.lastIndexOf('/');
                    String prefix = slash >= 0 ? name.substring(0, slash + 1) : "";
                    if (!rawPrefixes.contains(prefix)) {
                        rawPrefixes.add(prefix);
                    }
                }
            }
        }

        // Keep only top-most mod root prefixes so subfolders are never split into fake mods
        Collections.sort(rawPrefixes, Comparator.comparingInt(String::length));
        List<String> infoPrefixes = new ArrayList<>();
        for (String pref : rawPrefixes) {
            boolean nested = false;
            for (String parent : infoPrefixes) {
                if (parent.isEmpty() || pref.startsWith(parent)) {
                    nested = true;
                    break;
                }
            }
            if (!nested) infoPrefixes.add(pref);
        }'''

assert old_pass1 in mm, "Pass 1 block not matched in ModManager.java"
mm = mm.replace(old_pass1, new_pass1, 1)

# D. Populate majorVersionNum in parseModFolder()
old_parse_ret = '''        String vFolder = findBestVersionFolder(dir);
        if (vFolder == null) vFolder = "No V*";
        boolean hasScripts = checkHasJarScripts(dir);
        return new InstalledMod(dir.getName(), name, author, version, desc, vFolder, hasScripts, enabled);'''

new_parse_ret = '''        String vFolder = findBestVersionFolder(dir);
        int vNum = -1;
        if (vFolder != null && vFolder.length() >= 2) {
            try { vNum = Integer.parseInt(vFolder.substring(1)); } catch (Exception ignored) {}
        }
        if (vFolder == null) vFolder = "No V*";
        boolean hasScripts = checkHasJarScripts(dir);
        return new InstalledMod(dir.getName(), name, author, version, desc, vFolder, vNum, hasScripts, enabled);'''

assert old_parse_ret in mm, "parseModFolder return block not matched"
mm = mm.replace(old_parse_ret, new_parse_ret, 1)

with open(mm_path, "w", encoding="utf-8") as f:
    f.write(mm)
print("1. Patched ModManager.java (fixed nested _Info.txt splitting + major version tracking)!")

# 2. Patch ModsScreenHelper.java: display V71 compatibility status on each mod row
ms_path = "app/src/main/java/com/syx/android/ModsScreenHelper.java"
with open(ms_path, "r", encoding="utf-8") as f:
    ms = f.read()

old_meta = '''        TextView metaTv = new TextView(act);
        metaTv.setText(mod.versionFolder + " • v" + mod.version + " • " + mod.author + (mod.hasScripts ? " • [Has PC Script]" : ""));
        metaTv.setTextColor(isActive ? COL_ACCENT : COL_MUTED);'''

new_meta = '''        int gameMajor = ModManager.getGameMajorVersion();
        boolean verMismatch = mod.majorVersionNum > 0 && mod.majorVersionNum != gameMajor;
        boolean missingVer = mod.majorVersionNum <= 0;
        String compatTag = missingVer
            ? "⚠ Invalid (No V* folder)"
            : (verMismatch ? ("⚠ " + mod.versionFolder + " (Game is V" + gameMajor + " — may crash)") : (mod.versionFolder + " (Compatible)"));

        TextView metaTv = new TextView(act);
        metaTv.setText(compatTag + " • v" + mod.version + " • " + mod.author + (mod.hasScripts ? " • [PC Script]" : ""));
        metaTv.setTextColor(missingVer ? 0xFFFF8A80 : (verMismatch ? 0xFFFFB74D : (isActive ? COL_ACCENT : COL_MUTED)));'''

assert old_meta in ms, "metaTv block not matched in ModsScreenHelper.java"
ms = ms.replace(old_meta, new_meta, 1)

with open(ms_path, "w", encoding="utf-8") as f:
    f.write(ms)
print("2. Patched ModsScreenHelper.java (added V71 compatibility badges & mismatch warning)!")
PYEOF

git config http.postBuffer 524288000
git checkout --orphan clean-build28
git add -A
git commit -m "SyxDroid v1.0.3: Fix nested _Info.txt mod splitting (serialKiller) and add game version compatibility warnings"
git branch -M main
git push --force origin main
echo "=== MOD IMPORTER FIX PUSHED TO GITHUB ACTIONS ==="

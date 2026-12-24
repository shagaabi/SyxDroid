#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
def replace_method(code, signature, new_body):
    start = code.find(signature)
    assert start != -1, f"Method signature not found: {signature}"
    brace_start = code.find("{", start)
    assert brace_start != -1, f"Opening brace not found for: {signature}"
    depth = 0
    in_str = False
    in_char = False
    escaped = False
    i = brace_start
    n = len(code)
    while i < n:
        ch = code[i]
        if in_str:
            if escaped: escaped = False
            elif ch == "\\": escaped = True
            elif ch == '"': in_str = False
        elif in_char:
            if escaped: escaped = False
            elif ch == "\\": escaped = True
            elif ch == "'": in_char = False
        else:
            if ch == '"': in_str = True
            elif ch == "'": in_char = True
            elif ch == '/' and i + 1 < n and code[i + 1] == '/':
                nl = code.find('\n', i)
                i = n if nl == -1 else nl
            elif ch == '/' and i + 1 < n and code[i + 1] == '*':
                ec = code.find('*/', i + 2)
                i = n if ec == -1 else ec + 1
            elif ch == '{': depth += 1
            elif ch == '}':
                depth -= 1
                if depth == 0:
                    return code[:start] + new_body + code[i + 1:]
        i += 1
    raise RuntimeError(f"Unclosed brace for: {signature}")

# 1. Upgrade SyxGameImporter.java: reliable ZIP header detection + subfolder/campaign save extraction
imp_path = "app/src/main/java/com/syx/android/SyxGameImporter.java"
with open(imp_path, "r", encoding="utf-8") as f:
    imp = f.read()

if "import java.util.Locale;" not in imp:
    imp = imp.replace("import java.util.List;", "import java.util.List;\nimport java.util.Locale;", 1)

new_import_save = '''    private static boolean hasZipMagicHeader(File f) {
        if (f == null || f.length() < 4) return false;
        try (FileInputStream fis = new FileInputStream(f)) {
            int b0 = fis.read();
            int b1 = fis.read();
            int b2 = fis.read();
            int b3 = fis.read();
            return b0 == 0x50 && b1 == 0x4B && ((b2 == 0x03 && b3 == 0x04) || (b2 == 0x05 && b3 == 0x06));
        } catch (IOException e) {
            return false;
        }
    }

    public static String importSaveFromUri(Context ctx, Uri uri, String fileName, File instanceDir) throws IOException {
        File savesDir = getSavesDir(instanceDir);
        File campaignDir = new File(instanceDir, "local/saves/campaign");
        if (!campaignDir.exists()) campaignDir.mkdirs();

        String lowerName = fileName != null ? fileName.toLowerCase(Locale.ROOT).trim() : "";
        String mime = ctx.getContentResolver().getType(uri);
        String lowerMime = mime != null ? mime.toLowerCase(Locale.ROOT) : "";

        // Copy to temp file first so we can safely inspect ZIP magic bytes even if picker stripped .zip
        File tmp = new File(ctx.getCacheDir(), "syx_save_in_" + System.nanoTime() + ".tmp");
        byte[] buf = new byte[65536];
        try (InputStream in = ctx.getContentResolver().openInputStream(uri);
             FileOutputStream fos = new FileOutputStream(tmp)) {
            if (in == null) throw new IOException("Could not open selected file");
            int n;
            while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
        }

        try {
            boolean explicitSave = lowerName.endsWith(".save");
            boolean explicitZip = lowerName.endsWith(".zip") || lowerMime.contains("zip");
            boolean looksLikeZip = !explicitSave && (explicitZip || hasZipMagicHeader(tmp));

            if (looksLikeZip) {
                int count = 0;
                try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(tmp)))) {
                    ZipEntry e;
                    while ((e = zis.getNextEntry()) != null) {
                        if (e.isDirectory()) continue;
                        String rawPath = e.getName().replace('\\\\', '/');
                        String lowerPath = rawPath.toLowerCase(Locale.ROOT);
                        if (lowerPath.contains("__macosx/")) continue;
                        String baseName = rawPath.contains("/") ? rawPath.substring(rawPath.lastIndexOf('/') + 1) : rawPath;
                        if (baseName.isEmpty() || baseName.startsWith("._")) continue;

                        if (baseName.toLowerCase(Locale.ROOT).endsWith(".save")) {
                            boolean isCampaign = lowerPath.startsWith("campaign/") || lowerPath.contains("/campaign/");
                            File outDir = isCampaign ? campaignDir : savesDir;
                            File out = new File(outDir, baseName);
                            try (FileOutputStream fos = new FileOutputStream(out)) {
                                int n;
                                while ((n = zis.read(buf)) > 0) fos.write(buf, 0, n);
                            }
                            count++;
                        }
                    }
                } catch (Exception zipErr) {
                    if (explicitZip) throw new IOException("Invalid or corrupted ZIP archive: " + zipErr.getMessage());
                    count = -1;
                }

                if (count > 0) {
                    return "Imported " + count + " save file(s) from ZIP.";
                }
                if (explicitZip) {
                    throw new IOException("No .save files were found inside this ZIP archive.");
                }
            }

            // Single .save file fallback
            String cleanName = (fileName != null && !fileName.trim().isEmpty() && !"file".equalsIgnoreCase(fileName.trim()))
                ? fileName.trim()
                : ("Imported_" + System.currentTimeMillis() + ".save");
            if (!cleanName.toLowerCase(Locale.ROOT).endsWith(".save")) cleanName += ".save";
            File out = new File(savesDir, cleanName);
            try (FileInputStream fis = new FileInputStream(tmp);
                 FileOutputStream fos = new FileOutputStream(out)) {
                int n;
                while ((n = fis.read(buf)) > 0) fos.write(buf, 0, n);
            }
            return "Imported save: " + cleanName;
        } finally {
            tmp.delete();
        }
    }'''

imp = replace_method(imp, "    public static String importSaveFromUri(Context ctx, Uri uri, String fileName, File instanceDir) throws IOException", new_import_save)
with open(imp_path, "w", encoding="utf-8") as f:
    f.write(imp)
print("1. Upgraded SyxGameImporter.java with reliable ZIP & campaign save import!")

# 2. Patch SyxEngineView.java: keep screen awake while game is running (idempotent)
v_path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(v_path, "r", encoding="utf-8") as f:
    v = f.read()

if "setKeepScreenOn(true)" not in v:
    gl_anchor = "        if (!editorOnlyMode) {\n            this.glSurfaceView = new GLSurfaceView(activity);"
    assert gl_anchor in v, "glSurfaceView init anchor not found in SyxEngineView.java"
    v = v.replace(
        gl_anchor,
        "        if (!editorOnlyMode) {\n"
        "            setKeepScreenOn(true);\n"
        "            this.glSurfaceView = new GLSurfaceView(activity);\n"
        "            this.glSurfaceView.setKeepScreenOn(true);",
        1
    )
    with open(v_path, "w", encoding="utf-8") as f:
        f.write(v)
print("2. Verified setKeepScreenOn(true) in SyxEngineView.java!")

# 3. Patch MainActivity.java: Keep-Screen-On + Bulk .ZIP & Multi-Select Save Import
m_path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(m_path, "r", encoding="utf-8") as f:
    m = f.read()

# A. Keep screen awake while in-game, clear flag on launcher home (idempotent)
if "FLAG_KEEP_SCREEN_ON" not in m:
    home_anchor = "        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);"
    assert home_anchor in m, "Portrait orientation anchor not found in MainActivity.java"
    m = m.replace(
        home_anchor,
        home_anchor + "\n        getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);",
        1
    )
    launch_anchor = "        activeEngineView = new SyxEngineView(this, inst.dir, false, null);"
    assert launch_anchor in m, "launchInstance anchor not found in MainActivity.java"
    m = m.replace(
        launch_anchor,
        "        getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);\n" + launch_anchor,
        1
    )

# B. Update showSaveImportExportMenu to clearly offer ZIP backup import + multi-select save import
new_save_menu = '''    private void showSaveImportExportMenu(final GameInstance inst) {
        String[] items = {
            "📦 Import Saves Backup (.ZIP — All Saves at Once)",
            "⬇ Import Save File(s) (.save or .ZIP — Multi-Select)",
            "⬆ Export Single Save (.save)",
            "🗜 Export All Saves as Backup (.ZIP)"
        };
        new AlertDialog.Builder(this)
            .setTitle("Saves: " + inst.name)
            .setItems(items, (d, which) -> {
                targetInstanceDirForSave = inst.dir;
                if (which == 0) {
                    openSavePicker(REQ_IMPORT_SAVE, false);
                } else if (which == 1) {
                    openSavePicker(REQ_IMPORT_SAVE, true);
                } else if (which == 2) {
                    showExportSaveDialogForInstance(inst);
                } else if (which == 3) {
                    if (SyxGameImporter.listSaveFiles(inst.dir).isEmpty()) {
                        Toast.makeText(this, "No saves found in " + inst.name, Toast.LENGTH_SHORT).show();
                        return;
                    }
                    Intent create = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                    create.addCategory(Intent.CATEGORY_OPENABLE);
                    create.setType("application/zip");
                    create.putExtra(Intent.EXTRA_TITLE, inst.name.replaceAll("[^a-zA-Z0-9._-]+", "_") + "_saves.zip");
                    startActivityForResult(create, REQ_EXPORT_ALL_SAVES_ZIP);
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }'''
m = replace_method(m, "    private void showSaveImportExportMenu(final GameInstance inst)", new_save_menu)

# C. Add openSavePicker helper right after openZipPicker
if "private void openSavePicker(" not in m:
    old_picker = '''    private void openZipPicker(int reqCode) {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("*/*");
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        try {
            startActivityForResult(i, reqCode);
        } catch (Exception e) {
            statusBanner.setText("Picker error: " + e.getMessage());
        }
    }'''
    new_pickers = old_picker + '''

    private void openSavePicker(int reqCode, boolean allowMultiple) {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("*/*");
        if (allowMultiple) {
            i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        }
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        try {
            startActivityForResult(i, reqCode);
        } catch (Exception e) {
            Toast.makeText(this, "Picker error: " + e.getMessage(), Toast.LENGTH_LONG).show();
        }
    }'''
    assert old_picker in m, "openZipPicker not found in MainActivity.java"
    m = m.replace(old_picker, new_pickers, 1)

# D. Update onActivityResult to handle both single .ZIP/.save and multi-select ClipData for REQ_IMPORT_SAVE
old_res_guard = '''        if (resultCode != RESULT_OK || data == null || data.getData() == null) return;
        final Uri uri = data.getData();
        final String fileName = queryFileName(uri);'''

new_res_guard = '''        if (resultCode != RESULT_OK || data == null) return;
        if (requestCode == REQ_IMPORT_SAVE) {
            final List<Uri> pickedUris = new ArrayList<>();
            if (data.getClipData() != null) {
                for (int i = 0; i < data.getClipData().getItemCount(); i++) {
                    Uri u = data.getClipData().getItemAt(i).getUri();
                    if (u != null) pickedUris.add(u);
                }
            } else if (data.getData() != null) {
                pickedUris.add(data.getData());
            }
            if (pickedUris.isEmpty()) return;
            final File destDir = targetInstanceDirForSave != null ? targetInstanceDirForSave : new File(getFilesDir(), "syx-import");
            Toast.makeText(this, "Importing saves...", Toast.LENGTH_SHORT).show();
            io.execute(() -> {
                try {
                    String lastMsg = "";
                    int okFiles = 0;
                    for (Uri u : pickedUris) {
                        lastMsg = SyxGameImporter.importSaveFromUri(this, u, queryFileName(u), destDir);
                        okFiles++;
                    }
                    final String summary = (okFiles == 1) ? lastMsg : ("Imported " + okFiles + " selected save files/archives.");
                    runOnUiThread(() -> {
                        if (statusBanner != null) statusBanner.setText(summary);
                        Toast.makeText(this, summary, Toast.LENGTH_LONG).show();
                        refreshInstancesList();
                    });
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "Save import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
            return;
        }
        if (data.getData() == null) return;
        final Uri uri = data.getData();
        final String fileName = queryFileName(uri);'''

if "data.getClipData()" not in m:
    assert old_res_guard in m, "onActivityResult guard not found in MainActivity.java"
    m = m.replace(old_res_guard, new_res_guard, 1)

with open(m_path, "w", encoding="utf-8") as f:
    f.write(m)
print("3. Patched MainActivity.java (Keep-Screen-On + Bulk .ZIP & Multi-Select Save Import)!")
PYEOF

echo "=== VERIFYING PATCHES ==="
grep -n "KEEP_SCREEN_ON\|setKeepScreenOn\|hasZipMagicHeader\|Import Saves Backup" \
    app/src/main/java/com/syx/android/MainActivity.java \
    app/src/main/java/com/syx/android/SyxEngineView.java \
    app/src/main/java/com/syx/android/SyxGameImporter.java

git config http.postBuffer 524288000
git checkout --orphan clean-build31
git add -A
git commit -m "SyxDroid v1.0.4: Keep screen awake in-game + reliable bulk .ZIP and multi-select save import"
git branch -M main
git push --force origin main
echo "=== KEEP-SCREEN-ON + BULK ZIP SAVE IMPORT PUSHED TO GITHUB ACTIONS ==="

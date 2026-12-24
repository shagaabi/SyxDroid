package com.syx.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;
import java.util.List;

public final class ControlCustomizer {
    public interface Listener {
        void onControlAdded(ControlButtonSpec spec);
        void onControlDeleted(ControlButtonSpec spec);
        void onChanged();
    }

    private interface IntCallback {
        void onPick(int value);
    }

    private static final String[] SHAPE_LABELS = {
        "Circle", "Rounded Square", "Sharp Rectangle", "Pill / Capsule", "Diamond", "Hexagon"
    };
    private static final String[] SHAPE_VALUES = {
        ControlButtonSpec.SHAPE_CIRCLE,
        ControlButtonSpec.SHAPE_ROUNDED,
        ControlButtonSpec.SHAPE_RECT,
        ControlButtonSpec.SHAPE_PILL,
        ControlButtonSpec.SHAPE_DIAMOND,
        ControlButtonSpec.SHAPE_HEXAGON
    };

    private static final String[] COLOR_NAMES = {
        "Default Theme", "Transparent", "Dark Slate", "Jet Black",
        "Pure White", "Emerald Green", "Sky Cyan", "Royal Blue",
        "Gold Amber", "Flame Orange", "Crimson Red", "Neon Pink",
        "Royal Purple", "Lime Green", "Custom Hex (#RRGGBB)..."
    };
    private static final int[] COLOR_VALUES = {
        0, -1, 0xFF242C34, 0xFF101317,
        0xFFFFFFFF, 0xFF2ECC71, 0xFF00BCD4, 0xFF2979FF,
        0xFFFFC107, 0xFFFF6D00, 0xFFE53935, 0xFFFF4081,
        0xFFAB47BC, 0xFF76FF03, 0x12345678
    };

    private static int dp(Context ctx, int d) {
        return Math.round(d * ctx.getResources().getDisplayMetrics().density);
    }

    // ===================== ADD CONTROL HUB =====================
    public static void showAddControlDialog(final Activity act, final List<ControlButtonSpec> allSpecs, final Listener cb) {
        String[] choices = {
            "⌨ Add Any Keyboard Key (A-Z, 0-9, F1-F12, Arrows, Combos...)",
            "🕹 Add Custom 4-Key Joystick (Pick Any 4 Keys)",
            "🖱 Add Mouse Trackpad Joystick",
            "🖱 Add Mouse / Zoom Button (L-CLK, R-CLK, Zoom +/-)",
            "⚙ Add Modifier / Utility (Shift, Ctrl, Alt, Keyboard, Menu, Hide)",
            "⚡ Quick Songs of Syx Shortcuts (Pause, Speeds, Throne, Quicksave...)"
        };
        new AlertDialog.Builder(act)
            .setTitle("Add Custom Control")
            .setItems(choices, (d, which) -> {
                if (which == 0) {
                    showCreateKeyboardKeyDialog(act, allSpecs, cb);
                } else if (which == 1) {
                    showCreateCustomJoystickDialog(act, allSpecs, cb);
                } else if (which == 2) {
                    ControlButtonSpec s = new ControlButtonSpec("mstick_" + System.currentTimeMillis(), "🖱", "MOUSE_STICK", 0, 0.50f, 0.50f, 88, true);
                    cb.onControlAdded(s);
                    showEditControlDialog(act, s, allSpecs, cb);
                } else if (which == 3) {
                    showAddMouseButtonDialog(act, cb);
                } else if (which == 4) {
                    showAddUtilityDialog(act, cb);
                } else {
                    showAddSyxPresetsDialog(act, cb);
                }
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private static void showCreateKeyboardKeyDialog(final Activity act, final List<ControlButtonSpec> allSpecs, final Listener cb) {
        pickAnyKey(act, "Select Keyboard Key", 32, code -> {
            String autoLabel = KeyCodeCatalog.shortNameFor(code);
            ControlButtonSpec s = new ControlButtonSpec("key_" + System.currentTimeMillis(), autoLabel, "KEY", code, 0.48f, 0.45f, 44, true);
            cb.onControlAdded(s);
            // Open full customizer immediately so user can set modifiers, shape, label & color
            showEditControlDialog(act, s, allSpecs, cb);
        });
    }

    private static void showCreateCustomJoystickDialog(final Activity act, final List<ControlButtonSpec> allSpecs, final Listener cb) {
        ControlButtonSpec s = new ControlButtonSpec("stick_" + System.currentTimeMillis(), "🕹", "CUSTOM_STICK", 0, 0.48f, 0.48f, 92, true);
        s.keyUp = 87;    // W
        s.keyDown = 83;  // S
        s.keyLeft = 65;  // A
        s.keyRight = 68; // D
        cb.onControlAdded(s);
        showEditJoystickKeysDialog(act, s, () -> showEditControlDialog(act, s, allSpecs, cb));
    }

    private static void showAddMouseButtonDialog(final Activity act, final Listener cb) {
        String[] labels = {"Left-Click (L-CLK)", "Right-Click (R-CLK)", "Zoom In (N + Wheel Up)", "Zoom Out (B + Wheel Down)"};
        String[] types = {"LCLICK", "RCLICK", "ZOOM_IN_N", "ZOOM_OUT_B"};
        String[] shorts = {"L-CLK", "R-CLK", "🔍+ N", "🔍- B"};
        int[] codes = {0, 0, 78, 66};
        new AlertDialog.Builder(act)
            .setTitle("Add Mouse / Zoom Button")
            .setItems(labels, (d, w) -> {
                ControlButtonSpec s = new ControlButtonSpec("m_" + System.currentTimeMillis(), shorts[w], types[w], codes[w], 0.48f, 0.48f, 48, true);
                cb.onControlAdded(s);
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private static void showAddUtilityDialog(final Activity act, final Listener cb) {
        String[] labels = {
            "Shift Toggle (⇧ SHFT)", "Ctrl Toggle (⌃ CTRL)", "Alt Toggle (⎇ ALT)",
            "On-Screen Keyboard (⌨)", "SyxDroid Quick Menu (⚙)", "Hide / Show HUD (👁)"
        };
        String[] types = {"MOD_SHIFT", "MOD_CTRL", "MOD_ALT", "KEYBOARD", "MENU", "HIDE_HUD"};
        String[] shorts = {"⇧ SHFT", "⌃ CTRL", "⎇ ALT", "⌨", "⚙", "👁"};
        int[] codes = {340, 341, 342, 0, 0, 0};
        new AlertDialog.Builder(act)
            .setTitle("Add Modifier / Utility Button")
            .setItems(labels, (d, w) -> {
                ControlButtonSpec s = new ControlButtonSpec("u_" + System.currentTimeMillis(), shorts[w], types[w], codes[w], 0.48f, 0.48f, 42, w >= 3);
                cb.onControlAdded(s);
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private static void showAddSyxPresetsDialog(final Activity act, final Listener cb) {
        String[] labels = {
            "Pause (1)", "Speed 1x / 1/4x (2)", "Speed 5x (3)", "Speed 25x / 250x (4)",
            "Rotate (R)", "Increase Size (E)", "Decrease Size (Q)",
            "Inspect / Show (Space)", "Select All (Ctrl + Space)",
            "Minimap (M)", "Center Throne (Ctrl + A)", "Search (Ctrl + F)", "Quicksave (Ctrl + S)",
            "Screenshot (Print Screen)", "Stats / Debugger (F11)", "Toggle View (Tab)"
        };
        String[] shorts = {
            "⏸ ||", "1x", "5x", "25x",
            "↻ R", "+ E", "- Q",
            "🔍 SPC", "☑ C+SP",
            "🗺 M", "👑 C+A", "🔎 C+F", "💾 C+S",
            "📸 PRT", "F11", "⇄ TAB"
        };
        String[] types = {
            "KEY", "KEY", "KEY", "KEY",
            "KEY", "KEY", "KEY",
            "KEY", "CTRL_COMBO",
            "KEY", "CTRL_COMBO", "CTRL_COMBO", "CTRL_COMBO",
            "KEY", "KEY", "KEY"
        };
        int[] codes = {
            49, 50, 51, 52,
            82, 69, 81,
            32, 32,
            77, 65, 70, 83,
            283, 300, 258
        };
        new AlertDialog.Builder(act)
            .setTitle("Songs of Syx Shortcuts")
            .setItems(labels, (d, w) -> {
                ControlButtonSpec s = new ControlButtonSpec("syx_" + System.currentTimeMillis(), shorts[w], types[w], codes[w], 0.48f, 0.45f, 42, false);
                cb.onControlAdded(s);
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    // ===================== FULL KEYBOARD PICKER =====================
    public static void pickAnyKey(final Activity act, final String title, final int currentCode, final IntCallback onPicked) {
        new AlertDialog.Builder(act)
            .setTitle(title + " (Now: " + KeyCodeCatalog.shortNameFor(currentCode) + ")")
            .setItems(KeyCodeCatalog.CATEGORIES, (d, catIdx) -> {
                final List<KeyCodeCatalog.KeyEntry> entries = KeyCodeCatalog.getByCategory(KeyCodeCatalog.CATEGORIES[catIdx]);
                String[] names = new String[entries.size()];
                for (int i = 0; i < entries.size(); i++) {
                    KeyCodeCatalog.KeyEntry e = entries.get(i);
                    names[i] = e.name + "  [" + e.shortLabel + "]";
                }
                new AlertDialog.Builder(act)
                    .setTitle(KeyCodeCatalog.CATEGORIES[catIdx])
                    .setItems(names, (d2, kIdx) -> onPicked.onPick(entries.get(kIdx).code))
                    .setNegativeButton("Back", (d2, w2) -> pickAnyKey(act, title, currentCode, onPicked))
                    .show();
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    // ===================== EDIT SELECTED CONTROL =====================
    public static void showEditControlDialog(final Activity act, final ControlButtonSpec spec, final List<ControlButtonSpec> allSpecs, final Listener cb) {
        if (spec == null) {
            Toast.makeText(act, "Tap a button or joystick first to select it", Toast.LENGTH_SHORT).show();
            return;
        }

        ScrollView scroll = new ScrollView(act);
        LinearLayout root = new LinearLayout(act);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(act, 16), dp(act, 12), dp(act, 16), dp(act, 12));
        scroll.addView(root);

        // 1. Custom Label
        addSectionTitle(act, root, "Label & Binding");
        final EditText labelInput = new EditText(act);
        labelInput.setText(spec.label);
        labelInput.setHint("Button text or emoji");
        labelInput.setSingleLine(true);
        root.addView(labelInput);

        // 2. Key / Joystick Binding
        if (spec.isKeyStick()) {
            final Button joyKeysBtn = styledBtn(act,
                "🕹 4-Way Keys: ↑" + KeyCodeCatalog.shortNameFor(spec.keyUp)
                    + " ↓" + KeyCodeCatalog.shortNameFor(spec.keyDown)
                    + " ←" + KeyCodeCatalog.shortNameFor(spec.keyLeft)
                    + " →" + KeyCodeCatalog.shortNameFor(spec.keyRight));
            joyKeysBtn.setOnClickListener(v -> showEditJoystickKeysDialog(act, spec, () -> {
                joyKeysBtn.setText("🕹 4-Way Keys: ↑" + KeyCodeCatalog.shortNameFor(spec.keyUp)
                    + " ↓" + KeyCodeCatalog.shortNameFor(spec.keyDown)
                    + " ←" + KeyCodeCatalog.shortNameFor(spec.keyLeft)
                    + " →" + KeyCodeCatalog.shortNameFor(spec.keyRight));
                cb.onChanged();
            }));
            root.addView(joyKeysBtn);
        } else if ("KEY".equals(spec.actionType) || "CTRL_COMBO".equals(spec.actionType) || "SHIFT_COMBO".equals(spec.actionType) || "ALT_COMBO".equals(spec.actionType)) {
            final Button keyPickBtn = styledBtn(act, "⌨ Change Key: " + KeyCodeCatalog.fullNameFor(spec.keyCode) + " [" + KeyCodeCatalog.shortNameFor(spec.keyCode) + "]");
            keyPickBtn.setOnClickListener(v -> pickAnyKey(act, "Choose Keyboard Key", spec.keyCode, code -> {
                spec.keyCode = code;
                keyPickBtn.setText("⌨ Change Key: " + KeyCodeCatalog.fullNameFor(code) + " [" + KeyCodeCatalog.shortNameFor(code) + "]");
                cb.onChanged();
            }));
            root.addView(keyPickBtn);

            LinearLayout modRow = new LinearLayout(act);
            modRow.setOrientation(LinearLayout.HORIZONTAL);
            modRow.setGravity(Gravity.CENTER_VERTICAL);
            final CheckBox cbShift = new CheckBox(act);
            cbShift.setText("Shift");
            cbShift.setChecked((spec.modMask & 1) != 0 || "SHIFT_COMBO".equals(spec.actionType));
            final CheckBox cbCtrl = new CheckBox(act);
            cbCtrl.setText("Ctrl");
            cbCtrl.setChecked((spec.modMask & 2) != 0 || "CTRL_COMBO".equals(spec.actionType));
            final CheckBox cbAlt = new CheckBox(act);
            cbAlt.setText("Alt");
            cbAlt.setChecked((spec.modMask & 4) != 0 || "ALT_COMBO".equals(spec.actionType));
            View.OnClickListener modSync = v -> {
                int mask = (cbShift.isChecked() ? 1 : 0) | (cbCtrl.isChecked() ? 2 : 0) | (cbAlt.isChecked() ? 4 : 0);
                spec.modMask = mask;
                spec.actionType = "KEY";
                cb.onChanged();
            };
            cbShift.setOnClickListener(modSync);
            cbCtrl.setOnClickListener(modSync);
            cbAlt.setOnClickListener(modSync);
            modRow.addView(cbShift);
            modRow.addView(cbCtrl);
            modRow.addView(cbAlt);
            root.addView(modRow);
        }

        // 3. Shape Picker
        addSectionTitle(act, root, "Shape & Dimensions");
        final Button shapeBtn = styledBtn(act, "🔷 Shape: " + shapeNameFor(spec.effectiveShape()));
        shapeBtn.setOnClickListener(v -> new AlertDialog.Builder(act)
            .setTitle("Select Control Shape")
            .setItems(SHAPE_LABELS, (d, w) -> {
                spec.shape = SHAPE_VALUES[w];
                spec.circular = ControlButtonSpec.SHAPE_CIRCLE.equals(spec.shape);
                shapeBtn.setText("🔷 Shape: " + SHAPE_LABELS[w]);
                cb.onChanged();
            })
            .show());
        root.addView(shapeBtn);

        // Size / Width / Height / Opacity Sliders
        final int curW = spec.effectiveWidthDp();
        final int curH = spec.effectiveHeightDp();
        final TextView wLbl = addSlider(act, root, "Width: " + curW + " dp", 24, 180, curW, val -> {
            spec.widthDp = val;
            if (spec.isJoystick()) {
                spec.sizeDp = val;
                spec.heightDp = val;
            }
            cb.onChanged();
        });
        if (!spec.isJoystick()) {
            addSlider(act, root, "Height: " + curH + " dp", 24, 160, curH, val -> {
                spec.heightDp = val;
                spec.sizeDp = val;
                cb.onChanged();
            });
        } else {
            wLbl.setText("Joystick Size: " + curW + " dp");
        }

        addSlider(act, root, "Opacity: " + spec.opacityPct + "%", 15, 100, spec.opacityPct, val -> {
            spec.opacityPct = val;
            cb.onChanged();
        });

        // 4. Colors (Per-Button + Apply to All)
        addSectionTitle(act, root, "Colors (This Control or All)");
        final Button fillColBtn = colorRowBtn(act, "Fill Color", spec.bgColor);
        fillColBtn.setOnClickListener(v -> pickColor(act, "Fill Color", spec.bgColor, col -> {
            spec.bgColor = col;
            updateColorBtn(act, fillColBtn, "Fill Color", col);
            cb.onChanged();
        }));
        root.addView(fillColBtn);

        final Button borderColBtn = colorRowBtn(act, "Border Color", spec.borderColor);
        borderColBtn.setOnClickListener(v -> pickColor(act, "Border Color", spec.borderColor, col -> {
            spec.borderColor = col;
            updateColorBtn(act, borderColBtn, "Border Color", col);
            cb.onChanged();
        }));
        root.addView(borderColBtn);

        final Button textColBtn = colorRowBtn(act, "Text / Knob Color", spec.textColor);
        textColBtn.setOnClickListener(v -> pickColor(act, "Text / Knob Color", spec.textColor, col -> {
            spec.textColor = col;
            updateColorBtn(act, textColBtn, "Text / Knob Color", col);
            cb.onChanged();
        }));
        root.addView(textColBtn);

        Button applyAllBtn = styledBtn(act, "🎨 Apply This Style (Colors & Opacity) to ALL Controls");
        applyAllBtn.setOnClickListener(v -> {
            for (ControlButtonSpec other : allSpecs) {
                other.bgColor = spec.bgColor;
                other.borderColor = spec.borderColor;
                other.textColor = spec.textColor;
                other.opacityPct = spec.opacityPct;
            }
            cb.onChanged();
            Toast.makeText(act, "Applied colors & opacity to all " + allSpecs.size() + " controls!", Toast.LENGTH_SHORT).show();
        });
        root.addView(applyAllBtn);

        // 5. Duplicate / Reset Shape / Delete
        LinearLayout actRow = new LinearLayout(act);
        actRow.setOrientation(LinearLayout.HORIZONTAL);
        Button dupBtn = styledBtn(act, "📋 Duplicate");
        dupBtn.setOnClickListener(v -> {
            spec.label = labelInput.getText().toString();
            ControlButtonSpec copy = spec.copy();
            copy.id = "dup_" + System.currentTimeMillis();
            copy.normX = Math.min(0.88f, spec.normX + 0.05f);
            copy.normY = Math.min(0.85f, spec.normY + 0.05f);
            cb.onControlAdded(copy);
            Toast.makeText(act, "Duplicated control!", Toast.LENGTH_SHORT).show();
        });
        actRow.addView(dupBtn, new LinearLayout.LayoutParams(0, -2, 1f));
        root.addView(actRow);

        new AlertDialog.Builder(act)
            .setTitle("Customize: " + spec.label)
            .setView(scroll)
            .setPositiveButton("Save", (d, w) -> {
                String txt = labelInput.getText().toString().trim();
                if (!txt.isEmpty()) spec.label = txt;
                cb.onChanged();
            })
            .setNeutralButton("Delete", (d, w) -> cb.onControlDeleted(spec))
            .setNegativeButton("Close", (d, w) -> {
                String txt = labelInput.getText().toString().trim();
                if (!txt.isEmpty()) spec.label = txt;
                cb.onChanged();
            })
            .show();
    }

    // ===================== GLOBAL COLOR THEME FOR ALL CONTROLS =====================
    public static void showGlobalThemeDialog(final Activity act, final List<ControlButtonSpec> allSpecs, final Listener cb) {
        String[] options = {
            "Set Fill Color for ALL Controls",
            "Set Border Color for ALL Controls",
            "Set Text / Knob Color for ALL Controls",
            "Set Shape for ALL Buttons (Keeps Joysticks)",
            "Set Opacity for ALL Controls",
            "Reset ALL Colors & Opacity to Default"
        };
        new AlertDialog.Builder(act)
            .setTitle("Global Controls Theme")
            .setItems(options, (d, which) -> {
                if (which == 0) {
                    pickColor(act, "Fill Color (All Controls)", 0, col -> {
                        for (ControlButtonSpec s : allSpecs) s.bgColor = col;
                        cb.onChanged();
                    });
                } else if (which == 1) {
                    pickColor(act, "Border Color (All Controls)", 0, col -> {
                        for (ControlButtonSpec s : allSpecs) s.borderColor = col;
                        cb.onChanged();
                    });
                } else if (which == 2) {
                    pickColor(act, "Text / Knob Color (All Controls)", 0, col -> {
                        for (ControlButtonSpec s : allSpecs) s.textColor = col;
                        cb.onChanged();
                    });
                } else if (which == 3) {
                    new AlertDialog.Builder(act)
                        .setTitle("Shape for All Buttons")
                        .setItems(SHAPE_LABELS, (d2, w) -> {
                            for (ControlButtonSpec s : allSpecs) {
                                if (!s.isJoystick()) {
                                    s.shape = SHAPE_VALUES[w];
                                    s.circular = ControlButtonSpec.SHAPE_CIRCLE.equals(s.shape);
                                }
                            }
                            cb.onChanged();
                        })
                        .show();
                } else if (which == 4) {
                    String[] opLabels = {"100% (Full)", "80%", "60%", "40%", "25%"};
                    int[] opVals = {100, 80, 60, 40, 25};
                    new AlertDialog.Builder(act)
                        .setTitle("Opacity for All Controls")
                        .setItems(opLabels, (d2, w) -> {
                            for (ControlButtonSpec s : allSpecs) s.opacityPct = opVals[w];
                            cb.onChanged();
                        })
                        .show();
                } else {
                    for (ControlButtonSpec s : allSpecs) {
                        s.bgColor = 0;
                        s.borderColor = 0;
                        s.textColor = 0;
                        s.opacityPct = 100;
                    }
                    cb.onChanged();
                    Toast.makeText(act, "All control colors reset to default", Toast.LENGTH_SHORT).show();
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }

    // ===================== 4-WAY JOYSTICK KEY CONFIG =====================
    public static void showEditJoystickKeysDialog(final Activity act, final ControlButtonSpec spec, final Runnable onDone) {
        String[] items = {
            "↑ Up Key: " + KeyCodeCatalog.fullNameFor(spec.keyUp) + " [" + KeyCodeCatalog.shortNameFor(spec.keyUp) + "]",
            "↓ Down Key: " + KeyCodeCatalog.fullNameFor(spec.keyDown) + " [" + KeyCodeCatalog.shortNameFor(spec.keyDown) + "]",
            "← Left Key: " + KeyCodeCatalog.fullNameFor(spec.keyLeft) + " [" + KeyCodeCatalog.shortNameFor(spec.keyLeft) + "]",
            "→ Right Key: " + KeyCodeCatalog.fullNameFor(spec.keyRight) + " [" + KeyCodeCatalog.shortNameFor(spec.keyRight) + "]",
            "Preset: WASD (Camera)",
            "Preset: Arrow Keys (↑ ↓ ← →)",
            "Preset: IJKL"
        };
        new AlertDialog.Builder(act)
            .setTitle("Configure 4 Joystick Directions")
            .setItems(items, (d, which) -> {
                if (which == 0) {
                    pickAnyKey(act, "Joystick UP Key", spec.keyUp, c -> { spec.keyUp = c; showEditJoystickKeysDialog(act, spec, onDone); });
                } else if (which == 1) {
                    pickAnyKey(act, "Joystick DOWN Key", spec.keyDown, c -> { spec.keyDown = c; showEditJoystickKeysDialog(act, spec, onDone); });
                } else if (which == 2) {
                    pickAnyKey(act, "Joystick LEFT Key", spec.keyLeft, c -> { spec.keyLeft = c; showEditJoystickKeysDialog(act, spec, onDone); });
                } else if (which == 3) {
                    pickAnyKey(act, "Joystick RIGHT Key", spec.keyRight, c -> { spec.keyRight = c; showEditJoystickKeysDialog(act, spec, onDone); });
                } else if (which == 4) {
                    spec.keyUp = 87; spec.keyDown = 83; spec.keyLeft = 65; spec.keyRight = 68;
                    showEditJoystickKeysDialog(act, spec, onDone);
                } else if (which == 5) {
                    spec.keyUp = 265; spec.keyDown = 264; spec.keyLeft = 263; spec.keyRight = 262;
                    showEditJoystickKeysDialog(act, spec, onDone);
                } else {
                    spec.keyUp = 73; spec.keyDown = 75; spec.keyLeft = 74; spec.keyRight = 76;
                    showEditJoystickKeysDialog(act, spec, onDone);
                }
            })
            .setPositiveButton("Done", (d, w) -> {
                if (onDone != null) onDone.run();
            })
            .show();
    }

    // ===================== COLOR PICKER (PRESETS + CUSTOM HEX) =====================
    private static void pickColor(final Activity act, final String title, final int currentColor, final IntCallback cb) {
        new AlertDialog.Builder(act)
            .setTitle(title)
            .setItems(COLOR_NAMES, (d, w) -> {
                int val = COLOR_VALUES[w];
                if (val == 0x12345678) {
                    final EditText hexInput = new EditText(act);
                    hexInput.setInputType(InputType.TYPE_CLASS_TEXT);
                    hexInput.setHint("#FF5722");
                    if (currentColor != 0 && currentColor != -1) {
                        hexInput.setText(String.format("#%06X", currentColor & 0xFFFFFF));
                    } else {
                        hexInput.setText("#5CE67C");
                    }
                    new AlertDialog.Builder(act)
                        .setTitle("Enter Hex Color (#RRGGBB)")
                        .setView(hexInput)
                        .setPositiveButton("Apply", (d2, w2) -> {
                            try {
                                String raw = hexInput.getText().toString().trim();
                                if (!raw.startsWith("#")) raw = "#" + raw;
                                int parsed = Color.parseColor(raw);
                                cb.onPick(0xFF000000 | (parsed & 0x00FFFFFF));
                            } catch (Exception e) {
                                Toast.makeText(act, "Invalid hex color (use #RRGGBB)", Toast.LENGTH_SHORT).show();
                            }
                        })
                        .setNegativeButton("Cancel", null)
                        .show();
                } else {
                    cb.onPick(val);
                }
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private static void addSectionTitle(Context ctx, LinearLayout root, String text) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setTextSize(13);
        tv.setTextColor(0xFF5CE67C);
        tv.setPadding(0, dp(ctx, 10), 0, dp(ctx, 4));
        root.addView(tv);
    }

    private static Button styledBtn(Context ctx, String text) {
        Button b = new Button(ctx);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextSize(12);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = dp(ctx, 4);
        lp.bottomMargin = dp(ctx, 4);
        b.setLayoutParams(lp);
        return b;
    }

    private static Button colorRowBtn(Context ctx, String label, int col) {
        Button b = styledBtn(ctx, "");
        updateColorBtn(ctx, b, label, col);
        return b;
    }

    private static void updateColorBtn(Context ctx, Button b, String label, int col) {
        String desc = (col == 0) ? "Default" : (col == -1 ? "Transparent" : String.format("#%06X", col & 0xFFFFFF));
        b.setText(label + ": " + desc);
        GradientDrawable gd = new GradientDrawable();
        gd.setCornerRadius(dp(ctx, 8));
        if (col != 0 && col != -1) {
            gd.setColor(0xCC000000 | (col & 0x00FFFFFF));
            int r = (col >> 16) & 0xFF;
            int g = (col >> 8) & 0xFF;
            int bl = col & 0xFF;
            double lum = 0.299 * r + 0.587 * g + 0.114 * bl;
            b.setTextColor(lum > 155 ? 0xFF101317 : 0xFFFFFFFF);
        } else {
            gd.setColor(0xFF20262C);
            b.setTextColor(0xFFE5EAEE);
        }
        gd.setStroke(dp(ctx, 1), 0xFF607080);
        b.setBackground(gd);
    }

    private static TextView addSlider(Context ctx, LinearLayout root, final String initialLabel, final int min, int max, int cur, final IntCallback cb) {
        final String prefix = initialLabel.substring(0, initialLabel.indexOf(':') + 1);
        final String suffix = initialLabel.endsWith("%") ? "%" : " dp";
        final TextView tv = new TextView(ctx);
        tv.setText(initialLabel);
        tv.setTextSize(12);
        tv.setPadding(0, dp(ctx, 6), 0, dp(ctx, 2));
        root.addView(tv);

        SeekBar sb = new SeekBar(ctx);
        sb.setMax(Math.max(1, max - min));
        sb.setProgress(Math.max(0, Math.min(max - min, cur - min)));
        sb.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar seekBar, int progress, boolean fromUser) {
                int val = min + progress;
                tv.setText(prefix + " " + val + suffix);
                if (fromUser) cb.onPick(val);
            }
            @Override public void onStartTrackingTouch(SeekBar seekBar) {}
            @Override public void onStopTrackingTouch(SeekBar seekBar) {}
        });
        root.addView(sb);
        return tv;
    }

    private static String shapeNameFor(String shape) {
        for (int i = 0; i < SHAPE_VALUES.length; i++) {
            if (SHAPE_VALUES[i].equals(shape)) return SHAPE_LABELS[i];
        }
        return "Rounded Square";
    }
}

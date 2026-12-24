#!/usr/bin/env bash
set -e

# 1. Create KeyCodeCatalog.java (Full PC keyboard key catalog matching Snake2D KEYCODES / GLFW)
cat << 'EOF' > app/src/main/java/com/syx/android/KeyCodeCatalog.java
package com.syx.android;

import java.util.ArrayList;
import java.util.List;

public final class KeyCodeCatalog {
    public static final class KeyEntry {
        public final String category;
        public final String name;
        public final String shortLabel;
        public final int code;

        public KeyEntry(String category, String name, String shortLabel, int code) {
            this.category = category;
            this.name = name;
            this.shortLabel = shortLabel;
            this.code = code;
        }
    }

    public static final String[] CATEGORIES = {
        "All Keys",
        "Letters (A-Z)",
        "Numbers (0-9)",
        "Navigation & System",
        "Function Keys (F1-F12)",
        "Symbols & Punctuation",
        "Modifiers",
        "Numpad"
    };

    private static final List<KeyEntry> ALL = new ArrayList<>();

    static {
        // Letters A-Z (GLFW 65..90)
        for (char c = 'A'; c <= 'Z'; c++) {
            String s = String.valueOf(c);
            ALL.add(new KeyEntry("Letters (A-Z)", "Key " + s, s, (int) c));
        }

        // Numbers 0-9 (GLFW 48..57)
        for (int i = 1; i <= 9; i++) {
            String s = String.valueOf(i);
            ALL.add(new KeyEntry("Numbers (0-9)", "Number " + s, s, 48 + i));
        }
        ALL.add(new KeyEntry("Numbers (0-9)", "Number 0", "0", 48));

        // Navigation & System
        ALL.add(new KeyEntry("Navigation & System", "Space", "SPC", 32));
        ALL.add(new KeyEntry("Navigation & System", "Enter", "ENT", 257));
        ALL.add(new KeyEntry("Navigation & System", "Escape", "ESC", 256));
        ALL.add(new KeyEntry("Navigation & System", "Tab", "TAB", 258));
        ALL.add(new KeyEntry("Navigation & System", "Backspace", "BKSP", 259));
        ALL.add(new KeyEntry("Navigation & System", "Arrow Up", "↑", 265));
        ALL.add(new KeyEntry("Navigation & System", "Arrow Down", "↓", 264));
        ALL.add(new KeyEntry("Navigation & System", "Arrow Left", "←", 263));
        ALL.add(new KeyEntry("Navigation & System", "Arrow Right", "→", 262));
        ALL.add(new KeyEntry("Navigation & System", "Insert", "INS", 260));
        ALL.add(new KeyEntry("Navigation & System", "Delete", "DEL", 261));
        ALL.add(new KeyEntry("Navigation & System", "Page Up", "PGUP", 266));
        ALL.add(new KeyEntry("Navigation & System", "Page Down", "PGDN", 267));
        ALL.add(new KeyEntry("Navigation & System", "Home", "HOME", 268));
        ALL.add(new KeyEntry("Navigation & System", "End", "END", 269));
        ALL.add(new KeyEntry("Navigation & System", "Caps Lock", "CAPS", 280));
        ALL.add(new KeyEntry("Navigation & System", "Scroll Lock", "SCRL", 281));
        ALL.add(new KeyEntry("Navigation & System", "Num Lock", "NUM", 282));
        ALL.add(new KeyEntry("Navigation & System", "Print Screen", "PRT", 283));
        ALL.add(new KeyEntry("Navigation & System", "Pause / Break", "PAUS", 284));

        // Function Keys F1-F12 (GLFW 290..301)
        for (int i = 1; i <= 12; i++) {
            ALL.add(new KeyEntry("Function Keys (F1-F12)", "F" + i, "F" + i, 289 + i));
        }

        // Symbols & Punctuation
        ALL.add(new KeyEntry("Symbols & Punctuation", "Grave / Tilde (` ~)", "`", 96));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Minus (- _)", "-", 45));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Equal (= +)", "=", 61));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Left Bracket ([)", "[", 91));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Right Bracket (])", "]", 93));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Backslash (\\)", "\\", 92));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Semicolon (;)", ";", 59));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Apostrophe (')", "'", 39));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Comma (,)", ",", 44));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Period (.)", ".", 46));
        ALL.add(new KeyEntry("Symbols & Punctuation", "Slash (/)", "/", 47));

        // Modifiers
        ALL.add(new KeyEntry("Modifiers", "Left Shift", "LSHF", 340));
        ALL.add(new KeyEntry("Modifiers", "Left Ctrl", "LCTL", 341));
        ALL.add(new KeyEntry("Modifiers", "Left Alt", "LALT", 342));
        ALL.add(new KeyEntry("Modifiers", "Right Shift", "RSHF", 344));
        ALL.add(new KeyEntry("Modifiers", "Right Ctrl", "RCTL", 345));
        ALL.add(new KeyEntry("Modifiers", "Right Alt", "RALT", 346));

        // Numpad
        for (int i = 0; i <= 9; i++) {
            ALL.add(new KeyEntry("Numpad", "Numpad " + i, "KP" + i, 320 + i));
        }
        ALL.add(new KeyEntry("Numpad", "Numpad Decimal (.)", "KP.", 330));
        ALL.add(new KeyEntry("Numpad", "Numpad Divide (/)", "KP/", 331));
        ALL.add(new KeyEntry("Numpad", "Numpad Multiply (*)", "KP*", 332));
        ALL.add(new KeyEntry("Numpad", "Numpad Subtract (-)", "KP-", 333));
        ALL.add(new KeyEntry("Numpad", "Numpad Add (+)", "KP+", 334));
        ALL.add(new KeyEntry("Numpad", "Numpad Enter", "KENT", 335));
    }

    public static List<KeyEntry> getByCategory(String category) {
        if (category == null || "All Keys".equals(category)) {
            return ALL;
        }
        List<KeyEntry> out = new ArrayList<>();
        for (KeyEntry e : ALL) {
            if (category.equals(e.category)) out.add(e);
        }
        return out;
    }

    public static String shortNameFor(int code) {
        for (KeyEntry e : ALL) {
            if (e.code == code) return e.shortLabel;
        }
        return "K" + code;
    }

    public static String fullNameFor(int code) {
        for (KeyEntry e : ALL) {
            if (e.code == code) return e.name;
        }
        return "KeyCode " + code;
    }
}
EOF
echo "1. Created KeyCodeCatalog.java (full PC keyboard support)!"

# 2. Upgrade ControlButtonSpec.java with shape, custom W/H, per-button colors, opacity, modMask, and 4 joystick keys
cat << 'EOF' > app/src/main/java/com/syx/android/ControlButtonSpec.java
package com.syx.android;

public final class ControlButtonSpec {
    public static final String SHAPE_CIRCLE = "CIRCLE";
    public static final String SHAPE_ROUNDED = "ROUNDED";
    public static final String SHAPE_RECT = "RECT";
    public static final String SHAPE_PILL = "PILL";
    public static final String SHAPE_DIAMOND = "DIAMOND";
    public static final String SHAPE_HEXAGON = "HEXAGON";

    public String id;
    public String label;
    public String actionType; // KEY, CTRL_COMBO, SHIFT_COMBO, ALT_COMBO, MOD_SHIFT, MOD_CTRL, MOD_ALT, LCLICK, RCLICK, ZOOM_IN_N, ZOOM_OUT_B, KEYBOARD, HIDE_HUD, MENU, DPAD, CUSTOM_STICK, MOUSE_STICK
    public int keyCode;
    public float normX;
    public float normY;
    public int sizeDp;
    public boolean circular;

    // Extended customization fields (0 / default = exact original appearance)
    public String shape;
    public int widthDp;     // 0 = auto from sizeDp & shape
    public int heightDp;    // 0 = auto from sizeDp & shape
    public int bgColor;     // 0 = default theme fill; -1 = transparent fill; otherwise 0xFFRRGGBB / ARGB
    public int borderColor; // 0 = default theme border; -1 = no border; otherwise ARGB
    public int textColor;   // 0 = default text (0xFFE5EAEE); otherwise ARGB
    public int opacityPct;  // 10..100, default 100
    public int modMask;     // bit 0 = Shift(1), bit 1 = Ctrl(2), bit 2 = Alt(4)
    public int keyUp;       // 4-way custom joystick keys (default WASD = 87, 83, 65, 68)
    public int keyDown;
    public int keyLeft;
    public int keyRight;

    public ControlButtonSpec(String id, String label, String actionType, int keyCode, float normX, float normY, int sizeDp, boolean circular) {
        this.id = id;
        this.label = label;
        this.actionType = actionType;
        this.keyCode = keyCode;
        this.normX = normX;
        this.normY = normY;
        this.sizeDp = sizeDp;
        this.circular = circular;
        this.shape = circular ? SHAPE_CIRCLE : SHAPE_ROUNDED;
        this.widthDp = 0;
        this.heightDp = 0;
        this.bgColor = 0;
        this.borderColor = 0;
        this.textColor = 0;
        this.opacityPct = 100;
        this.modMask = "CTRL_COMBO".equals(actionType) ? 2 : ("SHIFT_COMBO".equals(actionType) ? 1 : ("ALT_COMBO".equals(actionType) ? 4 : 0));
        this.keyUp = 87;
        this.keyDown = 83;
        this.keyLeft = 65;
        this.keyRight = 68;
    }

    public boolean isJoystick() {
        return "DPAD".equals(actionType) || "CUSTOM_STICK".equals(actionType) || "MOUSE_STICK".equals(actionType);
    }

    public boolean isKeyStick() {
        return "DPAD".equals(actionType) || "CUSTOM_STICK".equals(actionType);
    }

    public String effectiveShape() {
        if (shape != null && !shape.isEmpty()) return shape;
        return circular ? SHAPE_CIRCLE : SHAPE_ROUNDED;
    }

    public int effectiveWidthDp() {
        if (widthDp > 0) return widthDp;
        if (isJoystick()) return sizeDp;
        String sh = effectiveShape();
        if (SHAPE_CIRCLE.equals(sh) || SHAPE_DIAMOND.equals(sh) || SHAPE_HEXAGON.equals(sh)) {
            return sizeDp;
        }
        return Math.max(sizeDp + 14, 48);
    }

    public int effectiveHeightDp() {
        if (heightDp > 0) return heightDp;
        return sizeDp;
    }

    public ControlButtonSpec copy() {
        ControlButtonSpec c = new ControlButtonSpec(id, label, actionType, keyCode, normX, normY, sizeDp, circular);
        c.shape = shape;
        c.widthDp = widthDp;
        c.heightDp = heightDp;
        c.bgColor = bgColor;
        c.borderColor = borderColor;
        c.textColor = textColor;
        c.opacityPct = opacityPct;
        c.modMask = modMask;
        c.keyUp = keyUp;
        c.keyDown = keyDown;
        c.keyLeft = keyLeft;
        c.keyRight = keyRight;
        return c;
    }
}
EOF
echo "2. Upgraded ControlButtonSpec.java with shapes, sizes, colors, opacity, modifiers & 4-key joysticks!"

# 3. Update ControlsManager.java to save/load all custom properties while keeping default layout identical
cat << 'EOF' > app/src/main/java/com/syx/android/ControlsManager.java
package com.syx.android;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

public final class ControlsManager {
    private static final String PREF_NAME = "syxdroid_controls_v2";

    public static List<ControlButtonSpec> getDefaultLayout() {
        List<ControlButtonSpec> list = new ArrayList<>();
        // Top-Left: Esc (Menu) + Exact PC Songs of Syx Speed Keys
        list.add(new ControlButtonSpec("esc", "☰ ESC", "KEY", 256, 0.02f, 0.03f, 42, false));
        list.add(new ControlButtonSpec("pause", "⏸ ||", "KEY", 49, 0.10f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("spd1", "1x", "KEY", 50, 0.17f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("spd2", "5x", "KEY", 51, 0.23f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("spd3", "25x", "KEY", 52, 0.29f, 0.03f, 40, true));

        // Top-Center/Right: Shortcuts
        list.add(new ControlButtonSpec("space", "🔍 SPC", "KEY", 32, 0.39f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("minimap", "🗺 M", "KEY", 77, 0.48f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("throne", "👑 C+A", "CTRL_COMBO", 65, 0.57f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("search", "🔎 C+F", "CTRL_COMBO", 70, 0.66f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("qsave", "💾 C+S", "CTRL_COMBO", 83, 0.75f, 0.03f, 40, false));

        // Top-Right Utility
        list.add(new ControlButtonSpec("kb", "⌨", "KEYBOARD", 0, 0.84f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("sysmenu", "⚙", "MENU", 0, 0.90f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("hide", "👁", "HIDE_HUD", 0, 0.95f, 0.03f, 40, true));

        // Left Column: Building & Selection
        list.add(new ControlButtonSpec("rot", "↻ R", "KEY", 82, 0.02f, 0.16f, 40, true));
        list.add(new ControlButtonSpec("inc", "+ E", "KEY", 69, 0.02f, 0.28f, 40, true));
        list.add(new ControlButtonSpec("dec", "- Q", "KEY", 81, 0.02f, 0.40f, 40, true));
        list.add(new ControlButtonSpec("sel", "☑ C+SP", "CTRL_COMBO", 32, 0.02f, 0.52f, 40, false));
        list.add(new ControlButtonSpec("shift", "⇧ SHFT", "MOD_SHIFT", 340, 0.02f, 0.64f, 40, false));

        // Bottom-Left: Camera Stick (WASD) + Left-Click
        list.add(new ControlButtonSpec("dpad", "✢ WASD", "DPAD", 0, 0.04f, 0.75f, 88, true));
        list.add(new ControlButtonSpec("lclick", "L-CLK", "LCLICK", 0, 0.17f, 0.76f, 52, true));

        // Bottom-Right: Right-Side Mouse Trackpad Stick + Right-Click + Zoom + Enter/Back
        list.add(new ControlButtonSpec("mstick", "🖱", "MOUSE_STICK", 0, 0.84f, 0.74f, 88, true));
        list.add(new ControlButtonSpec("rclick", "R-CLK", "RCLICK", 0, 0.73f, 0.76f, 52, true));
        list.add(new ControlButtonSpec("zin_n", "🔍+ N", "ZOOM_IN_N", 78, 0.91f, 0.38f, 44, true));
        list.add(new ControlButtonSpec("zout_b", "🔍- B", "ZOOM_OUT_B", 66, 0.91f, 0.53f, 44, true));
        list.add(new ControlButtonSpec("enter", "↵ ENT", "KEY", 257, 0.79f, 0.56f, 40, false));
        list.add(new ControlButtonSpec("bksp", "⌫ BK", "KEY", 259, 0.70f, 0.56f, 40, false));
        return list;
    }

    public static List<ControlButtonSpec> loadLayout(Context ctx) {
        SharedPreferences prefs = ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE);
        String raw = prefs.getString("layout_json", null);
        if (raw == null || raw.isEmpty()) {
            return getDefaultLayout();
        }
        try {
            JSONArray arr = new JSONArray(raw);
            List<ControlButtonSpec> list = new ArrayList<>();
            boolean migrated = false;
            boolean hasMouseStick = false;
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.getJSONObject(i);
                String id = o.optString("id", "btn_" + i);
                String label = o.optString("label", "BTN");
                String actionType = o.optString("actionType", "KEY");
                int keyCode = o.optInt("keyCode", 32);
                float normX = (float) o.optDouble("normX", 0.5);
                float normY = (float) o.optDouble("normY", 0.5);
                int sizeDp = o.optInt("sizeDp", 42);
                boolean circular = o.optBoolean("circular", true);

                if ("MOUSE_STICK".equals(actionType) || "mstick".equals(id)) {
                    hasMouseStick = true;
                }

                if ("spd4".equals(id)) {
                    migrated = true;
                    continue;
                } else if ("pause".equals(id) && keyCode == 80) {
                    label = "⏸ ||";
                    keyCode = 49;
                    migrated = true;
                } else if ("spd1".equals(id) && keyCode == 49) {
                    label = "1x";
                    keyCode = 50;
                    migrated = true;
                } else if ("spd2".equals(id) && keyCode == 50) {
                    label = "5x";
                    keyCode = 51;
                    migrated = true;
                } else if ("spd3".equals(id) && keyCode == 51) {
                    label = "25x";
                    keyCode = 52;
                    migrated = true;
                } else if ("throne".equals(id) && keyCode == 88) {
                    label = "👑 C+A";
                    keyCode = 65;
                    migrated = true;
                }

                ControlButtonSpec spec = new ControlButtonSpec(id, label, actionType, keyCode, normX, normY, sizeDp, circular);
                spec.shape = o.optString("shape", circular ? ControlButtonSpec.SHAPE_CIRCLE : ControlButtonSpec.SHAPE_ROUNDED);
                spec.widthDp = o.optInt("widthDp", 0);
                spec.heightDp = o.optInt("heightDp", 0);
                spec.bgColor = o.optInt("bgColor", 0);
                spec.borderColor = o.optInt("borderColor", 0);
                spec.textColor = o.optInt("textColor", 0);
                spec.opacityPct = Math.max(10, Math.min(100, o.optInt("opacityPct", 100)));
                spec.modMask = o.optInt("modMask", spec.modMask);
                spec.keyUp = o.optInt("keyUp", 87);
                spec.keyDown = o.optInt("keyDown", 83);
                spec.keyLeft = o.optInt("keyLeft", 65);
                spec.keyRight = o.optInt("keyRight", 68);
                list.add(spec);
            }

            if (!hasMouseStick && !prefs.getBoolean("migrated_v103_mstick", false)) {
                for (ControlButtonSpec b : list) {
                    if ("zout_b".equals(b.id) && b.normX > 0.80f && b.normY > 0.68f) {
                        b.normX = 0.91f;
                        b.normY = 0.53f;
                    } else if ("zin_n".equals(b.id) && b.normX > 0.80f && b.normY > 0.52f) {
                        b.normX = 0.91f;
                        b.normY = 0.38f;
                    } else if ("rclick".equals(b.id) && b.normX > 0.74f && b.normY > 0.68f) {
                        b.normX = 0.73f;
                        b.normY = 0.76f;
                    }
                }
                list.add(new ControlButtonSpec("mstick", "🖱", "MOUSE_STICK", 0, 0.84f, 0.74f, 88, true));
                prefs.edit().putBoolean("migrated_v103_mstick", true).apply();
                migrated = true;
            }

            if (migrated && !list.isEmpty()) {
                saveLayout(ctx, list);
            }
            return list.isEmpty() ? getDefaultLayout() : list;
        } catch (Exception e) {
            return getDefaultLayout();
        }
    }

    public static void saveLayout(Context ctx, List<ControlButtonSpec> list) {
        try {
            JSONArray arr = new JSONArray();
            for (ControlButtonSpec b : list) {
                JSONObject o = new JSONObject();
                o.put("id", b.id);
                o.put("label", b.label);
                o.put("actionType", b.actionType);
                o.put("keyCode", b.keyCode);
                o.put("normX", b.normX);
                o.put("normY", b.normY);
                o.put("sizeDp", b.sizeDp);
                o.put("circular", ControlButtonSpec.SHAPE_CIRCLE.equals(b.effectiveShape()));
                o.put("shape", b.effectiveShape());
                o.put("widthDp", b.widthDp);
                o.put("heightDp", b.heightDp);
                o.put("bgColor", b.bgColor);
                o.put("borderColor", b.borderColor);
                o.put("textColor", b.textColor);
                o.put("opacityPct", b.opacityPct);
                o.put("modMask", b.modMask);
                o.put("keyUp", b.keyUp);
                o.put("keyDown", b.keyDown);
                o.put("keyLeft", b.keyLeft);
                o.put("keyRight", b.keyRight);
                arr.put(o);
            }
            ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
                .edit()
                .putString("layout_json", arr.toString())
                .putBoolean("migrated_v103_mstick", true)
                .apply();
        } catch (Exception ignored) {}
    }

    public static boolean isShowBackground(Context ctx) {
        return ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).getBoolean("show_bg", true);
    }

    public static void setShowBackground(Context ctx, boolean show) {
        ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).edit().putBoolean("show_bg", show).apply();
    }
}
EOF
echo "3. Updated ControlsManager.java JSON serialization!"

# 4. Create ControlCustomizer.java (Rich editor UI: Any Keyboard Key, 4-Key Joystick, Shapes, Sizes, Per-Key & All-Keys Colors)
cat << 'EOF' > app/src/main/java/com/syx/android/ControlCustomizer.java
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
        root.setPadding(dp(16), dp(12), dp(16), dp(12));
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
        tv.setPadding(0, dp(10), 0, dp(4));
        root.addView(tv);
    }

    private static Button styledBtn(Context ctx, String text) {
        Button b = new Button(ctx);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextSize(12);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = dp(4);
        lp.bottomMargin = dp(4);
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
        gd.setCornerRadius(dp(8));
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
        gd.setStroke(dp(1), 0xFF607080);
        b.setBackground(gd);
    }

    private static TextView addSlider(Context ctx, LinearLayout root, final String initialLabel, final int min, int max, int cur, final IntCallback cb) {
        final String prefix = initialLabel.substring(0, initialLabel.indexOf(':') + 1);
        final String suffix = initialLabel.endsWith("%") ? "%" : " dp";
        final TextView tv = new TextView(ctx);
        tv.setText(initialLabel);
        tv.setTextSize(12);
        tv.setPadding(0, dp(6), 0, dp(2));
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
EOF
echo "4. Created ControlCustomizer.java (full customizer UI)!"

# 5. Patch SyxEngineView.java cleanly using brace-balanced method replacements
python3 - << 'PYEOF'
with open("app/src/main/java/com/syx/android/SyxEngineView.java", "r", encoding="utf-8") as f:
    src = f.read()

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
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
        elif in_char:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == "'":
                in_char = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "'":
                in_char = True
            elif ch == '/' and i + 1 < n and code[i + 1] == '/':
                nl = code.find('\n', i)
                i = n if nl == -1 else nl
            elif ch == '/' and i + 1 < n and code[i + 1] == '*':
                end_c = code.find('*/', i + 2)
                i = n if end_c == -1 else end_c + 1
            elif ch == '{':
                depth += 1
            elif ch == '}':
                depth -= 1
                if depth == 0:
                    return code[:start] + new_body + code[i + 1:]
        i += 1
    raise RuntimeError(f"Unclosed brace for method: {signature}")

# A. Add altLatched field next to ctrlLatched
if "altLatched" not in src:
    src = src.replace(
        "private volatile boolean ctrlLatched = false;",
        "private volatile boolean ctrlLatched = false;\n    private volatile boolean altLatched = false;",
        1
    )

# B. Update buildEditorBottomBar: Add | Edit | Colors | Reset | BG | Grid | Done
new_bar = '''    private LinearLayout buildEditorBottomBar() {
        LinearLayout bar = new LinearLayout(activity);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(6), dp(6), dp(6), dp(6));

        Button addBtn = editorPillButton("+ Add", false);
        addBtn.setOnClickListener(v -> showAddControlDialog());
        bar.addView(addBtn);

        Button editBtn = editorPillButton("Edit", false);
        editBtn.setOnClickListener(v -> showModifySelectedButtonDialog());
        bar.addView(editBtn);

        Button colorsBtn = editorPillButton("Colors", false);
        colorsBtn.setOnClickListener(v -> ControlCustomizer.showGlobalThemeDialog(activity, specs, customizerListener()));
        bar.addView(colorsBtn);

        Button resetBtn = editorPillButton("Reset", false);
        resetBtn.setOnClickListener(v -> {
            specs = ControlsManager.getDefaultLayout();
            selectedSpec = null;
            rebuildControlsLayer();
        });
        bar.addView(resetBtn);

        final Button bgBtn = editorPillButton(showControlBg ? "BG: on" : "BG: off", false);
        bgBtn.setOnClickListener(v -> {
            showControlBg = !showControlBg;
            ControlsManager.setShowBackground(activity, showControlBg);
            bgBtn.setText(showControlBg ? "BG: on" : "BG: off");
            rebuildControlsLayer();
        });
        bar.addView(bgBtn);

        final Button gridBtn = editorPillButton("Grid: off", false);
        gridBtn.setOnClickListener(v -> {
            gridEnabled = !gridEnabled;
            gridBtn.setText(gridEnabled ? "Grid: on" : "Grid: off");
            gridOverlay.setVisibility(gridEnabled ? View.VISIBLE : View.GONE);
        });
        bar.addView(gridBtn);

        Button doneBtn = editorPillButton("Done", true);
        doneBtn.setOnClickListener(v -> {
            ControlsManager.saveLayout(activity, specs);
            if (editorOnlyMode) {
                if (onExitEditor != null) onExitEditor.run();
            } else {
                editMode = false;
                selectedSpec = null;
                gridEnabled = false;
                gridOverlay.setVisibility(View.GONE);
                editorBottomBar.setVisibility(View.GONE);
                setBackgroundColor(0xFF000000);
                rebuildControlsLayer();
                Toast.makeText(activity, "Songs of Syx controls saved", Toast.LENGTH_SHORT).show();
            }
        });
        bar.addView(doneBtn);

        return bar;
    }

    private ControlCustomizer.Listener customizerListener() {
        return new ControlCustomizer.Listener() {
            @Override
            public void onControlAdded(ControlButtonSpec spec) {
                specs.add(spec);
                selectedSpec = spec;
                rebuildControlsLayer();
            }
            @Override
            public void onControlDeleted(ControlButtonSpec spec) {
                specs.remove(spec);
                if (selectedSpec == spec) selectedSpec = null;
                rebuildControlsLayer();
            }
            @Override
            public void onChanged() {
                rebuildControlsLayer();
            }
        };
    }

    private int applyAlpha(int color, int defaultAlpha, int opacityPct) {
        int a = Math.round(defaultAlpha * (Math.max(10, Math.min(100, opacityPct)) / 100f));
        return ((a & 0xFF) << 24) | (color & 0x00FFFFFF);
    }

    private android.graphics.Path buildPolygonPath(String shape, float w, float h, float pad) {
        android.graphics.Path p = new android.graphics.Path();
        float cx = w / 2f;
        float cy = h / 2f;
        float rx = Math.max(2f, cx - pad);
        float ry = Math.max(2f, cy - pad);
        if (ControlButtonSpec.SHAPE_DIAMOND.equals(shape)) {
            p.moveTo(cx, cy - ry);
            p.lineTo(cx + rx, cy);
            p.lineTo(cx, cy + ry);
            p.lineTo(cx - rx, cy);
            p.close();
        } else {
            // Hexagon
            for (int i = 0; i < 6; i++) {
                double ang = Math.toRadians(60 * i - 30);
                float px = cx + (float) (rx * Math.cos(ang));
                float py = cy + (float) (ry * Math.sin(ang));
                if (i == 0) p.moveTo(px, py); else p.lineTo(px, py);
            }
            p.close();
        }
        return p;
    }'''
src = replace_method(src, "    private LinearLayout buildEditorBottomBar()", new_bar)

# C. Update rebuildControlsLayer to route spec.isJoystick()
new_rebuild = '''    private void rebuildControlsLayer() {
        controlsLayer.removeAllViews();
        int parentW = Math.max(1, getWidth());
        int parentH = Math.max(1, getHeight());

        for (final ControlButtonSpec spec : specs) {
            boolean isHideButton = "HIDE_HUD".equals(spec.actionType);
            if (!hudVisible && !editMode && !isHideButton) {
                continue;
            }
            View controlView = spec.isJoystick()
                ? buildVirtualCameraStick(spec, parentW, parentH)
                : buildSingleControlButton(spec, parentW, parentH);
            controlsLayer.addView(controlView);
        }
    }'''
src = replace_method(src, "    private void rebuildControlsLayer()", new_rebuild)

# D. Update buildSingleControlButton to support ALL shapes (including Diamond & Hexagon), custom W/H, colors & opacity
new_single = '''    private View buildSingleControlButton(final ControlButtonSpec spec, final int parentW, final int parentH) {
        final String shape = spec.effectiveShape();
        final boolean isPoly = ControlButtonSpec.SHAPE_DIAMOND.equals(shape) || ControlButtonSpec.SHAPE_HEXAGON.equals(shape);
        final boolean[] pressedState = new boolean[]{false};

        final TextView tv = new TextView(activity) {
            private final Paint fillP = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint strokeP = new Paint(Paint.ANTI_ALIAS_FLAG);

            @Override
            protected void onDraw(Canvas canvas) {
                if (isPoly) {
                    boolean latched = isSpecLatched(spec);
                    int fill = resolveFillColor(spec, pressedState[0], latched);
                    int stroke = resolveBorderColor(spec, latched);
                    android.graphics.Path path = buildPolygonPath(shape, getWidth(), getHeight(), dp(2));
                    if ((fill >>> 24) > 0) {
                        fillP.setStyle(Paint.Style.FILL);
                        fillP.setColor(fill);
                        canvas.drawPath(path, fillP);
                    }
                    if ((stroke >>> 24) > 0) {
                        strokeP.setStyle(Paint.Style.STROKE);
                        strokeP.setStrokeWidth(dp(2));
                        strokeP.setColor(stroke);
                        canvas.drawPath(path, strokeP);
                    }
                }
                super.onDraw(canvas);
            }
        };
        tv.setText(spec.label);
        tv.setGravity(Gravity.CENTER);
        tv.setTextSize(10);
        tv.setTextColor(resolveTextColor(spec));

        int wPx = dp(spec.effectiveWidthDp());
        int hPx = dp(spec.effectiveHeightDp());
        styleControlDrawable(tv, spec, false);

        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(wPx, hPx);
        lp.leftMargin = Math.max(0, Math.min(parentW - wPx, Math.round(spec.normX * parentW)));
        lp.topMargin = Math.max(0, Math.min(parentH - hPx, Math.round(spec.normY * parentH)));
        tv.setLayoutParams(lp);

        tv.setOnTouchListener(new OnTouchListener() {
            private float dX, dY;
            @Override
            public boolean onTouch(View v, MotionEvent e) {
                if (editMode) {
                    FrameLayout.LayoutParams p = (FrameLayout.LayoutParams) v.getLayoutParams();
                    switch (e.getActionMasked()) {
                        case MotionEvent.ACTION_DOWN:
                            selectedSpec = spec;
                            dX = e.getRawX() - p.leftMargin;
                            dY = e.getRawY() - p.topMargin;
                            pressedState[0] = true;
                            styleControlDrawable(tv, spec, true);
                            tv.invalidate();
                            break;
                        case MotionEvent.ACTION_MOVE:
                            int nx = Math.round(e.getRawX() - dX);
                            int ny = Math.round(e.getRawY() - dY);
                            if (gridEnabled) {
                                int step = dp(16);
                                nx = (nx / step) * step;
                                ny = (ny / step) * step;
                            }
                            nx = Math.max(0, Math.min(parentW - v.getWidth(), nx));
                            ny = Math.max(0, Math.min(parentH - v.getHeight(), ny));
                            p.leftMargin = nx;
                            p.topMargin = ny;
                            v.setLayoutParams(p);
                            spec.normX = (float) nx / Math.max(1, parentW);
                            spec.normY = (float) ny / Math.max(1, parentH);
                            break;
                        case MotionEvent.ACTION_UP:
                        case MotionEvent.ACTION_CANCEL:
                            pressedState[0] = false;
                            rebuildControlsLayer();
                            break;
                    }
                    return true;
                }

                int act = e.getActionMasked();
                if (act == MotionEvent.ACTION_DOWN) {
                    pressedState[0] = true;
                    handleControlDown(spec);
                    styleControlDrawable(tv, spec, true);
                    tv.invalidate();
                } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                    pressedState[0] = false;
                    handleControlUp(spec);
                    styleControlDrawable(tv, spec, false);
                    tv.invalidate();
                }
                return true;
            }
        });
        return tv;
    }

    private boolean isSpecLatched(ControlButtonSpec spec) {
        return ("RCLICK".equals(spec.actionType) && rightClickLatched)
            || ("MOD_SHIFT".equals(spec.actionType) && shiftLatched)
            || ("MOD_CTRL".equals(spec.actionType) && ctrlLatched)
            || ("MOD_ALT".equals(spec.actionType) && altLatched);
    }

    private int resolveFillColor(ControlButtonSpec spec, boolean pressed, boolean latched) {
        if (spec.bgColor == -1) return pressed ? 0x443A5068 : 0x00000000;
        if (spec.bgColor != 0) {
            int baseAlpha = (showControlBg || editMode) ? (pressed || latched ? 0xCC : 0x88) : (pressed || latched ? 0x66 : 0x00);
            return applyAlpha(spec.bgColor, baseAlpha, spec.opacityPct);
        }
        int defCol = (pressed || latched) ? 0x3A5068 : 0x242C34;
        int defAlpha = (showControlBg || editMode) ? (pressed || latched ? 0xAA : 0x77) : (pressed || latched ? 0x55 : 0x00);
        return applyAlpha(defCol, defAlpha, spec.opacityPct);
    }

    private int resolveBorderColor(ControlButtonSpec spec, boolean latched) {
        if (editMode && selectedSpec == spec) return 0xFF5CE67C;
        if (latched) return 0xFFFFB74D;
        if (spec.borderColor == -1) return 0x00000000;
        if (spec.borderColor != 0) return applyAlpha(spec.borderColor, 0xCC, spec.opacityPct);
        return applyAlpha(0x8A99A8, 0x99, spec.opacityPct);
    }

    private int resolveTextColor(ControlButtonSpec spec) {
        int base = (spec.textColor != 0 && spec.textColor != -1) ? spec.textColor : 0xFFE5EAEE;
        return applyAlpha(base, 0xFF, spec.opacityPct);
    }'''
src = replace_method(src, "    private View buildSingleControlButton(final ControlButtonSpec spec, final int parentW, final int parentH)", new_single)

# E. Update buildVirtualCameraStick: custom shapes + custom colors + custom 4-key bindings + trackpad MOUSE_STICK
new_stick = '''    private View buildVirtualCameraStick(final ControlButtonSpec spec, final int parentW, final int parentH) {
        final int szPx = dp(spec.effectiveWidthDp());
        final View stickView = new View(activity) {
            private float knobX = 0f;
            private float knobY = 0f;
            private boolean upHeld = false, downHeld = false, leftHeld = false, rightHeld = false;
            private final Paint ringPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint txtPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

            @Override
            protected void onDraw(Canvas c) {
                float w = getWidth();
                float h = getHeight();
                float cx = w / 2f;
                float cy = h / 2f;
                float r = Math.min(cx, cy) - dp(3);
                String shape = spec.effectiveShape();
                int fillCol = (spec.bgColor == -1) ? 0x00000000
                    : (spec.bgColor != 0
                        ? applyAlpha(spec.bgColor, (showControlBg || editMode) ? 0x77 : 0x00, spec.opacityPct)
                        : ((showControlBg || editMode) ? applyAlpha(0x222A30, 0x55, spec.opacityPct) : 0x00000000));
                int strokeCol = (selectedSpec == spec && editMode) ? 0xFF5CE67C
                    : ((shiftLatched && "DPAD".equals(spec.actionType)) ? 0xFFFFB74D
                        : (spec.borderColor == -1 ? 0x00000000
                            : (spec.borderColor != 0 ? applyAlpha(spec.borderColor, 0xCC, spec.opacityPct)
                                : applyAlpha(0x8A99A8, 0x99, spec.opacityPct))));
                int knobCol = (spec.textColor != 0 && spec.textColor != -1)
                    ? applyAlpha(spec.textColor, 0xCC, spec.opacityPct)
                    : strokeCol;

                fillPaint.setStyle(Paint.Style.FILL);
                fillPaint.setColor(fillCol);
                ringPaint.setStyle(Paint.Style.STROKE);
                ringPaint.setStrokeWidth(dp(2));
                ringPaint.setColor(strokeCol);

                if (ControlButtonSpec.SHAPE_RECT.equals(shape) || ControlButtonSpec.SHAPE_ROUNDED.equals(shape) || ControlButtonSpec.SHAPE_PILL.equals(shape)) {
                    float rad = ControlButtonSpec.SHAPE_RECT.equals(shape) ? dp(2) : dp(16);
                    android.graphics.RectF rect = new android.graphics.RectF(dp(3), dp(3), w - dp(3), h - dp(3));
                    if ((fillCol >>> 24) > 0) c.drawRoundRect(rect, rad, rad, fillPaint);
                    if ((strokeCol >>> 24) > 0) c.drawRoundRect(rect, rad, rad, ringPaint);
                } else if (ControlButtonSpec.SHAPE_DIAMOND.equals(shape) || ControlButtonSpec.SHAPE_HEXAGON.equals(shape)) {
                    android.graphics.Path path = buildPolygonPath(shape, w, h, dp(3));
                    if ((fillCol >>> 24) > 0) c.drawPath(path, fillPaint);
                    if ((strokeCol >>> 24) > 0) c.drawPath(path, ringPaint);
                } else {
                    if ((fillCol >>> 24) > 0) c.drawCircle(cx, cy, r, fillPaint);
                    if ((strokeCol >>> 24) > 0) c.drawCircle(cx, cy, r, ringPaint);
                }

                ringPaint.setColor(knobCol);
                c.drawCircle(cx + knobX, cy + knobY, r * 0.42f, ringPaint);

                // Show short label in edit mode or for custom joysticks
                if (editMode || "CUSTOM_STICK".equals(spec.actionType) || "MOUSE_STICK".equals(spec.actionType)) {
                    String lbl = "MOUSE_STICK".equals(spec.actionType) ? "🖱" : spec.label;
                    if (lbl != null && !lbl.isEmpty()) {
                        txtPaint.setColor(resolveTextColor(spec));
                        txtPaint.setTextAlign(Paint.Align.CENTER);
                        txtPaint.setTextSize(dp(11));
                        c.drawText(lbl, cx + knobX, cy + knobY + dp(4), txtPaint);
                    }
                }
            }

            @Override
            public boolean onTouchEvent(MotionEvent e) {
                if (editMode) {
                    FrameLayout.LayoutParams p = (FrameLayout.LayoutParams) getLayoutParams();
                    switch (e.getActionMasked()) {
                        case MotionEvent.ACTION_DOWN:
                            selectedSpec = spec;
                            knobX = e.getRawX() - p.leftMargin;
                            knobY = e.getRawY() - p.topMargin;
                            invalidate();
                            break;
                        case MotionEvent.ACTION_MOVE:
                            int nx = Math.round(e.getRawX() - knobX);
                            int ny = Math.round(e.getRawY() - knobY);
                            if (gridEnabled) {
                                int step = dp(16);
                                nx = (nx / step) * step;
                                ny = (ny / step) * step;
                            }
                            nx = Math.max(0, Math.min(parentW - getWidth(), nx));
                            ny = Math.max(0, Math.min(parentH - getHeight(), ny));
                            p.leftMargin = nx;
                            p.topMargin = ny;
                            setLayoutParams(p);
                            spec.normX = (float) nx / Math.max(1, parentW);
                            spec.normY = (float) ny / Math.max(1, parentH);
                            break;
                        case MotionEvent.ACTION_UP:
                        case MotionEvent.ACTION_CANCEL:
                            knobX = 0f;
                            knobY = 0f;
                            rebuildControlsLayer();
                            break;
                    }
                    return true;
                }

                if ("MOUSE_STICK".equals(spec.actionType)) {
                    float cx = getWidth() / 2f;
                    float cy = getHeight() / 2f;
                    int act = e.getActionMasked();
                    if (act == MotionEvent.ACTION_DOWN) {
                        msDownX = e.getRawX();
                        msDownY = e.getRawY();
                        msPrevX = msDownX;
                        msPrevY = msDownY;
                        msPrevTimeMs = e.getEventTime();
                        msDragged = false;
                        long now = System.currentTimeMillis();
                        if (now - msLastTapUpMs < 320L) {
                            msDragClicking = true;
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 1);
                        } else {
                            msDragClicking = false;
                        }
                        knobX = 0f;
                        knobY = 0f;
                        invalidate();
                    } else if (act == MotionEvent.ACTION_MOVE) {
                        float curX = e.getRawX();
                        float curY = e.getRawY();
                        float ddx = curX - msPrevX;
                        float ddy = curY - msPrevY;
                        long nowMs = e.getEventTime();
                        long dtMs = Math.max(4L, Math.min(50L, nowMs - msPrevTimeMs));
                        msPrevX = curX;
                        msPrevY = curY;
                        msPrevTimeMs = nowMs;

                        if (!msDragged && Math.hypot(curX - msDownX, curY - msDownY) > dp(6)) {
                            msDragged = true;
                        }

                        if (msDragged && (ddx != 0f || ddy != 0f)) {
                            int sw = Math.max(1, SyxEngineView.this.getWidth());
                            int sh = Math.max(1, SyxEngineView.this.getHeight());
                            float baseSens = MOUSE_SENS_VALUES[Math.max(0, Math.min(3, mouseSensIdx))];
                            float speedPxPerMs = (float) Math.hypot(ddx, ddy) / dtMs;
                            float accel = Math.max(0.75f, Math.min(1.85f, 0.70f + speedPxPerMs * 0.55f));
                            float gain = baseSens * accel;
                            lastTouchNormX = Math.max(0f, Math.min(1f, lastTouchNormX + (ddx * gain) / sw));
                            lastTouchNormY = Math.max(0f, Math.min(1f, lastTouchNormY + (ddy * gain) / sh));
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, -1, 0);
                        }

                        float kx = e.getX() - cx;
                        float ky = e.getY() - cy;
                        float maxR = Math.max(1f, cx * 0.52f);
                        float dist = (float) Math.hypot(kx, ky);
                        if (dist > maxR && dist > 0f) {
                            kx = (kx / dist) * maxR;
                            ky = (ky / dist) * maxR;
                        }
                        knobX = kx;
                        knobY = ky;
                        invalidate();
                    } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                        knobX = 0f;
                        knobY = 0f;
                        if (msDragClicking) {
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                            msDragClicking = false;
                            msLastTapUpMs = 0L;
                        } else if (!msDragged && act == MotionEvent.ACTION_UP) {
                            final float tapX = lastTouchNormX;
                            final float tapY = lastTouchNormY;
                            Mouse.onAndroidTouch(tapX, tapY, 0, 1);
                            postDelayed(() -> Mouse.onAndroidTouch(tapX, tapY, 0, 0), 75);
                            msLastTapUpMs = System.currentTimeMillis();
                        } else {
                            msLastTapUpMs = 0L;
                        }
                        invalidate();
                    }
                    return true;
                }

                // 4-Key Joystick (Default WASD or Custom 4 Keys)
                float cx = getWidth() / 2f;
                float cy = getHeight() / 2f;
                int act = e.getActionMasked();
                int kUp = spec.keyUp > 0 ? spec.keyUp : 87;
                int kDown = spec.keyDown > 0 ? spec.keyDown : 83;
                int kLeft = spec.keyLeft > 0 ? spec.keyLeft : 65;
                int kRight = spec.keyRight > 0 ? spec.keyRight : 68;
                boolean defaultWasd = (kUp == 87 && kDown == 83 && kLeft == 65 && kRight == 68);

                if (act == MotionEvent.ACTION_DOWN || act == MotionEvent.ACTION_MOVE) {
                    float dx = e.getX() - cx;
                    float dy = e.getY() - cy;
                    float maxR = cx * 0.52f;
                    float dist = (float) Math.hypot(dx, dy);
                    if (dist > maxR && dist > 0) {
                        dx = (dx / dist) * maxR;
                        dy = (dy / dist) * maxR;
                    }
                    knobX = dx;
                    knobY = dy;
                    float deadZone = cx * 0.20f;
                    boolean wantUp = dy < -deadZone;
                    boolean wantDown = dy > deadZone;
                    boolean wantLeft = dx < -deadZone;
                    boolean wantRight = dx > deadZone;

                    if (defaultWasd && shiftLatched) {
                        KeyBoard.onAndroidKey(340, 1);
                        if (wantUp != upHeld) { KeyBoard.onAndroidKeyMod(265, wantUp ? 1 : 0, 1); upHeld = wantUp; }
                        if (wantDown != downHeld) { KeyBoard.onAndroidKeyMod(264, wantDown ? 1 : 0, 1); downHeld = wantDown; }
                        if (wantLeft != leftHeld) { KeyBoard.onAndroidKeyMod(263, wantLeft ? 1 : 0, 1); leftHeld = wantLeft; }
                        if (wantRight != rightHeld) { KeyBoard.onAndroidKeyMod(262, wantRight ? 1 : 0, 1); rightHeld = wantRight; }
                    } else {
                        if (wantUp != upHeld) { KeyBoard.onAndroidKey(kUp, wantUp ? 1 : 0); upHeld = wantUp; }
                        if (wantDown != downHeld) { KeyBoard.onAndroidKey(kDown, wantDown ? 1 : 0); downHeld = wantDown; }
                        if (wantLeft != leftHeld) { KeyBoard.onAndroidKey(kLeft, wantLeft ? 1 : 0); leftHeld = wantLeft; }
                        if (wantRight != rightHeld) { KeyBoard.onAndroidKey(kRight, wantRight ? 1 : 0); rightHeld = wantRight; }
                    }
                    invalidate();
                } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                    knobX = 0f;
                    knobY = 0f;
                    if (upHeld) { KeyBoard.onAndroidKey(kUp, 0); KeyBoard.onAndroidKey(265, 0); upHeld = false; }
                    if (downHeld) { KeyBoard.onAndroidKey(kDown, 0); KeyBoard.onAndroidKey(264, 0); downHeld = false; }
                    if (leftHeld) { KeyBoard.onAndroidKey(kLeft, 0); KeyBoard.onAndroidKey(263, 0); leftHeld = false; }
                    if (rightHeld) { KeyBoard.onAndroidKey(kRight, 0); KeyBoard.onAndroidKey(262, 0); rightHeld = false; }
                    invalidate();
                }
                return true;
            }
        };

        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(szPx, szPx);
        lp.leftMargin = Math.max(0, Math.min(parentW - szPx, Math.round(spec.normX * parentW)));
        lp.topMargin = Math.max(0, Math.min(parentH - szPx, Math.round(spec.normY * parentH)));
        stickView.setLayoutParams(lp);
        return stickView;
    }'''
src = replace_method(src, "    private View buildVirtualCameraStick(final ControlButtonSpec spec, final int parentW, final int parentH)", new_stick)

# F. Update styleControlDrawable for shapes & per-button colors
new_style = '''    private void styleControlDrawable(TextView tv, ControlButtonSpec spec, boolean pressed) {
        String shape = spec.effectiveShape();
        tv.setTextColor(resolveTextColor(spec));
        if (ControlButtonSpec.SHAPE_DIAMOND.equals(shape) || ControlButtonSpec.SHAPE_HEXAGON.equals(shape)) {
            tv.setBackground(null);
            return;
        }
        GradientDrawable gd = new GradientDrawable();
        boolean latched = isSpecLatched(spec);
        gd.setColor(resolveFillColor(spec, pressed, latched));
        if (ControlButtonSpec.SHAPE_CIRCLE.equals(shape)) {
            gd.setCornerRadius(dp(Math.max(spec.effectiveWidthDp(), spec.effectiveHeightDp())));
        } else if (ControlButtonSpec.SHAPE_PILL.equals(shape)) {
            gd.setCornerRadius(dp(spec.effectiveHeightDp()));
        } else if (ControlButtonSpec.SHAPE_RECT.equals(shape)) {
            gd.setCornerRadius(dp(2));
        } else {
            gd.setCornerRadius(dp(10));
        }
        int strokeCol = resolveBorderColor(spec, latched);
        gd.setStroke((strokeCol >>> 24) > 0 ? dp(2) : 0, strokeCol);
        tv.setBackground(gd);
    }'''
src = replace_method(src, "    private void styleControlDrawable(TextView tv, ControlButtonSpec spec, boolean pressed)", new_style)

# G. Update handleControlDown & handleControlUp to support modMask (Ctrl/Shift/Alt combos) & MOD_ALT
new_down = '''    private void handleControlDown(ControlButtonSpec spec) {
        switch (spec.actionType) {
            case "KEY":
                if (spec.modMask != 0) {
                    if ((spec.modMask & 1) != 0) KeyBoard.onAndroidKey(340, 1);
                    if ((spec.modMask & 2) != 0) KeyBoard.onAndroidKey(341, 1);
                    if ((spec.modMask & 4) != 0) KeyBoard.onAndroidKey(342, 1);
                    KeyBoard.onAndroidKeyMod(spec.keyCode, 1, spec.modMask);
                } else {
                    KeyBoard.onAndroidKey(spec.keyCode, 1);
                }
                break;
            case "CTRL_COMBO":
                KeyBoard.onAndroidCombo(341, spec.keyCode, 1);
                break;
            case "SHIFT_COMBO":
                KeyBoard.onAndroidCombo(340, spec.keyCode, 1);
                break;
            case "ALT_COMBO":
                KeyBoard.onAndroidKey(342, 1);
                KeyBoard.onAndroidKeyMod(spec.keyCode, 1, 4);
                break;
            case "MOD_SHIFT":
                shiftLatched = !shiftLatched;
                KeyBoard.onAndroidKey(340, shiftLatched ? 1 : 0);
                break;
            case "MOD_CTRL":
                ctrlLatched = !ctrlLatched;
                KeyBoard.onAndroidKey(341, ctrlLatched ? 1 : 0);
                break;
            case "MOD_ALT":
                altLatched = !altLatched;
                KeyBoard.onAndroidKey(342, altLatched ? 1 : 0);
                break;
            case "LCLICK":
                lClickHeld = true;
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 1);
                break;
            case "RCLICK":
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 1, 1);
                break;
            case "ZOOM_IN":
            case "ZOOM_IN_N":
                KeyBoard.onAndroidKey(78, 1);
                Mouse.onAndroidScroll(1.0f);
                break;
            case "ZOOM_OUT":
            case "ZOOM_OUT_B":
                KeyBoard.onAndroidKey(66, 1);
                Mouse.onAndroidScroll(-1.0f);
                break;
            case "KEYBOARD":
                requestFocus();
                InputMethodManager imm = (InputMethodManager) activity.getSystemService(Context.INPUT_METHOD_SERVICE);
                if (imm != null) imm.toggleSoftInput(InputMethodManager.SHOW_FORCED, 0);
                break;
            case "HIDE_HUD":
                hudVisible = !hudVisible;
                rebuildControlsLayer();
                break;
            case "MENU":
                showInGameQuickMenu();
                break;
        }
    }'''
src = replace_method(src, "    private void handleControlDown(ControlButtonSpec spec)", new_down)

new_up = '''    private void handleControlUp(ControlButtonSpec spec) {
        switch (spec.actionType) {
            case "KEY":
                if (spec.modMask != 0) {
                    KeyBoard.onAndroidKeyMod(spec.keyCode, 0, spec.modMask);
                    if ((spec.modMask & 1) != 0 && !shiftLatched) KeyBoard.onAndroidKey(340, 0);
                    if ((spec.modMask & 2) != 0 && !ctrlLatched) KeyBoard.onAndroidKey(341, 0);
                    if ((spec.modMask & 4) != 0 && !altLatched) KeyBoard.onAndroidKey(342, 0);
                } else {
                    KeyBoard.onAndroidKey(spec.keyCode, 0);
                }
                break;
            case "CTRL_COMBO":
                KeyBoard.onAndroidCombo(341, spec.keyCode, 0);
                break;
            case "SHIFT_COMBO":
                KeyBoard.onAndroidCombo(340, spec.keyCode, 0);
                break;
            case "ALT_COMBO":
                KeyBoard.onAndroidKeyMod(spec.keyCode, 0, 4);
                if (!altLatched) KeyBoard.onAndroidKey(342, 0);
                break;
            case "ZOOM_IN":
            case "ZOOM_IN_N":
                KeyBoard.onAndroidKey(78, 0);
                break;
            case "ZOOM_OUT":
            case "ZOOM_OUT_B":
                KeyBoard.onAndroidKey(66, 0);
                break;
            case "LCLICK":
                lClickHeld = false;
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                break;
            case "RCLICK":
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 1, 0);
                break;
        }
    }'''
src = replace_method(src, "    private void handleControlUp(ControlButtonSpec spec)", new_up)

# H. Delegate showAddControlDialog & showModifySelectedButtonDialog to ControlCustomizer
src = replace_method(
    src,
    "    private void showAddControlDialog()",
    "    private void showAddControlDialog() {\n        ControlCustomizer.showAddControlDialog(activity, specs, customizerListener());\n    }"
)
src = replace_method(
    src,
    "    private void showModifySelectedButtonDialog()",
    "    private void showModifySelectedButtonDialog() {\n        ControlCustomizer.showEditControlDialog(activity, selectedSpec, specs, customizerListener());\n    }"
)

with open("app/src/main/java/com/syx/android/SyxEngineView.java", "w", encoding="utf-8") as f:
    f.write(src)
print("5. Patched SyxEngineView.java cleanly with full shape, color, key & 4-way joystick customization!")
PYEOF

git config http.postBuffer 524288000
git checkout --orphan clean-build20
git add -A
git commit -m "SyxDroid v1.0.3: Full Controls Customizer (any keyboard key, 4-key joysticks, custom shapes/sizes, per-key & all-keys colors)"
git branch -M main
git push --force origin main
echo "=== SYXDROID v1.0.3 CUSTOM CONTROLS PUSHED TO GITHUB ACTIONS ==="

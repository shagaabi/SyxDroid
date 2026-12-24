#!/usr/bin/env bash
set -e

# 1. Update ControlsManager.java: add right-side Mouse Joystick + auto-migrate existing layouts once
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
        // Top-Left: Esc (Menu) + Exact PC Songs of Syx Speed Keys:
        // KEY_1 (49) = Pause, KEY_2 (50) = 1x (double-tap 1/4x), KEY_3 (51) = 5x, KEY_4 (52) = 25x (double-tap 250x)
        list.add(new ControlButtonSpec("esc", "☰ ESC", "KEY", 256, 0.02f, 0.03f, 42, false));
        list.add(new ControlButtonSpec("pause", "⏸ ||", "KEY", 49, 0.10f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("spd1", "1x", "KEY", 50, 0.17f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("spd2", "5x", "KEY", 51, 0.23f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("spd3", "25x", "KEY", 52, 0.29f, 0.03f, 40, true));

        // Top-Center/Right: Songs of Syx Shortcuts (Space=Inspect, M=Minimap, Ctrl+A=Throne, Ctrl+F=Search, Ctrl+S=Quicksave)
        list.add(new ControlButtonSpec("space", "🔍 SPC", "KEY", 32, 0.39f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("minimap", "🗺 M", "KEY", 77, 0.48f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("throne", "👑 C+A", "CTRL_COMBO", 65, 0.57f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("search", "🔎 C+F", "CTRL_COMBO", 70, 0.66f, 0.03f, 40, false));
        list.add(new ControlButtonSpec("qsave", "💾 C+S", "CTRL_COMBO", 83, 0.75f, 0.03f, 40, false));

        // Top-Right Utility: Keyboard, Quick Menu (⚙), Hide HUD (👁)
        list.add(new ControlButtonSpec("kb", "⌨", "KEYBOARD", 0, 0.84f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("sysmenu", "⚙", "MENU", 0, 0.90f, 0.03f, 40, true));
        list.add(new ControlButtonSpec("hide", "👁", "HIDE_HUD", 0, 0.95f, 0.03f, 40, true));

        // Left Column: Building & Selection (R=Rotate, E=Scale Up, Q=Scale Down, Ctrl+Space=Select, Shift=Undo)
        list.add(new ControlButtonSpec("rot", "↻ R", "KEY", 82, 0.02f, 0.16f, 40, true));
        list.add(new ControlButtonSpec("inc", "+ E", "KEY", 69, 0.02f, 0.28f, 40, true));
        list.add(new ControlButtonSpec("dec", "- Q", "KEY", 81, 0.02f, 0.40f, 40, true));
        list.add(new ControlButtonSpec("sel", "☑ C+SP", "CTRL_COMBO", 32, 0.02f, 0.52f, 40, false));
        list.add(new ControlButtonSpec("shift", "⇧ SHFT", "MOD_SHIFT", 340, 0.02f, 0.64f, 40, false));

        // Bottom-Left: Camera Stick (WASD) + Left-Click
        list.add(new ControlButtonSpec("dpad", "✢ WASD", "DPAD", 0, 0.04f, 0.75f, 88, true));
        list.add(new ControlButtonSpec("lclick", "L-CLK", "LCLICK", 0, 0.17f, 0.76f, 52, true));

        // Bottom-Right: Right-Side Mouse Cursor Stick (Tap=L-CLK, 2xTap+Drag=Click&Drag) + Right-Click + Zoom + Enter/Back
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

                list.add(new ControlButtonSpec(id, label, actionType, keyCode, normX, normY, sizeDp, circular));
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
                o.put("circular", b.circular);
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
echo "1. Updated ControlsManager.java with right-side Mouse Joystick!"

# 2. Patch SyxEngineView.java: Touch Click/Drag Mode + Right-Side Mouse Joystick (Tap=L-CLK, 2xTap+Drag=Click&Drag) + v1.0.3
python3 - << 'PYEOF'
import re

with open("app/src/main/java/com/syx/android/SyxEngineView.java", "r", encoding="utf-8") as f:
    v = f.read()

# A. Add Touch Click Mode & Mouse Joystick fields
old_field = "private volatile boolean ctrlLatched = false;"
new_fields = """private volatile boolean ctrlLatched = false;
    private volatile int touchClickMode = 0; // 0=Direct Click&Drag, 1=Tap to Click (No Click on Drag), 2=Move Cursor Only
    private float touchDownX = 0f;
    private float touchDownY = 0f;
    private boolean touchDragged = false;
    private volatile boolean lClickHeld = false;
    private float msVelX = 0f;
    private float msVelY = 0f;
    private float msDownX = 0f;
    private float msDownY = 0f;
    private boolean msDragged = false;
    private boolean msDragClicking = false;
    private boolean msTickRunning = false;
    private long msLastTapUpMs = 0L;
    private final Runnable msTickRunnable = new Runnable() {
        @Override
        public void run() {
            if (!msTickRunning) return;
            if (msVelX != 0f || msVelY != 0f) {
                int sw = Math.max(1, getWidth());
                int sh = Math.max(1, getHeight());
                float speedPxPerSec = Math.max(420f, sw * 0.58f);
                float dt = 0.016f;
                lastTouchNormX = Math.max(0f, Math.min(1f, lastTouchNormX + (msVelX * speedPxPerSec * dt) / sw));
                lastTouchNormY = Math.max(0f, Math.min(1f, lastTouchNormY + (msVelY * speedPxPerSec * dt) / sh));
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, -1, 0);
            }
            postDelayed(this, 16);
        }
    };"""
assert old_field in v, "ctrlLatched field not found"
v = v.replace(old_field, new_fields, 1)

# B. Load touchClickMode in constructor
old_fps_pref = 'getBoolean("show_fps", true);'
new_fps_pref = old_fps_pref + '\n        this.touchClickMode = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getInt("touch_click_mode", 0);'
assert old_fps_pref in v, "show_fps pref load not found"
v = v.replace(old_fps_pref, new_fps_pref, 1)

# C. Upgrade touchscreen handler for Touch Click Modes (0=Direct, 1=Tap Only / No Click on Drag, 2=Move Cursor Only)
old_touch = """                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        Mouse.onAndroidTouch(nx, ny, btn, 1);
                        break;
                    case MotionEvent.ACTION_MOVE:
                        Mouse.onAndroidTouch(nx, ny, -1, 0);
                        break;
                    case MotionEvent.ACTION_UP:
                    case MotionEvent.ACTION_CANCEL:
                        Mouse.onAndroidTouch(nx, ny, btn, 0);
                        break;
                }"""

new_touch = """                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        touchDownX = e.getX();
                        touchDownY = e.getY();
                        touchDragged = false;
                        if (touchClickMode == 0 && !lClickHeld) {
                            Mouse.onAndroidTouch(nx, ny, btn, 1);
                        } else {
                            Mouse.onAndroidTouch(nx, ny, -1, 0);
                        }
                        break;
                    case MotionEvent.ACTION_POINTER_DOWN:
                        touchDragged = true;
                        break;
                    case MotionEvent.ACTION_MOVE:
                        if (!touchDragged && Math.hypot(e.getX() - touchDownX, e.getY() - touchDownY) > dp(10)) {
                            touchDragged = true;
                        }
                        Mouse.onAndroidTouch(nx, ny, -1, 0);
                        break;
                    case MotionEvent.ACTION_UP:
                    case MotionEvent.ACTION_CANCEL:
                        if (touchClickMode == 0 && !lClickHeld) {
                            Mouse.onAndroidTouch(nx, ny, btn, 0);
                        } else if (touchClickMode == 1 && !touchDragged && !lClickHeld && e.getActionMasked() == MotionEvent.ACTION_UP) {
                            final float clickNx = nx;
                            final float clickNy = ny;
                            final int clickBtn = btn;
                            Mouse.onAndroidTouch(clickNx, clickNy, clickBtn, 1);
                            postDelayed(() -> Mouse.onAndroidTouch(clickNx, clickNy, clickBtn, 0), 90);
                        } else {
                            Mouse.onAndroidTouch(nx, ny, -1, 0);
                        }
                        break;
                }"""
assert old_touch in v, "touch switch block not found"
v = v.replace(old_touch, new_touch, 1)

# D. Route MOUSE_STICK to the joystick view builder
v, n_dpad = re.subn(
    r'("DPAD"\.equals\s*\(\s*spec\.actionType\s*\)|spec\.actionType\.equals\s*\(\s*"DPAD"\s*\))',
    '("DPAD".equals(spec.actionType) || "MOUSE_STICK".equals(spec.actionType))',
    v
)
assert n_dpad >= 1, "DPAD check in rebuildControlsLayer not found"

# E. Add MOUSE_STICK touch logic (drag=move cursor, tap=left-click, double-tap+drag=click-and-drag, works with L-CLK too)
old_stick = """                float cx = getWidth() / 2f;
                float cy = getHeight() / 2f;
                int act = e.getActionMasked();
                if (act == MotionEvent.ACTION_DOWN || act == MotionEvent.ACTION_MOVE) {"""

new_stick = """                if ("MOUSE_STICK".equals(spec.actionType)) {
                    float cx = getWidth() / 2f;
                    float cy = getHeight() / 2f;
                    int act = e.getActionMasked();
                    if (act == MotionEvent.ACTION_DOWN) {
                        msDownX = e.getX();
                        msDownY = e.getY();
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
                        msVelX = 0f;
                        msVelY = 0f;
                        if (!msTickRunning) {
                            msTickRunning = true;
                            post(msTickRunnable);
                        }
                        invalidate();
                    } else if (act == MotionEvent.ACTION_MOVE) {
                        float moveDist = (float) Math.hypot(e.getX() - msDownX, e.getY() - msDownY);
                        if (moveDist > dp(8)) {
                            msDragged = true;
                        }
                        if (msDragged) {
                            float dx = e.getX() - cx;
                            float dy = e.getY() - cy;
                            float maxR = Math.max(1f, cx * 0.52f);
                            float dist = (float) Math.hypot(dx, dy);
                            if (dist > maxR && dist > 0f) {
                                dx = (dx / dist) * maxR;
                                dy = (dy / dist) * maxR;
                                dist = maxR;
                            }
                            knobX = dx;
                            knobY = dy;
                            float normMag = dist / maxR;
                            if (normMag > 0.12f && dist > 0f) {
                                float t = (normMag - 0.12f) / 0.88f;
                                float curved = 0.35f * t + 0.65f * t * t;
                                msVelX = (dx / dist) * curved;
                                msVelY = (dy / dist) * curved;
                            } else {
                                msVelX = 0f;
                                msVelY = 0f;
                            }
                        }
                        invalidate();
                    } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                        msTickRunning = false;
                        removeCallbacks(msTickRunnable);
                        msVelX = 0f;
                        msVelY = 0f;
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
                            postDelayed(() -> Mouse.onAndroidTouch(tapX, tapY, 0, 0), 90);
                            msLastTapUpMs = System.currentTimeMillis();
                        } else {
                            msLastTapUpMs = 0L;
                        }
                        invalidate();
                    }
                    return true;
                }

                float cx = getWidth() / 2f;
                float cy = getHeight() / 2f;
                int act = e.getActionMasked();
                if (act == MotionEvent.ACTION_DOWN || act == MotionEvent.ACTION_MOVE) {"""
assert old_stick in v, "DPAD onTouchEvent block not found"
v = v.replace(old_stick, new_stick, 1)

# F. Track lClickHeld on LCLICK button down/up so holding L-CLK + dragging touchscreen or Mouse Stick works seamlessly
v = v.replace(
    'case "LCLICK":\n                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 1);',
    'case "LCLICK":\n                lClickHeld = true;\n                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 1);',
    1
)
v = v.replace(
    'case "LCLICK":\n                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);',
    'case "LCLICK":\n                lClickHeld = false;\n                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);',
    1
)

# G. Update Quick Menu with Touch Drag / Click Mode toggle + v1.0.3 title
old_qm = '''    private void showInGameQuickMenu() {
        String[] items = {
            showFpsCounter ? "FPS Counter: ON (Tap to Hide)" : "FPS Counter: OFF (Tap to Show)",
            "Edit On-Screen Controls",
            rightClickLatched ? "Touch Mode: Right-Click (Tap to switch to Left-Click)" : "Touch Mode: Left-Click (Tap to switch to Right-Click)",
            "Take Screenshot (Print Screen)",
            "Toggle Debugger / Stats (F11)",
            "Quicksave (Ctrl + S)",
            "View Engine Console Logs",
            "Reset Controls to Songs of Syx Default"
        };
        new AlertDialog.Builder(activity)
            .setTitle("SyxDroid v1.0 Quick Menu")
            .setItems(items, (d, which) -> {
                if (which == 0) {
                    showFpsCounter = !showFpsCounter;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("show_fps", showFpsCounter).apply();
                    fpsBadge.setVisibility(showFpsCounter ? View.VISIBLE : View.GONE);
                } else if (which == 1) {
                    editMode = true;
                    hudVisible = true;
                    editorBottomBar.setVisibility(View.VISIBLE);
                    rebuildControlsLayer();
                } else if (which == 2) {
                    rightClickLatched = !rightClickLatched;
                    rebuildControlsLayer();
                } else if (which == 3) {
                    tapKey(283); // Print Screen
                    Toast.makeText(activity, "Screenshot saved!", Toast.LENGTH_SHORT).show();
                } else if (which == 4) {
                    tapKey(300); // F11 Debugger / Stats
                } else if (which == 5) {
                    KeyBoard.onAndroidCombo(341, 83, 1);
                    KeyBoard.onAndroidCombo(341, 83, 0);
                } else if (which == 6) {
                    showLogsDialog(activity, "Engine Console Logs", getLogs());
                } else if (which == 7) {
                    specs = ControlsManager.getDefaultLayout();
                    ControlsManager.saveLayout(activity, specs);
                    rebuildControlsLayer();
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }'''

new_qm = '''    private void showInGameQuickMenu() {
        String dragModeLabel = touchClickMode == 0
            ? "Touch Drag: Direct Click & Drag (Tap to change)"
            : (touchClickMode == 1
                ? "Touch Drag: Tap to Click, Drag Moves Cursor (No M1 Spam)"
                : "Touch Drag: Move Cursor Only (Use L-CLK / Mouse Stick)");
        String[] items = {
            showFpsCounter ? "FPS Counter: ON (Tap to Hide)" : "FPS Counter: OFF (Tap to Show)",
            "Edit On-Screen Controls",
            dragModeLabel,
            rightClickLatched ? "Touch Button: Right-Click (Tap for Left-Click)" : "Touch Button: Left-Click (Tap for Right-Click)",
            "Take Screenshot (Print Screen)",
            "Toggle Debugger / Stats (F11)",
            "Quicksave (Ctrl + S)",
            "View Engine Console Logs",
            "Reset Controls to Songs of Syx Default"
        };
        new AlertDialog.Builder(activity)
            .setTitle("SyxDroid v1.0.3 Quick Menu")
            .setItems(items, (d, which) -> {
                if (which == 0) {
                    showFpsCounter = !showFpsCounter;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("show_fps", showFpsCounter).apply();
                    fpsBadge.setVisibility(showFpsCounter ? View.VISIBLE : View.GONE);
                } else if (which == 1) {
                    editMode = true;
                    hudVisible = true;
                    editorBottomBar.setVisibility(View.VISIBLE);
                    rebuildControlsLayer();
                } else if (which == 2) {
                    touchClickMode = (touchClickMode + 1) % 3;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putInt("touch_click_mode", touchClickMode).apply();
                    String msg = touchClickMode == 0
                        ? "Direct Click & Drag"
                        : (touchClickMode == 1 ? "Tap to Click (Drag Moves Cursor Only)" : "Move Cursor Only (No Touch Click)");
                    Toast.makeText(activity, "Touch Mode: " + msg, Toast.LENGTH_SHORT).show();
                } else if (which == 3) {
                    rightClickLatched = !rightClickLatched;
                    rebuildControlsLayer();
                } else if (which == 4) {
                    tapKey(283); // Print Screen
                    Toast.makeText(activity, "Screenshot saved!", Toast.LENGTH_SHORT).show();
                } else if (which == 5) {
                    tapKey(300); // F11 Debugger / Stats
                } else if (which == 6) {
                    KeyBoard.onAndroidCombo(341, 83, 1);
                    KeyBoard.onAndroidCombo(341, 83, 0);
                } else if (which == 7) {
                    showLogsDialog(activity, "Engine Console Logs", getLogs());
                } else if (which == 8) {
                    specs = ControlsManager.getDefaultLayout();
                    ControlsManager.saveLayout(activity, specs);
                    rebuildControlsLayer();
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }'''
assert old_qm in v, "showInGameQuickMenu block not found"
v = v.replace(old_qm, new_qm, 1)

# H. Add Mouse Cursor Joystick & fix speed entries in showAddControlDialog()
v = v.replace(
    '"Mouse: Right-Click (R-CLK)"\n        };',
    '"Mouse: Right-Click (R-CLK)",\n            "Mouse: Cursor Joystick (Tap=L-CLK, 2xTap+Drag)"\n        };',
    1
)
v = v.replace(
    '"MOD_CTRL", "LCLICK", "RCLICK"\n        };',
    '"MOD_CTRL", "LCLICK", "RCLICK", "MOUSE_STICK"\n        };',
    1
)
v = v.replace(
    '341, 0, 0\n        };',
    '341, 0, 0, 0\n        };',
    1
)
v = v.replace(
    '"⌃ CTRL", "L-CLK", "R-CLK"\n        };',
    '"⌃ CTRL", "L-CLK", "R-CLK", "🖱"\n        };',
    1
)
v = v.replace('"Speed & System: P (Pause)",', '"Speed & System: 1 (Pause)",', 1)
v = v.replace('"Speed & System: 1 (Speed 1x / 1/4x)",', '"Speed & System: 2 (Speed 1x / 1/4x)",', 1)
v = v.replace('"Speed & System: 2 (Speed 3x)",', '"Speed & System: 3 (Speed 5x)",', 1)
v = v.replace('"Speed & System: 3 (Speed 25x)",', '"Speed & System: 4 (Speed 25x / 250x)",', 1)
v = v.replace('80, 49, 50, 51, 52, 83, 283, 300,', '49, 50, 51, 52, 52, 83, 283, 300,', 1)
v = v.replace('"⏸ P", "1x", "3x", "25x", "250x",', '"⏸ ||", "1x", "5x", "25x", "25x",', 1)

# I. Bump console banner version to v1.0.3
v = v.replace("[SyxDroid v1.0.1 by SHAGAABI]", "[SyxDroid v1.0.3 by SHAGAABI]")

with open("app/src/main/java/com/syx/android/SyxEngineView.java", "w", encoding="utf-8") as f:
    f.write(v)
print("2. Patched SyxEngineView.java with Touch Drag Modes, Mouse Joystick, and v1.0.3!")
PYEOF

# 3. Patch MainActivity.java: add Touchscreen Drag & Click Mode setting in FPS & HUD tab + bump to v1.0.3
python3 - << 'PYEOF'
with open("app/src/main/java/com/syx/android/MainActivity.java", "r", encoding="utf-8") as f:
    m = f.read()

m = m.replace("v1.0.1", "v1.0.3")

target = 'addSettingsSectionHeader(content, "Interface & Fonts", "Text readability options");'
touch_setting_ui = '''int curTouchClickMode = prefs.getInt("touch_click_mode", 0);
            String tcmLabel = curTouchClickMode == 0
                ? "Direct Click & Drag (Default)"
                : (curTouchClickMode == 1
                    ? "Tap to Click, Drag Moves Cursor (Stops M1 Spam)"
                    : "Move Cursor Only (Use L-CLK / Mouse Stick to Click)");
            addSettingsSectionHeader(content, "Touchscreen & Cursor Controls", "Prevent accidental clicking while dragging cursor to place furniture or buildings");
            addSettingChoiceRow(content, "Touchscreen Drag & Click Mode", tcmLabel,
                new String[]{
                    "Direct Click & Drag (Default)",
                    "Tap to Click, Drag Moves Cursor (Stops M1 Spam on Drag)",
                    "Move Cursor Only (Use L-CLK / Mouse Joystick to Click)"
                },
                w -> {
                    prefs.edit().putInt("touch_click_mode", w).apply();
                    openInstanceSettingsPage(inst, 2);
                });

            ''' + target

assert target in m, "Interface & Fonts header not found in MainActivity.java"
m = m.replace(target, touch_setting_ui, 1)

with open("app/src/main/java/com/syx/android/MainActivity.java", "w", encoding="utf-8") as f:
    f.write(m)

# Bump CrashDetective.java, app/build.gradle, and .github/workflows/android.yml to v1.0.3
with open("app/src/main/java/com/syx/android/CrashDetective.java", "r", encoding="utf-8") as f:
    cd = f.read()
cd = cd.replace("v1.0.1", "v1.0.3")
with open("app/src/main/java/com/syx/android/CrashDetective.java", "w", encoding="utf-8") as f:
    f.write(cd)

with open("app/build.gradle", "r", encoding="utf-8") as f:
    bg = f.read()
bg = bg.replace("versionCode 21", "versionCode 23")
bg = bg.replace("versionName '1.0'", "versionName '1.0.3'")
bg = bg.replace('versionName "1.0.1"', 'versionName "1.0.3"')
bg = bg.replace("versionName '1.0.1'", "versionName '1.0.3'")
bg = bg.replace("SyxDroid v1.0.1.apk", "SyxDroid v1.0.3.apk")
with open("app/build.gradle", "w", encoding="utf-8") as f:
    f.write(bg)

with open(".github/workflows/android.yml", "r", encoding="utf-8") as f:
    yml = f.read()
yml = yml.replace("SyxDroid v1.0.1", "SyxDroid v1.0.3")
with open(".github/workflows/android.yml", "w", encoding="utf-8") as f:
    f.write(yml)

print("3. Updated MainActivity.java, CrashDetective.java, app/build.gradle, and android.yml to v1.0.3!")
PYEOF

echo "=== VERIFYING VERSION CONFIG ==="
grep -n "1.0.3" app/build.gradle .github/workflows/android.yml

git config http.postBuffer 524288000
git checkout --orphan clean-build18
git add -A
git commit -m "SyxDroid v1.0.3: Add Touchscreen Drag/Click modes, Right-Side Mouse Joystick (tap=L-CLK, 2xTap+Drag), and bump to v1.0.3"
git branch -M main
git push --force origin main
echo "=== SYXDROID v1.0.3 PUSHED TO GITHUB ACTIONS ==="

#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
# 1. Patch SyxEngineView.java: replace velocity joystick loop with instant relative trackpad movement + sensitivity
with open("app/src/main/java/com/syx/android/SyxEngineView.java", "r", encoding="utf-8") as f:
    v = f.read()

# A. Replace velocity fields & msTickRunnable with relative trackpad tracking fields
start_f = "    private float msVelX = 0f;"
end_f = "            postDelayed(this, 16);\n        }\n    };"
assert start_f in v and end_f in v, "Velocity fields block not found in SyxEngineView.java"
si = v.index(start_f)
ei = v.index(end_f) + len(end_f)

new_fields = """    private static final float[] MOUSE_SENS_VALUES = {1.4f, 2.2f, 3.2f, 4.5f};
    private volatile int mouseSensIdx = 1; // 0=Slow, 1=Normal, 2=Fast, 3=Ultra
    private float msDownX = 0f;
    private float msDownY = 0f;
    private float msPrevX = 0f;
    private float msPrevY = 0f;
    private long msPrevTimeMs = 0L;
    private boolean msDragged = false;
    private boolean msDragClicking = false;
    private long msLastTapUpMs = 0L;"""

v = v[:si] + new_fields + v[ei:]

# B. Load mouseSensIdx from SharedPreferences in constructor
pref_anchor = 'this.touchClickMode = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getInt("touch_click_mode", 0);'
assert pref_anchor in v, "touchClickMode pref anchor not found"
if "mouse_pad_sens" not in v:
    v = v.replace(
        pref_anchor,
        pref_anchor + '\n        this.mouseSensIdx = Math.max(0, Math.min(3, activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getInt("mouse_pad_sens", 1)));',
        1
    )

# C. Replace MOUSE_STICK touch handler with pure relative trackpad movement (instant stop when finger stops)
start_ms = '                if ("MOUSE_STICK".equals(spec.actionType)) {'
end_ms = '                    return true;\n                }\n\n                float cx = getWidth() / 2f;'
assert start_ms in v and end_ms in v, "MOUSE_STICK handler block not found"
msi = v.index(start_ms)
mei = v.index(end_ms) + len('                    return true;\n                }')

new_ms_handler = '''                if ("MOUSE_STICK".equals(spec.actionType)) {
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
                            // Slow movement = pixel-precise; fast swipe = smooth trackpad acceleration
                            float accel = Math.max(0.75f, Math.min(1.85f, 0.70f + speedPxPerMs * 0.55f));
                            float gain = baseSens * accel;
                            lastTouchNormX = Math.max(0f, Math.min(1f, lastTouchNormX + (ddx * gain) / sw));
                            lastTouchNormY = Math.max(0f, Math.min(1f, lastTouchNormY + (ddy * gain) / sh));
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, -1, 0);
                        }

                        // Visual knob follows finger within ring, cursor ONLY moves with finger delta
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
                }'''

v = v[:msi] + new_ms_handler + v[mei:]

# D. Add live Mouse Pad Speed toggle to Quick Menu
start_qm = "    private void showInGameQuickMenu() {"
end_qm = '            .setNegativeButton("Close", null)\n            .show();\n    }'
assert start_qm in v and end_qm in v, "showInGameQuickMenu not found"
qsi = v.index(start_qm)
qei = v.index(end_qm, qsi) + len(end_qm)

new_qm = '''    private void showInGameQuickMenu() {
        String dragModeLabel = touchClickMode == 0
            ? "Touch Drag: Direct Click & Drag (Tap to change)"
            : (touchClickMode == 1
                ? "Touch Drag: Tap to Click, Drag Moves Cursor (No M1 Spam)"
                : "Touch Drag: Move Cursor Only (Use L-CLK / Mouse Pad)");
        String[] sensNames = {"Slow (Precise)", "Normal", "Fast", "Ultra"};
        String sensLabel = "Mouse Pad Speed: " + sensNames[Math.max(0, Math.min(3, mouseSensIdx))] + " (Tap to change)";
        String[] items = {
            showFpsCounter ? "FPS Counter: ON (Tap to Hide)" : "FPS Counter: OFF (Tap to Show)",
            "Edit On-Screen Controls",
            dragModeLabel,
            sensLabel,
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
                    mouseSensIdx = (mouseSensIdx + 1) % 4;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putInt("mouse_pad_sens", mouseSensIdx).apply();
                    Toast.makeText(activity, "Mouse Pad Speed: " + sensNames[mouseSensIdx], Toast.LENGTH_SHORT).show();
                } else if (which == 4) {
                    rightClickLatched = !rightClickLatched;
                    rebuildControlsLayer();
                } else if (which == 5) {
                    tapKey(283); // Print Screen
                    Toast.makeText(activity, "Screenshot saved!", Toast.LENGTH_SHORT).show();
                } else if (which == 6) {
                    tapKey(300); // F11 Debugger / Stats
                } else if (which == 7) {
                    KeyBoard.onAndroidCombo(341, 83, 1);
                    KeyBoard.onAndroidCombo(341, 83, 0);
                } else if (which == 8) {
                    showLogsDialog(activity, "Engine Console Logs", getLogs());
                } else if (which == 9) {
                    specs = ControlsManager.getDefaultLayout();
                    ControlsManager.saveLayout(activity, specs);
                    rebuildControlsLayer();
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }'''

v = v[:qsi] + new_qm + v[qei:]

with open("app/src/main/java/com/syx/android/SyxEngineView.java", "w", encoding="utf-8") as f:
    f.write(v)
print("1. Patched SyxEngineView.java with smooth relative Trackpad Mouse Pad + Speed selector!")

# 2. Add Mouse Pad Sensitivity option to MainActivity.java (FPS & HUD tab)
with open("app/src/main/java/com/syx/android/MainActivity.java", "r", encoding="utf-8") as f:
    m = f.read()

if "mouse_pad_sens" not in m:
    target = 'addSettingsSectionHeader(content, "Interface & Fonts", "Text readability options");'
    sens_ui = '''int curMouseSens = Math.max(0, Math.min(3, prefs.getInt("mouse_pad_sens", 1)));
            String[] sensLabels = {"Slow (Precise)", "Normal (Default)", "Fast", "Ultra"};
            addSettingChoiceRow(content, "Mouse Pad Sensitivity", sensLabels[curMouseSens],
                sensLabels,
                w -> {
                    prefs.edit().putInt("mouse_pad_sens", w).apply();
                    openInstanceSettingsPage(inst, 2);
                });

            ''' + target
    assert target in m, "Interface & Fonts anchor not found in MainActivity.java"
    m = m.replace(target, sens_ui, 1)
    with open("app/src/main/java/com/syx/android/MainActivity.java", "w", encoding="utf-8") as f:
        f.write(m)
print("2. Added Mouse Pad Sensitivity to Launcher Settings!")
PYEOF

git config http.postBuffer 524288000
git checkout --orphan clean-build19
git add -A
git commit -m "SyxDroid v1.0.3: Switch Mouse Joystick to smooth relative trackpad movement with adjustable sensitivity"
git branch -M main
git push --force origin main
echo "=== TRACKPAD MOUSE PAD UPDATE PUSHED TO GITHUB ACTIONS ==="

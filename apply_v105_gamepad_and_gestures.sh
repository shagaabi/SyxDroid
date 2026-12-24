#!/usr/bin/env bash
set -e

# 1. Create GamepadManager.java (Full physical gamepad/handheld support + 16-button remapper)
cat << 'EOF' > app/src/main/java/com/syx/android/GamepadManager.java
package com.syx.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.SharedPreferences;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.widget.Toast;
import java.util.List;
import snake2d.KeyBoard;
import snake2d.Mouse;

public final class GamepadManager {
    private static final String PREF_NAME = "syxdroid_gamepad_v1";
    private static final float[] CURSOR_SPEEDS = {0.42f, 0.70f, 1.05f, 1.48f}; // screen-widths/sec at full tilt

    public static final String[] BUTTON_IDS = {
        "A", "B", "X", "Y",
        "L1", "R1", "L2", "R2",
        "L3", "R3", "START", "SELECT",
        "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT"
    };

    private static final String[] BUTTON_NAMES = {
        "A Button (Bottom)", "B Button (Right)", "X Button (Left)", "Y Button (Top)",
        "L1 / Left Bumper", "R1 / Right Bumper", "L2 / Left Trigger", "R2 / Right Trigger",
        "L3 / Left Stick Click", "R3 / Right Stick Click", "Start / Menu", "Select / Back",
        "D-Pad Up", "D-Pad Down", "D-Pad Left", "D-Pad Right"
    };

    private static final String[] DEFAULT_ACTIONS = {
        "LCLICK", "RCLICK", "KEY:82", "KEY:32",
        "RCLICK", "LCLICK", "ZOOM_OUT", "ZOOM_IN",
        "MOD_SHIFT", "THRONE", "KEY:256", "KEY:77",
        "KEY:69", "KEY:81", "PAUSE", "SPEED_CYCLE"
    };

    public interface Host {
        float getCursorNormX();
        float getCursorNormY();
        void setCursorNorm(float nx, float ny);
        boolean isShiftHeld();
        void onGamepadActivity();
        void onToggleHud();
        void onOpenQuickMenu();
        void onCycleSpeed(int direction);
    }

    public static boolean isEnabled(Context ctx) {
        return ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).getBoolean("gp_enabled", true);
    }

    public static void setEnabled(Context ctx, boolean enabled) {
        ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).edit().putBoolean("gp_enabled", enabled).apply();
    }

    public static int getCursorSensIndex(Context ctx) {
        return Math.max(0, Math.min(3, ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).getInt("gp_cursor_sens", 1)));
    }

    public static void setCursorSensIndex(Context ctx, int idx) {
        ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).edit().putInt("gp_cursor_sens", Math.max(0, Math.min(3, idx))).apply();
    }

    public static boolean isSwapSticks(Context ctx) {
        return ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).getBoolean("gp_swap_sticks", false);
    }

    public static void setSwapSticks(Context ctx, boolean swap) {
        ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).edit().putBoolean("gp_swap_sticks", swap).apply();
    }

    public static String getBinding(Context ctx, String btnId) {
        SharedPreferences p = ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE);
        for (int i = 0; i < BUTTON_IDS.length; i++) {
            if (BUTTON_IDS[i].equals(btnId)) {
                return p.getString("bind_" + btnId, DEFAULT_ACTIONS[i]);
            }
        }
        return "NONE";
    }

    public static void setBinding(Context ctx, String btnId, String action) {
        ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).edit().putString("bind_" + btnId, action).apply();
    }

    public static void resetBindings(Context ctx) {
        SharedPreferences.Editor ed = ctx.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE).edit();
        for (int i = 0; i < BUTTON_IDS.length; i++) {
            ed.putString("bind_" + BUTTON_IDS[i], DEFAULT_ACTIONS[i]);
        }
        ed.apply();
    }

    public static boolean isGamepadDevice(InputDevice dev) {
        if (dev == null || dev.isVirtual()) return false;
        int src = dev.getSources();
        boolean hasGamepad = (src & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD;
        boolean hasJoystick = (src & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK;
        return hasGamepad || hasJoystick;
    }

    public static boolean isGamepadMotionEvent(MotionEvent e) {
        if (e == null) return false;
        int src = e.getSource();
        return (src & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK
            || (src & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD;
    }

    public static boolean isGamepadKeyEvent(KeyEvent e) {
        if (e == null) return false;
        int kc = e.getKeyCode();
        if (isExplicitGamepadButtonCode(kc)) return true;
        if (isGamepadDevice(e.getDevice())) {
            return kc == KeyEvent.KEYCODE_DPAD_UP
                || kc == KeyEvent.KEYCODE_DPAD_DOWN
                || kc == KeyEvent.KEYCODE_DPAD_LEFT
                || kc == KeyEvent.KEYCODE_DPAD_RIGHT
                || kc == KeyEvent.KEYCODE_DPAD_CENTER
                || kc == KeyEvent.KEYCODE_BACK;
        }
        return false;
    }

    private static boolean isExplicitGamepadButtonCode(int kc) {
        switch (kc) {
            case KeyEvent.KEYCODE_BUTTON_A:
            case KeyEvent.KEYCODE_BUTTON_B:
            case KeyEvent.KEYCODE_BUTTON_X:
            case KeyEvent.KEYCODE_BUTTON_Y:
            case KeyEvent.KEYCODE_BUTTON_L1:
            case KeyEvent.KEYCODE_BUTTON_R1:
            case KeyEvent.KEYCODE_BUTTON_L2:
            case KeyEvent.KEYCODE_BUTTON_R2:
            case KeyEvent.KEYCODE_BUTTON_THUMBL:
            case KeyEvent.KEYCODE_BUTTON_THUMBR:
            case KeyEvent.KEYCODE_BUTTON_START:
            case KeyEvent.KEYCODE_BUTTON_SELECT:
            case KeyEvent.KEYCODE_BUTTON_MODE:
                return true;
            default:
                return false;
        }
    }

    private static String keyCodeToButtonId(int kc) {
        switch (kc) {
            case KeyEvent.KEYCODE_BUTTON_A:
            case KeyEvent.KEYCODE_DPAD_CENTER: return "A";
            case KeyEvent.KEYCODE_BUTTON_B: return "B";
            case KeyEvent.KEYCODE_BUTTON_X: return "X";
            case KeyEvent.KEYCODE_BUTTON_Y: return "Y";
            case KeyEvent.KEYCODE_BUTTON_L1: return "L1";
            case KeyEvent.KEYCODE_BUTTON_R1: return "R1";
            case KeyEvent.KEYCODE_BUTTON_L2: return "L2";
            case KeyEvent.KEYCODE_BUTTON_R2: return "R2";
            case KeyEvent.KEYCODE_BUTTON_THUMBL: return "L3";
            case KeyEvent.KEYCODE_BUTTON_THUMBR: return "R3";
            case KeyEvent.KEYCODE_BUTTON_START: return "START";
            case KeyEvent.KEYCODE_BUTTON_SELECT: return "SELECT";
            case KeyEvent.KEYCODE_DPAD_UP: return "DPAD_UP";
            case KeyEvent.KEYCODE_DPAD_DOWN: return "DPAD_DOWN";
            case KeyEvent.KEYCODE_DPAD_LEFT: return "DPAD_LEFT";
            case KeyEvent.KEYCODE_DPAD_RIGHT: return "DPAD_RIGHT";
            default: return null;
        }
    }

    public static String describeAction(String action) {
        if (action == null || "NONE".equals(action)) return "Unbound (None)";
        switch (action) {
            case "LCLICK": return "Mouse Left-Click (Hold to Drag)";
            case "RCLICK": return "Mouse Right-Click";
            case "MCLICK": return "Mouse Middle-Click";
            case "ZOOM_IN": return "Zoom In (N + Wheel Up)";
            case "ZOOM_OUT": return "Zoom Out (B + Wheel Down)";
            case "PAUSE": return "Pause / Resume (1)";
            case "SPEED_CYCLE": return "Cycle Speed (1x / 5x / 25x)";
            case "MOD_SHIFT": return "Shift / Slow Camera";
            case "MOD_CTRL": return "Left Ctrl";
            case "THRONE": return "Center Throne (Ctrl + A)";
            case "QUICKSAVE": return "Quicksave (Ctrl + S)";
            case "TOGGLE_HUD": return "Show / Hide Touch Controls";
            case "QUICK_MENU": return "Open SyxDroid Quick Menu";
            default:
                if (action.startsWith("KEY:")) {
                    try {
                        int code = Integer.parseInt(action.substring(4));
                        return "Key: " + KeyCodeCatalog.fullNameFor(code) + " [" + KeyCodeCatalog.shortNameFor(code) + "]";
                    } catch (Exception ignored) {}
                }
                return action;
        }
    }

    public static void showRemapDialog(final Activity act, final Runnable onUpdated) {
        String[] items = new String[BUTTON_IDS.length + 1];
        for (int i = 0; i < BUTTON_IDS.length; i++) {
            items[i] = BUTTON_NAMES[i] + "  →  " + describeAction(getBinding(act, BUTTON_IDS[i]));
        }
        items[BUTTON_IDS.length] = "↺ Reset All Controller Bindings to Default";

        new AlertDialog.Builder(act)
            .setTitle("Customize Controller Bindings")
            .setItems(items, (d, which) -> {
                if (which == BUTTON_IDS.length) {
                    resetBindings(act);
                    Toast.makeText(act, "Controller bindings reset to default", Toast.LENGTH_SHORT).show();
                    if (onUpdated != null) onUpdated.run();
                    return;
                }
                final String btnId = BUTTON_IDS[which];
                final String btnLabel = BUTTON_NAMES[which];
                pickActionForButton(act, btnId, btnLabel, () -> {
                    if (onUpdated != null) onUpdated.run();
                    showRemapDialog(act, onUpdated);
                });
            })
            .setNegativeButton("Close", null)
            .show();
    }

    private static void pickActionForButton(final Activity act, final String btnId, final String btnLabel, final Runnable done) {
        final String[] labels = {
            "Mouse Left-Click (Hold to Drag)",
            "Mouse Right-Click",
            "Mouse Middle-Click",
            "Zoom In (N + Wheel Up)",
            "Zoom Out (B + Wheel Down)",
            "Pause / Resume (1)",
            "Cycle Speed (1x / 5x / 25x)",
            "Shift / Slow Camera",
            "Left Ctrl",
            "Center Throne (Ctrl + A)",
            "Quicksave (Ctrl + S)",
            "Show / Hide Touch Controls",
            "Open SyxDroid Quick Menu",
            "⌨ Pick Any PC Keyboard Key...",
            "🚫 Unbind (None)"
        };
        final String[] vals = {
            "LCLICK", "RCLICK", "MCLICK", "ZOOM_IN", "ZOOM_OUT",
            "PAUSE", "SPEED_CYCLE", "MOD_SHIFT", "MOD_CTRL",
            "THRONE", "QUICKSAVE", "TOGGLE_HUD", "QUICK_MENU",
            "PICK_KEY", "NONE"
        };

        new AlertDialog.Builder(act)
            .setTitle("Bind " + btnLabel)
            .setItems(labels, (d, w) -> {
                if ("PICK_KEY".equals(vals[w])) {
                    pickAnyKeyCategory(act, btnId, btnLabel, done);
                } else {
                    setBinding(act, btnId, vals[w]);
                    if (done != null) done.run();
                }
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private static void pickAnyKeyCategory(final Activity act, final String btnId, final String btnLabel, final Runnable done) {
        new AlertDialog.Builder(act)
            .setTitle("Pick Keyboard Key for " + btnLabel)
            .setItems(KeyCodeCatalog.CATEGORIES, (d, catIdx) -> {
                final List<KeyCodeCatalog.KeyEntry> entries = KeyCodeCatalog.getByCategory(KeyCodeCatalog.CATEGORIES[catIdx]);
                String[] names = new String[entries.size()];
                for (int i = 0; i < entries.size(); i++) {
                    KeyCodeCatalog.KeyEntry e = entries.get(i);
                    names[i] = e.name + "  [" + e.shortLabel + "]";
                }
                new AlertDialog.Builder(act)
                    .setTitle(KeyCodeCatalog.CATEGORIES[catIdx])
                    .setItems(names, (d2, kIdx) -> {
                        setBinding(act, btnId, "KEY:" + entries.get(kIdx).code);
                        if (done != null) done.run();
                    })
                    .setNegativeButton("Back", (d2, w2) -> pickAnyKeyCategory(act, btnId, btnLabel, done))
                    .show();
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    // ===================== LIVE IN-GAME CONTROLLER SESSION =====================
    public static final class Session {
        private final Context ctx;
        private final View hostView;
        private final Host host;

        private boolean enabled;
        private int cursorSensIdx;
        private boolean swapSticks;

        // Left-stick camera WASD state
        private boolean camUp, camDown, camLeft, camRight;
        // Right-stick cursor velocity (-1..1)
        private float cursorVelX = 0f;
        private float cursorVelY = 0f;
        private boolean cursorLoopRunning = false;
        private long lastTickMs = 0L;

        // Analog triggers & Hat D-pad states
        private boolean l2Held = false;
        private boolean r2Held = false;
        private boolean hatUp = false, hatDown = false, hatLeft = false, hatRight = false;
        private boolean gpShiftHeld = false;
        private int zoomRepeatDir = 0; // -1 out, +1 in, 0 none

        private final Runnable cursorTick = new Runnable() {
            @Override
            public void run() {
                if (!cursorLoopRunning || !enabled) {
                    cursorLoopRunning = false;
                    return;
                }
                if (cursorVelX == 0f && cursorVelY == 0f) {
                    cursorLoopRunning = false;
                    return;
                }
                long now = System.currentTimeMillis();
                float dt = Math.max(0.008f, Math.min(0.045f, (now - lastTickMs) / 1000f));
                lastTickMs = now;

                float speed = CURSOR_SPEEDS[Math.max(0, Math.min(3, cursorSensIdx))];
                int vw = Math.max(1, hostView.getWidth());
                int vh = Math.max(1, hostView.getHeight());
                float aspect = (float) vw / vh;

                float nx = Math.max(0f, Math.min(1f, host.getCursorNormX() + cursorVelX * speed * dt));
                float ny = Math.max(0f, Math.min(1f, host.getCursorNormY() + cursorVelY * speed * aspect * dt));
                host.setCursorNorm(nx, ny);
                Mouse.onAndroidMouse(nx, ny, -1, 0);
                hostView.postDelayed(this, 16);
            }
        };

        private final Runnable zoomRepeatTick = new Runnable() {
            @Override
            public void run() {
                if (!enabled || zoomRepeatDir == 0) return;
                Mouse.onAndroidScroll(zoomRepeatDir > 0 ? 1.0f : -1.0f);
                hostView.postDelayed(this, 115);
            }
        };

        public Session(Context ctx, View hostView, Host host) {
            this.ctx = ctx;
            this.hostView = hostView;
            this.host = host;
            reloadPrefs();
        }

        public void reloadPrefs() {
            this.enabled = isEnabled(ctx);
            this.cursorSensIdx = getCursorSensIndex(ctx);
            this.swapSticks = isSwapSticks(ctx);
            if (!this.enabled) {
                stopAll();
            }
        }

        public boolean isSessionEnabled() {
            return enabled;
        }

        public void stopAll() {
            cursorLoopRunning = false;
            cursorVelX = 0f;
            cursorVelY = 0f;
            zoomRepeatDir = 0;
            hostView.removeCallbacks(cursorTick);
            hostView.removeCallbacks(zoomRepeatTick);
            releaseCameraKeys();
            if (gpShiftHeld) {
                gpShiftHeld = false;
                KeyBoard.onAndroidKey(340, 0);
            }
            l2Held = false;
            r2Held = false;
            hatUp = hatDown = hatLeft = hatRight = false;
        }

        public boolean onKeyEvent(KeyEvent e) {
            if (!enabled || !isGamepadKeyEvent(e)) return false;
            int kc = e.getKeyCode();
            if (kc == KeyEvent.KEYCODE_BACK && isGamepadDevice(e.getDevice())) {
                return true; // Suppress Android Back from gamepad B/Back
            }
            String btnId = keyCodeToButtonId(kc);
            if (btnId == null) return false;

            int act = e.getAction();
            if (act == KeyEvent.ACTION_DOWN) {
                if (e.getRepeatCount() == 0) {
                    host.onGamepadActivity();
                    if ("L2".equals(btnId)) {
                        if (!l2Held) { l2Held = true; triggerButton(btnId, true); }
                    } else if ("R2".equals(btnId)) {
                        if (!r2Held) { r2Held = true; triggerButton(btnId, true); }
                    } else {
                        triggerButton(btnId, true);
                    }
                }
                return true;
            } else if (act == KeyEvent.ACTION_UP) {
                if ("L2".equals(btnId)) {
                    if (l2Held) { l2Held = false; triggerButton(btnId, false); }
                } else if ("R2".equals(btnId)) {
                    if (r2Held) { r2Held = false; triggerButton(btnId, false); }
                } else {
                    triggerButton(btnId, false);
                }
                return true;
            }
            return false;
        }

        public boolean onGenericMotionEvent(MotionEvent e) {
            if (!enabled || !isGamepadMotionEvent(e)) return false;
            if (e.getActionMasked() != MotionEvent.ACTION_MOVE) return false;

            float lx = e.getAxisValue(MotionEvent.AXIS_X);
            float ly = e.getAxisValue(MotionEvent.AXIS_Y);
            float rx = e.getAxisValue(MotionEvent.AXIS_Z);
            float ry = e.getAxisValue(MotionEvent.AXIS_RZ);
            if (Math.abs(rx) < 0.05f && Math.abs(ry) < 0.05f) {
                float altRx = e.getAxisValue(MotionEvent.AXIS_RX);
                float altRy = e.getAxisValue(MotionEvent.AXIS_RY);
                if (Math.abs(altRx) > 0.05f || Math.abs(altRy) > 0.05f) {
                    rx = altRx;
                    ry = altRy;
                }
            }

            float camX = swapSticks ? rx : lx;
            float camY = swapSticks ? ry : ly;
            float curX = swapSticks ? lx : rx;
            float curY = swapSticks ? ly : ry;

            // 1. Camera Stick -> WASD (or Shift + Arrows if slow cam active)
            float camDead = 0.24f;
            boolean wantUp = camY < -camDead;
            boolean wantDown = camY > camDead;
            boolean wantLeft = camX < -camDead;
            boolean wantRight = camX > camDead;
            if (wantUp || wantDown || wantLeft || wantRight) {
                host.onGamepadActivity();
            }
            boolean slow = gpShiftHeld || host.isShiftHeld();
            updateCameraKeys(wantUp, wantDown, wantLeft, wantRight, slow);

            // 2. Cursor Stick -> Smooth Mouse Movement
            float mag = (float) Math.hypot(curX, curY);
            float curDead = 0.15f;
            if (mag > curDead) {
                host.onGamepadActivity();
                float clamped = Math.min(1f, mag);
                float t = (clamped - curDead) / (1f - curDead);
                float curved = 0.25f * t + 0.75f * t * t;
                cursorVelX = (curX / mag) * curved;
                cursorVelY = (curY / mag) * curved;
                if (!cursorLoopRunning) {
                    cursorLoopRunning = true;
                    lastTickMs = System.currentTimeMillis();
                    hostView.post(cursorTick);
                }
            } else {
                cursorVelX = 0f;
                cursorVelY = 0f;
            }

            // 3. Analog Triggers (L2 / R2)
            float lTrig = Math.max(e.getAxisValue(MotionEvent.AXIS_LTRIGGER), e.getAxisValue(MotionEvent.AXIS_BRAKE));
            float rTrig = Math.max(e.getAxisValue(MotionEvent.AXIS_RTRIGGER), e.getAxisValue(MotionEvent.AXIS_GAS));
            if (!l2Held && lTrig > 0.45f) {
                l2Held = true;
                host.onGamepadActivity();
                triggerButton("L2", true);
            } else if (l2Held && lTrig < 0.25f) {
                l2Held = false;
                triggerButton("L2", false);
            }
            if (!r2Held && rTrig > 0.45f) {
                r2Held = true;
                host.onGamepadActivity();
                triggerButton("R2", true);
            } else if (r2Held && rTrig < 0.25f) {
                r2Held = false;
                triggerButton("R2", false);
            }

            // 4. Hat D-Pad Axes
            float hx = e.getAxisValue(MotionEvent.AXIS_HAT_X);
            float hy = e.getAxisValue(MotionEvent.AXIS_HAT_Y);
            boolean hLeft = hx < -0.5f;
            boolean hRight = hx > 0.5f;
            boolean hUp = hy < -0.5f;
            boolean hDown = hy > 0.5f;
            if (hLeft != hatLeft) { hatLeft = hLeft; if (hLeft) host.onGamepadActivity(); triggerButton("DPAD_LEFT", hLeft); }
            if (hRight != hatRight) { hatRight = hRight; if (hRight) host.onGamepadActivity(); triggerButton("DPAD_RIGHT", hRight); }
            if (hUp != hatUp) { hatUp = hUp; if (hUp) host.onGamepadActivity(); triggerButton("DPAD_UP", hUp); }
            if (hDown != hatDown) { hatDown = hDown; if (hDown) host.onGamepadActivity(); triggerButton("DPAD_DOWN", hDown); }

            return true;
        }

        private void updateCameraKeys(boolean wUp, boolean wDown, boolean wLeft, boolean wRight, boolean slow) {
            if (slow) {
                if (wUp != camUp) { KeyBoard.onAndroidKeyMod(265, wUp ? 1 : 0, 1); KeyBoard.onAndroidKey(87, 0); camUp = wUp; }
                if (wDown != camDown) { KeyBoard.onAndroidKeyMod(264, wDown ? 1 : 0, 1); KeyBoard.onAndroidKey(83, 0); camDown = wDown; }
                if (wLeft != camLeft) { KeyBoard.onAndroidKeyMod(263, wLeft ? 1 : 0, 1); KeyBoard.onAndroidKey(65, 0); camLeft = wLeft; }
                if (wRight != camRight) { KeyBoard.onAndroidKeyMod(262, wRight ? 1 : 0, 1); KeyBoard.onAndroidKey(68, 0); camRight = wRight; }
            } else {
                if (wUp != camUp) { KeyBoard.onAndroidKey(87, wUp ? 1 : 0); KeyBoard.onAndroidKey(265, 0); camUp = wUp; }
                if (wDown != camDown) { KeyBoard.onAndroidKey(83, wDown ? 1 : 0); KeyBoard.onAndroidKey(264, 0); camDown = wDown; }
                if (wLeft != camLeft) { KeyBoard.onAndroidKey(65, wLeft ? 1 : 0); KeyBoard.onAndroidKey(263, 0); camLeft = wLeft; }
                if (wRight != camRight) { KeyBoard.onAndroidKey(68, wRight ? 1 : 0); KeyBoard.onAndroidKey(262, 0); camRight = wRight; }
            }
        }

        private void releaseCameraKeys() {
            if (camUp) { KeyBoard.onAndroidKey(87, 0); KeyBoard.onAndroidKey(265, 0); camUp = false; }
            if (camDown) { KeyBoard.onAndroidKey(83, 0); KeyBoard.onAndroidKey(264, 0); camDown = false; }
            if (camLeft) { KeyBoard.onAndroidKey(65, 0); KeyBoard.onAndroidKey(263, 0); camLeft = false; }
            if (camRight) { KeyBoard.onAndroidKey(68, 0); KeyBoard.onAndroidKey(262, 0); camRight = false; }
        }

        private void triggerButton(String btnId, boolean down) {
            String action = getBinding(ctx, btnId);
            if (action == null || "NONE".equals(action)) return;
            float nx = host.getCursorNormX();
            float ny = host.getCursorNormY();

            switch (action) {
                case "LCLICK":
                    Mouse.onAndroidMouse(nx, ny, 0, down ? 1 : 0);
                    break;
                case "RCLICK":
                    Mouse.onAndroidMouse(nx, ny, 1, down ? 1 : 0);
                    break;
                case "MCLICK":
                    Mouse.onAndroidMouse(nx, ny, 2, down ? 1 : 0);
                    break;
                case "ZOOM_IN":
                    KeyBoard.onAndroidKey(78, down ? 1 : 0);
                    if (down) {
                        Mouse.onAndroidScroll(1.0f);
                        zoomRepeatDir = 1;
                        hostView.removeCallbacks(zoomRepeatTick);
                        hostView.postDelayed(zoomRepeatTick, 240);
                    } else if (zoomRepeatDir == 1) {
                        zoomRepeatDir = 0;
                        hostView.removeCallbacks(zoomRepeatTick);
                    }
                    break;
                case "ZOOM_OUT":
                    KeyBoard.onAndroidKey(66, down ? 1 : 0);
                    if (down) {
                        Mouse.onAndroidScroll(-1.0f);
                        zoomRepeatDir = -1;
                        hostView.removeCallbacks(zoomRepeatTick);
                        hostView.postDelayed(zoomRepeatTick, 240);
                    } else if (zoomRepeatDir == -1) {
                        zoomRepeatDir = 0;
                        hostView.removeCallbacks(zoomRepeatTick);
                    }
                    break;
                case "PAUSE":
                    KeyBoard.onAndroidKey(49, down ? 1 : 0);
                    break;
                case "SPEED_CYCLE":
                    if (down) host.onCycleSpeed(1);
                    break;
                case "MOD_SHIFT":
                    gpShiftHeld = down;
                    KeyBoard.onAndroidKey(340, down ? 1 : 0);
                    break;
                case "MOD_CTRL":
                    KeyBoard.onAndroidKey(341, down ? 1 : 0);
                    break;
                case "THRONE":
                    KeyBoard.onAndroidCombo(341, 65, down ? 1 : 0);
                    break;
                case "QUICKSAVE":
                    KeyBoard.onAndroidCombo(341, 83, down ? 1 : 0);
                    break;
                case "TOGGLE_HUD":
                    if (down) host.onToggleHud();
                    break;
                case "QUICK_MENU":
                    if (down) host.onOpenQuickMenu();
                    break;
                default:
                    if (action.startsWith("KEY:")) {
                        try {
                            int code = Integer.parseInt(action.substring(4));
                            KeyBoard.onAndroidKey(code, down ? 1 : 0);
                        } catch (Exception ignored) {}
                    }
                    break;
            }
        }
    }
}
EOF
echo "1. Created GamepadManager.java (physical handheld & controller support + full 16-button remapper)!"

# 2. Patch SyxEngineView.java: wire GamepadManager.Session + toggleable Smart Screen Touch Gestures + v1.0.5
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(path, "r", encoding="utf-8") as f:
    src = f.read()

# A. Add Gamepad + Smart Screen Touch Gesture fields
old_field = "    private int glActivePointerId = MotionEvent.INVALID_POINTER_ID;"
new_fields = """    private int glActivePointerId = MotionEvent.INVALID_POINTER_ID;
    private GamepadManager.Session gamepadSession;
    private int currentSpeedStep = 0; // 0=1x(50), 1=5x(51), 2=25x(52)

    // Toggleable Smart Screen Touch Gestures (1-finger pan, tap-and-drag, 2-finger pause/speed, long-press R-click)
    private volatile boolean touchGesturesEnabled = false;
    private volatile boolean tgMapDragEnabled = true;
    private volatile boolean tgTwoFingerEnabled = true;
    private volatile boolean tgLongPressRClick = true;
    private volatile boolean tgHideHud = false;
    private int tgMaxPointers = 0;
    private long tgGestureStartMs = 0L;
    private float tgDownX = 0f, tgDownY = 0f;
    private float tgPrevX = 0f, tgPrevY = 0f;
    private float tgTwoStartX = 0f, tgTwoStartY = 0f, tgTwoStartDist = 0f;
    private boolean tgPinchOccurred = false;
    private boolean tgTwoFingerSwiped = false;
    private boolean tgMoved = false;
    private boolean tgDragClickMode = false;
    private boolean tgLongPressFired = false;
    private long tgLastTapUpMs = 0L;
    private float tgLastTapX = 0f, tgLastTapY = 0f;
    private boolean tgPanUp = false, tgPanDown = false, tgPanLeft = false, tgPanRight = false;
    private final Runnable tgPanStopRunnable = this::stopGestureMapPan;
    private final Runnable tgLongPressRunnable = () -> {
        if (touchGesturesEnabled && tgLongPressRClick && !tgMoved && !tgDragClickMode && tgMaxPointers == 1 && !editMode) {
            tgLongPressFired = true;
            final float rx = lastTouchNormX;
            final float ry = lastTouchNormY;
            Mouse.onAndroidTouch(rx, ry, 1, 1);
            postDelayed(() -> Mouse.onAndroidTouch(rx, ry, 1, 0), 80);
        }
    };"""
assert old_field in src, "glActivePointerId field not found in SyxEngineView.java"
if "gamepadSession" not in src:
    src = src.replace(old_field, new_fields, 1)

# B. Load Gesture prefs & initialize GamepadManager.Session in constructor
pref_anchor = 'this.hideSystemMouseCursor = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getBoolean("ext_hide_os_cursor", true);'
assert pref_anchor in src, "ext_hide_os_cursor pref anchor not found"
if "tg_enabled" not in src:
    init_block = pref_anchor + '''
        android.content.SharedPreferences sp = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE);
        this.touchGesturesEnabled = sp.getBoolean("tg_enabled", false);
        this.tgMapDragEnabled = sp.getBoolean("tg_map_drag", true);
        this.tgTwoFingerEnabled = sp.getBoolean("tg_two_finger", true);
        this.tgLongPressRClick = sp.getBoolean("tg_long_press_rclick", true);
        this.tgHideHud = sp.getBoolean("tg_hide_hud", false);
        if (!editorOnlyMode && this.touchGesturesEnabled && this.tgHideHud) {
            this.hudVisible = false;
        }
        this.gamepadSession = new GamepadManager.Session(activity, this, new GamepadManager.Host() {
            @Override public float getCursorNormX() { return lastTouchNormX; }
            @Override public float getCursorNormY() { return lastTouchNormY; }
            @Override public void setCursorNorm(float nx, float ny) { lastTouchNormX = nx; lastTouchNormY = ny; }
            @Override public boolean isShiftHeld() { return shiftLatched; }
            @Override public void onGamepadActivity() { onExternalInputActivity(); }
            @Override public void onToggleHud() {
                hudVisible = !hudVisible;
                rebuildControlsLayer();
            }
            @Override public void onOpenQuickMenu() { showInGameQuickMenu(); }
            @Override public void onCycleSpeed(int direction) { cycleGameSpeed(direction); }
        });'''
    src = src.replace(pref_anchor, init_block, 1)

# C. Hook Smart Screen Touch Gestures cleanly into glSurfaceView's touch listener (when touchGesturesEnabled is ON)
touch_anchor = '''                // Ignore accidental screen touches while thumb is actively steering the Mouse Pad
                if (mouseStickActive) {
                    return true;
                }'''
gesture_hook = touch_anchor + '''

                if (touchGesturesEnabled) {
                    return handleSmartTouchGesture(e, w, h);
                }'''
assert touch_anchor in src, "mouseStickActive anchor not found in SyxEngineView.java"
if "handleSmartTouchGesture" not in src:
    src = src.replace(touch_anchor, gesture_hook, 1)

# D. Update showInGameQuickMenu() with Screen Gestures ON/OFF, Controller ON/OFF, Remap Controller, and v1.0.5 title
start_qm = "    private void showInGameQuickMenu() {"
end_qm = '            .setNegativeButton("Close", null)\n            .show();\n    }'
assert start_qm in src and end_qm in src, "showInGameQuickMenu not found"
qsi = src.index(start_qm)
qei = src.index(end_qm, qsi) + len(end_qm)

new_qm = '''    private void showInGameQuickMenu() {
        String dragModeLabel = touchClickMode == 0
            ? "Touch Drag: Direct Click & Drag (Tap to change)"
            : (touchClickMode == 1
                ? "Touch Drag: Tap to Click, Drag Moves Cursor (No M1 Spam)"
                : "Touch Drag: Move Cursor Only (Use L-CLK / Mouse Pad)");
        String[] sensNames = {"Slow (Precise)", "Normal", "Fast", "Ultra"};
        String sensLabel = "Mouse Pad Speed: " + sensNames[Math.max(0, Math.min(3, mouseSensIdx))] + " (Tap to change)";
        boolean gpOn = GamepadManager.isEnabled(activity);
        String[] items = {
            showFpsCounter ? "FPS Counter: ON (Tap to Hide)" : "FPS Counter: OFF (Tap to Show)",
            "Edit On-Screen Controls",
            touchGesturesEnabled ? "Screen Touch Gestures: ON (Tap to Disable)" : "Screen Touch Gestures: OFF (Tap to Enable)",
            gpOn ? "Physical Controller / Gamepad: ON (Tap to Disable)" : "Physical Controller / Gamepad: OFF (Tap to Enable)",
            "Customize Controller Button Bindings...",
            dragModeLabel,
            sensLabel,
            autoHideHudOnExtInput ? "External Input Auto-Hide HUD: ON" : "External Input Auto-Hide HUD: OFF",
            hideSystemMouseCursor ? "Hide Android System Pointer: ON" : "Hide Android System Pointer: OFF",
            rightClickLatched ? "Touch Button: Right-Click (Tap for Left-Click)" : "Touch Button: Left-Click (Tap for Right-Click)",
            "Take Screenshot (Print Screen)",
            "Toggle Debugger / Stats (F11)",
            "Quicksave (Ctrl + S)",
            "View Engine Console Logs",
            "Reset Controls to Songs of Syx Default"
        };
        new AlertDialog.Builder(activity)
            .setTitle("SyxDroid v1.0.5 Quick Menu")
            .setItems(items, (d, which) -> {
                if (which == 0) {
                    showFpsCounter = !showFpsCounter;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("show_fps", showFpsCounter).apply();
                    fpsBadge.setVisibility(showFpsCounter ? View.VISIBLE : View.GONE);
                } else if (which == 1) {
                    editMode = true;
                    hudVisible = true;
                    applySystemCursorVisibility();
                    editorBottomBar.setVisibility(View.VISIBLE);
                    rebuildControlsLayer();
                } else if (which == 2) {
                    touchGesturesEnabled = !touchGesturesEnabled;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("tg_enabled", touchGesturesEnabled).apply();
                    if (!touchGesturesEnabled) {
                        stopGestureMapPan();
                        removeCallbacks(tgLongPressRunnable);
                    }
                    if (tgHideHud) {
                        hudVisible = !touchGesturesEnabled;
                        rebuildControlsLayer();
                    }
                    Toast.makeText(activity, touchGesturesEnabled
                        ? "Screen Gestures ON: 1-Finger Pan, Double-Tap+Drag, 2-Finger Tap Pause"
                        : "Screen Gestures OFF (Classic Touch Controls)", Toast.LENGTH_LONG).show();
                } else if (which == 3) {
                    boolean next = !GamepadManager.isEnabled(activity);
                    GamepadManager.setEnabled(activity, next);
                    if (gamepadSession != null) gamepadSession.reloadPrefs();
                    Toast.makeText(activity, "Physical Controller Support: " + (next ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 4) {
                    GamepadManager.showRemapDialog(activity, () -> {
                        if (gamepadSession != null) gamepadSession.reloadPrefs();
                    });
                } else if (which == 5) {
                    touchClickMode = (touchClickMode + 1) % 3;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putInt("touch_click_mode", touchClickMode).apply();
                    String msg = touchClickMode == 0
                        ? "Direct Click & Drag"
                        : (touchClickMode == 1 ? "Tap to Click (Drag Moves Cursor Only)" : "Move Cursor Only (No Touch Click)");
                    Toast.makeText(activity, "Touch Mode: " + msg, Toast.LENGTH_SHORT).show();
                } else if (which == 6) {
                    mouseSensIdx = (mouseSensIdx + 1) % 4;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putInt("mouse_pad_sens", mouseSensIdx).apply();
                    Toast.makeText(activity, "Mouse Pad Speed: " + sensNames[mouseSensIdx], Toast.LENGTH_SHORT).show();
                } else if (which == 7) {
                    autoHideHudOnExtInput = !autoHideHudOnExtInput;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("ext_autohide_hud", autoHideHudOnExtInput).apply();
                    Toast.makeText(activity, "Auto-Hide HUD on External Input: " + (autoHideHudOnExtInput ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 8) {
                    hideSystemMouseCursor = !hideSystemMouseCursor;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("ext_hide_os_cursor", hideSystemMouseCursor).apply();
                    applySystemCursorVisibility();
                    Toast.makeText(activity, "Hide System Pointer: " + (hideSystemMouseCursor ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 9) {
                    rightClickLatched = !rightClickLatched;
                    rebuildControlsLayer();
                } else if (which == 10) {
                    tapKey(283);
                    Toast.makeText(activity, "Screenshot saved!", Toast.LENGTH_SHORT).show();
                } else if (which == 11) {
                    tapKey(300);
                } else if (which == 12) {
                    KeyBoard.onAndroidCombo(341, 83, 1);
                    KeyBoard.onAndroidCombo(341, 83, 0);
                } else if (which == 13) {
                    showLogsDialog(activity, "Engine Console Logs", getLogs());
                } else if (which == 14) {
                    specs = ControlsManager.getDefaultLayout();
                    ControlsManager.saveLayout(activity, specs);
                    rebuildControlsLayer();
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }'''

src = src[:qsi] + new_qm + src[qei:]

# E. Route gamepad key events first in handleExternalKeyEvent() and add generic motion + smart touch gesture handlers
old_ext_key = "    public boolean handleExternalKeyEvent(KeyEvent event) {\n        if (editMode || event == null) return false;"
new_ext_key = '''    public boolean handleExternalGenericMotionEvent(MotionEvent event) {
        if (editMode || event == null) return false;
        if (gamepadSession != null && gamepadSession.onGenericMotionEvent(event)) {
            return true;
        }
        return false;
    }

    private void cycleGameSpeed(int direction) {
        int[] speedKeys = {50, 51, 52}; // 1x, 5x, 25x
        String[] speedLabels = {"1x", "5x", "25x"};
        if (direction > 0) {
            currentSpeedStep = (currentSpeedStep + 1) % speedKeys.length;
        } else {
            currentSpeedStep = (currentSpeedStep + speedKeys.length - 1) % speedKeys.length;
        }
        tapKey(speedKeys[currentSpeedStep]);
        Toast.makeText(activity, "Game Speed: " + speedLabels[currentSpeedStep], Toast.LENGTH_SHORT).show();
    }

    private void stopGestureMapPan() {
        if (tgPanUp) { KeyBoard.onAndroidKey(87, 0); tgPanUp = false; }
        if (tgPanDown) { KeyBoard.onAndroidKey(83, 0); tgPanDown = false; }
        if (tgPanLeft) { KeyBoard.onAndroidKey(65, 0); tgPanLeft = false; }
        if (tgPanRight) { KeyBoard.onAndroidKey(68, 0); tgPanRight = false; }
    }

    private void setGesturePanKeys(boolean wantUp, boolean wantDown, boolean wantLeft, boolean wantRight) {
        if (wantUp != tgPanUp) { KeyBoard.onAndroidKey(87, wantUp ? 1 : 0); tgPanUp = wantUp; }
        if (wantDown != tgPanDown) { KeyBoard.onAndroidKey(83, wantDown ? 1 : 0); tgPanDown = wantDown; }
        if (wantLeft != tgPanLeft) { KeyBoard.onAndroidKey(65, wantLeft ? 1 : 0); tgPanLeft = wantLeft; }
        if (wantRight != tgPanRight) { KeyBoard.onAndroidKey(68, wantRight ? 1 : 0); tgPanRight = wantRight; }
    }

    private boolean handleSmartTouchGesture(MotionEvent e, int w, int h) {
        scaleDetector.onTouchEvent(e);
        int act = e.getActionMasked();
        int pCount = e.getPointerCount();
        long now = System.currentTimeMillis();

        if (act == MotionEvent.ACTION_DOWN) {
            glActivePointerId = e.getPointerId(0);
            tgMaxPointers = 1;
            tgGestureStartMs = now;
            tgPinchOccurred = false;
            tgTwoFingerSwiped = false;
            tgMoved = false;
            tgLongPressFired = false;
            stopGestureMapPan();
            removeCallbacks(tgPanStopRunnable);
            removeCallbacks(tgLongPressRunnable);

            float px = e.getX(0);
            float py = e.getY(0);
            float nx = Math.max(0f, Math.min(1f, px / w));
            float ny = Math.max(0f, Math.min(1f, py / h));
            lastTouchNormX = nx;
            lastTouchNormY = ny;
            tgDownX = px;
            tgDownY = py;
            tgPrevX = px;
            tgPrevY = py;

            if (tgMapDragEnabled && !lClickHeld) {
                boolean isDoubleTapDrag = (now - tgLastTapUpMs < 340L)
                    && Math.hypot(px - tgLastTapX, py - tgLastTapY) < dp(52);
                if (isDoubleTapDrag) {
                    tgDragClickMode = true;
                    Mouse.onAndroidTouch(nx, ny, 0, 1);
                } else {
                    tgDragClickMode = false;
                    Mouse.onAndroidTouch(nx, ny, -1, 0);
                    if (tgLongPressRClick) {
                        postDelayed(tgLongPressRunnable, 420);
                    }
                }
            } else {
                tgDragClickMode = false;
                int btn = rightClickLatched ? 1 : 0;
                if (touchClickMode == 0 && !lClickHeld) {
                    Mouse.onAndroidTouch(nx, ny, btn, 1);
                } else {
                    Mouse.onAndroidTouch(nx, ny, -1, 0);
                }
            }
            return true;
        }

        if (act == MotionEvent.ACTION_POINTER_DOWN) {
            removeCallbacks(tgLongPressRunnable);
            removeCallbacks(tgPanStopRunnable);
            stopGestureMapPan();
            if (tgDragClickMode) {
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                tgDragClickMode = false;
            }
            if (pCount > tgMaxPointers) tgMaxPointers = pCount;
            if (pCount == 2) {
                tgTwoStartX = (e.getX(0) + e.getX(1)) * 0.5f;
                tgTwoStartY = (e.getY(0) + e.getY(1)) * 0.5f;
                tgTwoStartDist = (float) Math.hypot(e.getX(1) - e.getX(0), e.getY(1) - e.getY(0));
            }
            return true;
        }

        if (act == MotionEvent.ACTION_MOVE) {
            if (pCount >= 2) {
                if (pCount == 2) {
                    float curDist = (float) Math.hypot(e.getX(1) - e.getX(0), e.getY(1) - e.getY(0));
                    if (scaleDetector.isInProgress() || Math.abs(curDist - tgTwoStartDist) > dp(26)) {
                        tgPinchOccurred = true;
                    }
                    if (tgTwoFingerEnabled && !tgPinchOccurred && !tgTwoFingerSwiped) {
                        float midX = (e.getX(0) + e.getX(1)) * 0.5f;
                        float midY = (e.getY(0) + e.getY(1)) * 0.5f;
                        float adx = midX - tgTwoStartX;
                        float ady = midY - tgTwoStartY;
                        if (Math.abs(adx) > dp(52) && Math.abs(adx) > Math.abs(ady) * 1.5f) {
                            tgTwoFingerSwiped = true;
                            cycleGameSpeed(adx > 0 ? 1 : -1);
                        }
                    }
                }
                return true;
            }

            if (tgMaxPointers > 1 || glActivePointerId == MotionEvent.INVALID_POINTER_ID) return true;
            int idx = e.findPointerIndex(glActivePointerId);
            if (idx < 0) return true;
            float px = e.getX(idx);
            float py = e.getY(idx);
            float nx = Math.max(0f, Math.min(1f, px / w));
            float ny = Math.max(0f, Math.min(1f, py / h));

            if (!tgMoved && Math.hypot(px - tgDownX, py - tgDownY) > dp(10)) {
                tgMoved = true;
                removeCallbacks(tgLongPressRunnable);
            }

            if (tgDragClickMode || !tgMapDragEnabled) {
                lastTouchNormX = nx;
                lastTouchNormY = ny;
                Mouse.onAndroidTouch(nx, ny, -1, 0);
            } else if (tgMoved && !tgLongPressFired) {
                // 1-Finger Map Dragging: drag the map smoothly in the direction of finger motion
                float ddx = px - tgPrevX;
                float ddy = py - tgPrevY;
                float step = (float) Math.hypot(ddx, ddy);
                if (step >= dp(3)) {
                    tgPrevX = px;
                    tgPrevY = py;
                    float minAxis = Math.max(dp(2), step * 0.32f);
                    boolean panLeft = ddx > minAxis;   // Drag finger right -> pull map right (camera A)
                    boolean panRight = ddx < -minAxis; // Drag finger left -> pull map left (camera D)
                    boolean panUp = ddy > minAxis;     // Drag finger down -> pull map down (camera W)
                    boolean panDown = ddy < -minAxis;  // Drag finger up -> pull map up (camera S)
                    setGesturePanKeys(panUp, panDown, panLeft, panRight);
                    removeCallbacks(tgPanStopRunnable);
                    postDelayed(tgPanStopRunnable, 95);
                }
            }
            return true;
        }

        if (act == MotionEvent.ACTION_POINTER_UP) {
            return true;
        }

        if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
            removeCallbacks(tgLongPressRunnable);
            removeCallbacks(tgPanStopRunnable);
            stopGestureMapPan();

            int maxP = tgMaxPointers;
            tgMaxPointers = 0;
            glActivePointerId = MotionEvent.INVALID_POINTER_ID;

            if (maxP >= 2) {
                if (act == MotionEvent.ACTION_UP && tgTwoFingerEnabled && !tgPinchOccurred && !tgTwoFingerSwiped && (now - tgGestureStartMs) < 380L) {
                    if (maxP == 2) {
                        tapKey(49); // Pause / Resume (Key 1)
                        Toast.makeText(activity, "⏸ Pause / Resume", Toast.LENGTH_SHORT).show();
                    } else {
                        cycleGameSpeed(1); // 3-Finger Tap -> Cycle Speed (1x / 5x / 25x)
                    }
                }
                return true;
            }

            if (tgDragClickMode) {
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                tgDragClickMode = false;
                tgLastTapUpMs = 0L;
                return true;
            }

            if (tgMapDragEnabled) {
                if (act == MotionEvent.ACTION_UP && !tgMoved && !tgLongPressFired && !lClickHeld) {
                    final float cx = lastTouchNormX;
                    final float cy = lastTouchNormY;
                    final int btn = rightClickLatched ? 1 : 0;
                    Mouse.onAndroidTouch(cx, cy, btn, 1);
                    postDelayed(() -> Mouse.onAndroidTouch(cx, cy, btn, 0), 75);
                    tgLastTapUpMs = now;
                    tgLastTapX = tgDownX;
                    tgLastTapY = tgDownY;
                } else {
                    tgLastTapUpMs = 0L;
                }
            } else {
                int btn = rightClickLatched ? 1 : 0;
                if (touchClickMode == 0 && !lClickHeld) {
                    Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, btn, 0);
                } else if (touchClickMode == 1 && !tgMoved && !lClickHeld && act == MotionEvent.ACTION_UP) {
                    final float cx = lastTouchNormX;
                    final float cy = lastTouchNormY;
                    Mouse.onAndroidTouch(cx, cy, btn, 1);
                    postDelayed(() -> Mouse.onAndroidTouch(cx, cy, btn, 0), 90);
                }
            }
            return true;
        }
        return true;
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        stopGestureMapPan();
        removeCallbacks(tgPanStopRunnable);
        removeCallbacks(tgLongPressRunnable);
        if (gamepadSession != null) gamepadSession.stopAll();
    }

    public boolean handleExternalKeyEvent(KeyEvent event) {
        if (editMode || event == null) return false;
        if (gamepadSession != null && gamepadSession.onKeyEvent(event)) {
            return true;
        }'''

assert old_ext_key in src, "handleExternalKeyEvent signature not found in SyxEngineView.java"
src = src.replace(old_ext_key, new_ext_key, 1)

# F. Update External Input toast wording + bump v1.0.4 -> v1.0.5
src = src.replace(
    'External Mouse/Keyboard active — Touch HUD hidden (tap 👁 to show)',
    'External Controller / M+KB active — Touch HUD hidden (tap 👁 to show)'
)
src = src.replace("v1.0.4", "v1.0.5")

with open(path, "w", encoding="utf-8") as f:
    f.write(src)
print("2. Patched SyxEngineView.java with Physical Controller & Toggleable Screen Touch Gestures!")
PYEOF

# 3. Patch MainActivity.java: forward gamepad GenericMotionEvents, add Controller & Screen Gestures settings, bump to v1.0.5
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(path, "r", encoding="utf-8") as f:
    m = f.read()

# A. Add dispatchGenericMotionEvent() right after dispatchKeyEvent() so thumbsticks & triggers always reach the game
old_dispatch = '''    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (inGameOrEditor && activeEngineView != null && !activeEngineView.isControlsEditMode()) {
            if (activeEngineView.handleExternalKeyEvent(event)) {
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }'''

new_dispatch = old_dispatch + '''

    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (inGameOrEditor && activeEngineView != null && !activeEngineView.isControlsEditMode()) {
            if (activeEngineView.handleExternalGenericMotionEvent(event)) {
                return true;
            }
        }
        return super.dispatchGenericMotionEvent(event);
    }'''

if "dispatchGenericMotionEvent(" not in m:
    assert old_dispatch in m, "dispatchKeyEvent block not found in MainActivity.java"
    m = m.replace(old_dispatch, new_dispatch, 1)

# B. Add Physical Controller & Toggleable Screen Touch Gestures sections to Settings -> FPS & HUD tab
if "tg_enabled" not in m:
    target = 'addSettingsSectionHeader(content, "Interface & Fonts", "Text readability options");'
    ui_sections = '''boolean curGpEnabled = GamepadManager.isEnabled(this);
            int curGpSens = GamepadManager.getCursorSensIndex(this);
            boolean curGpSwap = GamepadManager.isSwapSticks(this);
            String[] gpSensLabels = {"Slow (Precise)", "Normal (Default)", "Fast", "Ultra"};

            addSettingsSectionHeader(content, "Physical Controller / Gamepad (Retroid Pocket, USB / BT)", "Left stick pans camera, right stick moves mouse cursor, face buttons & triggers fully remappable");
            addSettingToggleRow(content, "Enable Controller / Gamepad Support",
                curGpEnabled ? "ON (Physical thumbsticks, D-Pad, triggers & face buttons active)" : "OFF (Ignore gamepad input)",
                curGpEnabled,
                () -> {
                    GamepadManager.setEnabled(this, !curGpEnabled);
                    openInstanceSettingsPage(inst, 2);
                });
            addSettingChoiceRow(content, "Controller Right-Stick Cursor Speed", gpSensLabels[curGpSens],
                gpSensLabels,
                w -> {
                    GamepadManager.setCursorSensIndex(this, w);
                    openInstanceSettingsPage(inst, 2);
                });
            addSettingToggleRow(content, "Swap Left & Right Thumbsticks",
                curGpSwap ? "ON (Left Stick = Cursor, Right Stick = Camera)" : "OFF (Left Stick = Camera, Right Stick = Cursor)",
                curGpSwap,
                () -> {
                    GamepadManager.setSwapSticks(this, !curGpSwap);
                    openInstanceSettingsPage(inst, 2);
                });
            addSettingChoiceRow(content, "Controller Button Bindings", "Tap to remap A/B/X/Y, L/R, Triggers & D-Pad",
                new String[]{
                    "Customize All 16 Controller Buttons...",
                    "Reset Controller Bindings to Default"
                },
                w -> {
                    if (w == 0) {
                        GamepadManager.showRemapDialog(this, null);
                    } else {
                        GamepadManager.resetBindings(this);
                        Toast.makeText(this, "Controller bindings reset to default", Toast.LENGTH_SHORT).show();
                    }
                });

            boolean curTgEnabled = prefs.getBoolean("tg_enabled", false);
            boolean curTgMapDrag = prefs.getBoolean("tg_map_drag", true);
            boolean curTgTwoFinger = prefs.getBoolean("tg_two_finger", true);
            boolean curTgLongPress = prefs.getBoolean("tg_long_press_rclick", true);
            boolean curTgHideHud = prefs.getBoolean("tg_hide_hud", false);

            addSettingsSectionHeader(content, "Screen Touch Gestures (Optional Full-Screen Controls)", "Enable or disable multi-finger screen controls: 1-finger map pan, double-tap & drag, 2-finger pause/speed");
            addSettingToggleRow(content, "Enable Screen Touch Gestures",
                curTgEnabled ? "ON (Smart touch gestures active on screen)" : "OFF (Standard SyxDroid touch behavior)",
                curTgEnabled,
                () -> {
                    prefs.edit().putBoolean("tg_enabled", !curTgEnabled).apply();
                    openInstanceSettingsPage(inst, 2);
                });
            if (curTgEnabled) {
                addSettingToggleRow(content, "1-Finger Map Drag & Tap-and-Drag",
                    curTgMapDrag ? "ON (1-finger drag pans map; Tap = Click; Double-Tap & Drag = Place/Select)" : "OFF (Standard 1-finger touch mode)",
                    curTgMapDrag,
                    () -> {
                        prefs.edit().putBoolean("tg_map_drag", !curTgMapDrag).apply();
                        openInstanceSettingsPage(inst, 2);
                    });
                addSettingToggleRow(content, "2-Finger Pause & Speed Gestures",
                    curTgTwoFinger ? "ON (2-Finger Tap = Pause; 3-Finger Tap or 2-Finger Swipe L/R = Speed)" : "OFF (Pinch zoom only)",
                    curTgTwoFinger,
                    () -> {
                        prefs.edit().putBoolean("tg_two_finger", !curTgTwoFinger).apply();
                        openInstanceSettingsPage(inst, 2);
                    });
                addSettingToggleRow(content, "Long-Press Right-Click",
                    curTgLongPress ? "ON (Hold 1 finger to Right-Click / Cancel)" : "OFF (Use R-CLK button)",
                    curTgLongPress,
                    () -> {
                        prefs.edit().putBoolean("tg_long_press_rclick", !curTgLongPress).apply();
                        openInstanceSettingsPage(inst, 2);
                    });
                addSettingToggleRow(content, "Hide On-Screen Buttons in Gesture Mode",
                    curTgHideHud ? "ON (Clean full-screen view; tap 👁 anytime to show buttons)" : "OFF (Keep on-screen buttons visible)",
                    curTgHideHud,
                    () -> {
                        prefs.edit().putBoolean("tg_hide_hud", !curTgHideHud).apply();
                        openInstanceSettingsPage(inst, 2);
                    });
            }

            ''' + target
    assert target in m, "Interface & Fonts anchor not found in MainActivity.java"
    m = m.replace(target, ui_sections, 1)

# C. Bump version strings to v1.0.5
m = m.replace("v1.0.4", "v1.0.5")

with open(path, "w", encoding="utf-8") as f:
    f.write(m)

# D. Bump CrashDetective.java, app/build.gradle, and .github/workflows/android.yml to v1.0.5
with open("app/src/main/java/com/syx/android/CrashDetective.java", "r", encoding="utf-8") as f:
    cd = f.read()
cd = cd.replace("v1.0.4", "v1.0.5")
with open("app/src/main/java/com/syx/android/CrashDetective.java", "w", encoding="utf-8") as f:
    f.write(cd)

with open("app/build.gradle", "r", encoding="utf-8") as f:
    bg = f.read()
bg = bg.replace("versionCode 24", "versionCode 25")
bg = bg.replace("versionName '1.0.4'", "versionName '1.0.5'")
bg = bg.replace("SyxDroid v1.0.4.apk", "SyxDroid v1.0.5.apk")
with open("app/build.gradle", "w", encoding="utf-8") as f:
    f.write(bg)

with open(".github/workflows/android.yml", "r", encoding="utf-8") as f:
    yml = f.read()
yml = yml.replace("SyxDroid v1.0.4", "SyxDroid v1.0.5")
with open(".github/workflows/android.yml", "w", encoding="utf-8") as f:
    f.write(yml)

print("3. Patched MainActivity.java, CrashDetective.java, app/build.gradle, and android.yml to v1.0.5!")
PYEOF

echo "=== VERIFYING v1.0.5 CONFIG & HOOKS ==="
grep -n "1.0.5" app/build.gradle .github/workflows/android.yml
grep -n "dispatchGenericMotionEvent\|handleSmartTouchGesture\|GamepadManager" \
    app/src/main/java/com/syx/android/MainActivity.java \
    app/src/main/java/com/syx/android/SyxEngineView.java | head -n 12

git config http.postBuffer 524288000
git checkout --orphan clean-build34
git add -A
git commit -m "SyxDroid v1.0.5: Full physical controller/gamepad support (Retroid/USB/BT) + toggleable Smart Screen Touch Gestures"
git branch -M main
git push --force origin main
echo "=== SYXDROID v1.0.5 PUSHED TO GITHUB ACTIONS ==="

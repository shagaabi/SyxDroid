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

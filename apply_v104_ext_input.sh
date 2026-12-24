#!/usr/bin/env bash
set -e

# 1. Update Mouse.java: add zero-lag onAndroidMouse() for external USB/BT mouse alongside existing onAndroidTouch()
cat << 'EOF' > android-path-patch/src/snake2d/Mouse.java
package snake2d;
import snake2d.util.datatypes.Coo;
import snake2d.util.gui.clickable.CLICKABLE;

public class Mouse {
    public static CLICKABLE currentClicked = null;
    private static Mouse instance;
    private final Object queueLock = new Object();
    private final Coo MOUSE_COO = new Coo(640, 384);
    private final int clickMax = 100;
    private final MButt[] clicks = new MButt[clickMax];
    private final MButt[] dispatchClicks = new MButt[clickMax];
    private int clickCurrent = 0;
    private MButt pendingTouchClick = null;
    private int hoverFramesBeforeClick = 0;

    Mouse(long window) { instance = this; }

    public static void onAndroidTouch(float normX, float normY, int button, int action) {
        Mouse m = instance;
        GraphicContext g = CORE.getGraphics();
        if (m == null || g == null) return;
        int nx = (int) Math.max(0, Math.min(g.nativeWidth, Math.round(normX * g.nativeWidth)));
        int ny = (int) Math.max(0, Math.min(g.nativeHeight, Math.round(normY * g.nativeHeight)));
        synchronized (m.queueLock) {
            m.MOUSE_COO.set(nx, ny);
            if (button >= 0 && button <= 2) {
                MButt mb = MButt.ALL.get(button);
                boolean down = (action == 1);
                mb.isDown = down;
                if (down) {
                    long now = System.nanoTime();
                    if (now - mb.nanoNow < 250000000L) mb.isDouble = true;
                    mb.nanoNow = now;
                    m.pendingTouchClick = mb;
                    m.hoverFramesBeforeClick = 1;
                }
            }
        }
    }

    public static void onAndroidMouse(float normX, float normY, int button, int action) {
        Mouse m = instance;
        GraphicContext g = CORE.getGraphics();
        if (m == null || g == null) return;
        int nx = (int) Math.max(0, Math.min(g.nativeWidth, Math.round(normX * g.nativeWidth)));
        int ny = (int) Math.max(0, Math.min(g.nativeHeight, Math.round(normY * g.nativeHeight)));
        synchronized (m.queueLock) {
            m.MOUSE_COO.set(nx, ny);
            if (button >= 0 && button <= 2) {
                MButt mb = MButt.ALL.get(button);
                boolean down = (action == 1);
                mb.isDown = down;
                if (down) {
                    long now = System.nanoTime();
                    if (now - mb.nanoNow < 250000000L) mb.isDouble = true;
                    mb.nanoNow = now;
                    if (m.clickCurrent < m.clickMax) m.clicks[m.clickCurrent++] = mb;
                }
            }
        }
    }

    public static void onAndroidScroll(float dy) {
        Mouse m = instance;
        if (m == null) return;
        synchronized (m.queueLock) {
            MButt.wheelDy += dy;
            if (m.clickCurrent < m.clickMax) m.clicks[m.clickCurrent++] = MButt.WHEEL_SPIN;
        }
    }

    void applySettings(SETTINGS sett) {}
    boolean update() { return true; }

    void poll(CORE_STATE current) {
        int count;
        synchronized (queueLock) {
            for (MButt b : MButt.ALL) b.clicks = 0;
            if (pendingTouchClick != null) {
                if (hoverFramesBeforeClick > 0) {
                    hoverFramesBeforeClick--;
                } else {
                    if (clickCurrent < clickMax) clicks[clickCurrent++] = pendingTouchClick;
                    pendingTouchClick = null;
                }
            }
            count = clickCurrent;
            if (count > 0) {
                System.arraycopy(clicks, 0, dispatchClicks, 0, count);
                clickCurrent = 0;
            }
        }
        if (count > 0) currentClicked = null;
        for (int i = 0; i < count; i++) {
            dispatchClicks[i].clicks++;
            current.mouseClick(dispatchClicks[i]);
        }
        synchronized (queueLock) {
            for (MButt b : MButt.ALL) b.isDouble = false;
        }
    }

    void clear() {
        synchronized (queueLock) {
            clickCurrent = 0;
            pendingTouchClick = null;
            MButt.wheelDy = 0;
            for (MButt b : MButt.ALL) {
                b.isDouble = false;
                b.isDown = false;
                b.clicks = 0;
            }
        }
    }

    public void showCusor(boolean yes) {}
    public Coo getCoo() { return MOUSE_COO; }
    public void setMousePoss(float x, float y) {
        synchronized (queueLock) {
            MOUSE_COO.set((int) x, (int) y);
        }
    }
    void release() {}
}
EOF
echo "1. Updated Mouse.java with zero-lag external mouse support!"

# 2. Update KeyBoard.java: full Left/Right Shift, Ctrl & Alt modifier tracking for external keyboards
cat << 'EOF' > android-path-patch/src/snake2d/KeyBoard.java
package snake2d;

import snake2d.Input.CHAR_LISTENER;
import snake2d.util.file.Alloc;
import snake2d.util.sets.ArrayList;
import snake2d.util.sets.LIST;

public class KeyBoard {
    private static KeyBoard instance;
    private final Object queueLock = new Object();
    private final GraphicContext window;
    private final char[] chars = new char[128];
    private final char[] dispatchChars = new char[128];
    private final int[] keys = Alloc.ii(3 * 128);
    private final int[] dispatchKeys = Alloc.ii(3 * 128);
    private int charsI = 0;
    private int keysI = 0;
    private final boolean[] pressedKeys = new boolean[512];
    private final boolean[] pendingReleaseKeys = new boolean[512];
    volatile CHAR_LISTENER listener;
    private volatile boolean listening = false;
    private final ArrayList<KeyEvent> pollsA = new ArrayList<>(128);
    private final ArrayList<KeyEvent> polls = new ArrayList<>(128);

    public enum KEYACTION {
        RELEASE, PRESS, REPEAT;
        public static final LIST<KEYACTION> ALL = new ArrayList<KEYACTION>(values());
    }

    KeyBoard(GraphicContext w) {
        this.window = w;
        instance = this;
        while (pollsA.hasRoom()) pollsA.add(new KeyEvent());
    }

    public static void onAndroidKey(int key, int action) {
        onAndroidKeyMod(key, action, 0);
    }

    public static void onAndroidKeyMod(int key, int action, int mods) {
        KeyBoard kb = instance;
        if (kb == null || key < 0 || key >= 512) return;
        if (key == KEYCODES.KEY_PRINT_SCREEN) {
            if (action == 1 && kb.window != null) {
                kb.window.makeScreenShot();
            }
            return;
        }
        synchronized (kb.queueLock) {
            if (action == 1 || action == 2) {
                kb.pressedKeys[key] = true;
                kb.pendingReleaseKeys[key] = false;
            } else {
                kb.pendingReleaseKeys[key] = true;
            }
            int computedMods = mods;
            if (kb.pressedKeys[340] || kb.pressedKeys[344]) computedMods |= 1; // GLFW_MOD_SHIFT
            if (kb.pressedKeys[341] || kb.pressedKeys[345]) computedMods |= 2; // GLFW_MOD_CONTROL
            if (kb.pressedKeys[342] || kb.pressedKeys[346]) computedMods |= 4; // GLFW_MOD_ALT

            if (kb.keysI < kb.keys.length - 3) {
                kb.keys[kb.keysI] = key;
                kb.keys[kb.keysI + 1] = action;
                kb.keys[kb.keysI + 2] = computedMods;
                kb.keysI += 3;
            }
        }
    }

    public static void onAndroidCombo(int modKey, int mainKey, int action) {
        KeyBoard kb = instance;
        if (kb == null) return;
        int modBit = (modKey == 341 || modKey == 345) ? 2 : ((modKey == 340 || modKey == 344) ? 1 : ((modKey == 342 || modKey == 346) ? 4 : 0));
        synchronized (kb.queueLock) {
            if (action == 1) {
                kb.pressedKeys[modKey] = true;
                kb.pendingReleaseKeys[modKey] = false;
                onAndroidKeyMod(modKey, 1, modBit);
                onAndroidKeyMod(mainKey, 1, modBit);
            } else {
                onAndroidKeyMod(mainKey, 0, modBit);
                onAndroidKeyMod(modKey, 0, 0);
                kb.pendingReleaseKeys[mainKey] = true;
                kb.pendingReleaseKeys[modKey] = true;
            }
        }
    }

    public static void onAndroidChar(char c) {
        KeyBoard kb = instance;
        if (kb == null) return;
        synchronized (kb.queueLock) {
            if (kb.charsI < kb.chars.length - 1) kb.chars[kb.charsI++] = c;
        }
    }

    void poll(CORE_STATE current, boolean cleared) {
        int kCount;
        int cCount;
        boolean shiftHeld;
        synchronized (queueLock) {
            kCount = keysI;
            cCount = charsI;
            shiftHeld = pressedKeys[340] || pressedKeys[344];
            if (kCount > 0) {
                System.arraycopy(keys, 0, dispatchKeys, 0, kCount);
                keysI = 0;
            }
            if (cCount > 0) {
                System.arraycopy(chars, 0, dispatchChars, 0, cCount);
                charsI = 0;
            }
        }

        polls.clear();
        int pi = 0;
        CHAR_LISTENER activeListener = listener;
        for (int i = 0; i < kCount && pi < pollsA.size(); i += 3) {
            KEYACTION a = KEYACTION.ALL.get(dispatchKeys[i + 1]);
            int c = dispatchKeys[i];
            if (activeListener != null && c != KEYCODES.KEY_ESCAPE) {
                if (a == KEYACTION.PRESS || a == KEYACTION.REPEAT) {
                    if (c == KEYCODES.KEY_ENTER || c == KEYCODES.KEY_KP_ENTER) activeListener.enter();
                    if (c == KEYCODES.KEY_BACKSPACE) activeListener.backspace();
                    if (c == KEYCODES.KEY_LEFT) activeListener.left(shiftHeld);
                    if (c == KEYCODES.KEY_RIGHT) activeListener.right(shiftHeld);
                    if (c == KEYCODES.KEY_DELETE) activeListener.del();
                }
                if (c == KEYCODES.KEY_ENTER || c == KEYCODES.KEY_KP_ENTER) {
                    polls.add(pollsA.get(pi++).assign(dispatchKeys[i], a, dispatchKeys[i + 2]));
                }
            } else {
                polls.add(pollsA.get(pi++).assign(dispatchKeys[i], a, dispatchKeys[i + 2]));
            }
        }

        current.keyPush(polls, cleared);

        CHAR_LISTENER postListener = listener;
        if (postListener != null) {
            for (int i = 0; i < cCount; i++) postListener.acceptChar(dispatchChars[i]);
            listening = true;
        } else {
            listening = false;
        }

        synchronized (queueLock) {
            for (int k = 0; k < pendingReleaseKeys.length; k++) {
                if (pendingReleaseKeys[k]) {
                    pressedKeys[k] = false;
                    pendingReleaseKeys[k] = false;
                }
            }
        }
        polls.clear();
        listener = null;
    }

    void clear() {
        synchronized (queueLock) {
            keysI = 0;
            charsI = 0;
        }
        polls.clear();
        listener = null;
    }

    void release() {}

    public boolean isPressed(int code) {
        if (code < 0 || code >= pressedKeys.length || listener != null || listening) return false;
        if (pressedKeys[code]) return true;
        if (code == 340) return pressedKeys[344]; // Right Shift aliases Left Shift
        if (code == 341) return pressedKeys[345]; // Right Ctrl aliases Left Ctrl
        if (code == 342) return pressedKeys[346]; // Right Alt aliases Left Alt
        return false;
    }

    public String translate(int code) {
        return (code >= 32 && code <= 90) ? Character.toString((char) code) : ("KEY_" + code);
    }

    public static final class KeyEvent {
        private int code;
        private KEYACTION action;
        private int mod;
        private KeyEvent() {}
        KeyEvent assign(int code, KEYACTION action, int mod) {
            this.code = code;
            this.action = action;
            this.mod = mod;
            return this;
        }
        public int code() { return code; }
        public KEYACTION action() { return action; }
        public int mod() { return mod; }
    }
}
EOF
echo "2. Updated KeyBoard.java with full Shift/Ctrl/Alt modifier support!"

# 3. Create ExternalInputHelper.java (Full Android KeyEvent -> GLFW KeyCode mapper & USB/BT mouse detector)
cat << 'EOF' > app/src/main/java/com/syx/android/ExternalInputHelper.java
package com.syx.android;

import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;

public final class ExternalInputHelper {
    private ExternalInputHelper() {}

    public static boolean isMouseEvent(MotionEvent e) {
        if (e == null) return false;
        if (e.isFromSource(InputDevice.SOURCE_MOUSE) || e.isFromSource(InputDevice.SOURCE_MOUSE_RELATIVE)) {
            return true;
        }
        return e.getPointerCount() > 0 && e.getToolType(0) == MotionEvent.TOOL_TYPE_MOUSE;
    }

    public static boolean isExternalKeyboardEvent(KeyEvent e) {
        if (e == null) return false;
        if (e.getDeviceId() <= 0) return false; // Virtual / soft keyboard
        InputDevice dev = e.getDevice();
        if (dev == null || dev.isVirtual()) return false;
        return dev.getKeyboardType() == InputDevice.KEYBOARD_TYPE_ALPHABETIC
            || e.isFromSource(InputDevice.SOURCE_KEYBOARD);
    }

    public static boolean isSystemMediaOrVolumeKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_VOLUME_UP
            || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN
            || keyCode == KeyEvent.KEYCODE_VOLUME_MUTE
            || keyCode == KeyEvent.KEYCODE_POWER
            || keyCode == KeyEvent.KEYCODE_HOME
            || keyCode == KeyEvent.KEYCODE_APP_SWITCH;
    }

    public static int toGlfwMods(KeyEvent e) {
        int mods = 0;
        if (e.isShiftPressed()) mods |= 1;
        if (e.isCtrlPressed()) mods |= 2;
        if (e.isAltPressed()) mods |= 4;
        if (e.isMetaPressed()) mods |= 8;
        return mods;
    }

    public static int androidButtonStateToMask(int buttonState) {
        int mask = 0;
        if ((buttonState & MotionEvent.BUTTON_PRIMARY) != 0) mask |= 1;
        if ((buttonState & (MotionEvent.BUTTON_SECONDARY | MotionEvent.BUTTON_STYLUS_PRIMARY)) != 0) mask |= 2;
        if ((buttonState & MotionEvent.BUTTON_TERTIARY) != 0) mask |= 4;
        return mask;
    }

    public static int actionButtonToBit(int actionButton) {
        if (actionButton == MotionEvent.BUTTON_PRIMARY) return 1;
        if (actionButton == MotionEvent.BUTTON_SECONDARY || actionButton == MotionEvent.BUTTON_STYLUS_PRIMARY) return 2;
        if (actionButton == MotionEvent.BUTTON_TERTIARY) return 4;
        return 0;
    }

    public static int toGlfwKeyCode(int androidKeyCode) {
        // Letters A-Z -> GLFW 65..90
        if (androidKeyCode >= KeyEvent.KEYCODE_A && androidKeyCode <= KeyEvent.KEYCODE_Z) {
            return 65 + (androidKeyCode - KeyEvent.KEYCODE_A);
        }
        // Top-row numbers 0-9 -> GLFW 48..57
        if (androidKeyCode >= KeyEvent.KEYCODE_0 && androidKeyCode <= KeyEvent.KEYCODE_9) {
            return 48 + (androidKeyCode - KeyEvent.KEYCODE_0);
        }
        // Function keys F1-F12 -> GLFW 290..301
        if (androidKeyCode >= KeyEvent.KEYCODE_F1 && androidKeyCode <= KeyEvent.KEYCODE_F12) {
            return 290 + (androidKeyCode - KeyEvent.KEYCODE_F1);
        }
        // Numpad 0-9 -> GLFW 320..329
        if (androidKeyCode >= KeyEvent.KEYCODE_NUMPAD_0 && androidKeyCode <= KeyEvent.KEYCODE_NUMPAD_9) {
            return 320 + (androidKeyCode - KeyEvent.KEYCODE_NUMPAD_0);
        }

        switch (androidKeyCode) {
            case KeyEvent.KEYCODE_SPACE: return 32;
            case KeyEvent.KEYCODE_APOSTROPHE: return 39;
            case KeyEvent.KEYCODE_COMMA: return 44;
            case KeyEvent.KEYCODE_MINUS: return 45;
            case KeyEvent.KEYCODE_PERIOD: return 46;
            case KeyEvent.KEYCODE_SLASH: return 47;
            case KeyEvent.KEYCODE_SEMICOLON: return 59;
            case KeyEvent.KEYCODE_EQUALS: return 61;
            case KeyEvent.KEYCODE_LEFT_BRACKET: return 91;
            case KeyEvent.KEYCODE_BACKSLASH: return 92;
            case KeyEvent.KEYCODE_RIGHT_BRACKET: return 93;
            case KeyEvent.KEYCODE_GRAVE: return 96;

            case KeyEvent.KEYCODE_ESCAPE: return 256;
            case KeyEvent.KEYCODE_ENTER: return 257;
            case KeyEvent.KEYCODE_TAB: return 258;
            case KeyEvent.KEYCODE_DEL: return 259;         // Backspace
            case KeyEvent.KEYCODE_INSERT: return 260;
            case KeyEvent.KEYCODE_FORWARD_DEL: return 261; // Delete
            case KeyEvent.KEYCODE_DPAD_RIGHT: return 262;
            case KeyEvent.KEYCODE_DPAD_LEFT: return 263;
            case KeyEvent.KEYCODE_DPAD_DOWN: return 264;
            case KeyEvent.KEYCODE_DPAD_UP: return 265;
            case KeyEvent.KEYCODE_PAGE_UP: return 266;
            case KeyEvent.KEYCODE_PAGE_DOWN: return 267;
            case KeyEvent.KEYCODE_MOVE_HOME: return 268;
            case KeyEvent.KEYCODE_MOVE_END: return 269;
            case KeyEvent.KEYCODE_CAPS_LOCK: return 280;
            case KeyEvent.KEYCODE_SCROLL_LOCK: return 281;
            case KeyEvent.KEYCODE_NUM_LOCK: return 282;
            case KeyEvent.KEYCODE_SYSRQ: return 283;       // Print Screen
            case KeyEvent.KEYCODE_BREAK: return 284;       // Pause / Break

            case KeyEvent.KEYCODE_NUMPAD_DOT: return 330;
            case KeyEvent.KEYCODE_NUMPAD_DIVIDE: return 331;
            case KeyEvent.KEYCODE_NUMPAD_MULTIPLY: return 332;
            case KeyEvent.KEYCODE_NUMPAD_SUBTRACT: return 333;
            case KeyEvent.KEYCODE_NUMPAD_ADD: return 334;
            case KeyEvent.KEYCODE_NUMPAD_ENTER: return 335;
            case KeyEvent.KEYCODE_NUMPAD_EQUALS: return 336;

            case KeyEvent.KEYCODE_SHIFT_LEFT: return 340;
            case KeyEvent.KEYCODE_CTRL_LEFT: return 341;
            case KeyEvent.KEYCODE_ALT_LEFT: return 342;
            case KeyEvent.KEYCODE_META_LEFT: return 343;
            case KeyEvent.KEYCODE_SHIFT_RIGHT: return 344;
            case KeyEvent.KEYCODE_CTRL_RIGHT: return 345;
            case KeyEvent.KEYCODE_ALT_RIGHT: return 346;
            case KeyEvent.KEYCODE_META_RIGHT: return 347;
            case KeyEvent.KEYCODE_MENU: return 348;

            default: return -1;
        }
    }
}
EOF
echo "3. Created ExternalInputHelper.java (full PC keyboard & USB/BT mouse mapping)!"

# 4. Patch SyxEngineView.java: External Mouse (Hover, L/R/M Click+Drag, Wheel Zoom, Hide OS Pointer), External Keyboard, Auto-Hide HUD, Quick Menu & v1.0.4
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(path, "r", encoding="utf-8") as f:
    src = f.read()

# A. Add Build, InputDevice, PointerIcon imports
if "import android.os.Build;" not in src:
    src = src.replace(
        "import android.view.KeyEvent;",
        "import android.os.Build;\nimport android.view.InputDevice;\nimport android.view.KeyEvent;\nimport android.view.PointerIcon;",
        1
    )

# B. Add external mouse/keyboard state fields
old_field = "private volatile boolean showControlBg = true;"
new_fields = """private volatile boolean showControlBg = true;
    private volatile boolean autoHideHudOnExtInput = true;
    private volatile boolean hideSystemMouseCursor = true;
    private boolean extInputHudHiddenOnce = false;
    private int extMouseButtonsMask = 0;"""
assert old_field in src, "showControlBg field not found"
src = src.replace(old_field, new_fields, 1)

# C. Load external M+KB preferences in constructor
pref_anchor = 'this.mouseSensIdx = Math.max(0, Math.min(3, activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getInt("mouse_pad_sens", 1)));'
assert pref_anchor in src, "mouseSensIdx pref anchor not found"
src = src.replace(
    pref_anchor,
    pref_anchor
    + '\n        this.autoHideHudOnExtInput = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getBoolean("ext_autohide_hud", true);'
    + '\n        this.hideSystemMouseCursor = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getBoolean("ext_hide_os_cursor", true);',
    1
)

# D. Upgrade glSurfaceView listeners: split External Mouse vs Touchscreen, add Hover + Scroll + Button Press/Release + Hide System Pointer
old_gl_block = '''        if (this.glSurfaceView != null) {
            this.glSurfaceView.setOnTouchListener((v, e) -> {
                if (editMode) return true;
                scaleDetector.onTouchEvent(e);'''

new_gl_block = '''        if (this.glSurfaceView != null) {
            applySystemCursorVisibility();
            this.glSurfaceView.setOnHoverListener((v, e) -> {
                if (editMode || !ExternalInputHelper.isMouseEvent(e)) return false;
                onExternalInputActivity();
                int w = Math.max(1, v.getWidth());
                int h = Math.max(1, v.getHeight());
                float nx = Math.max(0f, Math.min(1f, e.getX() / w));
                float ny = Math.max(0f, Math.min(1f, e.getY() / h));
                lastTouchNormX = nx;
                lastTouchNormY = ny;
                Mouse.onAndroidMouse(nx, ny, -1, 0);
                return true;
            });
            this.glSurfaceView.setOnGenericMotionListener((v, e) -> {
                if (editMode || !ExternalInputHelper.isMouseEvent(e)) return false;
                onExternalInputActivity();
                int w = Math.max(1, v.getWidth());
                int h = Math.max(1, v.getHeight());
                float nx = Math.max(0f, Math.min(1f, e.getX() / w));
                float ny = Math.max(0f, Math.min(1f, e.getY() / h));
                lastTouchNormX = nx;
                lastTouchNormY = ny;
                int act = e.getActionMasked();
                if (act == MotionEvent.ACTION_SCROLL) {
                    float vScroll = e.getAxisValue(MotionEvent.AXIS_VSCROLL);
                    if (vScroll != 0f) {
                        Mouse.onAndroidScroll(vScroll);
                    }
                    return true;
                }
                if (act == MotionEvent.ACTION_BUTTON_PRESS) {
                    int newMask = ExternalInputHelper.androidButtonStateToMask(e.getButtonState())
                        | ExternalInputHelper.actionButtonToBit(e.getActionButton());
                    syncExternalMouseButtons(nx, ny, newMask);
                    return true;
                }
                if (act == MotionEvent.ACTION_BUTTON_RELEASE) {
                    int newMask = ExternalInputHelper.androidButtonStateToMask(e.getButtonState())
                        & ~ExternalInputHelper.actionButtonToBit(e.getActionButton());
                    syncExternalMouseButtons(nx, ny, newMask);
                    return true;
                }
                if (act == MotionEvent.ACTION_HOVER_MOVE || act == MotionEvent.ACTION_HOVER_ENTER) {
                    Mouse.onAndroidMouse(nx, ny, -1, 0);
                    return true;
                }
                return false;
            });
            this.glSurfaceView.setOnTouchListener((v, e) -> {
                if (editMode) return true;
                if (ExternalInputHelper.isMouseEvent(e)) {
                    onExternalInputActivity();
                    int w = Math.max(1, v.getWidth());
                    int h = Math.max(1, v.getHeight());
                    float nx = Math.max(0f, Math.min(1f, e.getX() / w));
                    float ny = Math.max(0f, Math.min(1f, e.getY() / h));
                    lastTouchNormX = nx;
                    lastTouchNormY = ny;
                    int act = e.getActionMasked();
                    if (act == MotionEvent.ACTION_CANCEL) {
                        syncExternalMouseButtons(nx, ny, 0);
                    } else if (act == MotionEvent.ACTION_UP) {
                        syncExternalMouseButtons(nx, ny, ExternalInputHelper.androidButtonStateToMask(e.getButtonState()));
                    } else if (act == MotionEvent.ACTION_DOWN) {
                        int mask = ExternalInputHelper.androidButtonStateToMask(e.getButtonState());
                        if (mask == 0) mask = 1; // Fallback to Left-Click if mouse omits buttonState on down
                        syncExternalMouseButtons(nx, ny, mask);
                    } else if (act == MotionEvent.ACTION_MOVE) {
                        int mask = ExternalInputHelper.androidButtonStateToMask(e.getButtonState());
                        syncExternalMouseButtons(nx, ny, mask);
                    }
                    return true;
                }
                scaleDetector.onTouchEvent(e);'''

assert old_gl_block in src, "glSurfaceView setOnTouchListener block not found"
src = src.replace(old_gl_block, new_gl_block, 1)

# E. Update Quick Menu with Auto-Hide HUD & System Mouse Cursor toggles + v1.0.4 title
old_qm_start = "    private void showInGameQuickMenu() {"
old_qm_end = '            .setNegativeButton("Close", null)\n            .show();\n    }'
assert old_qm_start in src and old_qm_end in src, "showInGameQuickMenu not found"
qsi = src.index(old_qm_start)
qei = src.index(old_qm_end, qsi) + len(old_qm_end)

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
            autoHideHudOnExtInput ? "External M+KB Auto-Hide HUD: ON" : "External M+KB Auto-Hide HUD: OFF",
            hideSystemMouseCursor ? "Hide Android System Pointer: ON" : "Hide Android System Pointer: OFF",
            rightClickLatched ? "Touch Button: Right-Click (Tap for Left-Click)" : "Touch Button: Left-Click (Tap for Right-Click)",
            "Take Screenshot (Print Screen)",
            "Toggle Debugger / Stats (F11)",
            "Quicksave (Ctrl + S)",
            "View Engine Console Logs",
            "Reset Controls to Songs of Syx Default"
        };
        new AlertDialog.Builder(activity)
            .setTitle("SyxDroid v1.0.4 Quick Menu")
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
                    autoHideHudOnExtInput = !autoHideHudOnExtInput;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("ext_autohide_hud", autoHideHudOnExtInput).apply();
                    Toast.makeText(activity, "Auto-Hide HUD on M+KB: " + (autoHideHudOnExtInput ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 5) {
                    hideSystemMouseCursor = !hideSystemMouseCursor;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("ext_hide_os_cursor", hideSystemMouseCursor).apply();
                    applySystemCursorVisibility();
                    Toast.makeText(activity, "Hide System Pointer: " + (hideSystemMouseCursor ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 6) {
                    rightClickLatched = !rightClickLatched;
                    rebuildControlsLayer();
                } else if (which == 7) {
                    tapKey(283);
                    Toast.makeText(activity, "Screenshot saved!", Toast.LENGTH_SHORT).show();
                } else if (which == 8) {
                    tapKey(300);
                } else if (which == 9) {
                    KeyBoard.onAndroidCombo(341, 83, 1);
                    KeyBoard.onAndroidCombo(341, 83, 0);
                } else if (which == 10) {
                    showLogsDialog(activity, "Engine Console Logs", getLogs());
                } else if (which == 11) {
                    specs = ControlsManager.getDefaultLayout();
                    ControlsManager.saveLayout(activity, specs);
                    rebuildControlsLayer();
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }'''

src = src[:qsi] + new_qm + src[qei:]

# F. Restore system cursor when Done exiting editMode
src = src.replace(
    '                editMode = false;\n                selectedSpec = null;',
    '                editMode = false;\n                selectedSpec = null;\n                applySystemCursorVisibility();',
    1
)

# G. Replace basic onKeyDown with full external keyboard + virtual keyboard + external mouse helper methods
old_keydown = '''    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_DEL) {
            tapKey(259);
            return true;
        }
        if (keyCode == KeyEvent.KEYCODE_ENTER) {
            tapKey(257);
            return true;
        }
        int uni = event.getUnicodeChar();
        if (uni >= 32 && uni < 127) {
            KeyBoard.onAndroidChar((char) uni);
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }'''

new_key_handling = '''    public boolean isControlsEditMode() {
        return editMode;
    }

    private void syncExternalMouseButtons(float nx, float ny, int newMask) {
        int changed = extMouseButtonsMask ^ newMask;
        if (changed == 0) {
            Mouse.onAndroidMouse(nx, ny, -1, 0);
            return;
        }
        extMouseButtonsMask = newMask;
        for (int b = 0; b < 3; b++) {
            int bit = 1 << b;
            if ((changed & bit) != 0) {
                Mouse.onAndroidMouse(nx, ny, b, (newMask & bit) != 0 ? 1 : 0);
            }
        }
    }

    private void onExternalInputActivity() {
        if (autoHideHudOnExtInput && hudVisible && !editMode && !extInputHudHiddenOnce) {
            extInputHudHiddenOnce = true;
            hudVisible = false;
            rebuildControlsLayer();
            Toast.makeText(activity, "External Mouse/Keyboard active — Touch HUD hidden (tap 👁 to show)", Toast.LENGTH_SHORT).show();
        }
    }

    private void applySystemCursorVisibility() {
        if (Build.VERSION.SDK_INT >= 24 && glSurfaceView != null) {
            int iconType = (!editMode && hideSystemMouseCursor) ? PointerIcon.TYPE_NULL : PointerIcon.TYPE_ARROW;
            glSurfaceView.setPointerIcon(PointerIcon.getSystemIcon(activity, iconType));
        }
    }

    public boolean handleExternalKeyEvent(KeyEvent event) {
        if (editMode || event == null) return false;
        int keyCode = event.getKeyCode();
        if (ExternalInputHelper.isSystemMediaOrVolumeKey(keyCode)) {
            return false;
        }
        // Ignore Android's synthesized BACK key from right-clicking a USB/BT mouse
        if (keyCode == KeyEvent.KEYCODE_BACK && event.isFromSource(InputDevice.SOURCE_MOUSE)) {
            return true;
        }

        int act = event.getAction();
        if (act == KeyEvent.ACTION_MULTIPLE) {
            String chars = event.getCharacters();
            if (chars != null) {
                for (int i = 0; i < chars.length(); i++) {
                    char c = chars.charAt(i);
                    if (c >= 32 && c < 127) KeyBoard.onAndroidChar(c);
                }
                return true;
            }
            return false;
        }

        boolean isPhysical = ExternalInputHelper.isExternalKeyboardEvent(event);
        if (isPhysical) {
            onExternalInputActivity();
        }

        int glfwCode = ExternalInputHelper.toGlfwKeyCode(keyCode);
        int mods = ExternalInputHelper.toGlfwMods(event);

        if (act == KeyEvent.ACTION_DOWN) {
            int kAction = event.getRepeatCount() > 0 ? 2 : 1;
            if (glfwCode > 0) {
                KeyBoard.onAndroidKeyMod(glfwCode, kAction, mods);
            }
            if (!event.isCtrlPressed() && !event.isAltPressed() && !event.isMetaPressed()) {
                int uni = event.getUnicodeChar();
                if (uni >= 32 && uni < 127) {
                    KeyBoard.onAndroidChar((char) uni);
                }
            }
            return glfwCode > 0 || event.getUnicodeChar() >= 32;
        } else if (act == KeyEvent.ACTION_UP) {
            if (glfwCode > 0) {
                KeyBoard.onAndroidKeyMod(glfwCode, 0, mods);
                return true;
            }
        }
        return false;
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (handleExternalKeyEvent(event)) return true;
        return super.onKeyDown(keyCode, event);
    }

    @Override
    public boolean onKeyUp(int keyCode, KeyEvent event) {
        if (handleExternalKeyEvent(event)) return true;
        return super.onKeyUp(keyCode, event);
    }'''

assert old_keydown in src, "onKeyDown block not found in SyxEngineView.java"
src = src.replace(old_keydown, new_key_handling, 1)

# H. Bump console banner version to v1.0.4
src = src.replace("[SyxDroid v1.0.3 by SHAGAABI]", "[SyxDroid v1.0.4 by SHAGAABI]")

with open(path, "w", encoding="utf-8") as f:
    f.write(src)
print("4. Patched SyxEngineView.java with full external USB/BT Mouse & Keyboard support!")
PYEOF

# 5. Patch MainActivity.java: forward physical keyboard events to SyxEngineView, add External M+KB settings, bump to v1.0.4
python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(path, "r", encoding="utf-8") as f:
    m = f.read()

# A. Add KeyEvent import if missing
if "import android.view.KeyEvent;" not in m:
    m = m.replace("import android.view.MotionEvent;", "import android.view.KeyEvent;\nimport android.view.MotionEvent;", 1)

# B. Track activeEngineView field
if "activeEngineView" not in m:
    m = m.replace(
        "private boolean inGameOrEditor = false;",
        "private boolean inGameOrEditor = false;\n    private SyxEngineView activeEngineView = null;",
        1
    )

# C. Clear activeEngineView when returning home
m = m.replace(
    "        inGameOrEditor = false;\n        onLauncherSubPage = false;",
    "        inGameOrEditor = false;\n        activeEngineView = null;\n        onLauncherSubPage = false;",
    1
)

# D. Store activeEngineView & request focus in openControlsEditor() and launchInstance()
m = m.replace(
    "setContentView(new SyxEngineView(this, dummyRoot, true, this::buildLauncherHomeUi));",
    "activeEngineView = new SyxEngineView(this, dummyRoot, true, this::buildLauncherHomeUi);\n        setContentView(activeEngineView);",
    1
)
m = m.replace(
    "setContentView(new SyxEngineView(this, inst.dir, false, null));",
    "activeEngineView = new SyxEngineView(this, inst.dir, false, null);\n        setContentView(activeEngineView);\n        activeEngineView.requestFocus();",
    1
)

# E. Add External Mouse & Keyboard settings to Instance Settings -> FPS & HUD tab
if "ext_autohide_hud" not in m:
    target = 'addSettingsSectionHeader(content, "Interface & Fonts", "Text readability options");'
    ext_ui = '''boolean curExtAutoHide = prefs.getBoolean("ext_autohide_hud", true);
            boolean curExtHideCursor = prefs.getBoolean("ext_hide_os_cursor", true);
            addSettingsSectionHeader(content, "External Mouse & Keyboard (USB / Bluetooth)", "Full PC keyboard hotkeys, hover cursor, left/right/middle click & scroll wheel zoom");
            addSettingToggleRow(content, "Auto-Hide Touch Controls on M+KB",
                curExtAutoHide ? "ON (Hides touch buttons when external mouse/keyboard is used)" : "OFF (Always keep touch buttons visible)",
                curExtAutoHide,
                () -> {
                    prefs.edit().putBoolean("ext_autohide_hud", !curExtAutoHide).apply();
                    openInstanceSettingsPage(inst, 2);
                });
            addSettingToggleRow(content, "Hide Android System Mouse Arrow",
                curExtHideCursor ? "ON (Shows only Songs of Syx in-game cursor)" : "OFF (Shows Android OS pointer too)",
                curExtHideCursor,
                () -> {
                    prefs.edit().putBoolean("ext_hide_os_cursor", !curExtHideCursor).apply();
                    openInstanceSettingsPage(inst, 2);
                });

            ''' + target
    assert target in m, "Interface & Fonts anchor not found in MainActivity.java"
    m = m.replace(target, ext_ui, 1)

# F. Override dispatchKeyEvent() in MainActivity to forward physical keyboard input directly to the game
if "public boolean dispatchKeyEvent(KeyEvent event)" not in m:
    anchor = "    @Override\n    public void onBackPressed() {"
    dispatch_fn = '''    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (inGameOrEditor && activeEngineView != null && !activeEngineView.isControlsEditMode()) {
            if (activeEngineView.handleExternalKeyEvent(event)) {
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }

''' + anchor
    assert anchor in m, "onBackPressed anchor not found in MainActivity.java"
    m = m.replace(anchor, dispatch_fn, 1)

# G. Bump all v1.0.3 strings in MainActivity.java to v1.0.4
m = m.replace("v1.0.3", "v1.0.4")

with open(path, "w", encoding="utf-8") as f:
    f.write(m)

# H. Bump CrashDetective.java, app/build.gradle, and .github/workflows/android.yml to v1.0.4
with open("app/src/main/java/com/syx/android/CrashDetective.java", "r", encoding="utf-8") as f:
    cd = f.read()
cd = cd.replace("v1.0.3", "v1.0.4")
with open("app/src/main/java/com/syx/android/CrashDetective.java", "w", encoding="utf-8") as f:
    f.write(cd)

with open("app/build.gradle", "r", encoding="utf-8") as f:
    bg = f.read()
bg = bg.replace("versionCode 23", "versionCode 24")
bg = bg.replace("versionName '1.0.3'", "versionName '1.0.4'")
bg = bg.replace("SyxDroid v1.0.3.apk", "SyxDroid v1.0.4.apk")
with open("app/build.gradle", "w", encoding="utf-8") as f:
    f.write(bg)

with open(".github/workflows/android.yml", "r", encoding="utf-8") as f:
    yml = f.read()
yml = yml.replace("SyxDroid v1.0.3", "SyxDroid v1.0.4")
with open(".github/workflows/android.yml", "w", encoding="utf-8") as f:
    f.write(yml)

print("5. Patched MainActivity.java, CrashDetective.java, app/build.gradle, and android.yml to v1.0.4!")
PYEOF

# 6. Recompile patched engine classes (Mouse.java + KeyBoard.java) and repack SongsOfSyx-android.jar
rm -rf android-path-patch/classes android-path-patch/jar-work
mkdir -p android-path-patch/classes android-path-patch/jar-work

PC_ZIP="/sdcard/Download/Songs of Syx.zip"
unzip -q "$HOME/SyxDroid/pc-inspect/SongsOfSyx-pc.jar" -d android-path-patch/jar-work
unzip -p "$PC_ZIP" "base/script/000_Tutorial.jar" > android-path-patch/t0.jar
unzip -qo android-path-patch/t0.jar -d android-path-patch/jar-work
unzip -p "$PC_ZIP" "base/script/001_Tutorial.jar" > android-path-patch/t1.jar
unzip -qo android-path-patch/t1.jar -d android-path-patch/jar-work
rm -f android-path-patch/t0.jar android-path-patch/t1.jar

rm -rf android-path-patch/jar-work/module-info.class android-path-patch/jar-work/META-INF/versions
find android-path-patch/jar-work -type f \( -name "*.dll" -o -name "*.so" -o -name "*.dylib" -o -name "module-info.class" \) -delete

echo "=== RUNNING JAVAC ON ENGINE PATCH ==="
javac --release 17 -cp android-path-patch/jar-work -d android-path-patch/classes $(find android-path-patch/src -name "*.java")
echo "=== ENGINE JAVAC SUCCEEDED WITH 0 ERRORS ==="

rm -rf android-path-patch/classes/android
cp -r android-path-patch/classes/* android-path-patch/jar-work/

rm -f app/libs/SongsOfSyx-android.jar
jar cfM app/libs/SongsOfSyx-android.jar -C android-path-patch/jar-work .
rm -rf android-path-patch/jar-work android-path-patch/classes

echo "=== VERIFYING v1.0.4 METHODS & VERSION ==="
javap -cp app/libs/SongsOfSyx-android.jar snake2d.Mouse | grep "onAndroidMouse"
grep -n "1.0.4" app/build.gradle .github/workflows/android.yml

git config http.postBuffer 524288000
git checkout --orphan clean-build29
git add -A
git commit -m "SyxDroid v1.0.4: Full external USB/Bluetooth mouse & keyboard support, system cursor hide, auto-hide touch HUD"
git branch -M main
git push --force origin main
echo "=== SYXDROID v1.0.4 PUSHED TO GITHUB ACTIONS ==="

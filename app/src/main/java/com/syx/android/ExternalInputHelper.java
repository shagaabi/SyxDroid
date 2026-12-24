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

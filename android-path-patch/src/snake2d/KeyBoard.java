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

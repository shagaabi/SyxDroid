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

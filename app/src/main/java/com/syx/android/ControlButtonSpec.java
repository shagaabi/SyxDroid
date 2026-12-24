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

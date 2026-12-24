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

package com.syx.android;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.Window;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

public final class WhatsNewHelper {
    private static final int WHATS_NEW_VERSION = 25; // SyxDroid v1.0.6
    private static final int COL_CARD = 0xFF131B17;
    private static final int COL_STROKE = 0xFF283D32;
    private static final int COL_ACCENT = 0xFF5CE67C;
    private static final int COL_TEXT = 0xFFE8F0EC;
    private static final int COL_MUTED = 0xFF93A89D;

    private WhatsNewHelper() {}

    private static long getAppVersionCode(Context ctx) {
        try {
            android.content.pm.PackageInfo pi = ctx.getPackageManager().getPackageInfo(ctx.getPackageName(), 0);
            return (android.os.Build.VERSION.SDK_INT >= 28) ? pi.getLongVersionCode() : pi.versionCode;
        } catch (Throwable t) {
            return WHATS_NEW_VERSION;
        }
    }

    public static void showIfFirstLaunchForVersion(Activity act) {
        SharedPreferences sp = act.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE);
        long curVer = getAppVersionCode(act);
        if (sp.getLong("whats_new_seen_ver_long", 0L) < curVer) {
            sp.edit().putLong("whats_new_seen_ver_long", curVer).apply();
            show(act);
        }
    }

    public static void show(Activity act) {
        final Dialog dlg = new Dialog(act);
        dlg.requestWindowFeature(Window.FEATURE_NO_TITLE);

        LinearLayout card = new LinearLayout(act);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(act, 20), dp(act, 18), dp(act, 20), dp(act, 16));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(COL_CARD);
        bg.setCornerRadius(dp(act, 18));
        bg.setStroke(dp(act, 1), COL_STROKE);
        card.setBackground(bg);

        // Header badge + Title
        TextView badge = new TextView(act);
        badge.setText("SYXDROID UPDATE");
        badge.setTextColor(COL_ACCENT);
        badge.setTextSize(10);
        badge.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(badge);

        TextView title = new TextView(act);
        title.setText("What's New in v1.0.6 (Build #" + getAppVersionCode(act) + ")");
        title.setTextColor(COL_TEXT);
        title.setTextSize(20);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setPadding(0, dp(act, 2), 0, dp(act, 12));
        card.addView(title);

        ScrollView scroll = new ScrollView(act);
        LinearLayout list = new LinearLayout(act);
        list.setOrientation(LinearLayout.VERTICAL);

        addItem(act, list, "Direct Steam Game Download (One-Time Login)",
            "Open the new Steam tab to sign in once, verify with Steam Mobile App or Steam Guard code, and download Songs of Syx V71 directly as a .ZIP — no PC needed. Login data is never saved.");
        addItem(act, list, "Physical Controller & Handheld Support",
            "Play on Retroid Pocket, handhelds, or USB/Bluetooth gamepads: Left Stick pans the camera, Right Stick moves the cursor, triggers zoom, and all 16 buttons are remappable in Settings or Quick Menu.");
        addItem(act, list, "Optional Screen Touch Gestures & Smooth Pinch Zoom",
            "Toggle ON/OFF in Settings or Quick Menu: choose 1-Finger or 2-Finger map drag, adjust scroll sensitivity, zoom smoothly with custom pinch tracking, silent 2-finger tap to pause, and long-press to right-click.");
        addItem(act, list, "Songs of Syx 0.71.96 Engine Upgrade",
            "Rebased SyxDroid's core engine directly onto Songs of Syx 0.71.96 so the latest Steam V71 builds (past 0.71.52) run natively without config crashes.");

        // Backup tip box
        LinearLayout tipBox = new LinearLayout(act);
        tipBox.setOrientation(LinearLayout.VERTICAL);
        tipBox.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        GradientDrawable tipBg = new GradientDrawable();
        tipBg.setColor(0xFF19241E);
        tipBg.setCornerRadius(dp(act, 12));
        tipBg.setStroke(dp(act, 1), 0xFF283830);
        tipBox.setBackground(tipBg);
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(-1, -2);
        tLp.topMargin = dp(act, 6);
        tipBox.setLayoutParams(tLp);

        TextView tipTv = new TextView(act);
        tipTv.setText("Tip: Back up your cities before updating via Saves → Export All Saves as Backup (.ZIP).");
        tipTv.setTextColor(COL_MUTED);
        tipTv.setTextSize(11);
        tipBox.addView(tipTv);
        list.addView(tipBox);

        scroll.addView(list);
        LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(-1, 0, 1.0f);
        card.addView(scroll, sLp);

        // Action row
        LinearLayout footer = new LinearLayout(act);
        footer.setOrientation(LinearLayout.HORIZONTAL);
        footer.setGravity(Gravity.END);
        footer.setPadding(0, dp(act, 14), 0, 0);

        Button okBtn = new Button(act);
        okBtn.setText("Got it");
        okBtn.setAllCaps(false);
        okBtn.setTextSize(13);
        okBtn.setTypeface(Typeface.DEFAULT_BOLD);
        okBtn.setTextColor(0xFF0A2912);
        GradientDrawable btnBg = new GradientDrawable();
        btnBg.setColor(COL_ACCENT);
        btnBg.setCornerRadius(dp(act, 14));
        okBtn.setBackground(btnBg);
        okBtn.setPadding(dp(act, 24), dp(act, 8), dp(act, 24), dp(act, 8));
        okBtn.setMinimumHeight(0);
        okBtn.setOnClickListener(v -> dlg.dismiss());
        footer.addView(okBtn);
        card.addView(footer);

        dlg.setContentView(card);
        if (dlg.getWindow() != null) {
            dlg.getWindow().setBackgroundDrawable(new ColorDrawable(0x00000000));
            int maxW = Math.min(dp(act, 360), Math.round(act.getResources().getDisplayMetrics().widthPixels * 0.90f));
            int maxH = Math.round(act.getResources().getDisplayMetrics().heightPixels * 0.78f);
            dlg.getWindow().setLayout(maxW, maxH);
        }
        dlg.show();
    }

    private static void addItem(Context ctx, LinearLayout parent, String heading, String body) {
        LinearLayout box = new LinearLayout(ctx);
        box.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(ctx, 12);
        box.setLayoutParams(lp);

        TextView h = new TextView(ctx);
        h.setText("• " + heading);
        h.setTextColor(COL_ACCENT);
        h.setTextSize(13);
        h.setTypeface(Typeface.DEFAULT_BOLD);
        box.addView(h);

        TextView b = new TextView(ctx);
        b.setText(body);
        b.setTextColor(COL_TEXT);
        b.setTextSize(12);
        b.setPadding(dp(ctx, 10), dp(ctx, 3), 0, 0);
        box.addView(b);

        parent.addView(box);
    }

    private static int dp(Context ctx, int v) {
        return Math.round(v * ctx.getResources().getDisplayMetrics().density);
    }
}

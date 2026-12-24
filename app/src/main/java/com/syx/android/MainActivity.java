package com.syx.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ActivityInfo;
import android.database.Cursor;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.provider.OpenableColumns;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends Activity {
    private static final int REQ_IMPORT_GAME_ZIP = 4102;
    private static final int REQ_IMPORT_SAVE = 4103;
    private static final int REQ_EXPORT_SINGLE_SAVE = 4104;
    private static final int REQ_EXPORT_ALL_SAVES_ZIP = 4105;
    private static final int REQ_IMPORT_TURNIP_DRIVER = 4106;
    private static final int REQ_IMPORT_MOD_ZIP = 4107;
    private GameInstance pendingInstanceForDriver;
    private GameInstance pendingInstanceForMod;
    private Runnable pendingModRefresh;
    private View drawerScrim;
    private View drawerPanel;
    private int drawerWidthPx;
    private boolean drawerOpen = false;
    private boolean onLauncherSubPage = false;

    private static final int COL_BG = 0xFF0E1210;
    private static final int COL_CARD = 0xFF171F1B;
    private static final int COL_CARD_STROKE = 0xFF283830;
    private static final int COL_ACCENT = 0xFF5CE67C;
    private static final int COL_TEXT = 0xFFE8F0EC;
    private static final int COL_MUTED = 0xFF8FA398;

    private LinearLayout instancesContainer;
    private TextView statusBanner;
    private boolean inGameOrEditor = false;
    private SyxEngineView activeEngineView = null;
    private File targetInstanceDirForZip;
    private File targetInstanceDirForSave;
    private File pendingSingleSaveToExport;
    private final ExecutorService io = Executors.newSingleThreadExecutor();

    public static final class GameInstance {
        public final String id;
        public final String name;
        public final File dir;
        public final boolean installed;
        public final int saveCount;
        public final int resHeight;
        public final int renderMode;
        public final boolean easyFont;

        GameInstance(String id, String name, File dir, boolean installed, int saveCount, int resHeight, int renderMode, boolean easyFont) {
            this.id = id;
            this.name = name;
            this.dir = dir;
            this.installed = installed;
            this.saveCount = saveCount;
            this.resHeight = resHeight;
            this.renderMode = renderMode;
            this.easyFont = easyFont;
        }
    }

    private static final String REDDIT_URL = "https://www.reddit.com/r/SyxDroid/s/6odWkSNALp";
    private static final String YOUTUBE_URL = "https://youtube.com/@shagaabi?si=kmsdPgncl_7idLtT";

    private void openOfficialYoutube() {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(YOUTUBE_URL)));
        } catch (Exception e) {
            Toast.makeText(this, "Could not open YouTube link", Toast.LENGTH_SHORT).show();
        }
    }

    private View buildYoutubeLogoButton() {
        View v = new View(this) {
            private final android.graphics.Paint p = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
            @Override
            protected void onDraw(android.graphics.Canvas c) {
                float cx = getWidth() / 2f;
                float cy = getHeight() / 2f;
                float r = Math.min(cx, cy) - dp(2);
                // Red YouTube circle
                p.setStyle(android.graphics.Paint.Style.FILL);
                p.setColor(0xFFFF0000);
                c.drawCircle(cx, cy, r, p);
                // White play triangle centered slightly right for optical balance
                p.setColor(0xFFFFFFFF);
                android.graphics.Path tri = new android.graphics.Path();
                tri.moveTo(cx - r * 0.24f, cy - r * 0.36f);
                tri.lineTo(cx + r * 0.42f, cy);
                tri.lineTo(cx - r * 0.24f, cy + r * 0.36f);
                tri.close();
                c.drawPath(tri, p);
            }
        };
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(36), dp(36));
        lp.rightMargin = dp(6);
        v.setLayoutParams(lp);
        v.setOnClickListener(btn -> openOfficialYoutube());
        return v;
    }

    private void openOfficialReddit() {
        try {
            Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(REDDIT_URL));
            startActivity(intent);
        } catch (Exception e) {
            Toast.makeText(this, "Could not open Reddit link", Toast.LENGTH_SHORT).show();
        }
    }

    private View buildRedditLogoButton() {
        View v = new View(this) {
            private final android.graphics.Paint p = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
            @Override
            protected void onDraw(android.graphics.Canvas c) {
                float cx = getWidth() / 2f;
                float cy = getHeight() / 2f;
                float r = Math.min(cx, cy) - dp(2);
                // Orange Reddit circle
                p.setStyle(android.graphics.Paint.Style.FILL);
                p.setColor(0xFFFF4500);
                c.drawCircle(cx, cy, r, p);
                // White Snoo head oval
                p.setColor(0xFFFFFFFF);
                android.graphics.RectF head = new android.graphics.RectF(cx - r * 0.52f, cy - r * 0.30f, cx + r * 0.52f, cy + r * 0.46f);
                c.drawOval(head, p);
                // Ears
                c.drawCircle(cx - r * 0.48f, cy - r * 0.18f, r * 0.15f, p);
                c.drawCircle(cx + r * 0.48f, cy - r * 0.18f, r * 0.15f, p);
                // Antenna
                p.setStyle(android.graphics.Paint.Style.STROKE);
                p.setStrokeWidth(dp(2));
                c.drawLine(cx, cy - r * 0.30f, cx + r * 0.18f, cy - r * 0.62f, p);
                c.drawLine(cx + r * 0.18f, cy - r * 0.62f, cx + r * 0.40f, cy - r * 0.54f, p);
                p.setStyle(android.graphics.Paint.Style.FILL);
                c.drawCircle(cx + r * 0.42f, cy - r * 0.54f, r * 0.11f, p);
                // Orange eyes
                p.setColor(0xFFFF4500);
                c.drawCircle(cx - r * 0.22f, cy + r * 0.04f, r * 0.10f, p);
                c.drawCircle(cx + r * 0.22f, cy + r * 0.04f, r * 0.10f, p);
            }
        };
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(dp(36), dp(36));
        lp.rightMargin = dp(6);
        v.setLayoutParams(lp);
        v.setOnClickListener(btn -> openOfficialReddit());
        return v;
    }

    private long getInstalledVersionCode() {
        try {
            android.content.pm.PackageInfo pi = getPackageManager().getPackageInfo(getPackageName(), 0);
            return (android.os.Build.VERSION.SDK_INT >= 28) ? pi.getLongVersionCode() : pi.versionCode;
        } catch (Throwable t) {
            return 25L;
        }
    }

    private long getInstalledUpdateTime() {
        try {
            android.content.pm.PackageInfo pi = getPackageManager().getPackageInfo(getPackageName(), 0);
            return pi.lastUpdateTime;
        } catch (Throwable t) {
            return 0L;
        }
    }

    private static void clearCacheDirectoryContents(File dir) {
        if (dir == null || !dir.isDirectory()) return;
        File[] children = dir.listFiles();
        if (children == null) return;
        for (File c : children) {
            try {
                if (c.isDirectory()) {
                    clearCacheDirectoryContents(c);
                }
                c.delete();
            } catch (Throwable ignored) {}
        }
    }

    private boolean handleAppUpgradeIfNeeded() {
        SharedPreferences sp = getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE);
        long curVer = getInstalledVersionCode();
        long curUpd = getInstalledUpdateTime();
        long prevVer = sp.getLong("last_installed_ver_code", -1L);
        long prevUpd = sp.getLong("last_installed_upd_time", -1L);

        boolean updated = (prevVer != curVer) || (curUpd > 0L && prevUpd != curUpd);
        if (updated) {
            // Discard any stale crash report left behind by the previous app version
            try { CrashDetective.consumePendingCrashReport(this); } catch (Throwable ignored) {}
            // Purge stale cache/code_cache only (keeps instances, saves, and mods intact)
            clearCacheDirectoryContents(getCacheDir());
            if (android.os.Build.VERSION.SDK_INT >= 21) {
                clearCacheDirectoryContents(getCodeCacheDir());
            }
            sp.edit()
                .putLong("last_installed_ver_code", curVer)
                .putLong("last_installed_upd_time", curUpd)
                .apply();
        }
        return updated;
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(null);
        boolean justUpdated = handleAppUpgradeIfNeeded();
        CrashDetective.installGlobalHandler(this);
        try {
            buildLauncherHomeUi();
        } catch (ClassCastException prefErr) {
            getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE).edit()
                .remove("touch_click_mode")
                .remove("mouse_pad_sens")
                .remove("tg_map_scroll_mode")
                .remove("tg_pan_sens")
                .apply();
            buildLauncherHomeUi();
        }
        long verCode = getInstalledVersionCode();
        if (justUpdated) {
            if (statusBanner != null) {
                statusBanner.setText("Updated to SyxDroid v1.0.6 (Build #" + verCode + ") • Ready");
            }
            WhatsNewHelper.showIfFirstLaunchForVersion(this);
        } else {
            String lastCrash = CrashDetective.consumePendingCrashReport(this);
            if (lastCrash != null) {
                SyxEngineView.showLogsDialog(this, "Last Crash Report (Copy & Share)", lastCrash);
            } else {
                WhatsNewHelper.showIfFirstLaunchForVersion(this);
            }
        }
    }

    private int getSystemBarHeight(String name, int fallbackDp) {
        int resId = getResources().getIdentifier(name, "dimen", "android");
        if (resId > 0) {
            return Math.max(getResources().getDimensionPixelSize(resId), dp(fallbackDp));
        }
        return dp(fallbackDp);
    }

    private void buildLauncherHomeUi() {
        inGameOrEditor = false;
        activeEngineView = null;
        onLauncherSubPage = false;
        drawerOpen = false;
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
        getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_VISIBLE);
        getWindow().getDecorView().setBackgroundColor(COL_BG);

        int topSafeInset = getSystemBarHeight("status_bar_height", 32) + dp(8);
        int bottomSafeInset = getSystemBarHeight("navigation_bar_height", 48) + dp(10);
        drawerWidthPx = Math.min(dp(292), Math.round(getResources().getDisplayMetrics().widthPixels * 0.80f));

        // Swipe-aware root container supporting left-to-right slide drawer gesture
        FrameLayout rootHost = new FrameLayout(this) {
            private float downX, downY;
            private boolean trackingOpen = false;
            private boolean trackingClose = false;
            private boolean dragging = false;

            @Override
            public boolean onInterceptTouchEvent(MotionEvent ev) {
                int act = ev.getActionMasked();
                if (act == MotionEvent.ACTION_DOWN) {
                    downX = ev.getRawX();
                    downY = ev.getRawY();
                    dragging = false;
                    trackingOpen = !drawerOpen && downX < dp(36);
                    trackingClose = drawerOpen;
                } else if (act == MotionEvent.ACTION_MOVE) {
                    float dx = ev.getRawX() - downX;
                    float dy = Math.abs(ev.getRawY() - downY);
                    if (trackingOpen && dx > dp(16) && dx > dy * 1.4f) {
                        dragging = true;
                        if (drawerScrim != null) drawerScrim.setVisibility(View.VISIBLE);
                        return true;
                    }
                    if (trackingClose && dx < -dp(16) && Math.abs(dx) > dy * 1.4f) {
                        dragging = true;
                        return true;
                    }
                }
                return super.onInterceptTouchEvent(ev);
            }

            @Override
            public boolean onTouchEvent(MotionEvent ev) {
                if (!dragging) return super.onTouchEvent(ev);
                int act = ev.getActionMasked();
                float dx = ev.getRawX() - downX;
                if (act == MotionEvent.ACTION_MOVE) {
                    float tx = trackingOpen
                        ? Math.max(-drawerWidthPx, Math.min(0f, -drawerWidthPx + dx))
                        : Math.max(-drawerWidthPx, Math.min(0f, dx));
                    float progress = 1f + (tx / Math.max(1f, drawerWidthPx));
                    if (drawerPanel != null) drawerPanel.setTranslationX(tx);
                    if (drawerScrim != null) drawerScrim.setAlpha(Math.max(0f, Math.min(1f, progress)));
                } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                    dragging = false;
                    float curTx = drawerPanel != null ? drawerPanel.getTranslationX() : -drawerWidthPx;
                    if (curTx > -drawerWidthPx * 0.55f) openNavigationDrawer();
                    else closeNavigationDrawer();
                }
                return true;
            }
        };
        rootHost.setBackgroundColor(COL_BG);

        LinearLayout master = new LinearLayout(this);
        master.setOrientation(LinearLayout.VERTICAL);
        master.setBackgroundColor(COL_BG);
        master.setPadding(0, topSafeInset, 0, bottomSafeInset);

        // Top App Bar
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(16), dp(10), dp(16), dp(12));

        TextView menuBtn = iconButton("☰", 20);
        menuBtn.setOnClickListener(v -> openNavigationDrawer());
        topBar.addView(menuBtn);

        LinearLayout titleCol = new LinearLayout(this);
        titleCol.setOrientation(LinearLayout.VERTICAL);
        titleCol.setPadding(dp(14), 0, 0, 0);

        TextView appTitle = new TextView(this);
        appTitle.setText("SyxDroid");
        appTitle.setTextColor(COL_TEXT);
        appTitle.setTextSize(21);
        appTitle.setTypeface(Typeface.DEFAULT_BOLD);
        titleCol.addView(appTitle);

        TextView verSub = new TextView(this);
        verSub.setText("v1.0.6 • Created by SHAGAABI");
        verSub.setTextColor(COL_ACCENT);
        verSub.setTextSize(11);
        titleCol.addView(verSub);

        topBar.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1.0f));

        topBar.addView(buildYoutubeLogoButton());
        topBar.addView(buildRedditLogoButton());
        TextView helpBtn = iconButton("?", 16);
        helpBtn.setOnClickListener(v -> showCreditsAndAboutDialog());
        topBar.addView(helpBtn);

        TextView addBtn = iconButton("＋", 22);
        LinearLayout.LayoutParams addLp = new LinearLayout.LayoutParams(dp(40), dp(40));
        addLp.leftMargin = dp(8);
        addBtn.setLayoutParams(addLp);
        addBtn.setOnClickListener(v -> showAddInstanceDialog());
        topBar.addView(addBtn);

        master.addView(topBar);

        // Main Scroll Content
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(COL_BG);

        LinearLayout body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setPadding(dp(16), dp(8), dp(16), dp(24));

        statusBanner = new TextView(this);
        statusBanner.setText("Ready • Swipe right from left edge for menu & Steam");
        statusBanner.setTextColor(COL_MUTED);
        statusBanner.setTextSize(12);
        statusBanner.setPadding(dp(4), 0, dp(4), dp(12));
        body.addView(statusBanner);

        instancesContainer = new LinearLayout(this);
        instancesContainer.setOrientation(LinearLayout.VERTICAL);
        body.addView(instancesContainer, new LinearLayout.LayoutParams(-1, -2));

        // Quick Tools Card
        LinearLayout quickCard = new LinearLayout(this);
        quickCard.setOrientation(LinearLayout.VERTICAL);
        quickCard.setPadding(dp(16), dp(16), dp(16), dp(16));
        quickCard.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(14)));
        LinearLayout.LayoutParams qcLp = new LinearLayout.LayoutParams(-1, -2);
        qcLp.topMargin = dp(12);
        quickCard.setLayoutParams(qcLp);

        TextView qcTitle = new TextView(this);
        qcTitle.setText("Quick Tools & Steam");
        qcTitle.setTextColor(COL_TEXT);
        qcTitle.setTextSize(15);
        qcTitle.setTypeface(Typeface.DEFAULT_BOLD);
        quickCard.addView(qcTitle);

        TextView qcSub = new TextView(this);
        qcSub.setText("Download Songs of Syx Workshop mods, customize on-screen controls, or back up your saves.");
        qcSub.setTextColor(COL_MUTED);
        qcSub.setTextSize(12);
        qcSub.setPadding(0, dp(4), 0, dp(12));
        quickCard.addView(qcSub);

        LinearLayout row1 = new LinearLayout(this);
        row1.setOrientation(LinearLayout.HORIZONTAL);

        Button modsBtn = actionButton("☁ Steam & Mods", 0xFF213329);
        modsBtn.setOnClickListener(v -> openModsScreen(null, 0));
        row1.addView(modsBtn, new LinearLayout.LayoutParams(0, dp(42), 1.0f));

        Button editCtrlBtn = actionButton("🎛 Edit Controls", 0xFF213329);
        LinearLayout.LayoutParams ecLp = new LinearLayout.LayoutParams(0, dp(42), 1.0f);
        ecLp.leftMargin = dp(8);
        editCtrlBtn.setLayoutParams(ecLp);
        editCtrlBtn.setOnClickListener(v -> openControlsEditor());
        row1.addView(editCtrlBtn);

        quickCard.addView(row1);
        body.addView(quickCard);

        scroll.addView(body, new ScrollView.LayoutParams(-1, -1));
        master.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1.0f));

        // Bottom Navigation Bar
        master.addView(buildBottomNavBar(), new LinearLayout.LayoutParams(-1, -2));

        rootHost.addView(master, new FrameLayout.LayoutParams(-1, -1));

        // Scrim overlay behind slide-out drawer
        drawerScrim = new View(this);
        drawerScrim.setBackgroundColor(0xB3000000);
        drawerScrim.setAlpha(0f);
        drawerScrim.setVisibility(View.GONE);
        drawerScrim.setOnClickListener(v -> closeNavigationDrawer());
        rootHost.addView(drawerScrim, new FrameLayout.LayoutParams(-1, -1));

        // Slide-out Navigation Drawer Panel
        drawerPanel = buildSlideDrawerPanel(topSafeInset, bottomSafeInset);
        drawerPanel.setTranslationX(-drawerWidthPx);
        rootHost.addView(drawerPanel, new FrameLayout.LayoutParams(drawerWidthPx, -1));

        setContentView(rootHost);
        refreshInstancesList();
    }

    private View buildSlideDrawerPanel(int topSafeInset, int bottomSafeInset) {
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setBackgroundColor(0xFF0C120E);
        panel.setPadding(0, topSafeInset, 0, bottomSafeInset);
        panel.setClickable(true);

        // Drawer Header
        LinearLayout hdr = new LinearLayout(this);
        hdr.setOrientation(LinearLayout.VERTICAL);
        hdr.setPadding(dp(20), dp(14), dp(16), dp(14));

        TextView hTitle = new TextView(this);
        hTitle.setText("SyxDroid");
        hTitle.setTextColor(COL_TEXT);
        hTitle.setTextSize(22);
        hTitle.setTypeface(Typeface.DEFAULT_BOLD);
        hdr.addView(hTitle);

        TextView hSub = new TextView(this);
        hSub.setText("v1.0.6 • Songs of Syx Android Port");
        hSub.setTextColor(COL_ACCENT);
        hSub.setTextSize(11);
        hdr.addView(hSub);
        panel.addView(hdr);

        addDrawerDivider(panel);

        ScrollView drawerScroll = new ScrollView(this);
        LinearLayout items = new LinearLayout(this);
        items.setOrientation(LinearLayout.VERTICAL);
        items.setPadding(dp(8), dp(6), dp(8), dp(16));

        items.addView(drawerRow("＋", "Add game instance", () -> {
            closeNavigationDrawer();
            showAddInstanceDialog();
        }));
        items.addView(drawerRow("📦", "Import PC game (.ZIP)", () -> {
            closeNavigationDrawer();
            targetInstanceDirForZip = new File(getFilesDir(), "syx-import");
            openZipPicker(REQ_IMPORT_GAME_ZIP);
        }));
        items.addView(drawerRow("☁", "Steam (Download Game)", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 0);
        }));
        items.addView(drawerRow("📦", "Instance Mods", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 2);
        }));
        items.addView(drawerRow("✨", "What's New (v1.0.6)", () -> {
            closeNavigationDrawer();
            WhatsNewHelper.show(this);
        }));
        items.addView(drawerRow("🌐", "Steam Workshop (Anonymous)", () -> {
            closeNavigationDrawer();
            openModsScreen(null, 1);
        }));
        items.addView(drawerRow("⬇", "Install mod (.ZIP)", () -> {
            closeNavigationDrawer();
            promptInstanceForModZipImport();
        }));

        addDrawerDivider(items);

        items.addView(drawerRow("🎛", "Edit on-screen controls", () -> {
            closeNavigationDrawer();
            openControlsEditor();
        }));
        items.addView(drawerRow("⇅", "Import / export saves", () -> {
            closeNavigationDrawer();
            promptInstanceForSaveManage();
        }));

        addDrawerDivider(items);

        items.addView(drawerRow("📜", "Engine console logs", () -> {
            closeNavigationDrawer();
            SyxEngineView.showLogsDialog(this, "Engine Console Logs", SyxEngineView.getLogs());
        }));
        items.addView(drawerRow("🩹", "Last crash report", () -> {
            closeNavigationDrawer();
            SyxEngineView.showLogsDialog(this, "Last Crash Report", CrashDetective.getLastSavedReport(this));
        }));
        items.addView(drawerRow("🟠", "Official Reddit (r/SyxDroid)", () -> {
            closeNavigationDrawer();
            openOfficialReddit();
        }));
        items.addView(drawerRow("▶", "Official YouTube (@shagaabi)", () -> {
            closeNavigationDrawer();
            openOfficialYoutube();
        }));
        items.addView(drawerRow("👑", "Credits & About", () -> {
            closeNavigationDrawer();
            showCreditsAndAboutDialog();
        }));

        drawerScroll.addView(items, new ScrollView.LayoutParams(-1, -2));
        panel.addView(drawerScroll, new LinearLayout.LayoutParams(-1, 0, 1.0f));
        return panel;
    }

    private View drawerRow(String icon, String label, Runnable action) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(14), dp(13), dp(14), dp(13));
        row.setBackground(cardDrawable(0x00000000, 0, dp(10)));

        TextView ic = new TextView(this);
        ic.setText(icon);
        ic.setTextColor(COL_ACCENT);
        ic.setTextSize(17);
        ic.setGravity(Gravity.CENTER);
        ic.setLayoutParams(new LinearLayout.LayoutParams(dp(30), -2));
        row.addView(ic);

        TextView tv = new TextView(this);
        tv.setText(label);
        tv.setTextColor(COL_TEXT);
        tv.setTextSize(14);
        tv.setPadding(dp(12), 0, 0, 0);
        row.addView(tv, new LinearLayout.LayoutParams(0, -2, 1.0f));

        row.setOnClickListener(v -> action.run());
        return row;
    }

    private void addDrawerDivider(LinearLayout parent) {
        View div = new View(this);
        div.setBackgroundColor(0xFF284834);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, dp(1));
        lp.leftMargin = dp(14);
        lp.rightMargin = dp(14);
        lp.topMargin = dp(6);
        lp.bottomMargin = dp(6);
        div.setLayoutParams(lp);
        parent.addView(div);
    }

    private void openNavigationDrawer() {
        if (drawerPanel == null || drawerScrim == null) return;
        drawerOpen = true;
        drawerScrim.setVisibility(View.VISIBLE);
        drawerScrim.animate().alpha(1f).setDuration(200).start();
        drawerPanel.animate().translationX(0f).setDuration(220).start();
    }

    private void closeNavigationDrawer() {
        if (drawerPanel == null || drawerScrim == null) return;
        drawerOpen = false;
        drawerScrim.animate().alpha(0f).setDuration(180).withEndAction(() -> {
            if (!drawerOpen && drawerScrim != null) drawerScrim.setVisibility(View.GONE);
        }).start();
        drawerPanel.animate().translationX(-drawerWidthPx).setDuration(200).start();
    }

    private void promptImportSteamDownloadedGame(final File localZipFile, final String displayLabel) {
        final List<GameInstance> list = getAllInstances();
        if (list.isEmpty()) {
            Toast.makeText(this, "Create an instance on the Home tab first.", Toast.LENGTH_SHORT).show();
            buildLauncherHomeUi();
            return;
        }
        String[] names = new String[list.size()];
        for (int i = 0; i < list.size(); i++) {
            names[i] = list.get(i).name + (list.get(i).installed ? " (Replace game files)" : " (Empty — Ready)");
        }
        new AlertDialog.Builder(this)
            .setTitle("Import " + displayLabel + " into:")
            .setItems(names, (d, w) -> {
                final GameInstance target = list.get(w);
                final TextView progTv = new TextView(this);
                progTv.setText("Preparing to unpack Songs of Syx...");
                progTv.setPadding(dp(20), dp(16), dp(20), dp(16));
                final AlertDialog progDlg = new AlertDialog.Builder(this)
                    .setTitle("Importing into " + target.name)
                    .setView(progTv)
                    .setCancelable(false)
                    .show();

                io.execute(() -> {
                    try {
                        final SyxGameImporter.Report rep = SyxGameImporter.importZipFileToDir(
                            localZipFile,
                            target.dir,
                            msg -> runOnUiThread(() -> progTv.setText(msg))
                        );
                        final String v71Warn = SyxGameImporter.checkV71Compatibility(target.dir);
                        runOnUiThread(() -> {
                            progDlg.dismiss();
                            buildLauncherHomeUi();
                            if (statusBanner != null) {
                                statusBanner.setText(v71Warn != null ? "⚠ Version warning: check instance" : rep.summary);
                            }
                            Toast.makeText(this, "Imported into " + target.name + "!", Toast.LENGTH_LONG).show();
                            if (v71Warn != null) {
                                showVersionMismatchDialog(target.dir, v71Warn, null);
                            }
                        });
                    } catch (Exception e) {
                        runOnUiThread(() -> {
                            progDlg.dismiss();
                            Toast.makeText(this, "Import failed: " + e.getMessage(), Toast.LENGTH_LONG).show();
                        });
                    }
                });
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private void openModsScreen(String instanceId, int initialTab) {
        onLauncherSubPage = true;
        int topSafeInset = getSystemBarHeight("status_bar_height", 32) + dp(8);
        int bottomSafeInset = getSystemBarHeight("navigation_bar_height", 48) + dp(10);
        ModsScreenHelper.openModsPage(this, new ModsScreenHelper.Host() {
            @Override public List<GameInstance> getInstances() { return getAllInstances(); }
            @Override public ExecutorService getIoExecutor() { return io; }
            @Override public void onBackHome() { buildLauncherHomeUi(); }
            @Override public void requestPickModZip(GameInstance targetInst, Runnable onImported) {
                pendingInstanceForMod = targetInst;
                pendingModRefresh = onImported;
                openZipPicker(REQ_IMPORT_MOD_ZIP);
            }
            @Override
            public void onSteamGameZipDownloaded(File localZipFile, String displayLabel) {
                promptImportSteamDownloadedGame(localZipFile, displayLabel);
            }
        }, instanceId, initialTab, topSafeInset, bottomSafeInset);
    }

    private void promptInstanceForModZipImport() {
        final List<GameInstance> list = getAllInstances();
        if (list.size() == 1) {
            pendingInstanceForMod = list.get(0);
            pendingModRefresh = () -> openModsScreen(list.get(0).id, 2);
            openZipPicker(REQ_IMPORT_MOD_ZIP);
            return;
        }
        String[] names = new String[list.size()];
        for (int i = 0; i < list.size(); i++) names[i] = list.get(i).name;
        new AlertDialog.Builder(this)
            .setTitle("Install Mod (.ZIP) into:")
            .setItems(names, (d, w) -> {
                pendingInstanceForMod = list.get(w);
                pendingModRefresh = () -> openModsScreen(list.get(w).id, 2);
                openZipPicker(REQ_IMPORT_MOD_ZIP);
            })
            .show();
    }

    private View buildBottomNavBar() {
        LinearLayout nav = new LinearLayout(this);
        nav.setOrientation(LinearLayout.HORIZONTAL);
        nav.setGravity(Gravity.CENTER_VERTICAL);
        nav.setBackground(cardDrawable(0xFF151E19, COL_CARD_STROKE, dp(18)));
        nav.setPadding(dp(8), dp(10), dp(8), dp(10));
        LinearLayout.LayoutParams navLp = new LinearLayout.LayoutParams(-1, -2);
        navLp.leftMargin = dp(12);
        navLp.rightMargin = dp(12);
        navLp.bottomMargin = dp(6);
        nav.setLayoutParams(navLp);

        nav.addView(navItem("🏠 Home", true, this::refreshInstancesList), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("☁ Steam", false, () -> openModsScreen(null, 0)), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("🎛 Controls", false, this::openControlsEditor), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("⇅ Saves", false, this::promptInstanceForSaveManage), new LinearLayout.LayoutParams(0, -2, 1.0f));
        nav.addView(navItem("🟠 Reddit", false, this::openOfficialReddit), new LinearLayout.LayoutParams(0, -2, 1.0f));
        return nav;
    }

    private TextView navItem(String text, boolean active, Runnable action) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setGravity(Gravity.CENTER);
        tv.setTextSize(11);
        tv.setTypeface(Typeface.DEFAULT, active ? Typeface.BOLD : Typeface.NORMAL);
        tv.setTextColor(active ? COL_ACCENT : COL_MUTED);
        tv.setPadding(dp(6), dp(10), dp(6), dp(10));
        if (active) {
            tv.setBackground(cardDrawable(0xFF1E3326, 0x00000000, dp(14)));
        }
        tv.setOnClickListener(v -> action.run());
        return tv;
    }

    private List<GameInstance> getAllInstances() {
        SharedPreferences prefs = getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE);
        List<GameInstance> list = new ArrayList<>();

        File primaryDir = new File(getFilesDir(), "syx-import");
        SyxGameImporter.repairLegacyImportIfNeeded(primaryDir);
        if (!primaryDir.exists()) primaryDir.mkdirs();

        String primaryName = prefs.getString("name_syx-import", "Songs of Syx");
        list.add(loadInstanceModel("syx-import", primaryName, primaryDir, prefs));

        File multiRoot = new File(getFilesDir(), "instances");
        if (multiRoot.isDirectory()) {
            File[] children = multiRoot.listFiles();
            if (children != null) {
                for (File c : children) {
                    if (c.isDirectory()) {
                        String id = c.getName();
                        String title = prefs.getString("name_" + id, id);
                        list.add(loadInstanceModel(id, title, c, prefs));
                    }
                }
            }
        }
        return list;
    }

    private GameInstance loadInstanceModel(String id, String name, File dir, SharedPreferences prefs) {
        boolean installed = new File(dir, "zipdata/data").isDirectory() || new File(dir, "base/data.zip").isFile();
        int saves = SyxGameImporter.listSaveFiles(dir).size();
        int resH = prefs.getInt("res_" + id, 768);
        int rMode = prefs.getInt("rmode_" + id, 1);
        boolean easy = prefs.getBoolean("easy_" + id, false);
        return new GameInstance(id, name, dir, installed, saves, resH, rMode, easy);
    }

    private void refreshInstancesList() {
        if (instancesContainer == null) return;
        instancesContainer.removeAllViews();
        List<GameInstance> instances = getAllInstances();

        for (final GameInstance inst : instances) {
            LinearLayout card = new LinearLayout(this);
            card.setOrientation(LinearLayout.HORIZONTAL);
            card.setGravity(Gravity.CENTER_VERTICAL);
            card.setPadding(dp(18), dp(16), dp(14), dp(16));
            card.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(16)));
            LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(-1, -2);
            cardLp.bottomMargin = dp(12);
            card.setLayoutParams(cardLp);

            LinearLayout infoCol = new LinearLayout(this);
            infoCol.setOrientation(LinearLayout.VERTICAL);

            TextView nameTv = new TextView(this);
            nameTv.setText(inst.name);
            nameTv.setTextColor(COL_TEXT);
            nameTv.setTextSize(17);
            nameTv.setTypeface(Typeface.DEFAULT_BOLD);
            infoCol.addView(nameTv);

            String statusStr = inst.installed
                ? ("Ready • " + inst.resHeight + "p • " + (inst.renderMode == 1 ? "Deferred" : "Fast") + (TurnipDriverManager.getDriverById(this, getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE).getString("driver_" + inst.id, "none")) != null ? " • Turnip" : "") + (ModManager.countActiveMods(this, inst.id, inst.dir) > 0 ? (" • Mods: " + ModManager.countActiveMods(this, inst.id, inst.dir)) : "") + " • Saves: " + inst.saveCount)
                : "Game Data Not Imported (Tap ⋮ or ▶ to Import PC ZIP)";
            String v71Issue = inst.installed ? SyxGameImporter.checkV71Compatibility(inst.dir) : null;
            if (v71Issue != null) {
                statusStr = "⚠ Incompatible Game Version (Needs Songs of Syx V71)";
            }
            TextView metaTv = new TextView(this);
            metaTv.setText(statusStr);
            metaTv.setTextColor((inst.installed && v71Issue == null) ? COL_MUTED : 0xFFFFB74D);
            metaTv.setTextSize(11);
            metaTv.setPadding(0, dp(4), 0, 0);
            infoCol.addView(metaTv);

            card.addView(infoCol, new LinearLayout.LayoutParams(0, -2, 1.0f));

            TextView moreBtn = iconButton("⋮", 18);
            moreBtn.setOnClickListener(v -> showInstanceMoreMenu(inst));
            card.addView(moreBtn);

            TextView gearBtn = iconButton("⚙", 17);
            LinearLayout.LayoutParams gLp = new LinearLayout.LayoutParams(dp(40), dp(40));
            gLp.leftMargin = dp(4);
            gearBtn.setLayoutParams(gLp);
            gearBtn.setOnClickListener(v -> showInstanceSettingsDialog(inst));
            card.addView(gearBtn);

            TextView playBtn = iconButton("▶", 18);
            playBtn.setTextColor(inst.installed ? COL_ACCENT : 0xFFFFB74D);
            LinearLayout.LayoutParams pLp = new LinearLayout.LayoutParams(dp(44), dp(40));
            pLp.leftMargin = dp(4);
            playBtn.setLayoutParams(pLp);
            playBtn.setOnClickListener(v -> {
                if (inst.installed) {
                    launchInstance(inst);
                } else {
                    targetInstanceDirForZip = inst.dir;
                    openZipPicker(REQ_IMPORT_GAME_ZIP);
                }
            });
            card.addView(playBtn);

            instancesContainer.addView(card);
        }
    }

    private void showNavigationMenuDialog() {
        String[] items = {
            "＋ Add Game Instance",
            "📦 Import PC Game .ZIP into Primary Instance",
            "🎛 Edit On-Screen Controls",
            "⇅ Import / Export Saves",
            "📜 View Engine Console Logs",
            "🩹 View Last Crash Report",
            "🟠 Join Official Reddit (r/SyxDroid)",
            "👑 Credits & About (SHAGAABI)"
        };
        new AlertDialog.Builder(this)
            .setTitle("SyxDroid v1.0.6 Menu")
            .setItems(items, (d, w) -> {
                if (w == 0) showAddInstanceDialog();
                else if (w == 1) {
                    targetInstanceDirForZip = new File(getFilesDir(), "syx-import");
                    openZipPicker(REQ_IMPORT_GAME_ZIP);
                } else if (w == 2) openControlsEditor();
                else if (w == 3) promptInstanceForSaveManage();
                else if (w == 4) SyxEngineView.showLogsDialog(this, "Engine Console Logs", SyxEngineView.getLogs());
                else if (w == 5) SyxEngineView.showLogsDialog(this, "Last Crash Report", CrashDetective.getLastSavedReport(this));
                else if (w == 6) openOfficialReddit();
                else if (w == 7) showCreditsAndAboutDialog();
            })
            .setNegativeButton("Close", null)
            .show();
    }

    private void showAddInstanceDialog() {
        final EditText nameInput = new EditText(this);
        nameInput.setHint("e.g. Songs of Syx Modded");
        nameInput.setText("Songs of Syx #" + (getAllInstances().size() + 1));

        File primaryDir = new File(getFilesDir(), "syx-import");
        final boolean canSharePrimary = new File(primaryDir, "zipdata/data").isDirectory()
            || new File(primaryDir, "base/data.zip").isFile();

        AlertDialog.Builder b = new AlertDialog.Builder(this)
            .setTitle("Add Game Instance")
            .setMessage("Enter a name for the new instance. You can either share base game data from your primary installation (instant, separate saves & settings) or import a new PC .ZIP archive.")
            .setView(nameInput)
            .setNegativeButton("Cancel", null);

        if (canSharePrimary) {
            b.setPositiveButton("Create (Share Base Data)", (d, w) -> {
                String name = nameInput.getText().toString().trim();
                if (name.isEmpty()) name = "Songs of Syx Instance";
                createNewInstance(name, true);
            });
            b.setNeutralButton("Import New .ZIP", (d, w) -> {
                String name = nameInput.getText().toString().trim();
                if (name.isEmpty()) name = "Songs of Syx Instance";
                createNewInstance(name, false);
            });
        } else {
            b.setPositiveButton("Create & Import .ZIP", (d, w) -> {
                String name = nameInput.getText().toString().trim();
                if (name.isEmpty()) name = "Songs of Syx Instance";
                createNewInstance(name, false);
            });
        }
        b.show();
    }

    private void createNewInstance(String name, boolean sharePrimaryBase) {
        String id = "inst_" + (System.currentTimeMillis() / 1000);
        File newDir = new File(new File(getFilesDir(), "instances"), id);
        newDir.mkdirs();
        getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE)
            .edit()
            .putString("name_" + id, name)
            .apply();

        if (sharePrimaryBase) {
            File primaryDir = new File(getFilesDir(), "syx-import");
            boolean ok = SyxGameImporter.cloneSharedBaseFromPrimary(primaryDir, newDir);
            statusBanner.setText(ok ? ("Created instance: " + name) : "Created empty instance.");
            refreshInstancesList();
        } else {
            refreshInstancesList();
            targetInstanceDirForZip = newDir;
            openZipPicker(REQ_IMPORT_GAME_ZIP);
        }
    }

    private void showInstanceMoreMenu(final GameInstance inst) {
        String[] options = {
            "Rename Instance",
            "Import Save (.save / .zip)",
            "Export Save (.save / .zip)",
            "Import / Reinstall PC Game .ZIP",
            "Clear Texture Cache",
            "Delete Instance"
        };
        new AlertDialog.Builder(this)
            .setTitle(inst.name)
            .setItems(options, (d, w) -> {
                if (w == 0) promptRenameInstance(inst);
                else if (w == 1) {
                    targetInstanceDirForSave = inst.dir;
                    openZipPicker(REQ_IMPORT_SAVE);
                } else if (w == 2) {
                    showExportSaveDialogForInstance(inst);
                } else if (w == 3) {
                    targetInstanceDirForZip = inst.dir;
                    openZipPicker(REQ_IMPORT_GAME_ZIP);
                } else if (w == 4) {
                    SyxGameImporter.deleteRecursive(new File(inst.dir, "local/cache"));
                    Toast.makeText(this, "Cleared texture cache for " + inst.name, Toast.LENGTH_SHORT).show();
                } else if (w == 5) {
                    promptDeleteInstanceWithWarning(inst);
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }

    private void promptRenameInstance(final GameInstance inst) {
        final EditText input = new EditText(this);
        input.setText(inst.name);
        new AlertDialog.Builder(this)
            .setTitle("Rename Instance")
            .setView(input)
            .setPositiveButton("Save", (d, w) -> {
                String n = input.getText().toString().trim();
                if (!n.isEmpty()) {
                    getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE)
                        .edit()
                        .putString("name_" + inst.id, n)
                        .apply();
                    refreshInstancesList();
                }
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private void promptDeleteInstanceWithWarning(final GameInstance inst) {
        new AlertDialog.Builder(this)
            .setTitle("Delete \"" + inst.name + "\"?")
            .setMessage("Warning: This action cannot be undone!\n\nDeleting this instance will permanently erase its game data, configuration, and all saved cities (" + inst.saveCount + " save files).")
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Delete Permanently", (d, w) -> {
                SyxGameImporter.deleteRecursive(inst.dir);
                SharedPreferences.Editor ed = getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE).edit();
                ed.remove("name_" + inst.id);
                ed.remove("res_" + inst.id);
                ed.remove("rmode_" + inst.id);
                ed.remove("easy_" + inst.id);
                ed.apply();
                statusBanner.setText("Deleted instance: " + inst.name);
                refreshInstancesList();
            })
            .show();
    }

    private void showInstanceSettingsDialog(final GameInstance inst) {
        openInstanceSettingsPage(inst, 0);
    }

    private void openInstanceSettingsPage(final GameInstance inst, final int activeTab) {
        onLauncherSubPage = true;
        inGameOrEditor = false;
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_VISIBLE);
        getWindow().getDecorView().setBackgroundColor(COL_BG);

        final SharedPreferences prefs = getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE);
        int topSafeInset = getSystemBarHeight("status_bar_height", 32) + dp(8);
        int bottomSafeInset = getSystemBarHeight("navigation_bar_height", 48) + dp(10);

        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setBackgroundColor(COL_BG);
        page.setPadding(0, topSafeInset, 0, bottomSafeInset);

        // Top Bar: Back Button + Instance Title + Launch Button
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(16), dp(10), dp(16), dp(12));

        TextView backBtn = iconButton("←", 18);
        backBtn.setOnClickListener(v -> buildLauncherHomeUi());
        topBar.addView(backBtn);

        LinearLayout titleCol = new LinearLayout(this);
        titleCol.setOrientation(LinearLayout.VERTICAL);
        titleCol.setPadding(dp(14), 0, 0, 0);

        TextView titleTv = new TextView(this);
        titleTv.setText(inst.name);
        titleTv.setTextColor(COL_TEXT);
        titleTv.setTextSize(18);
        titleTv.setTypeface(Typeface.DEFAULT_BOLD);
        titleCol.addView(titleTv);

        TextView subTv = new TextView(this);
        subTv.setText("Instance Configuration & Performance Tuning");
        subTv.setTextColor(COL_ACCENT);
        subTv.setTextSize(11);
        titleCol.addView(subTv);

        topBar.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1.0f));

        Button playNow = actionButton("▶ Launch", 0xFF1E3A28);
        playNow.setTextColor(COL_ACCENT);
        playNow.setOnClickListener(v -> {
            List<GameInstance> refreshed = getAllInstances();
            for (GameInstance g : refreshed) {
                if (g.id.equals(inst.id)) {
                    if (g.installed) launchInstance(g);
                    else Toast.makeText(this, "Import PC Game .ZIP first", Toast.LENGTH_SHORT).show();
                    return;
                }
            }
        });
        topBar.addView(playNow, new LinearLayout.LayoutParams(-2, dp(38)));
        page.addView(topBar);

        // Category Tab Bar (List-Style Tabs: Video | Performance | FPS & HUD)
        LinearLayout tabRow = new LinearLayout(this);
        tabRow.setOrientation(LinearLayout.HORIZONTAL);
        tabRow.setPadding(dp(16), dp(4), dp(16), dp(12));

        String[] tabNames = {"🖥 Video", "⚡ Performance", "📊 FPS & HUD"};
        for (int i = 0; i < tabNames.length; i++) {
            final int tabIdx = i;
            boolean isSel = (activeTab == i);
            TextView tabTv = new TextView(this);
            tabTv.setText(tabNames[i]);
            tabTv.setGravity(Gravity.CENTER);
            tabTv.setTextSize(12);
            tabTv.setTypeface(Typeface.DEFAULT, isSel ? Typeface.BOLD : Typeface.NORMAL);
            tabTv.setTextColor(isSel ? 0xFF0A2412 : COL_TEXT);
            tabTv.setPadding(dp(10), dp(10), dp(10), dp(10));
            tabTv.setBackground(cardDrawable(isSel ? COL_ACCENT : COL_CARD, isSel ? COL_ACCENT : COL_CARD_STROKE, dp(12)));
            LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(0, -2, 1.0f);
            if (i > 0) tLp.leftMargin = dp(8);
            tabTv.setLayoutParams(tLp);
            tabTv.setOnClickListener(v -> openInstanceSettingsPage(inst, tabIdx));
            tabRow.addView(tabTv);
        }
        page.addView(tabRow);

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(16), dp(4), dp(16), dp(24));

        int curRes = prefs.getInt("res_" + inst.id, 768);
        int curMode = prefs.getInt("rmode_" + inst.id, 1);
        String curFilter = prefs.getString("filter_" + inst.id, "linear");
        String curPreset = prefs.getString("preset_" + inst.id, "PC Original (Full Quality)");
        String curTexComp = prefs.getString("texcomp_" + inst.id, "high");
        boolean curFbo16 = prefs.getBoolean("fbo16_" + inst.id, false);
        String curLightQ = prefs.getString("light_q_" + inst.id, "full");
        String curShadowQ = prefs.getString("shadow_q_" + inst.id, "full");
        int curParticleD = prefs.getInt("particle_d_" + inst.id, 100);
        String curDisplaceQ = prefs.getString("displace_q_" + inst.id, "full");
        boolean curLowRam = prefs.getBoolean("lowram_" + inst.id, true);
        boolean curShowFps = prefs.getBoolean("show_fps", true);
        int curFpsLimit = prefs.getInt("fpslimit_" + inst.id, 60);
        boolean curEasyFont = prefs.getBoolean("easy_" + inst.id, false);

        if (activeTab == 0) {
            // VIDEO TAB
            addSettingsSectionHeader(content, "Quick Graphics Preset", "Scales visual workload without removing game features (Main Menu always stays full quality)");
            addSettingChoiceRow(content, "Overall Quality Preset", "Current: " + curPreset,
                new String[]{
                    "Ultra Low-End (480p • Compact Lights & 25% Particles • 16-bit)",
                    "Low-End (540p • Reduced Lights, Shadows & 50% Particles • 16-bit)",
                    "Balanced (648p • Reduced Lights & Shadows • Balanced Textures)",
                    "High (720p • Full Lights & Shadows • Balanced Textures)",
                    "PC Original (Default • 768p Full 32-bit Quality)"
                },
                w -> {
                    SharedPreferences.Editor ed = prefs.edit();
                    if (w == 0) {
                        ed.putString("preset_" + inst.id, "Ultra Low-End");
                        ed.putInt("res_" + inst.id, 480);
                        ed.putInt("rmode_" + inst.id, 0);
                        ed.putString("texcomp_" + inst.id, "low");
                        ed.putBoolean("fbo16_" + inst.id, true);
                        ed.putString("light_q_" + inst.id, "compact");
                        ed.putString("shadow_q_" + inst.id, "light");
                        ed.putInt("particle_d_" + inst.id, 25);
                        ed.putString("displace_q_" + inst.id, "reduced");
                    } else if (w == 1) {
                        ed.putString("preset_" + inst.id, "Low-End");
                        ed.putInt("res_" + inst.id, 540);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "low");
                        ed.putBoolean("fbo16_" + inst.id, true);
                        ed.putString("light_q_" + inst.id, "reduced");
                        ed.putString("shadow_q_" + inst.id, "reduced");
                        ed.putInt("particle_d_" + inst.id, 50);
                        ed.putString("displace_q_" + inst.id, "reduced");
                    } else if (w == 2) {
                        ed.putString("preset_" + inst.id, "Balanced");
                        ed.putInt("res_" + inst.id, 648);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "medium");
                        ed.putBoolean("fbo16_" + inst.id, false);
                        ed.putString("light_q_" + inst.id, "reduced");
                        ed.putString("shadow_q_" + inst.id, "reduced");
                        ed.putInt("particle_d_" + inst.id, 50);
                        ed.putString("displace_q_" + inst.id, "full");
                    } else if (w == 3) {
                        ed.putString("preset_" + inst.id, "High");
                        ed.putInt("res_" + inst.id, 720);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "medium");
                        ed.putBoolean("fbo16_" + inst.id, false);
                        ed.putString("light_q_" + inst.id, "full");
                        ed.putString("shadow_q_" + inst.id, "full");
                        ed.putInt("particle_d_" + inst.id, 100);
                        ed.putString("displace_q_" + inst.id, "full");
                    } else {
                        ed.putString("preset_" + inst.id, "PC Original (Full Quality)");
                        ed.putInt("res_" + inst.id, 768);
                        ed.putInt("rmode_" + inst.id, 1);
                        ed.putString("texcomp_" + inst.id, "high");
                        ed.putBoolean("fbo16_" + inst.id, false);
                        ed.putString("light_q_" + inst.id, "full");
                        ed.putString("shadow_q_" + inst.id, "full");
                        ed.putInt("particle_d_" + inst.id, 100);
                        ed.putString("displace_q_" + inst.id, "full");
                    }
                    ed.apply();
                    openInstanceSettingsPage(inst, 0);
                });

            addSettingsSectionHeader(content, "Display & Rendering Pipeline", "Adjust internal render resolution and scaling filter");
            addSettingChoiceRow(content, "Internal Resolution", curRes + "p",
                new String[]{
                    "480p (Ultra Low-End)",
                    "540p (Low-End Fast FPS)",
                    "648p (Balanced)",
                    "720p (HD)",
                    "768p (PC Default)",
                    "864p (Sharp)",
                    "960p (High Detail)",
                    "1080p (Ultra)"
                },
                w -> {
                    int[] heights = {480, 540, 648, 720, 768, 864, 960, 1080};
                    prefs.edit().putInt("res_" + inst.id, heights[w]).apply();
                    openInstanceSettingsPage(inst, 0);
                });

            addSettingChoiceRow(content, "Rendering Engine",
                curMode == 1 ? "Deferred Lighting (PC Standard)" : "Deferred Lite (Compact Lights + 16-bit Buffer)",
                new String[]{
                    "Deferred Lighting (PC Standard)",
                    "Deferred Lite (Compact Lights + 16-bit Buffer)"
                },
                w -> {
                    prefs.edit().putInt("rmode_" + inst.id, w == 0 ? 1 : 0).apply();
                    openInstanceSettingsPage(inst, 0);
                });

            addSettingChoiceRow(content, "Upscaling Filter",
                "nearest".equals(curFilter) ? "Nearest (Crisp Pixel Art)" : "Linear (Smooth Scaling)",
                new String[]{"Linear (Smooth Scaling)", "Nearest (Crisp Pixel Art)"},
                w -> {
                    prefs.edit().putString("filter_" + inst.id, w == 0 ? "linear" : "nearest").apply();
                    openInstanceSettingsPage(inst, 0);
                });

        } else if (activeTab == 1) {
            // PERFORMANCE TAB
            addSettingsSectionHeader(content, "Turnip / Custom GPU Driver (Adreno)", "Load custom Turnip libvulkan_freedreno.so or AdrenoTools .zip per instance (Default: None)");
            final List<TurnipDriverManager.DriverInfo> installedDrivers = TurnipDriverManager.listInstalledDrivers(this);
            String curDriverLabel = TurnipDriverManager.getInstanceDriverLabel(this, prefs, inst.id);
            String[] driverOpts = new String[installedDrivers.size() + 2];
            driverOpts[0] = "None (System Default Driver)";
            for (int i = 0; i < installedDrivers.size(); i++) {
                driverOpts[i + 1] = "🟣 " + installedDrivers.get(i).displayTitle();
            }
            driverOpts[installedDrivers.size() + 1] = "＋ Import Turnip Driver (.so / .zip)...";

            addSettingChoiceRow(content, "Active Turnip GPU Driver", curDriverLabel, driverOpts, w -> {
                if (w == 0) {
                    prefs.edit().putString("driver_" + inst.id, TurnipDriverManager.DRIVER_NONE).apply();
                    openInstanceSettingsPage(inst, 1);
                } else if (w <= installedDrivers.size()) {
                    TurnipDriverManager.DriverInfo chosen = installedDrivers.get(w - 1);
                    prefs.edit().putString("driver_" + inst.id, chosen.id).apply();
                    openInstanceSettingsPage(inst, 1);
                } else {
                    pendingInstanceForDriver = inst;
                    openZipPicker(REQ_IMPORT_TURNIP_DRIVER);
                }
            });

            LinearLayout driverBtnRow = new LinearLayout(this);
            driverBtnRow.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout.LayoutParams dbRowLp = new LinearLayout.LayoutParams(-1, -2);
            dbRowLp.bottomMargin = dp(10);
            driverBtnRow.setLayoutParams(dbRowLp);

            Button importDrvBtn = actionButton("＋ Import .so / .zip", 0xFF213329);
            importDrvBtn.setOnClickListener(v -> {
                pendingInstanceForDriver = inst;
                openZipPicker(REQ_IMPORT_TURNIP_DRIVER);
            });
            driverBtnRow.addView(importDrvBtn, new LinearLayout.LayoutParams(0, dp(40), 1.0f));

            Button dlDrvBtn = actionButton("⬇ Download Turnip", 0xFF213329);
            LinearLayout.LayoutParams dlLp = new LinearLayout.LayoutParams(0, dp(40), 1.0f);
            dlLp.leftMargin = dp(8);
            dlDrvBtn.setLayoutParams(dlLp);
            dlDrvBtn.setOnClickListener(v -> {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(TurnipDriverManager.DOWNLOAD_URL)));
                } catch (Exception e) {
                    Toast.makeText(this, "Could not open browser", Toast.LENGTH_SHORT).show();
                }
            });
            driverBtnRow.addView(dlDrvBtn);
            content.addView(driverBtnRow);

            if (!installedDrivers.isEmpty()) {
                String[] delItems = new String[installedDrivers.size()];
                for (int i = 0; i < installedDrivers.size(); i++) {
                    delItems[i] = "🗑 Delete " + installedDrivers.get(i).displayTitle();
                }
                addSettingChoiceRow(content, "Manage Installed Drivers", installedDrivers.size() + " custom driver(s) installed", delItems, w -> {
                    TurnipDriverManager.DriverInfo toDel = installedDrivers.get(w);
                    TurnipDriverManager.deleteDriver(this, toDel.id);
                    if (toDel.id.equals(prefs.getString("driver_" + inst.id, "none"))) {
                        prefs.edit().putString("driver_" + inst.id, TurnipDriverManager.DRIVER_NONE).apply();
                    }
                    Toast.makeText(this, "Deleted driver: " + toDel.name, Toast.LENGTH_SHORT).show();
                    openInstanceSettingsPage(inst, 1);
                });
            }

            addSettingsSectionHeader(content, "GPU & In-Game Reduction Tuning", "Lossless instanced sprites & dual FBOs are always active. Settings below reduce workload in-game only (Main Menu stays 100% original).");

            String tcLabel = "low".equals(curTexComp) ? "Compact (16-bit RGBA4 All - Fastest)"
                : ("medium".equals(curTexComp) ? "Balanced (32-bit Diffuse + 16-bit Normals)" : "PC Original (32-bit RGBA8 All)");
            addSettingChoiceRow(content, "Texture Bandwidth (VRAM)", tcLabel,
                new String[]{
                    "PC Original (32-bit RGBA8 All)",
                    "Balanced (32-bit Diffuse + 16-bit Normals)",
                    "Compact (16-bit RGBA4 All - Fastest Low-End)"
                },
                w -> {
                    String[] vals = {"high", "medium", "low"};
                    prefs.edit().putString("texcomp_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            addSettingToggleRow(content, "16-bit Lightmap Buffer (RGB565)",
                curFbo16 ? "ON (50% Less Lighting Bandwidth • Keeps All Lights)" : "OFF (Full 32-bit RGBA8 PC Color)",
                curFbo16,
                () -> {
                    prefs.edit().putBoolean("fbo16_" + inst.id, !curFbo16).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String lqLabel = "compact".equals(curLightQ) ? "Compact (55% Radius • ~70% Less Overdraw)"
                : ("reduced".equals(curLightQ) ? "Reduced (74% Radius • ~45% Less Overdraw)" : "Full (100% PC Original Glow)");
            addSettingChoiceRow(content, "Torch & Point Light Radius", lqLabel,
                new String[]{
                    "Full (100% PC Original Torch Glow)",
                    "Reduced (74% Radius • Keeps Every Torch Lit)",
                    "Compact (55% Radius • Max FPS, Keeps Every Torch Lit)"
                },
                w -> {
                    String[] vals = {"full", "reduced", "compact"};
                    prefs.edit().putString("light_q_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String sqLabel = "light".equals(curShadowQ) ? "Major Objects Only (Buildings, Walls, Trees)"
                : ("reduced".equals(curShadowQ) ? "Reduced (Skips Tiny Micro-Shadows)" : "Full (All PC Shadows)");
            addSettingChoiceRow(content, "Shadow Detail", sqLabel,
                new String[]{
                    "Full (All PC Shadows)",
                    "Reduced (Skips Tiny Micro-Shadows)",
                    "Major Objects Only (Buildings, Walls, Trees)"
                },
                w -> {
                    String[] vals = {"full", "reduced", "light"};
                    prefs.edit().putString("shadow_q_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String pdLabel = curParticleD <= 25 ? "25% Density (Light Atmosphere)"
                : (curParticleD <= 50 ? "50% Density (Balanced)" : "100% Density (Full PC Weather & Sparks)");
            addSettingChoiceRow(content, "Weather & Spark Particle Density", pdLabel,
                new String[]{
                    "100% Density (Full PC Weather & Sparks)",
                    "50% Density (Half Particles • Smooth Storms)",
                    "25% Density (Light Atmosphere • Low-End Boost)"
                },
                w -> {
                    int[] vals = {100, 50, 25};
                    prefs.edit().putInt("particle_d_" + inst.id, vals[w]).apply();
                    openInstanceSettingsPage(inst, 1);
                });

            String dqLabel = "reduced".equals(curDisplaceQ) ? "Reduced (Keeps Rivers & Fire, Skips Tiny Ripples)"
                : "Full (All Water & Heat Shimmer)";
            addSettingChoiceRow(content, "Water & Heat Shimmer", dqLabel,
                new String[]{
                    "Full (All Water & Heat Shimmer)",
                    "Reduced (Keeps Rivers & Fire, Skips Tiny Ripples)"
                },
                w -> {
                    prefs.edit().putString("displace_q_" + inst.id, w == 0 ? "full" : "reduced").apply();
                    openInstanceSettingsPage(inst, 1);
                });

            addSettingsSectionHeader(content, "Memory & Pathfinding", "Prevents crashes on low-RAM devices");
            addSettingToggleRow(content, "Low-RAM Safe Mode",
                curLowRam ? "ON (Conservative memory cleanup active)" : "OFF (Keep all pathfinder buffers in RAM)",
                curLowRam,
                () -> {
                    prefs.edit().putBoolean("lowram_" + inst.id, !curLowRam).apply();
                    openInstanceSettingsPage(inst, 1);
                });

        } else {
            // FPS & HUD TAB
            addSettingsSectionHeader(content, "Framerate & Overlay", "Configure on-screen FPS counter and framerate cap");

            addSettingToggleRow(content, "Show On-Screen FPS Counter",
                curShowFps ? "ON (Displayed in top-left corner during gameplay)" : "OFF (Hidden)",
                curShowFps,
                () -> {
                    prefs.edit().putBoolean("show_fps", !curShowFps).apply();
                    openInstanceSettingsPage(inst, 2);
                });

            addSettingChoiceRow(content, "FPS Limit",
                curFpsLimit >= 120 ? "120 FPS (Unlimited)" : (curFpsLimit + " FPS"),
                new String[]{
                    "30 FPS (Battery Saver / Coolest)",
                    "45 FPS (Smooth Balanced)",
                    "60 FPS (Standard)",
                    "90 FPS (High Refresh)",
                    "120 FPS (Unlimited)"
                },
                w -> {
                    int[] caps = {30, 45, 60, 90, 120};
                    prefs.edit().putInt("fpslimit_" + inst.id, caps[w]).apply();
                    openInstanceSettingsPage(inst, 2);
                });

            int curTouchClickMode = prefs.getInt("touch_click_mode", 0);
            String tcmLabel = curTouchClickMode == 0
                ? "Direct Click & Drag (Default)"
                : (curTouchClickMode == 1
                    ? "Tap to Click, Drag Moves Cursor (Stops M1 Spam)"
                    : "Move Cursor Only (Use L-CLK / Mouse Stick to Click)");
            addSettingsSectionHeader(content, "Touchscreen & Cursor Controls", "Prevent accidental clicking while dragging cursor to place furniture or buildings");
            addSettingChoiceRow(content, "Touchscreen Drag & Click Mode", tcmLabel,
                new String[]{
                    "Direct Click & Drag (Default)",
                    "Tap to Click, Drag Moves Cursor (Stops M1 Spam on Drag)",
                    "Move Cursor Only (Use L-CLK / Mouse Joystick to Click)"
                },
                w -> {
                    prefs.edit().putInt("touch_click_mode", w).apply();
                    openInstanceSettingsPage(inst, 2);
                });

            int curMouseSens = Math.max(0, Math.min(3, prefs.getInt("mouse_pad_sens", 1)));
            String[] sensLabels = {"Slow (Precise)", "Normal (Default)", "Fast", "Ultra"};
            addSettingChoiceRow(content, "Mouse Pad Sensitivity", sensLabels[curMouseSens],
                sensLabels,
                w -> {
                    prefs.edit().putInt("mouse_pad_sens", w).apply();
                    openInstanceSettingsPage(inst, 2);
                });

            boolean curExtAutoHide = prefs.getBoolean("ext_autohide_hud", true);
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

            boolean curGpEnabled = GamepadManager.isEnabled(this);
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
            int curTgScrollMode = Math.max(0, Math.min(1, prefs.getInt("tg_map_scroll_mode", 0)));
            int curTgPanSens = Math.max(0, Math.min(2, prefs.getInt("tg_pan_sens", 1)));
            boolean curTgTwoFinger = prefs.getBoolean("tg_two_finger", true);
            boolean curTgLongPress = prefs.getBoolean("tg_long_press_rclick", true);
            boolean curTgHideHud = prefs.getBoolean("tg_hide_hud", false);

            addSettingsSectionHeader(content, "Screen Touch Gestures (Optional Full-Screen Controls)", "Enable or disable screen gestures: 1-finger or 2-finger map pan, pinch zoom, 2-finger pause & speed");
            addSettingToggleRow(content, "Enable Screen Touch Gestures",
                curTgEnabled ? "ON (Smart touch gestures active on screen)" : "OFF (Standard SyxDroid touch behavior)",
                curTgEnabled,
                () -> {
                    prefs.edit().putBoolean("tg_enabled", !curTgEnabled).apply();
                    openInstanceSettingsPage(inst, 2);
                });
            if (curTgEnabled) {
                String[] scrollModeLabels = {
                    "1-Finger Map Drag (Double-Tap & Drag to Place)",
                    "2-Finger Map Drag (1-Finger Free for Click & Drag)",
                    "Disabled (No Gesture Map Scroll)"
                };
                int scrollModeUiIdx = !curTgMapDrag ? 2 : curTgScrollMode;
                addSettingChoiceRow(content, "Map Scroll Gesture Mode", scrollModeLabels[scrollModeUiIdx],
                    scrollModeLabels,
                    w -> {
                        if (w == 2) {
                            prefs.edit().putBoolean("tg_map_drag", false).apply();
                        } else {
                            prefs.edit().putBoolean("tg_map_drag", true).putInt("tg_map_scroll_mode", w).apply();
                        }
                        openInstanceSettingsPage(inst, 2);
                    });
                String[] panSensLabels = {"Slow (Precise Camera)", "Normal (Default)", "Fast (Quick Glide)"};
                addSettingChoiceRow(content, "Map Scroll Sensitivity", panSensLabels[curTgPanSens],
                    panSensLabels,
                    w -> {
                        prefs.edit().putInt("tg_pan_sens", w).apply();
                        openInstanceSettingsPage(inst, 2);
                    });
                addSettingToggleRow(content, "2-Finger Pause & Speed Gestures",
                    curTgTwoFinger ? "ON (2-Finger Tap = Silent Pause; 3-Finger Tap = Speed)" : "OFF (Pinch zoom only)",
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

            addSettingsSectionHeader(content, "Interface & Fonts", "Text readability options");
            addSettingToggleRow(content, "Easy Font Mode",
                curEasyFont ? "ON (High-readability font)" : "OFF (Default pixel font)",
                curEasyFont,
                () -> {
                    prefs.edit().putBoolean("easy_" + inst.id, !curEasyFont).apply();
                    openInstanceSettingsPage(inst, 2);
                });
        }

        scroll.addView(content, new ScrollView.LayoutParams(-1, -2));
        page.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1.0f));
        setContentView(page);
    }

    private void addSettingsSectionHeader(LinearLayout parent, String title, String subtitle) {
        TextView tv = new TextView(this);
        tv.setText(title);
        tv.setTextColor(COL_ACCENT);
        tv.setTextSize(13);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setPadding(dp(4), dp(10), dp(4), dp(2));
        parent.addView(tv);

        TextView sub = new TextView(this);
        sub.setText(subtitle);
        sub.setTextColor(COL_MUTED);
        sub.setTextSize(11);
        sub.setPadding(dp(4), 0, dp(4), dp(8));
        parent.addView(sub);
    }

    private interface ChoiceCallback {
        void onChosen(int index);
    }

    private void addSettingChoiceRow(LinearLayout parent, String title, String currentVal, String[] options, ChoiceCallback cb) {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.HORIZONTAL);
        card.setGravity(Gravity.CENTER_VERTICAL);
        card.setPadding(dp(16), dp(14), dp(16), dp(14));
        card.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(14)));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(10);
        card.setLayoutParams(lp);

        LinearLayout left = new LinearLayout(this);
        left.setOrientation(LinearLayout.VERTICAL);

        TextView t = new TextView(this);
        t.setText(title);
        t.setTextColor(COL_TEXT);
        t.setTextSize(15);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        left.addView(t);

        TextView s = new TextView(this);
        s.setText(currentVal);
        s.setTextColor(COL_ACCENT);
        s.setTextSize(12);
        s.setPadding(0, dp(3), 0, 0);
        left.addView(s);

        card.addView(left, new LinearLayout.LayoutParams(0, -2, 1.0f));

        TextView chev = new TextView(this);
        chev.setText("Change ▾");
        chev.setTextColor(COL_MUTED);
        chev.setTextSize(12);
        card.addView(chev);

        card.setOnClickListener(v -> new AlertDialog.Builder(this)
            .setTitle(title)
            .setItems(options, (d, which) -> cb.onChosen(which))
            .setNegativeButton("Cancel", null)
            .show());

        parent.addView(card);
    }

    private void addSettingToggleRow(LinearLayout parent, String title, String subtitle, boolean enabled, Runnable onToggle) {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.HORIZONTAL);
        card.setGravity(Gravity.CENTER_VERTICAL);
        card.setPadding(dp(16), dp(14), dp(16), dp(14));
        card.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(14)));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(10);
        card.setLayoutParams(lp);

        LinearLayout left = new LinearLayout(this);
        left.setOrientation(LinearLayout.VERTICAL);

        TextView t = new TextView(this);
        t.setText(title);
        t.setTextColor(COL_TEXT);
        t.setTextSize(15);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        left.addView(t);

        TextView s = new TextView(this);
        s.setText(subtitle);
        s.setTextColor(COL_MUTED);
        s.setTextSize(11);
        s.setPadding(0, dp(3), dp(8), 0);
        left.addView(s);

        card.addView(left, new LinearLayout.LayoutParams(0, -2, 1.0f));

        TextView badge = new TextView(this);
        badge.setText(enabled ? "ON" : "OFF");
        badge.setTextColor(enabled ? 0xFF0A2412 : COL_TEXT);
        badge.setTextSize(11);
        badge.setTypeface(Typeface.DEFAULT_BOLD);
        badge.setPadding(dp(12), dp(6), dp(12), dp(6));
        badge.setBackground(cardDrawable(enabled ? COL_ACCENT : 0xFF28332D, 0, dp(10)));
        card.addView(badge);

        card.setOnClickListener(v -> onToggle.run());
        parent.addView(card);
    }

    private void promptInstanceForSaveManage() {
        final List<GameInstance> instances = getAllInstances();
        if (instances.size() == 1) {
            showSaveImportExportMenu(instances.get(0));
            return;
        }
        String[] names = new String[instances.size()];
        for (int i = 0; i < instances.size(); i++) {
            GameInstance g = instances.get(i);
            names[i] = g.name + " (" + g.saveCount + " saves)";
        }
        new AlertDialog.Builder(this)
            .setTitle("Which instance?")
            .setItems(names, (d, w) -> showSaveImportExportMenu(instances.get(w)))
            .setNegativeButton("Cancel", null)
            .show();
    }

    private void showSaveImportExportMenu(final GameInstance inst) {
        String[] items = {
            "📦 Import Saves Backup (.ZIP — All Saves at Once)",
            "⬇ Import Save File(s) (.save or .ZIP — Multi-Select)",
            "⬆ Export Single Save (.save)",
            "🗜 Export All Saves as Backup (.ZIP)"
        };
        new AlertDialog.Builder(this)
            .setTitle("Saves: " + inst.name)
            .setItems(items, (d, which) -> {
                targetInstanceDirForSave = inst.dir;
                if (which == 0) {
                    openSavePicker(REQ_IMPORT_SAVE, false);
                } else if (which == 1) {
                    openSavePicker(REQ_IMPORT_SAVE, true);
                } else if (which == 2) {
                    showExportSaveDialogForInstance(inst);
                } else if (which == 3) {
                    if (SyxGameImporter.listSaveFiles(inst.dir).isEmpty()) {
                        Toast.makeText(this, "No saves found in " + inst.name, Toast.LENGTH_SHORT).show();
                        return;
                    }
                    Intent create = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                    create.addCategory(Intent.CATEGORY_OPENABLE);
                    create.setType("application/zip");
                    create.putExtra(Intent.EXTRA_TITLE, inst.name.replaceAll("[^a-zA-Z0-9._-]+", "_") + "_saves.zip");
                    startActivityForResult(create, REQ_EXPORT_ALL_SAVES_ZIP);
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }

    private void showExportSaveDialogForInstance(final GameInstance inst) {
        final List<File> saves = SyxGameImporter.listSaveFiles(inst.dir);
        if (saves.isEmpty()) {
            Toast.makeText(this, "No .save files found in " + inst.name, Toast.LENGTH_SHORT).show();
            return;
        }
        String[] items = new String[saves.size() + 1];
        items[0] = "📦 Export ALL Saves as .ZIP (" + saves.size() + " files)";
        for (int i = 0; i < saves.size(); i++) {
            items[i + 1] = "💾 " + saves.get(i).getName();
        }
        new AlertDialog.Builder(this)
            .setTitle("Export Save • " + inst.name)
            .setItems(items, (d, w) -> {
                if (w == 0) {
                    targetInstanceDirForSave = inst.dir;
                    Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                    intent.addCategory(Intent.CATEGORY_OPENABLE);
                    intent.setType("application/zip");
                    intent.putExtra(Intent.EXTRA_TITLE, inst.name.replace(' ', '_') + "_Saves.zip");
                    startActivityForResult(intent, REQ_EXPORT_ALL_SAVES_ZIP);
                } else {
                    pendingSingleSaveToExport = saves.get(w - 1);
                    Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                    intent.addCategory(Intent.CATEGORY_OPENABLE);
                    intent.setType("application/octet-stream");
                    intent.putExtra(Intent.EXTRA_TITLE, pendingSingleSaveToExport.getName());
                    startActivityForResult(intent, REQ_EXPORT_SINGLE_SAVE);
                }
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private void openControlsEditor() {
        inGameOrEditor = true;
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_FULLSCREEN |
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY |
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE |
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
        );
        File dummyRoot = new File(getFilesDir(), "syx-import");
        activeEngineView = new SyxEngineView(this, dummyRoot, true, this::buildLauncherHomeUi);
        setContentView(activeEngineView);
    }

    private void launchInstance(final GameInstance inst) {
        String v71Issue = SyxGameImporter.checkV71Compatibility(inst.dir);
        if (v71Issue != null) {
            showVersionMismatchDialog(inst.dir, v71Issue, inst);
            return;
        }
        launchInstanceInternal(inst);
    }

    private void showVersionMismatchDialog(final File instDir, String reason, final GameInstance optionalInst) {
        AlertDialog.Builder b = new AlertDialog.Builder(this)
            .setTitle("Incompatible Songs of Syx Version")
            .setMessage("SyxDroid v1.0.6 runs on the Songs of Syx V71 (0.71.x) engine.\n\n"
                + reason + "\n\n"
                + "Older PC versions (V66–V70 or the older Steam Demo) do not include the required V71 files. Please import a Songs of Syx V71 PC .ZIP archive.")
            .setPositiveButton("Import V71 .ZIP", (d, w) -> {
                targetInstanceDirForZip = instDir;
                openZipPicker(REQ_IMPORT_GAME_ZIP);
            })
            .setNegativeButton("Close", null);
        if (optionalInst != null) {
            b.setNeutralButton("Try Anyway", (d, w) -> launchInstanceInternal(optionalInst));
        }
        b.show();
    }

    private void launchInstanceInternal(GameInstance inst) {
        inGameOrEditor = true;
        SharedPreferences prefs = getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE);
        System.setProperty("syx.root", inst.dir.getAbsolutePath());
        System.setProperty("syx.mods", ModManager.getActiveModsProperty(this, inst.id, inst.dir));
        System.setProperty("syx.res.height", String.valueOf(inst.resHeight));
        System.setProperty("syx.rendermode", String.valueOf(inst.renderMode));
        System.setProperty("syx.easyfont", inst.easyFont ? "1" : "0");
        System.setProperty("syx.filter", prefs.getString("filter_" + inst.id, "linear"));
        System.setProperty("syx.tex.compress", prefs.getString("texcomp_" + inst.id, "high"));
        System.setProperty("syx.fbo16", prefs.getBoolean("fbo16_" + inst.id, false) ? "1" : "0");
        System.setProperty("syx.light.quality", prefs.getString("light_q_" + inst.id, "full"));
        System.setProperty("syx.shadow.quality", prefs.getString("shadow_q_" + inst.id, "full"));
        System.setProperty("syx.particle.density", String.valueOf(prefs.getInt("particle_d_" + inst.id, 100)));
        System.setProperty("syx.displace.quality", prefs.getString("displace_q_" + inst.id, "full"));
        System.setProperty("syx.lowram", prefs.getBoolean("lowram_" + inst.id, true) ? "1" : "0");
        System.setProperty("syx.fps.limit", String.valueOf(prefs.getInt("fpslimit_" + inst.id, 60)));
        String drvId = prefs.getString("driver_" + inst.id, TurnipDriverManager.DRIVER_NONE);
        TurnipDriverManager.activateDriverForInstance(this, drvId);

        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        getWindow().getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_FULLSCREEN |
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY |
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE |
            View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
        );
        getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        activeEngineView = new SyxEngineView(this, inst.dir, false, null);
        setContentView(activeEngineView);
        activeEngineView.requestFocus();
    }

    private void showCreditsAndAboutDialog() {
        String credits = "SyxDroid v1.0.6\n"
            + "Native Songs of Syx Android Launcher & Port\n\n"
            + "⚠️ Requirement:\n"
            + "SyxDroid does NOT come with Songs of Syx game files. You must provide your own legitimate PC Songs of Syx .zip archive.\n\n"
            + "👑 Creator & Lead Developer:\n"
            + "• SHAGAABI (github.com/shagaabi)\n\n"
            + "⚔ Original Game & Snake2D Engine:\n"
            + "• Jakob de Laval (Gamatron AB) — Songs of Syx\n\n"
            + "🛠 Native Android Porting Layer:\n"
            + "• OpenGL ES 3.2 GLSL Shader Translator (MRT + Geometry Shaders)\n"
            + "• Android SoundPool & MediaPlayer Audio Bridge\n"
            + "• Android BitmapFactory & NIO Virtual Filesystem Bridge\n"
            + "• UI & Control Editor inspired by RimDroid / Zomdroid";

        new AlertDialog.Builder(this)
            .setTitle("About & Credits")
            .setMessage(credits)
            .setNeutralButton("Join r/SyxDroid Reddit", (d, w) -> openOfficialReddit())
            .setPositiveButton("Close", null)
            .show();
    }

    private void openZipPicker(int reqCode) {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("*/*");
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        try {
            startActivityForResult(i, reqCode);
        } catch (Exception e) {
            statusBanner.setText("Picker error: " + e.getMessage());
        }
    }

    private void openSavePicker(int reqCode, boolean allowMultiple) {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("*/*");
        if (allowMultiple) {
            i.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
        }
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        try {
            startActivityForResult(i, reqCode);
        } catch (Exception e) {
            Toast.makeText(this, "Picker error: " + e.getMessage(), Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (resultCode != RESULT_OK || data == null) return;
        if (requestCode == REQ_IMPORT_SAVE) {
            final List<Uri> pickedUris = new ArrayList<>();
            if (data.getClipData() != null) {
                for (int i = 0; i < data.getClipData().getItemCount(); i++) {
                    Uri u = data.getClipData().getItemAt(i).getUri();
                    if (u != null) pickedUris.add(u);
                }
            } else if (data.getData() != null) {
                pickedUris.add(data.getData());
            }
            if (pickedUris.isEmpty()) return;
            final File destDir = targetInstanceDirForSave != null ? targetInstanceDirForSave : new File(getFilesDir(), "syx-import");
            Toast.makeText(this, "Importing saves...", Toast.LENGTH_SHORT).show();
            io.execute(() -> {
                try {
                    String lastMsg = "";
                    int okFiles = 0;
                    for (Uri u : pickedUris) {
                        lastMsg = SyxGameImporter.importSaveFromUri(this, u, queryFileName(u), destDir);
                        okFiles++;
                    }
                    final String summary = (okFiles == 1) ? lastMsg : ("Imported " + okFiles + " selected save files/archives.");
                    runOnUiThread(() -> {
                        if (statusBanner != null) statusBanner.setText(summary);
                        Toast.makeText(this, summary, Toast.LENGTH_LONG).show();
                        refreshInstancesList();
                    });
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "Save import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
            return;
        }
        if (data.getData() == null) return;
        final Uri uri = data.getData();
        final String fileName = queryFileName(uri);

        if (requestCode == REQ_IMPORT_MOD_ZIP) {
            final GameInstance targetInst = pendingInstanceForMod != null ? pendingInstanceForMod : getAllInstances().get(0);
            final Runnable doneCb = pendingModRefresh;
            Toast.makeText(this, "Importing mod " + fileName + "...", Toast.LENGTH_SHORT).show();
            io.execute(() -> {
                try {
                    final List<String> names = ModManager.importModZipFromUri(this, targetInst.id, targetInst.dir, uri, fileName);
                    runOnUiThread(() -> {
                        Toast.makeText(this, "Imported & enabled in " + targetInst.name + ": " + String.join(", ", names), Toast.LENGTH_LONG).show();
                        if (doneCb != null) doneCb.run();
                        else refreshInstancesList();
                    });
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "Mod import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
            return;
        }
        if (requestCode == REQ_IMPORT_TURNIP_DRIVER) {
            io.execute(() -> {
                try {
                    final TurnipDriverManager.DriverInfo info = TurnipDriverManager.importDriverFromUri(this, uri, fileName);
                    runOnUiThread(() -> {
                        if (pendingInstanceForDriver != null) {
                            getSharedPreferences("syxdroid_instances_v1", MODE_PRIVATE)
                                .edit()
                                .putString("driver_" + pendingInstanceForDriver.id, info.id)
                                .apply();
                            Toast.makeText(this, "Imported & enabled Turnip driver: " + info.displayTitle(), Toast.LENGTH_LONG).show();
                            openInstanceSettingsPage(pendingInstanceForDriver, 1);
                        } else {
                            Toast.makeText(this, "Imported Turnip driver: " + info.displayTitle(), Toast.LENGTH_LONG).show();
                        }
                    });
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "Driver import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
            return;
        }
        if (requestCode == REQ_IMPORT_GAME_ZIP) {
            final File destDir = targetInstanceDirForZip != null ? targetInstanceDirForZip : new File(getFilesDir(), "syx-import");
            statusBanner.setText("Importing " + fileName + "...");
            io.execute(() -> {
                try {
                    SyxGameImporter.Report rep = SyxGameImporter.importZipToDir(
                        this, uri, destDir, msg -> runOnUiThread(() -> statusBanner.setText(msg))
                    );
                    final String v71Warn = SyxGameImporter.checkV71Compatibility(destDir);
                    runOnUiThread(() -> {
                        statusBanner.setText(v71Warn != null ? "⚠ Incompatible game version (Needs Songs of Syx V71)" : rep.summary);
                        refreshInstancesList();
                        if (v71Warn != null) {
                            showVersionMismatchDialog(destDir, v71Warn, null);
                        }
                    });
                } catch (Exception e) {
                    runOnUiThread(() -> {
                        statusBanner.setText("Import error: " + e.getMessage());
                        refreshInstancesList();
                    });
                }
            });
        } else if (requestCode == REQ_IMPORT_SAVE) {
            final File destDir = targetInstanceDirForSave != null ? targetInstanceDirForSave : new File(getFilesDir(), "syx-import");
            io.execute(() -> {
                try {
                    final String msg = SyxGameImporter.importSaveFromUri(this, uri, fileName, destDir);
                    runOnUiThread(() -> {
                        statusBanner.setText(msg);
                        Toast.makeText(this, msg, Toast.LENGTH_LONG).show();
                        refreshInstancesList();
                    });
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "Save import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
        } else if (requestCode == REQ_EXPORT_SINGLE_SAVE && pendingSingleSaveToExport != null) {
            final File saveFile = pendingSingleSaveToExport;
            io.execute(() -> {
                try {
                    SyxGameImporter.exportSaveToUri(this, saveFile, uri);
                    runOnUiThread(() -> Toast.makeText(this, "Exported save: " + saveFile.getName(), Toast.LENGTH_LONG).show());
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "Export failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
        } else if (requestCode == REQ_EXPORT_ALL_SAVES_ZIP && targetInstanceDirForSave != null) {
            final File instDir = targetInstanceDirForSave;
            io.execute(() -> {
                try {
                    final int count = SyxGameImporter.exportAllSavesZipToUri(this, instDir, uri);
                    runOnUiThread(() -> Toast.makeText(this, "Exported " + count + " saves to ZIP!", Toast.LENGTH_LONG).show());
                } catch (Exception e) {
                    runOnUiThread(() -> Toast.makeText(this, "ZIP export failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                }
            });
        }
    }

    private TextView iconButton(String symbol, int textSizeSp) {
        TextView tv = new TextView(this);
        tv.setText(symbol);
        tv.setTextColor(COL_TEXT);
        tv.setTextSize(textSizeSp);
        tv.setGravity(Gravity.CENTER);
        tv.setLayoutParams(new LinearLayout.LayoutParams(dp(40), dp(40)));
        tv.setBackground(cardDrawable(0xFF1A241E, COL_CARD_STROKE, dp(20)));
        return tv;
    }

    private Button actionButton(String text, int bgColor) {
        Button b = new Button(this);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextColor(COL_TEXT);
        b.setTextSize(12);
        b.setBackground(cardDrawable(bgColor, COL_CARD_STROKE, dp(12)));
        return b;
    }

    private static GradientDrawable cardDrawable(int fill, int stroke, int radiusPx) {
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(fill);
        gd.setCornerRadius(radiusPx);
        if (stroke != 0) gd.setStroke(2, stroke);
        return gd;
    }

    private String queryFileName(Uri uri) {
        try (Cursor c = getContentResolver().query(uri, null, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                int idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (idx >= 0) return c.getString(idx);
            }
        } catch (Exception ignored) {}
        return "file";
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (inGameOrEditor && activeEngineView != null && !activeEngineView.isControlsEditMode()) {
            if (activeEngineView.handleExternalKeyEvent(event)) {
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }

    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (inGameOrEditor && activeEngineView != null && !activeEngineView.isControlsEditMode()) {
            if (activeEngineView.handleExternalGenericMotionEvent(event)) {
                return true;
            }
        }
        return super.dispatchGenericMotionEvent(event);
    }

    @Override
    public void onBackPressed() {
        if (inGameOrEditor) return;
        if (drawerOpen) {
            closeNavigationDrawer();
            return;
        }
        if (onLauncherSubPage) {
            buildLauncherHomeUi();
            return;
        }
        super.onBackPressed();
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        io.shutdown();
    }
}

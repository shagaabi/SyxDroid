package com.syx.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.atomic.AtomicBoolean;

public final class ModsScreenHelper {
    private static final int COL_BG = 0xFF0E1210;
    private static final int COL_CARD = 0xFF171F1B;
    private static final int COL_CARD_STROKE = 0xFF283830;
    private static final int COL_ACCENT = 0xFF5CE67C;
    private static final int COL_TEXT = 0xFFE8F0EC;
    private static final int COL_MUTED = 0xFF8FA398;

    public interface Host {
        List<MainActivity.GameInstance> getInstances();
        ExecutorService getIoExecutor();
        void onBackHome();
        void requestPickModZip(MainActivity.GameInstance targetInst, Runnable onImported);
        void onSteamGameZipDownloaded(File localZipFile, String displayLabel);
    }

    private static int dp(Context ctx, int v) {
        return Math.round(v * ctx.getResources().getDisplayMetrics().density);
    }

    private static GradientDrawable cardDrawable(int fill, int stroke, int radiusPx) {
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(fill);
        gd.setCornerRadius(radiusPx);
        if (stroke != 0) gd.setStroke(2, stroke);
        return gd;
    }

    // initialTab: 0 = Game (Steam Login), 1 = Steam Workshop, 2 = Instance Mods
    public static void openModsPage(final Activity act, final Host host, final String initialInstId, final int initialTab, int topSafeInset, int bottomSafeInset) {
        final List<MainActivity.GameInstance> instances = host.getInstances();
        MainActivity.GameInstance found = instances.isEmpty() ? null : instances.get(0);
        if (initialInstId != null) {
            for (MainActivity.GameInstance gi : instances) {
                if (initialInstId.equals(gi.id)) {
                    found = gi;
                    break;
                }
            }
        }
        final MainActivity.GameInstance[] currentInst = new MainActivity.GameInstance[]{found};
        final int[] currentTab = new int[]{Math.max(0, Math.min(2, initialTab))};

        LinearLayout page = new LinearLayout(act);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setBackgroundColor(COL_BG);
        page.setPadding(0, topSafeInset, 0, bottomSafeInset);

        // Top Bar
        LinearLayout topBar = new LinearLayout(act);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(act, 14), dp(act, 8), dp(act, 14), dp(act, 10));

        TextView backBtn = new TextView(act);
        backBtn.setText("←");
        backBtn.setTextColor(COL_TEXT);
        backBtn.setTextSize(20);
        backBtn.setGravity(Gravity.CENTER);
        backBtn.setLayoutParams(new LinearLayout.LayoutParams(dp(act, 40), dp(act, 40)));
        backBtn.setBackground(cardDrawable(0xFF1A241E, COL_CARD_STROKE, dp(act, 20)));
        backBtn.setOnClickListener(v -> host.onBackHome());
        topBar.addView(backBtn);

        LinearLayout titleCol = new LinearLayout(act);
        titleCol.setOrientation(LinearLayout.VERTICAL);
        titleCol.setPadding(dp(act, 12), 0, 0, 0);

        TextView titleTv = new TextView(act);
        titleTv.setText("Steam");
        titleTv.setTextColor(COL_TEXT);
        titleTv.setTextSize(19);
        titleTv.setTypeface(Typeface.DEFAULT_BOLD);
        titleCol.addView(titleTv);

        TextView subTv = new TextView(act);
        subTv.setText("Download Songs of Syx, Steam Workshop & Mods");
        subTv.setTextColor(COL_MUTED);
        subTv.setTextSize(11);
        titleCol.addView(subTv);

        topBar.addView(titleCol, new LinearLayout.LayoutParams(0, -2, 1.0f));

        TextView helpBtn = new TextView(act);
        helpBtn.setText("?");
        helpBtn.setTextColor(COL_TEXT);
        helpBtn.setTextSize(16);
        helpBtn.setGravity(Gravity.CENTER);
        helpBtn.setLayoutParams(new LinearLayout.LayoutParams(dp(act, 38), dp(act, 38)));
        helpBtn.setBackground(cardDrawable(0xFF1A241E, COL_CARD_STROKE, dp(act, 19)));
        helpBtn.setOnClickListener(v -> new AlertDialog.Builder(act)
            .setTitle("How the Steam Hub Works")
            .setMessage("1. Game Tab (One-Time Steam Login):\nSign into the Steam account that owns Songs of Syx (AppID 1162750). Approve via Steam Mobile App or enter your Steam Guard code to download the supported V71 build as a .ZIP directly into Download/SyxDroid/. Login details are never stored.\n\n"
                + "2. Workshop Tab (Anonymous):\nPaste any Songs of Syx Workshop link or ID to download mods anonymously without logging in.\n\n"
                + "3. Mods Tab:\nImport mod .ZIPs into any game instance, toggle mods ON/OFF, and adjust load order with ▲ / ▼.")
            .setPositiveButton("Got it", null)
            .show());
        topBar.addView(helpBtn);
        page.addView(topBar);

        // Three-Tab Pill Switcher (SyxDroid Dark-Emerald Style)
        LinearLayout tabRow = new LinearLayout(act);
        tabRow.setOrientation(LinearLayout.HORIZONTAL);
        tabRow.setPadding(dp(act, 14), 0, dp(act, 14), dp(act, 10));

        final TextView tabGame = tabPill(act, "⬇ Game", currentTab[0] == 0);
        final TextView tabWs = tabPill(act, "🌐 Workshop", currentTab[0] == 1);
        final TextView tabMods = tabPill(act, "📦 Mods", currentTab[0] == 2);

        LinearLayout.LayoutParams t1Lp = new LinearLayout.LayoutParams(0, dp(act, 38), 1.0f);
        t1Lp.rightMargin = dp(act, 4);
        LinearLayout.LayoutParams t2Lp = new LinearLayout.LayoutParams(0, dp(act, 38), 1.0f);
        t2Lp.leftMargin = dp(act, 4);
        t2Lp.rightMargin = dp(act, 4);
        LinearLayout.LayoutParams t3Lp = new LinearLayout.LayoutParams(0, dp(act, 38), 1.0f);
        t3Lp.leftMargin = dp(act, 4);

        tabRow.addView(tabGame, t1Lp);
        tabRow.addView(tabWs, t2Lp);
        tabRow.addView(tabMods, t3Lp);
        page.addView(tabRow);

        ScrollView scroll = new ScrollView(act);
        scroll.setFillViewport(true);
        final LinearLayout content = new LinearLayout(act);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(act, 14), dp(act, 4), dp(act, 14), dp(act, 24));
        scroll.addView(content, new ScrollView.LayoutParams(-1, -2));
        page.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1.0f));

        final Runnable[] renderRef = new Runnable[1];
        renderRef[0] = () -> {
            styleTabPill(act, tabGame, currentTab[0] == 0);
            styleTabPill(act, tabWs, currentTab[0] == 1);
            styleTabPill(act, tabMods, currentTab[0] == 2);
            content.removeAllViews();
            if (currentTab[0] == 0) {
                buildSteamGameTab(act, host, content, renderRef[0]);
            } else if (currentTab[0] == 1) {
                buildWorkshopTab(act, host, content, instances, currentInst, () -> {
                    currentTab[0] = 2;
                    renderRef[0].run();
                }, renderRef[0]);
            } else {
                buildInstanceModsTab(act, host, content, instances, currentInst, renderRef[0]);
            }
        };

        tabGame.setOnClickListener(v -> { currentTab[0] = 0; renderRef[0].run(); });
        tabWs.setOnClickListener(v -> { currentTab[0] = 1; renderRef[0].run(); });
        tabMods.setOnClickListener(v -> { currentTab[0] = 2; renderRef[0].run(); });

        renderRef[0].run();
        act.setContentView(page);
    }

    // ===================== TAB 0: DIRECT STEAM GAME DOWNLOAD (ONE-TIME LOGIN) =====================
    private static void buildSteamGameTab(
        final Activity act,
        final Host host,
        final LinearLayout content,
        final Runnable refreshPage
    ) {
        LinearLayout card = new LinearLayout(act);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(act, 16), dp(act, 16), dp(act, 16), dp(act, 16));
        card.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 16)));
        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(-1, -2);
        cLp.bottomMargin = dp(act, 14);
        card.setLayoutParams(cLp);

        TextView hdr = new TextView(act);
        hdr.setText("Download Songs of Syx from Steam");
        hdr.setTextColor(COL_ACCENT);
        hdr.setTextSize(15);
        hdr.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(hdr);

        TextView privacyTv = new TextView(act);
        privacyTv.setText("One-time sign-in sent directly to Valve's Steam servers — your login details and tokens are NEVER saved. Approve in the Steam Mobile app or enter your Steam Guard code when prompted.");
        privacyTv.setTextColor(COL_MUTED);
        privacyTv.setTextSize(11);
        privacyTv.setPadding(0, dp(act, 4), 0, dp(act, 12));
        card.addView(privacyTv);

        // Steam Username
        final EditText userInput = new EditText(act);
        userInput.setHint("Steam account username");
        userInput.setTextColor(COL_TEXT);
        userInput.setHintTextColor(COL_MUTED);
        userInput.setTextSize(13);
        userInput.setSingleLine(true);
        userInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD);
        userInput.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        userInput.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams uLp = new LinearLayout.LayoutParams(-1, -2);
        uLp.bottomMargin = dp(act, 8);
        userInput.setLayoutParams(uLp);
        card.addView(userInput);

        // Steam Password + Show/Hide Toggle
        LinearLayout passRow = new LinearLayout(act);
        passRow.setOrientation(LinearLayout.HORIZONTAL);
        passRow.setGravity(Gravity.CENTER_VERTICAL);
        passRow.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams prLp = new LinearLayout.LayoutParams(-1, -2);
        prLp.bottomMargin = dp(act, 12);
        passRow.setLayoutParams(prLp);

        final EditText passInput = new EditText(act);
        passInput.setHint("Steam password (not saved)");
        passInput.setTextColor(COL_TEXT);
        passInput.setHintTextColor(COL_MUTED);
        passInput.setTextSize(13);
        passInput.setSingleLine(true);
        passInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        passInput.setBackgroundColor(0x00000000);
        passInput.setPadding(dp(act, 12), dp(act, 10), dp(act, 8), dp(act, 10));
        passRow.addView(passInput, new LinearLayout.LayoutParams(0, -2, 1.0f));

        final boolean[] showPass = new boolean[]{false};
        final TextView eyeBtn = new TextView(act);
        eyeBtn.setText("👁");
        eyeBtn.setTextColor(COL_MUTED);
        eyeBtn.setTextSize(16);
        eyeBtn.setGravity(Gravity.CENTER);
        eyeBtn.setPadding(dp(act, 10), dp(act, 6), dp(act, 12), dp(act, 6));
        eyeBtn.setOnClickListener(v -> {
            showPass[0] = !showPass[0];
            passInput.setInputType(showPass[0]
                ? (InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD)
                : (InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD));
            passInput.setSelection(passInput.getText().length());
            eyeBtn.setTextColor(showPass[0] ? COL_ACCENT : COL_MUTED);
        });
        passRow.addView(eyeBtn);
        card.addView(passRow);

        // Supported Version Selector
        TextView verHdr = new TextView(act);
        verHdr.setText("Supported Game Version");
        verHdr.setTextColor(COL_TEXT);
        verHdr.setTextSize(12);
        verHdr.setTypeface(Typeface.DEFAULT_BOLD);
        verHdr.setPadding(0, 0, 0, dp(act, 6));
        card.addView(verHdr);

        final String[] selectedBranch = new String[]{"public"};
        LinearLayout branchRow = new LinearLayout(act);
        branchRow.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams brLp = new LinearLayout.LayoutParams(-1, -2);
        brLp.bottomMargin = dp(act, 10);
        branchRow.setLayoutParams(brLp);

        final TextView brPublic = tabPill(act, "V71 Stable (Recommended)", true);
        final TextView brEa = tabPill(act, "V71 EA (eav71)", false);
        brPublic.setTextSize(11);
        brEa.setTextSize(11);
        LinearLayout.LayoutParams b1Lp = new LinearLayout.LayoutParams(0, dp(act, 36), 1.15f);
        b1Lp.rightMargin = dp(act, 5);
        LinearLayout.LayoutParams b2Lp = new LinearLayout.LayoutParams(0, dp(act, 36), 0.85f);
        b2Lp.leftMargin = dp(act, 5);
        branchRow.addView(brPublic, b1Lp);
        branchRow.addView(brEa, b2Lp);
        card.addView(branchRow);

        brPublic.setOnClickListener(v -> {
            selectedBranch[0] = "public";
            styleTabPill(act, brPublic, true);
            styleTabPill(act, brEa, false);
        });
        brEa.setOnClickListener(v -> {
            selectedBranch[0] = "eav71";
            styleTabPill(act, brPublic, false);
            styleTabPill(act, brEa, true);
        });

        // Optional Manifest ID
        final EditText manifestInput = new EditText(act);
        manifestInput.setHint("Advanced: Custom Manifest ID (leave blank for latest)");
        manifestInput.setTextColor(COL_TEXT);
        manifestInput.setHintTextColor(COL_MUTED);
        manifestInput.setTextSize(11);
        manifestInput.setSingleLine(true);
        manifestInput.setInputType(InputType.TYPE_CLASS_NUMBER);
        manifestInput.setPadding(dp(act, 12), dp(act, 9), dp(act, 12), dp(act, 9));
        manifestInput.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams mLp = new LinearLayout.LayoutParams(-1, -2);
        mLp.bottomMargin = dp(act, 10);
        manifestInput.setLayoutParams(mLp);
        card.addView(manifestInput);

        final TextView statusTv = new TextView(act);
        statusTv.setText("Downloads Songs of Syx V71 (AppID 1162750) directly into Download/SyxDroid/ — PC bloat skipped.");
        statusTv.setTextColor(COL_MUTED);
        statusTv.setTextSize(11);
        statusTv.setPadding(0, 0, 0, dp(act, 10));
        card.addView(statusTv);

        LinearLayout actRow = new LinearLayout(act);
        actRow.setOrientation(LinearLayout.HORIZONTAL);

        final Button downloadBtn = pillActionBtn(act, "⬇ Sign In & Download Game", true);
        final Button cancelBtn = pillActionBtn(act, "Cancel", false);
        cancelBtn.setVisibility(View.GONE);
        LinearLayout.LayoutParams canLp = new LinearLayout.LayoutParams(0, dp(act, 42), 0.7f);
        canLp.leftMargin = dp(act, 8);

        actRow.addView(downloadBtn, new LinearLayout.LayoutParams(0, dp(act, 42), 1.6f));
        actRow.addView(cancelBtn, canLp);
        card.addView(actRow);
        content.addView(card);

        final AtomicBoolean[] activeCancel = new AtomicBoolean[]{null};
        final AlertDialog[] guardDialogRef = new AlertDialog[]{null};

        cancelBtn.setOnClickListener(v -> {
            if (activeCancel[0] != null) {
                activeCancel[0].set(true);
                statusTv.setTextColor(0xFFFFB74D);
                statusTv.setText("Cancelling download...");
            }
        });

        downloadBtn.setOnClickListener(v -> {
            final String u = userInput.getText().toString().trim();
            final String p = passInput.getText().toString();
            final String br = selectedBranch[0];
            final String man = manifestInput.getText().toString().trim();
            if (u.isEmpty() || p.isEmpty()) {
                Toast.makeText(act, "Enter your Steam username and password", Toast.LENGTH_SHORT).show();
                return;
            }

            // Clear password box immediately from UI for privacy
            passInput.setText("");

            final AtomicBoolean cancelFlag = new AtomicBoolean(false);
            activeCancel[0] = cancelFlag;
            downloadBtn.setEnabled(false);
            downloadBtn.setText("Working...");
            cancelBtn.setVisibility(View.VISIBLE);
            statusTv.setTextColor(COL_ACCENT);
            statusTv.setText("Connecting to Valve Steam servers...");

            host.getIoExecutor().execute(() -> {
                try {
                    final SteamDirectGameDownloader.GameDownloadResult res = SteamDirectGameDownloader.downloadGameOneTime(
                        act,
                        u,
                        p,
                        br,
                        man,
                        cancelFlag,
                        new SteamDirectGameDownloader.Callback() {
                            @Override
                            public void onStatus(String message) {
                                act.runOnUiThread(() -> statusTv.setText(message));
                            }

                            @Override
                            public void onGuardRequired(boolean allowMobileApproval, boolean allowDeviceCode, boolean allowEmailCode, String hint, SteamDirectGameDownloader.GuardCodeSubmitter submitter) {
                                act.runOnUiThread(() -> {
                                    if (guardDialogRef[0] != null && guardDialogRef[0].isShowing()) {
                                        guardDialogRef[0].dismiss();
                                    }
                                    guardDialogRef[0] = showSteamGuardDialog(act, allowMobileApproval, allowDeviceCode, allowEmailCode, hint, submitter);
                                });
                            }

                            @Override
                            public void onGuardResolved() {
                                act.runOnUiThread(() -> {
                                    if (guardDialogRef[0] != null && guardDialogRef[0].isShowing()) {
                                        guardDialogRef[0].dismiss();
                                    }
                                    guardDialogRef[0] = null;
                                });
                            }
                        }
                    );

                    act.runOnUiThread(() -> {
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Sign In & Download Game");
                        cancelBtn.setVisibility(View.GONE);
                        activeCancel[0] = null;
                        statusTv.setTextColor(COL_ACCENT);
                        statusTv.setText("Saved: " + res.savedLocation + " (" + ModManager.formatSize(res.sizeBytes) + ")");
                        refreshPage.run();

                        new AlertDialog.Builder(act)
                            .setTitle("Songs of Syx Downloaded!")
                            .setMessage("Saved to:\n" + res.savedLocation + "\n(" + ModManager.formatSize(res.sizeBytes) + ")\n\nYour Steam login was cleared and not saved.\n\nImport this build into a game instance now?")
                            .setPositiveButton("Import to Instance", (d, w) -> host.onSteamGameZipDownloaded(res.localCopy, res.fileName))
                            .setNegativeButton("Later", null)
                            .show();
                    });
                } catch (final Exception e) {
                    act.runOnUiThread(() -> {
                        if (guardDialogRef[0] != null && guardDialogRef[0].isShowing()) {
                            guardDialogRef[0].dismiss();
                            guardDialogRef[0] = null;
                        }
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Sign In & Download Game");
                        cancelBtn.setVisibility(View.GONE);
                        activeCancel[0] = null;
                        statusTv.setTextColor(0xFFFF8A80);
                        statusTv.setText("Error: " + e.getMessage());
                    });
                }
            });
        });

        // Downloaded Game Archives Section
        List<File> gameZips = SteamDirectGameDownloader.listDownloadedGameZips(act);
        addSectionLabel(act, content, "Downloaded Game Archives (" + gameZips.size() + ")", COL_ACCENT);
        if (gameZips.isEmpty()) {
            addSubNote(act, content, "No Steam game downloads yet. Sign in above to download your owned Songs of Syx V71 copy directly.");
            return;
        }

        for (final File z : gameZips) {
            LinearLayout row = new LinearLayout(act);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(act, 14), dp(act, 12), dp(act, 10), dp(act, 12));
            row.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 14)));
            LinearLayout.LayoutParams rLp = new LinearLayout.LayoutParams(-1, -2);
            rLp.bottomMargin = dp(act, 8);
            row.setLayoutParams(rLp);

            LinearLayout info = new LinearLayout(act);
            info.setOrientation(LinearLayout.VERTICAL);

            TextView fn = new TextView(act);
            fn.setText(z.getName());
            fn.setTextColor(COL_TEXT);
            fn.setTextSize(12);
            fn.setTypeface(Typeface.DEFAULT_BOLD);
            info.addView(fn);

            TextView meta = new TextView(act);
            meta.setText("Download/SyxDroid • " + ModManager.formatSize(z.length()));
            meta.setTextColor(COL_MUTED);
            meta.setTextSize(11);
            info.addView(meta);

            row.addView(info, new LinearLayout.LayoutParams(0, -2, 1.0f));

            Button impBtn = pillActionBtn(act, "Import", true);
            impBtn.setPadding(dp(act, 12), dp(act, 4), dp(act, 12), dp(act, 4));
            impBtn.setOnClickListener(v -> host.onSteamGameZipDownloaded(z, z.getName()));
            row.addView(impBtn, new LinearLayout.LayoutParams(-2, dp(act, 34)));

            TextView delBtn = smallIconBtn(act, "🗑", 0xFFFF8A80);
            delBtn.setOnClickListener(v -> {
                z.delete();
                refreshPage.run();
            });
            row.addView(delBtn);

            content.addView(row);
        }
    }

    private static AlertDialog showSteamGuardDialog(
        Activity act,
        boolean allowMobileApproval,
        boolean allowDeviceCode,
        boolean allowEmailCode,
        String emailHint,
        final SteamDirectGameDownloader.GuardCodeSubmitter submitter
    ) {
        LinearLayout box = new LinearLayout(act);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(act, 20), dp(act, 14), dp(act, 20), dp(act, 6));

        StringBuilder msg = new StringBuilder();
        if (allowMobileApproval) {
            msg.append("• Open the Steam Mobile app and tap Approve — download will start automatically.\n\n");
        }
        if (allowDeviceCode) {
            msg.append("• Or enter your 5-character Steam Guard mobile code below:");
        } else if (allowEmailCode) {
            msg.append("• Enter the 5-character Steam Guard code sent to your email");
            if (emailHint != null && !emailHint.isEmpty()) msg.append(" (").append(emailHint).append(")");
            msg.append(":");
        }

        TextView tv = new TextView(act);
        tv.setText(msg.toString());
        tv.setTextSize(13);
        box.addView(tv);

        final EditText codeInput = new EditText(act);
        codeInput.setHint("5-character Steam Guard code");
        codeInput.setSingleLine(true);
        codeInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS);
        if (allowDeviceCode || allowEmailCode) {
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
            lp.topMargin = dp(act, 10);
            codeInput.setLayoutParams(lp);
            box.addView(codeInput);
        }

        final int codeType = allowDeviceCode ? 3 : 2;
        AlertDialog.Builder b = new AlertDialog.Builder(act)
            .setTitle("Steam Guard Verification")
            .setView(box)
            .setCancelable(false)
            .setNegativeButton("Cancel", (d, w) -> submitter.cancel());

        if (allowDeviceCode || allowEmailCode) {
            b.setPositiveButton("Verify Code", null);
        }

        final AlertDialog dlg = b.create();
        dlg.show();

        if (allowDeviceCode || allowEmailCode) {
            Button pos = dlg.getButton(AlertDialog.BUTTON_POSITIVE);
            if (pos != null) {
                pos.setOnClickListener(v -> {
                    String c = codeInput.getText().toString().trim();
                    if (c.length() < 4) {
                        Toast.makeText(act, "Enter the 5-character Steam Guard code", Toast.LENGTH_SHORT).show();
                        return;
                    }
                    pos.setEnabled(false);
                    pos.setText("Verifying...");
                    submitter.submitCode(c, codeType);
                });
            }
        }
        return dlg;
    }

    // ===================== TAB 2: INSTANCE MODS MANAGER =====================
    private static void buildInstanceModsTab(
        final Activity act,
        final Host host,
        final LinearLayout content,
        final List<MainActivity.GameInstance> instances,
        final MainActivity.GameInstance[] currentInst,
        final Runnable refreshPage
    ) {
        if (instances.isEmpty() || currentInst[0] == null) {
            addSubNote(act, content, "Create a game instance on the Home tab first to manage mods.");
            return;
        }
        final MainActivity.GameInstance inst = currentInst[0];

        LinearLayout card = new LinearLayout(act);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(act, 14), dp(act, 14), dp(act, 14), dp(act, 14));
        card.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 16)));
        LinearLayout.LayoutParams cLp = new LinearLayout.LayoutParams(-1, -2);
        cLp.bottomMargin = dp(act, 12);
        card.setLayoutParams(cLp);

        TextView instHdr = new TextView(act);
        instHdr.setText("Manage mods for instance");
        instHdr.setTextColor(COL_ACCENT);
        instHdr.setTextSize(12);
        instHdr.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(instHdr);

        LinearLayout pickerRow = new LinearLayout(act);
        pickerRow.setOrientation(LinearLayout.HORIZONTAL);
        pickerRow.setGravity(Gravity.CENTER_VERTICAL);
        pickerRow.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        pickerRow.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 12)));
        LinearLayout.LayoutParams pLp = new LinearLayout.LayoutParams(-1, -2);
        pLp.topMargin = dp(act, 6);
        pLp.bottomMargin = dp(act, 10);
        pickerRow.setLayoutParams(pLp);

        TextView instNameTv = new TextView(act);
        instNameTv.setText(inst.name);
        instNameTv.setTextColor(COL_TEXT);
        instNameTv.setTextSize(15);
        instNameTv.setTypeface(Typeface.DEFAULT_BOLD);
        pickerRow.addView(instNameTv, new LinearLayout.LayoutParams(0, -2, 1.0f));

        TextView arrowTv = new TextView(act);
        arrowTv.setText("▼");
        arrowTv.setTextColor(COL_ACCENT);
        arrowTv.setTextSize(12);
        pickerRow.addView(arrowTv);

        pickerRow.setOnClickListener(v -> {
            String[] names = new String[instances.size()];
            for (int i = 0; i < instances.size(); i++) names[i] = instances.get(i).name;
            new AlertDialog.Builder(act)
                .setTitle("Choose Instance")
                .setItems(names, (d, w) -> {
                    currentInst[0] = instances.get(w);
                    refreshPage.run();
                })
                .show();
        });
        card.addView(pickerRow);

        LinearLayout btnRow = new LinearLayout(act);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);
        btnRow.setGravity(Gravity.CENTER_VERTICAL);

        Button importBtn = pillActionBtn(act, "＋ Import Mod ZIP", true);
        importBtn.setOnClickListener(v -> showImportModSourceDialog(act, host, inst, refreshPage));
        btnRow.addView(importBtn, new LinearLayout.LayoutParams(0, dp(act, 40), 1.4f));

        Button enAllBtn = pillActionBtn(act, "All ON", false);
        LinearLayout.LayoutParams eLp = new LinearLayout.LayoutParams(0, dp(act, 40), 0.8f);
        eLp.leftMargin = dp(act, 6);
        enAllBtn.setLayoutParams(eLp);
        enAllBtn.setOnClickListener(v -> {
            ModManager.setAllModsEnabled(act, inst.id, inst.dir, true);
            refreshPage.run();
        });
        btnRow.addView(enAllBtn);

        Button disAllBtn = pillActionBtn(act, "All OFF", false);
        LinearLayout.LayoutParams dLp = new LinearLayout.LayoutParams(0, dp(act, 40), 0.8f);
        dLp.leftMargin = dp(act, 6);
        disAllBtn.setLayoutParams(dLp);
        disAllBtn.setOnClickListener(v -> {
            ModManager.setAllModsEnabled(act, inst.id, inst.dir, false);
            refreshPage.run();
        });
        btnRow.addView(disAllBtn);

        card.addView(btnRow);

        TextView tipTv = new TextView(act);
        tipTv.setText("Active mods load top-to-bottom. Use ▲ / ▼ to change load order.");
        tipTv.setTextColor(COL_MUTED);
        tipTv.setTextSize(11);
        tipTv.setPadding(0, dp(act, 8), 0, 0);
        card.addView(tipTv);

        content.addView(card);

        final EditText searchInput = new EditText(act);
        searchInput.setHint("Search mods...");
        searchInput.setTextColor(COL_TEXT);
        searchInput.setHintTextColor(COL_MUTED);
        searchInput.setTextSize(13);
        searchInput.setSingleLine(true);
        searchInput.setPadding(dp(act, 14), dp(act, 10), dp(act, 14), dp(act, 10));
        searchInput.setBackground(cardDrawable(0xFF141B17, COL_CARD_STROKE, dp(act, 12)));
        LinearLayout.LayoutParams sLp = new LinearLayout.LayoutParams(-1, -2);
        sLp.bottomMargin = dp(act, 12);
        searchInput.setLayoutParams(sLp);
        content.addView(searchInput);

        final LinearLayout listContainer = new LinearLayout(act);
        listContainer.setOrientation(LinearLayout.VERTICAL);
        content.addView(listContainer, new LinearLayout.LayoutParams(-1, -2));

        final List<ModManager.InstalledMod> allMods = ModManager.listInstanceMods(act, inst.id, inst.dir);
        final Runnable renderList = () -> {
            listContainer.removeAllViews();
            String q = searchInput.getText().toString().trim().toLowerCase(Locale.ROOT);
            List<ModManager.InstalledMod> activeList = new ArrayList<>();
            List<ModManager.InstalledMod> inactiveList = new ArrayList<>();
            for (ModManager.InstalledMod m : allMods) {
                if (!q.isEmpty()) {
                    boolean hit = m.name.toLowerCase(Locale.ROOT).contains(q)
                        || m.author.toLowerCase(Locale.ROOT).contains(q)
                        || m.folderName.toLowerCase(Locale.ROOT).contains(q);
                    if (!hit) continue;
                }
                if (m.enabled) activeList.add(m);
                else inactiveList.add(m);
            }

            if (allMods.isEmpty()) {
                TextView empty = new TextView(act);
                empty.setText("No mods installed in " + inst.name + " yet.\n\nDownload a Songs of Syx mod in the 🌐 Workshop tab or tap '＋ Import Mod ZIP' above.");
                empty.setTextColor(COL_MUTED);
                empty.setTextSize(13);
                empty.setGravity(Gravity.CENTER);
                empty.setPadding(dp(act, 16), dp(act, 28), dp(act, 16), dp(act, 28));
                listContainer.addView(empty);
                return;
            }

            addSectionLabel(act, listContainer, "Active (" + activeList.size() + ") — in load order", COL_ACCENT);
            if (activeList.isEmpty()) {
                addSubNote(act, listContainer, "No active mods enabled.");
            } else {
                for (int i = 0; i < activeList.size(); i++) {
                    listContainer.addView(buildModRow(act, inst, activeList.get(i), true, i > 0, i < activeList.size() - 1, refreshPage));
                }
            }

            addSectionLabel(act, listContainer, "Disabled (" + inactiveList.size() + ")", COL_MUTED);
            if (inactiveList.isEmpty()) {
                addSubNote(act, listContainer, "No disabled mods.");
            } else {
                for (ModManager.InstalledMod m : inactiveList) {
                    listContainer.addView(buildModRow(act, inst, m, false, false, false, refreshPage));
                }
            }
        };

        searchInput.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) { renderList.run(); }
            @Override public void afterTextChanged(Editable s) {}
        });
        renderList.run();
    }

    private static View buildModRow(
        final Activity act,
        final MainActivity.GameInstance inst,
        final ModManager.InstalledMod mod,
        boolean isActive,
        boolean canMoveUp,
        boolean canMoveDown,
        final Runnable refreshPage
    ) {
        LinearLayout row = new LinearLayout(act);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(act, 14), dp(act, 12), dp(act, 10), dp(act, 12));
        row.setBackground(cardDrawable(COL_CARD, isActive ? 0xFF2D4B38 : COL_CARD_STROKE, dp(act, 14)));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.bottomMargin = dp(act, 8);
        row.setLayoutParams(lp);

        LinearLayout info = new LinearLayout(act);
        info.setOrientation(LinearLayout.VERTICAL);

        TextView nameTv = new TextView(act);
        nameTv.setText(mod.name);
        nameTv.setTextColor(COL_TEXT);
        nameTv.setTextSize(14);
        nameTv.setTypeface(Typeface.DEFAULT_BOLD);
        info.addView(nameTv);

        int gameMajor = ModManager.getGameMajorVersion();
        boolean verMismatch = mod.majorVersionNum > 0 && mod.majorVersionNum != gameMajor;
        boolean missingVer = mod.majorVersionNum <= 0;
        String compatTag = missingVer
            ? "⚠ Invalid (No V* folder)"
            : (verMismatch ? ("⚠ " + mod.versionFolder + " (Game is V" + gameMajor + " — may crash)") : (mod.versionFolder + " (Compatible)"));

        TextView metaTv = new TextView(act);
        metaTv.setText(compatTag + " • v" + mod.version + " • " + mod.author + (mod.hasScripts ? " • [PC Script]" : ""));
        metaTv.setTextColor(missingVer ? 0xFFFF8A80 : (verMismatch ? 0xFFFFB74D : (isActive ? COL_ACCENT : COL_MUTED)));
        metaTv.setTextSize(11);
        metaTv.setPadding(0, dp(act, 2), 0, 0);
        info.addView(metaTv);

        info.setOnClickListener(v -> new AlertDialog.Builder(act)
            .setTitle(mod.name)
            .setMessage("Author: " + mod.author
                + "\nVersion: " + mod.version + " (" + mod.versionFolder + ")"
                + "\nFolder: " + mod.folderName
                + (mod.desc.isEmpty() ? "" : "\n\n" + mod.desc))
            .setPositiveButton("Close", null)
            .show());

        row.addView(info, new LinearLayout.LayoutParams(0, -2, 1.0f));

        if (isActive) {
            TextView upBtn = smallIconBtn(act, "▲", canMoveUp ? COL_TEXT : 0xFF45554D);
            if (canMoveUp) {
                upBtn.setOnClickListener(v -> {
                    ModManager.moveActiveMod(act, inst.id, mod.folderName, -1);
                    refreshPage.run();
                });
            }
            row.addView(upBtn);

            TextView dnBtn = smallIconBtn(act, "▼", canMoveDown ? COL_TEXT : 0xFF45554D);
            if (canMoveDown) {
                dnBtn.setOnClickListener(v -> {
                    ModManager.moveActiveMod(act, inst.id, mod.folderName, 1);
                    refreshPage.run();
                });
            }
            row.addView(dnBtn);
        }

        Switch sw = new Switch(act);
        sw.setChecked(isActive);
        sw.setOnCheckedChangeListener((buttonView, checked) -> {
            ModManager.toggleMod(act, inst.id, inst.dir, mod.folderName, checked);
            refreshPage.run();
        });
        row.addView(sw);

        TextView delBtn = smallIconBtn(act, "🗑", 0xFFFF8A80);
        delBtn.setOnClickListener(v -> new AlertDialog.Builder(act)
            .setTitle("Delete Mod?")
            .setMessage("Remove '" + mod.name + "' from " + inst.name + "?")
            .setPositiveButton("Delete", (d, w) -> {
                ModManager.deleteInstalledMod(act, inst.id, inst.dir, mod.folderName);
                refreshPage.run();
            })
            .setNegativeButton("Cancel", null)
            .show());
        row.addView(delBtn);

        return row;
    }

    private static void showImportModSourceDialog(final Activity act, final Host host, final MainActivity.GameInstance inst, final Runnable refreshPage) {
        final List<ModManager.DownloadedZip> dlZips = ModManager.listDownloadedWorkshopZips(act);
        List<String> opts = new ArrayList<>();
        opts.add("📂 Browse Device Storage (.ZIP)...");
        for (ModManager.DownloadedZip z : dlZips) {
            opts.add("📦 Download/SyxDroid: " + z.fileName + " (" + ModManager.formatSize(z.sizeBytes) + ")");
        }

        new AlertDialog.Builder(act)
            .setTitle("Import Mod into " + inst.name)
            .setItems(opts.toArray(new String[0]), (d, which) -> {
                if (which == 0) {
                    host.requestPickModZip(inst, refreshPage);
                } else {
                    final ModManager.DownloadedZip chosen = dlZips.get(which - 1);
                    Toast.makeText(act, "Importing " + chosen.fileName + "...", Toast.LENGTH_SHORT).show();
                    host.getIoExecutor().execute(() -> {
                        try {
                            List<String> names = ModManager.importModZipFromFile(act, inst.id, inst.dir, chosen.file, chosen.fileName);
                            act.runOnUiThread(() -> {
                                Toast.makeText(act, "Imported into " + inst.name + ": " + String.join(", ", names), Toast.LENGTH_LONG).show();
                                refreshPage.run();
                            });
                        } catch (Exception e) {
                            act.runOnUiThread(() -> Toast.makeText(act, "Import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                        }
                    });
                }
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    // ===================== TAB 1: STEAM WORKSHOP ANONYMOUS DOWNLOADER =====================
    private static void buildWorkshopTab(
        final Activity act,
        final Host host,
        final LinearLayout content,
        final List<MainActivity.GameInstance> instances,
        final MainActivity.GameInstance[] currentInst,
        final Runnable switchToInstanceModsTab,
        final Runnable refreshPage
    ) {
        LinearLayout dlCard = new LinearLayout(act);
        dlCard.setOrientation(LinearLayout.VERTICAL);
        dlCard.setPadding(dp(act, 16), dp(act, 16), dp(act, 16), dp(act, 16));
        dlCard.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 16)));
        LinearLayout.LayoutParams dcLp = new LinearLayout.LayoutParams(-1, -2);
        dcLp.bottomMargin = dp(act, 14);
        dlCard.setLayoutParams(dcLp);

        TextView hdr = new TextView(act);
        hdr.setText("Songs of Syx Steam Workshop (Anonymous)");
        hdr.setTextColor(COL_TEXT);
        hdr.setTextSize(15);
        hdr.setTypeface(Typeface.DEFAULT_BOLD);
        dlCard.addView(hdr);

        TextView desc = new TextView(act);
        desc.setText("Paste any Songs of Syx Steam Workshop link or Mod ID. Strictly verified for Songs of Syx (AppID 1162750) and saved as a .ZIP in Download/SyxDroid/.");
        desc.setTextColor(COL_MUTED);
        desc.setTextSize(11);
        desc.setPadding(0, dp(act, 4), 0, dp(act, 12));
        dlCard.addView(desc);

        final EditText urlInput = new EditText(act);
        urlInput.setHint("https://steamcommunity.com/sharedfiles/filedetails/?id=...");
        urlInput.setTextColor(COL_TEXT);
        urlInput.setHintTextColor(COL_MUTED);
        urlInput.setTextSize(12);
        urlInput.setSingleLine(true);
        urlInput.setPadding(dp(act, 12), dp(act, 10), dp(act, 12), dp(act, 10));
        urlInput.setBackground(cardDrawable(0xFF101613, COL_CARD_STROKE, dp(act, 10)));
        LinearLayout.LayoutParams uLp = new LinearLayout.LayoutParams(-1, -2);
        uLp.bottomMargin = dp(act, 10);
        urlInput.setLayoutParams(uLp);
        dlCard.addView(urlInput);

        final TextView statusTv = new TextView(act);
        statusTv.setText("Ready • Saves to Download/SyxDroid/");
        statusTv.setTextColor(COL_MUTED);
        statusTv.setTextSize(12);
        statusTv.setPadding(0, 0, 0, dp(act, 10));
        dlCard.addView(statusTv);

        LinearLayout btnRow = new LinearLayout(act);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);

        Button pasteBtn = pillActionBtn(act, "📋 Paste", false);
        pasteBtn.setOnClickListener(v -> {
            try {
                ClipboardManager cm = (ClipboardManager) act.getSystemService(Context.CLIPBOARD_SERVICE);
                if (cm != null && cm.hasPrimaryClip() && cm.getPrimaryClip() != null && cm.getPrimaryClip().getItemCount() > 0) {
                    CharSequence txt = cm.getPrimaryClip().getItemAt(0).coerceToText(act);
                    if (txt != null) urlInput.setText(txt.toString().trim());
                }
            } catch (Exception ignored) {}
        });
        btnRow.addView(pasteBtn, new LinearLayout.LayoutParams(0, dp(act, 42), 0.75f));

        final Button downloadBtn = pillActionBtn(act, "⬇ Download Mod (.ZIP)", true);
        LinearLayout.LayoutParams dlLp = new LinearLayout.LayoutParams(0, dp(act, 42), 1.65f);
        dlLp.leftMargin = dp(act, 8);
        downloadBtn.setLayoutParams(dlLp);
        downloadBtn.setOnClickListener(v -> {
            final String input = urlInput.getText().toString().trim();
            if (input.isEmpty()) {
                Toast.makeText(act, "Paste a Songs of Syx Workshop link first", Toast.LENGTH_SHORT).show();
                return;
            }
            downloadBtn.setEnabled(false);
            downloadBtn.setText("Downloading...");
            statusTv.setTextColor(COL_ACCENT);
            statusTv.setText("Connecting to Steam Workshop...");

            host.getIoExecutor().execute(() -> {
                try {
                    final WorkshopDownloader.DownloadResult res = WorkshopDownloader.downloadAnonymously(
                        act,
                        input,
                        msg -> act.runOnUiThread(() -> statusTv.setText(msg))
                    );
                    act.runOnUiThread(() -> {
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Download Mod (.ZIP)");
                        statusTv.setTextColor(COL_ACCENT);
                        statusTv.setText("Saved: " + res.savedLocation + " (" + ModManager.formatSize(res.sizeBytes) + ")");
                        urlInput.setText("");
                        refreshPage.run();

                        new AlertDialog.Builder(act)
                            .setTitle("Mod Downloaded!")
                            .setMessage("'" + res.modTitle + "' was saved to:\n" + res.savedLocation + "\n\nWould you like to import it into an instance now?")
                            .setPositiveButton("Import to Instance", (d, w) -> promptImportDownloadedZip(act, host, instances, currentInst,
                                new ModManager.DownloadedZip(res.fileName, res.sizeBytes, System.currentTimeMillis(), res.localCopy),
                                switchToInstanceModsTab))
                            .setNegativeButton("Later", null)
                            .show();
                    });
                } catch (final Exception e) {
                    act.runOnUiThread(() -> {
                        downloadBtn.setEnabled(true);
                        downloadBtn.setText("⬇ Download Mod (.ZIP)");
                        statusTv.setTextColor(0xFFFF8A80);
                        statusTv.setText("Error: " + e.getMessage());
                    });
                }
            });
        });
        btnRow.addView(downloadBtn);
        dlCard.addView(btnRow);
        content.addView(dlCard);

        List<ModManager.DownloadedZip> zips = ModManager.listDownloadedWorkshopZips(act);
        addSectionLabel(act, content, "Downloaded in Download/SyxDroid (" + zips.size() + ")", COL_ACCENT);

        if (zips.isEmpty()) {
            addSubNote(act, content, "No downloaded Workshop .ZIP files yet. Paste a Songs of Syx Workshop link above to download.");
            return;
        }

        for (final ModManager.DownloadedZip z : zips) {
            LinearLayout row = new LinearLayout(act);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(dp(act, 14), dp(act, 12), dp(act, 10), dp(act, 12));
            row.setBackground(cardDrawable(COL_CARD, COL_CARD_STROKE, dp(act, 14)));
            LinearLayout.LayoutParams rLp = new LinearLayout.LayoutParams(-1, -2);
            rLp.bottomMargin = dp(act, 8);
            row.setLayoutParams(rLp);

            LinearLayout info = new LinearLayout(act);
            info.setOrientation(LinearLayout.VERTICAL);

            TextView fn = new TextView(act);
            fn.setText(z.fileName);
            fn.setTextColor(COL_TEXT);
            fn.setTextSize(13);
            fn.setTypeface(Typeface.DEFAULT_BOLD);
            info.addView(fn);

            TextView meta = new TextView(act);
            meta.setText("Download/SyxDroid • " + ModManager.formatSize(z.sizeBytes));
            meta.setTextColor(COL_MUTED);
            meta.setTextSize(11);
            info.addView(meta);

            row.addView(info, new LinearLayout.LayoutParams(0, -2, 1.0f));

            Button impBtn = pillActionBtn(act, "Import", true);
            impBtn.setPadding(dp(act, 12), dp(act, 4), dp(act, 12), dp(act, 4));
            impBtn.setOnClickListener(v -> promptImportDownloadedZip(act, host, instances, currentInst, z, switchToInstanceModsTab));
            row.addView(impBtn, new LinearLayout.LayoutParams(-2, dp(act, 34)));

            TextView delBtn = smallIconBtn(act, "🗑", 0xFFFF8A80);
            delBtn.setOnClickListener(v -> {
                ModManager.deleteDownloadedZip(act, z);
                refreshPage.run();
            });
            row.addView(delBtn);

            content.addView(row);
        }
    }

    private static void promptImportDownloadedZip(
        final Activity act,
        final Host host,
        final List<MainActivity.GameInstance> instances,
        final MainActivity.GameInstance[] currentInst,
        final ModManager.DownloadedZip zip,
        final Runnable onImportedSuccess
    ) {
        if (instances.isEmpty()) {
            Toast.makeText(act, "Create a game instance first!", Toast.LENGTH_SHORT).show();
            return;
        }
        String[] names = new String[instances.size()];
        for (int i = 0; i < instances.size(); i++) names[i] = instances.get(i).name;
        new AlertDialog.Builder(act)
            .setTitle("Import '" + zip.fileName + "' into:")
            .setItems(names, (d, w) -> {
                final MainActivity.GameInstance target = instances.get(w);
                currentInst[0] = target;
                Toast.makeText(act, "Importing into " + target.name + "...", Toast.LENGTH_SHORT).show();
                host.getIoExecutor().execute(() -> {
                    try {
                        List<String> imported = ModManager.importModZipFromFile(act, target.id, target.dir, zip.file, zip.fileName);
                        act.runOnUiThread(() -> {
                            Toast.makeText(act, "Imported & enabled in " + target.name + ": " + String.join(", ", imported), Toast.LENGTH_LONG).show();
                            if (onImportedSuccess != null) onImportedSuccess.run();
                        });
                    } catch (Exception e) {
                        act.runOnUiThread(() -> Toast.makeText(act, "Import failed: " + e.getMessage(), Toast.LENGTH_LONG).show());
                    }
                });
            })
            .setNegativeButton("Cancel", null)
            .show();
    }

    private static TextView tabPill(Context ctx, String text, boolean active) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setGravity(Gravity.CENTER);
        tv.setTextSize(12);
        styleTabPill(ctx, tv, active);
        return tv;
    }

    private static void styleTabPill(Context ctx, TextView tv, boolean active) {
        tv.setTypeface(Typeface.DEFAULT, active ? Typeface.BOLD : Typeface.NORMAL);
        tv.setTextColor(active ? 0xFF0A2912 : COL_TEXT);
        tv.setBackground(cardDrawable(active ? COL_ACCENT : 0xFF171F1B, active ? COL_ACCENT : COL_CARD_STROKE, dp(ctx, 18)));
    }

    private static Button pillActionBtn(Context ctx, String text, boolean primary) {
        Button b = new Button(ctx);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextSize(12);
        b.setTypeface(Typeface.DEFAULT, primary ? Typeface.BOLD : Typeface.NORMAL);
        b.setTextColor(primary ? 0xFF0A2912 : COL_TEXT);
        b.setBackground(cardDrawable(primary ? COL_ACCENT : 0xFF213329, primary ? COL_ACCENT : COL_CARD_STROKE, dp(ctx, 14)));
        b.setMinimumWidth(0);
        b.setMinimumHeight(0);
        return b;
    }

    private static TextView smallIconBtn(Context ctx, String sym, int color) {
        TextView tv = new TextView(ctx);
        tv.setText(sym);
        tv.setTextColor(color);
        tv.setTextSize(15);
        tv.setGravity(Gravity.CENTER);
        tv.setLayoutParams(new LinearLayout.LayoutParams(dp(ctx, 32), dp(ctx, 36)));
        return tv;
    }

    private static void addSectionLabel(Context ctx, LinearLayout parent, String text, int color) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setTextColor(color);
        tv.setTextSize(13);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setPadding(dp(ctx, 4), dp(ctx, 6), dp(ctx, 4), dp(ctx, 8));
        parent.addView(tv);
    }

    private static void addSubNote(Context ctx, LinearLayout parent, String text) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setTextColor(COL_MUTED);
        tv.setTextSize(12);
        tv.setPadding(dp(ctx, 6), dp(ctx, 4), dp(ctx, 6), dp(ctx, 14));
        parent.addView(tv);
    }
}

package com.syx.android;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.GradientDrawable;
import android.opengl.GLSurfaceView;
import android.view.Gravity;
import android.os.Build;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.PointerIcon;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import game.VERSION;
import init.paths.PATHS;
import java.io.File;
import java.io.OutputStream;
import java.io.PrintStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.util.ArrayList;
import java.util.List;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;
import launcher.LSettings;
import menu.Menu;
import snake2d.CORE;
import snake2d.GraphicContext;
import snake2d.KeyBoard;
import snake2d.Mouse;
import util.error.ErrorHandler;
import util.text.D;

public final class SyxEngineView extends FrameLayout implements GLSurfaceView.Renderer {
    private static volatile byte[] oomEmergencyReserve = new byte[512 * 1024];

    private final Activity activity;
    private final File instanceRoot;
    private final boolean editorOnlyMode;
    private final Runnable onExitEditor;
    private final GLSurfaceView glSurfaceView;
    private final FrameLayout controlsLayer;
    private final LinearLayout editorBottomBar;
    private final GridOverlayView gridOverlay;
    private final TextView fpsBadge;
    private volatile boolean showFpsCounter = true;
    private int fpsFrameCount = 0;
    private long fpsLastTimeMs = System.currentTimeMillis();
    private final ScaleGestureDetector scaleDetector;

    private static final StringBuilder logBuffer = new StringBuilder();
    private List<ControlButtonSpec> specs = new ArrayList<>();
    private ControlButtonSpec selectedSpec = null;

    private volatile boolean started = false;
    private volatile boolean crashed = false;
    private volatile boolean rightClickLatched = false;
    private volatile boolean shiftLatched = false;
    private volatile boolean ctrlLatched = false;
    private volatile boolean altLatched = false;
    private volatile int touchClickMode = 0; // 0=Direct Click&Drag, 1=Tap to Click (No Click on Drag), 2=Move Cursor Only
    private float touchDownX = 0f;
    private float touchDownY = 0f;
    private boolean touchDragged = false;
    private volatile boolean lClickHeld = false;
    private static final float[] MOUSE_SENS_VALUES = {1.4f, 2.2f, 3.2f, 4.5f};
    private volatile int mouseSensIdx = 1; // 0=Slow, 1=Normal, 2=Fast, 3=Ultra
    private int msActivePointerId = MotionEvent.INVALID_POINTER_ID;
    private volatile boolean mouseStickActive = false;
    private int glActivePointerId = MotionEvent.INVALID_POINTER_ID;
    private GamepadManager.Session gamepadSession;
    private int currentSpeedStep = 0; // 0=1x(50), 1=5x(51), 2=25x(52)

    // Toggleable Smart Screen Touch Gestures (1-finger pan, tap-and-drag, 2-finger pause/speed, long-press R-click)
    private volatile boolean touchGesturesEnabled = false;
    private volatile boolean tgMapDragEnabled = true;
    private volatile boolean tgTwoFingerEnabled = true;
    private volatile boolean tgLongPressRClick = true;
    private volatile boolean tgHideHud = false;
    private int tgMaxPointers = 0;
    private long tgGestureStartMs = 0L;
    private float tgDownX = 0f, tgDownY = 0f;
    private float tgPrevX = 0f, tgPrevY = 0f;
    private float tgTwoStartX = 0f, tgTwoStartY = 0f, tgTwoStartDist = 0f;
    private boolean tgPinchOccurred = false;
    private boolean tgTwoFingerSwiped = false;
    private boolean tgMoved = false;
    private boolean tgDragClickMode = false;
    private boolean tgLongPressFired = false;
    private long tgLastTapUpMs = 0L;
    private float tgLastTapX = 0f, tgLastTapY = 0f;
    private volatile int tgMapScrollMode = 0; // 0=1-Finger Drag, 1=2-Finger Drag
    private volatile int tgPanSensIdx = 1;    // 0=Slow (Precise), 1=Normal, 2=Fast
    private float tgTwoPrevMidX = 0f, tgTwoPrevMidY = 0f;
    private boolean tgTwoPanActive = false;
    private float pinchPrevDist = 0f;
    private float pinchAccumPx = 0f;
    private boolean pinchActive = false;
    private boolean tgPanUp = false, tgPanDown = false, tgPanLeft = false, tgPanRight = false;
    private boolean tgPanShiftHeld = false;
    private final Runnable tgPanStopRunnable = this::stopGestureMapPan;
    private final Runnable tgLongPressRunnable = this::onGestureLongPress;
    private float msDownX = 0f;
    private float msDownY = 0f;
    private float msPrevX = 0f;
    private float msPrevY = 0f;
    private long msPrevTimeMs = 0L;
    private boolean msDragged = false;
    private boolean msDragClicking = false;
    private long msLastTapUpMs = 0L;
    private volatile boolean hudVisible = true;
    private volatile boolean editMode = false;
    private volatile boolean gridEnabled = false;
    private volatile boolean showControlBg = true;
    private volatile boolean autoHideHudOnExtInput = true;
    private volatile boolean hideSystemMouseCursor = true;
    private boolean extInputHudHiddenOnce = false;
    private int extMouseButtonsMask = 0;
    private float lastTouchNormX = 0.5f;
    private float lastTouchNormY = 0.5f;
    private int surfaceW = 0;
    private int surfaceH = 0;

    public SyxEngineView(Activity activity, File instanceRoot, boolean editorOnlyMode, Runnable onExitEditor) {
        super(activity);
        this.activity = activity;
        this.instanceRoot = instanceRoot;
        this.editorOnlyMode = editorOnlyMode;
        this.onExitEditor = onExitEditor;
        this.editMode = editorOnlyMode;
        this.showControlBg = ControlsManager.isShowBackground(activity);
        this.specs = ControlsManager.loadLayout(activity);

        setBackgroundColor(editorOnlyMode ? 0xFF1E262C : 0xFF000000);
        setFocusable(true);
        setFocusableInTouchMode(true);
        hookStdStreams();

        if (!editorOnlyMode) {
            setKeepScreenOn(true);
            this.glSurfaceView = new GLSurfaceView(activity);
            this.glSurfaceView.setKeepScreenOn(true);
            this.glSurfaceView.setEGLContextClientVersion(3);
            this.glSurfaceView.setEGLConfigChooser(8, 8, 8, 8, 24, 8);
            this.glSurfaceView.setPreserveEGLContextOnPause(true);
            this.glSurfaceView.setRenderer(this);
            this.glSurfaceView.setRenderMode(GLSurfaceView.RENDERMODE_CONTINUOUSLY);
            addView(this.glSurfaceView, new LayoutParams(-1, -1));
        } else {
            this.glSurfaceView = null;
        }

        this.gridOverlay = new GridOverlayView(activity);
        this.gridOverlay.setVisibility(View.GONE);
        addView(this.gridOverlay, new LayoutParams(-1, -1));

        this.controlsLayer = new FrameLayout(activity);
        addView(this.controlsLayer, new LayoutParams(-1, -1));

        this. showFpsCounter = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getBoolean("show_fps", true);
        this.touchClickMode = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getInt("touch_click_mode", 0);
        this.mouseSensIdx = Math.max(0, Math.min(3, activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getInt("mouse_pad_sens", 1)));
        this.autoHideHudOnExtInput = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getBoolean("ext_autohide_hud", true);
        this.hideSystemMouseCursor = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE).getBoolean("ext_hide_os_cursor", true);
        android.content.SharedPreferences sp = activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE);
        this.touchGesturesEnabled = sp.getBoolean("tg_enabled", false);
        this.tgMapDragEnabled = sp.getBoolean("tg_map_drag", true);
        this.tgTwoFingerEnabled = sp.getBoolean("tg_two_finger", true);
        this.tgLongPressRClick = sp.getBoolean("tg_long_press_rclick", true);
        this.tgHideHud = sp.getBoolean("tg_hide_hud", false);
        this.tgMapScrollMode = Math.max(0, Math.min(1, sp.getInt("tg_map_scroll_mode", 0)));
        this.tgPanSensIdx = Math.max(0, Math.min(2, sp.getInt("tg_pan_sens", 1)));
        if (!editorOnlyMode && this.touchGesturesEnabled && this.tgHideHud) {
            this.hudVisible = false;
        }
        this.gamepadSession = new GamepadManager.Session(activity, this, new GamepadManager.Host() {
            @Override public float getCursorNormX() { return lastTouchNormX; }
            @Override public float getCursorNormY() { return lastTouchNormY; }
            @Override public void setCursorNorm(float nx, float ny) { lastTouchNormX = nx; lastTouchNormY = ny; }
            @Override public boolean isShiftHeld() { return shiftLatched; }
            @Override public void onGamepadActivity() { onExternalInputActivity(); }
            @Override public void onToggleHud() {
                hudVisible = !hudVisible;
                rebuildControlsLayer();
            }
            @Override public void onOpenQuickMenu() { showInGameQuickMenu(); }
            @Override public void onCycleSpeed(int direction) { cycleGameSpeed(direction); }
        });
        this.fpsBadge = new TextView(activity);
        this.fpsBadge.setText("FPS: --");
        this.fpsBadge.setTextSize(10);
        this.fpsBadge.setTextColor(0xFF5CE67C);
        this.fpsBadge.setPadding(dp(8), dp(3), dp(8), dp(3));
        GradientDrawable fpsBg = new GradientDrawable();
        fpsBg.setColor(0x99101613);
        fpsBg.setCornerRadius(dp(8));
        fpsBg.setStroke(dp(1), 0x665CE67C);
        this.fpsBadge.setBackground(fpsBg);
        this.fpsBadge.setClickable(false);
        this.fpsBadge.setFocusable(false);
        this.fpsBadge.setVisibility((!editorOnlyMode && this.showFpsCounter) ? View.VISIBLE : View.GONE);
        LayoutParams fpsLp = new LayoutParams(-2, -2, Gravity.TOP | Gravity.LEFT);
        fpsLp.leftMargin = dp(10);
        fpsLp.topMargin = dp(48);
        addView(this.fpsBadge, fpsLp);

        this.editorBottomBar = buildEditorBottomBar();
        this.editorBottomBar.setVisibility(editMode ? View.VISIBLE : View.GONE);
        LayoutParams barLp = new LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        barLp.bottomMargin = dp(12);
        addView(this.editorBottomBar, barLp);

        this.scaleDetector = new ScaleGestureDetector(activity, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
            private float accum = 0.0f;
            @Override
            public boolean onScale(ScaleGestureDetector d) {
                if (editMode) return true;
                accum += (d.getScaleFactor() - 1.0f) * 10.0f;
                if (Math.abs(accum) >= 1.0f) {
                    Mouse.onAndroidScroll(accum > 0 ? 1.0f : -1.0f);
                    accum = 0.0f;
                }
                return true;
            }
        });

        if (this.glSurfaceView != null) {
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
                float rawX = e.getX();
                float rawY = e.getY();
                int act = e.getActionMasked();
                boolean bogusZeroClick = (rawX == 0f && rawY == 0f)
                    && (act == MotionEvent.ACTION_BUTTON_PRESS || act == MotionEvent.ACTION_BUTTON_RELEASE)
                    && (lastTouchNormX > 0.05f || lastTouchNormY > 0.05f);
                float nx = bogusZeroClick ? lastTouchNormX : Math.max(0f, Math.min(1f, rawX / w));
                float ny = bogusZeroClick ? lastTouchNormY : Math.max(0f, Math.min(1f, rawY / h));
                lastTouchNormX = nx;
                lastTouchNormY = ny;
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
                int w = Math.max(1, v.getWidth());
                int h = Math.max(1, v.getHeight());
                if (ExternalInputHelper.isMouseEvent(e)) {
                    onExternalInputActivity();
                    float rawX = e.getX();
                    float rawY = e.getY();
                    int act = e.getActionMasked();
                    boolean bogusZero = (rawX == 0f && rawY == 0f)
                        && (act == MotionEvent.ACTION_DOWN || act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL)
                        && (lastTouchNormX > 0.05f || lastTouchNormY > 0.05f);
                    float nx = bogusZero ? lastTouchNormX : Math.max(0f, Math.min(1f, rawX / w));
                    float ny = bogusZero ? lastTouchNormY : Math.max(0f, Math.min(1f, rawY / h));
                    lastTouchNormX = nx;
                    lastTouchNormY = ny;
                    if (act == MotionEvent.ACTION_CANCEL) {
                        syncExternalMouseButtons(nx, ny, 0);
                    } else if (act == MotionEvent.ACTION_UP) {
                        syncExternalMouseButtons(nx, ny, ExternalInputHelper.androidButtonStateToMask(e.getButtonState()));
                    } else if (act == MotionEvent.ACTION_DOWN) {
                        int mask = ExternalInputHelper.androidButtonStateToMask(e.getButtonState());
                        if (mask == 0) mask = 1;
                        syncExternalMouseButtons(nx, ny, mask);
                    } else if (act == MotionEvent.ACTION_MOVE) {
                        int mask = ExternalInputHelper.androidButtonStateToMask(e.getButtonState());
                        syncExternalMouseButtons(nx, ny, mask);
                    }
                    return true;
                }

                // Ignore accidental screen touches while thumb is actively steering the Mouse Pad
                if (mouseStickActive) {
                    return true;
                }

                if (touchGesturesEnabled) {
                    return handleSmartTouchGesture(e, w, h);
                }

                int act = e.getActionMasked();
                int btn = rightClickLatched ? 1 : 0;

                if (act == MotionEvent.ACTION_POINTER_DOWN) {
                    touchDragged = true;
                    if (e.getPointerCount() == 2) {
                        if (touchClickMode == 0 && !lClickHeld && glActivePointerId != MotionEvent.INVALID_POINTER_ID) {
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, btn, 0);
                        }
                        glActivePointerId = MotionEvent.INVALID_POINTER_ID;
                        pinchPrevDist = (float) Math.hypot(e.getX(1) - e.getX(0), e.getY(1) - e.getY(0));
                        pinchAccumPx = 0f;
                        pinchActive = true;
                    }
                    return true;
                }
                if (act == MotionEvent.ACTION_MOVE && e.getPointerCount() >= 2) {
                    if (e.getPointerCount() == 2) {
                        float curDist = (float) Math.hypot(e.getX(1) - e.getX(0), e.getY(1) - e.getY(0));
                        if (!pinchActive) {
                            pinchPrevDist = curDist;
                            pinchAccumPx = 0f;
                            pinchActive = true;
                        } else {
                            processPinchDelta(curDist);
                        }
                    }
                    return true;
                }
                if (act == MotionEvent.ACTION_POINTER_UP) {
                    int liftedId = e.getPointerId(e.getActionIndex());
                    if (liftedId == glActivePointerId) {
                        if (touchClickMode == 0 && !lClickHeld) {
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, btn, 0);
                        }
                        glActivePointerId = MotionEvent.INVALID_POINTER_ID;
                    }
                    if (e.getPointerCount() <= 2) {
                        pinchActive = false;
                        pinchPrevDist = 0f;
                        pinchAccumPx = 0f;
                    }
                    return true;
                }
                if (e.getPointerCount() > 1 || pinchActive) {
                    if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                        pinchActive = false;
                        pinchPrevDist = 0f;
                        pinchAccumPx = 0f;
                        glActivePointerId = MotionEvent.INVALID_POINTER_ID;
                    }
                    return true;
                }

                if (act == MotionEvent.ACTION_DOWN) {
                    glActivePointerId = e.getPointerId(0);
                    float px = e.getX(0);
                    float py = e.getY(0);
                    float nx = Math.max(0f, Math.min(1f, px / w));
                    float ny = Math.max(0f, Math.min(1f, py / h));
                    lastTouchNormX = nx;
                    lastTouchNormY = ny;
                    touchDownX = px;
                    touchDownY = py;
                    touchDragged = false;
                    if (touchClickMode == 0 && !lClickHeld) {
                        Mouse.onAndroidTouch(nx, ny, btn, 1);
                    } else {
                        Mouse.onAndroidTouch(nx, ny, -1, 0);
                    }
                } else if (act == MotionEvent.ACTION_MOVE) {
                    if (glActivePointerId == MotionEvent.INVALID_POINTER_ID) return true;
                    int idx = e.findPointerIndex(glActivePointerId);
                    if (idx < 0) return true;
                    float px = e.getX(idx);
                    float py = e.getY(idx);
                    float nx = Math.max(0f, Math.min(1f, px / w));
                    float ny = Math.max(0f, Math.min(1f, py / h));
                    lastTouchNormX = nx;
                    lastTouchNormY = ny;
                    if (!touchDragged && Math.hypot(px - touchDownX, py - touchDownY) > dp(10)) {
                        touchDragged = true;
                    }
                    Mouse.onAndroidTouch(nx, ny, -1, 0);
                } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                    int idx = (glActivePointerId != MotionEvent.INVALID_POINTER_ID) ? e.findPointerIndex(glActivePointerId) : -1;
                    float nx = lastTouchNormX;
                    float ny = lastTouchNormY;
                    if (idx >= 0) {
                        nx = Math.max(0f, Math.min(1f, e.getX(idx) / w));
                        ny = Math.max(0f, Math.min(1f, e.getY(idx) / h));
                        lastTouchNormX = nx;
                        lastTouchNormY = ny;
                    }
                    boolean wasValidPointer = (idx >= 0);
                    glActivePointerId = MotionEvent.INVALID_POINTER_ID;
                    if (wasValidPointer) {
                        if (touchClickMode == 0 && !lClickHeld) {
                            Mouse.onAndroidTouch(nx, ny, btn, 0);
                        } else if (touchClickMode == 1 && !touchDragged && !lClickHeld && act == MotionEvent.ACTION_UP) {
                            final float clickNx = nx;
                            final float clickNy = ny;
                            final int clickBtn = btn;
                            Mouse.onAndroidTouch(clickNx, clickNy, clickBtn, 1);
                            postDelayed(() -> Mouse.onAndroidTouch(clickNx, clickNy, clickBtn, 0), 90);
                        } else {
                            Mouse.onAndroidTouch(nx, ny, -1, 0);
                        }
                    }
                }
                return true;
            });
        }

        post(this::rebuildControlsLayer);
    }

    private LinearLayout buildEditorBottomBar() {
        LinearLayout bar = new LinearLayout(activity);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(6), dp(6), dp(6), dp(6));

        Button addBtn = editorPillButton("+ Add", false);
        addBtn.setOnClickListener(v -> showAddControlDialog());
        bar.addView(addBtn);

        Button editBtn = editorPillButton("Edit", false);
        editBtn.setOnClickListener(v -> showModifySelectedButtonDialog());
        bar.addView(editBtn);

        Button colorsBtn = editorPillButton("Colors", false);
        colorsBtn.setOnClickListener(v -> ControlCustomizer.showGlobalThemeDialog(activity, specs, customizerListener()));
        bar.addView(colorsBtn);

        Button resetBtn = editorPillButton("Reset", false);
        resetBtn.setOnClickListener(v -> {
            specs = ControlsManager.getDefaultLayout();
            selectedSpec = null;
            rebuildControlsLayer();
        });
        bar.addView(resetBtn);

        final Button bgBtn = editorPillButton(showControlBg ? "BG: on" : "BG: off", false);
        bgBtn.setOnClickListener(v -> {
            showControlBg = !showControlBg;
            ControlsManager.setShowBackground(activity, showControlBg);
            bgBtn.setText(showControlBg ? "BG: on" : "BG: off");
            rebuildControlsLayer();
        });
        bar.addView(bgBtn);

        final Button gridBtn = editorPillButton("Grid: off", false);
        gridBtn.setOnClickListener(v -> {
            gridEnabled = !gridEnabled;
            gridBtn.setText(gridEnabled ? "Grid: on" : "Grid: off");
            gridOverlay.setVisibility(gridEnabled ? View.VISIBLE : View.GONE);
        });
        bar.addView(gridBtn);

        Button doneBtn = editorPillButton("Done", true);
        doneBtn.setOnClickListener(v -> {
            ControlsManager.saveLayout(activity, specs);
            if (editorOnlyMode) {
                if (onExitEditor != null) onExitEditor.run();
            } else {
                editMode = false;
                selectedSpec = null;
                applySystemCursorVisibility();
                gridEnabled = false;
                gridOverlay.setVisibility(View.GONE);
                editorBottomBar.setVisibility(View.GONE);
                setBackgroundColor(0xFF000000);
                rebuildControlsLayer();
                Toast.makeText(activity, "Songs of Syx controls saved", Toast.LENGTH_SHORT).show();
            }
        });
        bar.addView(doneBtn);

        return bar;
    }

    private ControlCustomizer.Listener customizerListener() {
        return new ControlCustomizer.Listener() {
            @Override
            public void onControlAdded(ControlButtonSpec spec) {
                specs.add(spec);
                selectedSpec = spec;
                rebuildControlsLayer();
            }
            @Override
            public void onControlDeleted(ControlButtonSpec spec) {
                specs.remove(spec);
                if (selectedSpec == spec) selectedSpec = null;
                rebuildControlsLayer();
            }
            @Override
            public void onChanged() {
                rebuildControlsLayer();
            }
        };
    }

    private int applyAlpha(int color, int defaultAlpha, int opacityPct) {
        int a = Math.round(defaultAlpha * (Math.max(10, Math.min(100, opacityPct)) / 100f));
        return ((a & 0xFF) << 24) | (color & 0x00FFFFFF);
    }

    private android.graphics.Path buildPolygonPath(String shape, float w, float h, float pad) {
        android.graphics.Path p = new android.graphics.Path();
        float cx = w / 2f;
        float cy = h / 2f;
        float rx = Math.max(2f, cx - pad);
        float ry = Math.max(2f, cy - pad);
        if (ControlButtonSpec.SHAPE_DIAMOND.equals(shape)) {
            p.moveTo(cx, cy - ry);
            p.lineTo(cx + rx, cy);
            p.lineTo(cx, cy + ry);
            p.lineTo(cx - rx, cy);
            p.close();
        } else {
            // Hexagon
            for (int i = 0; i < 6; i++) {
                double ang = Math.toRadians(60 * i - 30);
                float px = cx + (float) (rx * Math.cos(ang));
                float py = cy + (float) (ry * Math.sin(ang));
                if (i == 0) p.moveTo(px, py); else p.lineTo(px, py);
            }
            p.close();
        }
        return p;
    }

    private Button editorPillButton(String text, boolean greenDone) {
        Button b = new Button(activity);
        b.setText(text);
        b.setAllCaps(false);
        b.setTextSize(11);
        b.setTextColor(greenDone ? 0xFF0A2912 : 0xFFFFFFFF);
        b.setPadding(dp(14), dp(6), dp(14), dp(6));
        b.setMinimumWidth(0);
        b.setMinimumHeight(0);
        GradientDrawable gd = new GradientDrawable();
        gd.setColor(greenDone ? 0xFF5CE67C : 0xFF0D1114);
        gd.setCornerRadius(dp(14));
        gd.setStroke(dp(1), greenDone ? 0xFF5CE67C : 0xFFD0D5DA);
        b.setBackground(gd);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, dp(36));
        lp.leftMargin = dp(4);
        lp.rightMargin = dp(4);
        b.setLayoutParams(lp);
        return b;
    }

    private boolean rebuildQueued = false;
    private boolean isRebuildingControls = false;

    private void rebuildControlsLayer() {
        if (rebuildQueued) return;
        rebuildQueued = true;
        post(() -> {
            rebuildQueued = false;
            rebuildControlsLayerNow();
        });
    }

    private void rebuildControlsLayerNow() {
        if (isRebuildingControls || controlsLayer == null) return;
        isRebuildingControls = true;
        try {
            controlsLayer.removeAllViews();
            int parentW = Math.max(1, getWidth());
            int parentH = Math.max(1, getHeight());

            for (final ControlButtonSpec spec : specs) {
                if (spec == null) continue;
                boolean isHideButton = "HIDE_HUD".equals(spec.actionType);
                if (!hudVisible && !editMode && !isHideButton) {
                    continue;
                }
                View controlView = spec.isJoystick()
                    ? buildVirtualCameraStick(spec, parentW, parentH)
                    : buildSingleControlButton(spec, parentW, parentH);
                if (controlView != null) {
                    controlsLayer.addView(controlView);
                }
            }
        } finally {
            isRebuildingControls = false;
        }
    }

    private View buildSingleControlButton(final ControlButtonSpec spec, final int parentW, final int parentH) {
        final String shape = spec.effectiveShape();
        final boolean isPoly = ControlButtonSpec.SHAPE_DIAMOND.equals(shape) || ControlButtonSpec.SHAPE_HEXAGON.equals(shape);
        final boolean[] pressedState = new boolean[]{false};

        final TextView tv = new TextView(activity) {
            private final Paint fillP = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint strokeP = new Paint(Paint.ANTI_ALIAS_FLAG);

            @Override
            protected void onDraw(Canvas canvas) {
                if (isPoly) {
                    boolean latched = isSpecLatched(spec);
                    int fill = resolveFillColor(spec, pressedState[0], latched);
                    int stroke = resolveBorderColor(spec, latched);
                    android.graphics.Path path = buildPolygonPath(shape, getWidth(), getHeight(), dp(2));
                    if ((fill >>> 24) > 0) {
                        fillP.setStyle(Paint.Style.FILL);
                        fillP.setColor(fill);
                        canvas.drawPath(path, fillP);
                    }
                    if ((stroke >>> 24) > 0) {
                        strokeP.setStyle(Paint.Style.STROKE);
                        strokeP.setStrokeWidth(dp(2));
                        strokeP.setColor(stroke);
                        canvas.drawPath(path, strokeP);
                    }
                }
                super.onDraw(canvas);
            }
        };
        tv.setText(spec.label);
        tv.setGravity(Gravity.CENTER);
        tv.setTextSize(10);
        tv.setTextColor(resolveTextColor(spec));

        int wPx = dp(spec.effectiveWidthDp());
        int hPx = dp(spec.effectiveHeightDp());
        styleControlDrawable(tv, spec, false);

        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(wPx, hPx);
        lp.leftMargin = Math.max(0, Math.min(parentW - wPx, Math.round(spec.normX * parentW)));
        lp.topMargin = Math.max(0, Math.min(parentH - hPx, Math.round(spec.normY * parentH)));
        tv.setLayoutParams(lp);

        tv.setOnTouchListener(new OnTouchListener() {
            private float dX, dY;
            @Override
            public boolean onTouch(View v, MotionEvent e) {
                if (editMode) {
                    FrameLayout.LayoutParams p = (FrameLayout.LayoutParams) v.getLayoutParams();
                    switch (e.getActionMasked()) {
                        case MotionEvent.ACTION_DOWN:
                            selectedSpec = spec;
                            dX = e.getRawX() - p.leftMargin;
                            dY = e.getRawY() - p.topMargin;
                            pressedState[0] = true;
                            styleControlDrawable(tv, spec, true);
                            tv.invalidate();
                            break;
                        case MotionEvent.ACTION_MOVE:
                            int nx = Math.round(e.getRawX() - dX);
                            int ny = Math.round(e.getRawY() - dY);
                            if (gridEnabled) {
                                int step = dp(16);
                                nx = (nx / step) * step;
                                ny = (ny / step) * step;
                            }
                            nx = Math.max(0, Math.min(parentW - v.getWidth(), nx));
                            ny = Math.max(0, Math.min(parentH - v.getHeight(), ny));
                            p.leftMargin = nx;
                            p.topMargin = ny;
                            v.setLayoutParams(p);
                            spec.normX = (float) nx / Math.max(1, parentW);
                            spec.normY = (float) ny / Math.max(1, parentH);
                            break;
                        case MotionEvent.ACTION_UP:
                            pressedState[0] = false;
                            rebuildControlsLayer();
                            break;
                        case MotionEvent.ACTION_CANCEL:
                            pressedState[0] = false;
                            styleControlDrawable(tv, spec, false);
                            tv.invalidate();
                            break;
                    }
                    return true;
                }

                int act = e.getActionMasked();
                if (act == MotionEvent.ACTION_DOWN) {
                    pressedState[0] = true;
                    handleControlDown(spec);
                    styleControlDrawable(tv, spec, true);
                    tv.invalidate();
                } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                    pressedState[0] = false;
                    handleControlUp(spec);
                    styleControlDrawable(tv, spec, false);
                    tv.invalidate();
                }
                return true;
            }
        });
        return tv;
    }

    private boolean isSpecLatched(ControlButtonSpec spec) {
        return ("RCLICK".equals(spec.actionType) && rightClickLatched)
            || ("MOD_SHIFT".equals(spec.actionType) && shiftLatched)
            || ("MOD_CTRL".equals(spec.actionType) && ctrlLatched)
            || ("MOD_ALT".equals(spec.actionType) && altLatched);
    }

    private int resolveFillColor(ControlButtonSpec spec, boolean pressed, boolean latched) {
        if (spec.bgColor == -1) return pressed ? 0x443A5068 : 0x00000000;
        if (spec.bgColor != 0) {
            int baseAlpha = (showControlBg || editMode) ? (pressed || latched ? 0xCC : 0x88) : (pressed || latched ? 0x66 : 0x00);
            return applyAlpha(spec.bgColor, baseAlpha, spec.opacityPct);
        }
        int defCol = (pressed || latched) ? 0x3A5068 : 0x242C34;
        int defAlpha = (showControlBg || editMode) ? (pressed || latched ? 0xAA : 0x77) : (pressed || latched ? 0x55 : 0x00);
        return applyAlpha(defCol, defAlpha, spec.opacityPct);
    }

    private int resolveBorderColor(ControlButtonSpec spec, boolean latched) {
        if (editMode && selectedSpec == spec) return 0xFF5CE67C;
        if (latched) return 0xFFFFB74D;
        if (spec.borderColor == -1) return 0x00000000;
        if (spec.borderColor != 0) return applyAlpha(spec.borderColor, 0xCC, spec.opacityPct);
        return applyAlpha(0x8A99A8, 0x99, spec.opacityPct);
    }

    private int resolveTextColor(ControlButtonSpec spec) {
        int base = (spec.textColor != 0 && spec.textColor != -1) ? spec.textColor : 0xFFE5EAEE;
        return applyAlpha(base, 0xFF, spec.opacityPct);
    }

    private View buildVirtualCameraStick(final ControlButtonSpec spec, final int parentW, final int parentH) {
        final int szPx = dp(spec.effectiveWidthDp());
        final View stickView = new View(activity) {
            private float knobX = 0f;
            private float knobY = 0f;
            private boolean upHeld = false, downHeld = false, leftHeld = false, rightHeld = false;
            private final Paint ringPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint txtPaint = new Paint(Paint.ANTI_ALIAS_FLAG);

            @Override
            protected void onDraw(Canvas c) {
                float w = getWidth();
                float h = getHeight();
                float cx = w / 2f;
                float cy = h / 2f;
                float r = Math.min(cx, cy) - dp(3);
                String shape = spec.effectiveShape();
                int fillCol = (spec.bgColor == -1) ? 0x00000000
                    : (spec.bgColor != 0
                        ? applyAlpha(spec.bgColor, (showControlBg || editMode) ? 0x77 : 0x00, spec.opacityPct)
                        : ((showControlBg || editMode) ? applyAlpha(0x222A30, 0x55, spec.opacityPct) : 0x00000000));
                int strokeCol = (selectedSpec == spec && editMode) ? 0xFF5CE67C
                    : ((shiftLatched && "DPAD".equals(spec.actionType)) ? 0xFFFFB74D
                        : (spec.borderColor == -1 ? 0x00000000
                            : (spec.borderColor != 0 ? applyAlpha(spec.borderColor, 0xCC, spec.opacityPct)
                                : applyAlpha(0x8A99A8, 0x99, spec.opacityPct))));
                int knobCol = (spec.textColor != 0 && spec.textColor != -1)
                    ? applyAlpha(spec.textColor, 0xCC, spec.opacityPct)
                    : strokeCol;

                fillPaint.setStyle(Paint.Style.FILL);
                fillPaint.setColor(fillCol);
                ringPaint.setStyle(Paint.Style.STROKE);
                ringPaint.setStrokeWidth(dp(2));
                ringPaint.setColor(strokeCol);

                if (ControlButtonSpec.SHAPE_RECT.equals(shape) || ControlButtonSpec.SHAPE_ROUNDED.equals(shape) || ControlButtonSpec.SHAPE_PILL.equals(shape)) {
                    float rad = ControlButtonSpec.SHAPE_RECT.equals(shape) ? dp(2) : dp(16);
                    android.graphics.RectF rect = new android.graphics.RectF(dp(3), dp(3), w - dp(3), h - dp(3));
                    if ((fillCol >>> 24) > 0) c.drawRoundRect(rect, rad, rad, fillPaint);
                    if ((strokeCol >>> 24) > 0) c.drawRoundRect(rect, rad, rad, ringPaint);
                } else if (ControlButtonSpec.SHAPE_DIAMOND.equals(shape) || ControlButtonSpec.SHAPE_HEXAGON.equals(shape)) {
                    android.graphics.Path path = buildPolygonPath(shape, w, h, dp(3));
                    if ((fillCol >>> 24) > 0) c.drawPath(path, fillPaint);
                    if ((strokeCol >>> 24) > 0) c.drawPath(path, ringPaint);
                } else {
                    if ((fillCol >>> 24) > 0) c.drawCircle(cx, cy, r, fillPaint);
                    if ((strokeCol >>> 24) > 0) c.drawCircle(cx, cy, r, ringPaint);
                }

                ringPaint.setColor(knobCol);
                c.drawCircle(cx + knobX, cy + knobY, r * 0.42f, ringPaint);

                // Show short label in edit mode or for custom joysticks
                if (editMode || "CUSTOM_STICK".equals(spec.actionType) || "MOUSE_STICK".equals(spec.actionType)) {
                    String lbl = "MOUSE_STICK".equals(spec.actionType) ? "🖱" : spec.label;
                    if (lbl != null && !lbl.isEmpty()) {
                        txtPaint.setColor(resolveTextColor(spec));
                        txtPaint.setTextAlign(Paint.Align.CENTER);
                        txtPaint.setTextSize(dp(11));
                        c.drawText(lbl, cx + knobX, cy + knobY + dp(4), txtPaint);
                    }
                }
            }

            @Override
            public boolean onTouchEvent(MotionEvent e) {
                if (editMode) {
                    FrameLayout.LayoutParams p = (FrameLayout.LayoutParams) getLayoutParams();
                    switch (e.getActionMasked()) {
                        case MotionEvent.ACTION_DOWN:
                            selectedSpec = spec;
                            knobX = e.getRawX() - p.leftMargin;
                            knobY = e.getRawY() - p.topMargin;
                            invalidate();
                            break;
                        case MotionEvent.ACTION_MOVE:
                            int nx = Math.round(e.getRawX() - knobX);
                            int ny = Math.round(e.getRawY() - knobY);
                            if (gridEnabled) {
                                int step = dp(16);
                                nx = (nx / step) * step;
                                ny = (ny / step) * step;
                            }
                            nx = Math.max(0, Math.min(parentW - getWidth(), nx));
                            ny = Math.max(0, Math.min(parentH - getHeight(), ny));
                            p.leftMargin = nx;
                            p.topMargin = ny;
                            setLayoutParams(p);
                            spec.normX = (float) nx / Math.max(1, parentW);
                            spec.normY = (float) ny / Math.max(1, parentH);
                            break;
                        case MotionEvent.ACTION_UP:
                            knobX = 0f;
                            knobY = 0f;
                            rebuildControlsLayer();
                            break;
                        case MotionEvent.ACTION_CANCEL:
                            knobX = 0f;
                            knobY = 0f;
                            invalidate();
                            break;
                    }
                    return true;
                }

                if ("MOUSE_STICK".equals(spec.actionType)) {
                    float cx = getWidth() / 2f;
                    float cy = getHeight() / 2f;
                    int act = e.getActionMasked();
                    if (act == MotionEvent.ACTION_DOWN) {
                        int idx = e.getActionIndex();
                        msActivePointerId = e.getPointerId(idx);
                        mouseStickActive = true;
                        msDownX = e.getX(idx);
                        msDownY = e.getY(idx);
                        msPrevX = msDownX;
                        msPrevY = msDownY;
                        msPrevTimeMs = e.getEventTime();
                        msDragged = false;
                        long now = System.currentTimeMillis();
                        if (now - msLastTapUpMs < 320L) {
                            msDragClicking = true;
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 1);
                        } else {
                            msDragClicking = false;
                        }
                        knobX = 0f;
                        knobY = 0f;
                        invalidate();
                    } else if (act == MotionEvent.ACTION_MOVE) {
                        int idx = (msActivePointerId != MotionEvent.INVALID_POINTER_ID)
                            ? e.findPointerIndex(msActivePointerId)
                            : -1;
                        if (idx < 0) return true;

                        float curX = e.getX(idx);
                        float curY = e.getY(idx);
                        float ddx = curX - msPrevX;
                        float ddy = curY - msPrevY;
                        long nowMs = e.getEventTime();
                        long dtMs = Math.max(4L, Math.min(50L, nowMs - msPrevTimeMs));
                        msPrevX = curX;
                        msPrevY = curY;
                        msPrevTimeMs = nowMs;

                        // Guard against corrupted OEM multi-touch jump spikes
                        float stepDist = (float) Math.hypot(ddx, ddy);
                        if (stepDist > dp(140)) {
                            return true;
                        }

                        if (!msDragged && Math.hypot(curX - msDownX, curY - msDownY) > dp(6)) {
                            msDragged = true;
                        }

                        if (msDragged && (ddx != 0f || ddy != 0f)) {
                            int sw = Math.max(1, SyxEngineView.this.getWidth());
                            int sh = Math.max(1, SyxEngineView.this.getHeight());
                            float baseSens = MOUSE_SENS_VALUES[Math.max(0, Math.min(3, mouseSensIdx))];
                            float speedPxPerMs = stepDist / dtMs;
                            float accel = Math.max(0.75f, Math.min(1.85f, 0.70f + speedPxPerMs * 0.55f));
                            float gain = baseSens * accel;
                            lastTouchNormX = Math.max(0f, Math.min(1f, lastTouchNormX + (ddx * gain) / sw));
                            lastTouchNormY = Math.max(0f, Math.min(1f, lastTouchNormY + (ddy * gain) / sh));
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, -1, 0);
                        }

                        float kx = curX - cx;
                        float ky = curY - cy;
                        float maxR = Math.max(1f, cx * 0.52f);
                        float dist = (float) Math.hypot(kx, ky);
                        if (dist > maxR && dist > 0f) {
                            kx = (kx / dist) * maxR;
                            ky = (ky / dist) * maxR;
                        }
                        knobX = kx;
                        knobY = ky;
                        invalidate();
                    } else if (act == MotionEvent.ACTION_POINTER_UP) {
                        int liftedId = e.getPointerId(e.getActionIndex());
                        if (liftedId == msActivePointerId) {
                            msActivePointerId = MotionEvent.INVALID_POINTER_ID;
                            mouseStickActive = false;
                            knobX = 0f;
                            knobY = 0f;
                            if (msDragClicking) {
                                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                                msDragClicking = false;
                            }
                            invalidate();
                        }
                    } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                        boolean wasActive = (msActivePointerId != MotionEvent.INVALID_POINTER_ID);
                        msActivePointerId = MotionEvent.INVALID_POINTER_ID;
                        mouseStickActive = false;
                        knobX = 0f;
                        knobY = 0f;
                        if (msDragClicking) {
                            Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                            msDragClicking = false;
                            msLastTapUpMs = 0L;
                        } else if (wasActive && !msDragged && act == MotionEvent.ACTION_UP) {
                            final float tapX = lastTouchNormX;
                            final float tapY = lastTouchNormY;
                            Mouse.onAndroidTouch(tapX, tapY, 0, 1);
                            postDelayed(() -> Mouse.onAndroidTouch(tapX, tapY, 0, 0), 75);
                            msLastTapUpMs = System.currentTimeMillis();
                        } else {
                            msLastTapUpMs = 0L;
                        }
                        invalidate();
                    }
                    return true;
                }

                // 4-Key Joystick (Default WASD or Custom 4 Keys)
                float cx = getWidth() / 2f;
                float cy = getHeight() / 2f;
                int act = e.getActionMasked();
                int kUp = spec.keyUp > 0 ? spec.keyUp : 87;
                int kDown = spec.keyDown > 0 ? spec.keyDown : 83;
                int kLeft = spec.keyLeft > 0 ? spec.keyLeft : 65;
                int kRight = spec.keyRight > 0 ? spec.keyRight : 68;
                boolean defaultWasd = (kUp == 87 && kDown == 83 && kLeft == 65 && kRight == 68);

                if (act == MotionEvent.ACTION_DOWN || act == MotionEvent.ACTION_MOVE) {
                    float dx = e.getX() - cx;
                    float dy = e.getY() - cy;
                    float maxR = cx * 0.52f;
                    float dist = (float) Math.hypot(dx, dy);
                    if (dist > maxR && dist > 0) {
                        dx = (dx / dist) * maxR;
                        dy = (dy / dist) * maxR;
                    }
                    knobX = dx;
                    knobY = dy;
                    float deadZone = cx * 0.20f;
                    boolean wantUp = dy < -deadZone;
                    boolean wantDown = dy > deadZone;
                    boolean wantLeft = dx < -deadZone;
                    boolean wantRight = dx > deadZone;

                    if (defaultWasd && shiftLatched) {
                        KeyBoard.onAndroidKey(340, 1);
                        if (wantUp != upHeld) { KeyBoard.onAndroidKeyMod(265, wantUp ? 1 : 0, 1); upHeld = wantUp; }
                        if (wantDown != downHeld) { KeyBoard.onAndroidKeyMod(264, wantDown ? 1 : 0, 1); downHeld = wantDown; }
                        if (wantLeft != leftHeld) { KeyBoard.onAndroidKeyMod(263, wantLeft ? 1 : 0, 1); leftHeld = wantLeft; }
                        if (wantRight != rightHeld) { KeyBoard.onAndroidKeyMod(262, wantRight ? 1 : 0, 1); rightHeld = wantRight; }
                    } else {
                        if (wantUp != upHeld) { KeyBoard.onAndroidKey(kUp, wantUp ? 1 : 0); upHeld = wantUp; }
                        if (wantDown != downHeld) { KeyBoard.onAndroidKey(kDown, wantDown ? 1 : 0); downHeld = wantDown; }
                        if (wantLeft != leftHeld) { KeyBoard.onAndroidKey(kLeft, wantLeft ? 1 : 0); leftHeld = wantLeft; }
                        if (wantRight != rightHeld) { KeyBoard.onAndroidKey(kRight, wantRight ? 1 : 0); rightHeld = wantRight; }
                    }
                    invalidate();
                } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
                    knobX = 0f;
                    knobY = 0f;
                    if (upHeld) { KeyBoard.onAndroidKey(kUp, 0); KeyBoard.onAndroidKey(265, 0); upHeld = false; }
                    if (downHeld) { KeyBoard.onAndroidKey(kDown, 0); KeyBoard.onAndroidKey(264, 0); downHeld = false; }
                    if (leftHeld) { KeyBoard.onAndroidKey(kLeft, 0); KeyBoard.onAndroidKey(263, 0); leftHeld = false; }
                    if (rightHeld) { KeyBoard.onAndroidKey(kRight, 0); KeyBoard.onAndroidKey(262, 0); rightHeld = false; }
                    invalidate();
                }
                return true;
            }
        };

        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(szPx, szPx);
        lp.leftMargin = Math.max(0, Math.min(parentW - szPx, Math.round(spec.normX * parentW)));
        lp.topMargin = Math.max(0, Math.min(parentH - szPx, Math.round(spec.normY * parentH)));
        stickView.setLayoutParams(lp);
        return stickView;
    }

    private void styleControlDrawable(TextView tv, ControlButtonSpec spec, boolean pressed) {
        String shape = spec.effectiveShape();
        tv.setTextColor(resolveTextColor(spec));
        if (ControlButtonSpec.SHAPE_DIAMOND.equals(shape) || ControlButtonSpec.SHAPE_HEXAGON.equals(shape)) {
            tv.setBackground(null);
            return;
        }
        GradientDrawable gd = new GradientDrawable();
        boolean latched = isSpecLatched(spec);
        gd.setColor(resolveFillColor(spec, pressed, latched));
        if (ControlButtonSpec.SHAPE_CIRCLE.equals(shape)) {
            gd.setCornerRadius(dp(Math.max(spec.effectiveWidthDp(), spec.effectiveHeightDp())));
        } else if (ControlButtonSpec.SHAPE_PILL.equals(shape)) {
            gd.setCornerRadius(dp(spec.effectiveHeightDp()));
        } else if (ControlButtonSpec.SHAPE_RECT.equals(shape)) {
            gd.setCornerRadius(dp(2));
        } else {
            gd.setCornerRadius(dp(10));
        }
        int strokeCol = resolveBorderColor(spec, latched);
        gd.setStroke((strokeCol >>> 24) > 0 ? dp(2) : 0, strokeCol);
        tv.setBackground(gd);
    }

    private void handleControlDown(ControlButtonSpec spec) {
        switch (spec.actionType) {
            case "KEY":
                if (spec.modMask != 0) {
                    if ((spec.modMask & 1) != 0) KeyBoard.onAndroidKey(340, 1);
                    if ((spec.modMask & 2) != 0) KeyBoard.onAndroidKey(341, 1);
                    if ((spec.modMask & 4) != 0) KeyBoard.onAndroidKey(342, 1);
                    KeyBoard.onAndroidKeyMod(spec.keyCode, 1, spec.modMask);
                } else {
                    KeyBoard.onAndroidKey(spec.keyCode, 1);
                }
                break;
            case "CTRL_COMBO":
                KeyBoard.onAndroidCombo(341, spec.keyCode, 1);
                break;
            case "SHIFT_COMBO":
                KeyBoard.onAndroidCombo(340, spec.keyCode, 1);
                break;
            case "ALT_COMBO":
                KeyBoard.onAndroidKey(342, 1);
                KeyBoard.onAndroidKeyMod(spec.keyCode, 1, 4);
                break;
            case "MOD_SHIFT":
                shiftLatched = !shiftLatched;
                KeyBoard.onAndroidKey(340, shiftLatched ? 1 : 0);
                break;
            case "MOD_CTRL":
                ctrlLatched = !ctrlLatched;
                KeyBoard.onAndroidKey(341, ctrlLatched ? 1 : 0);
                break;
            case "MOD_ALT":
                altLatched = !altLatched;
                KeyBoard.onAndroidKey(342, altLatched ? 1 : 0);
                break;
            case "LCLICK":
                lClickHeld = true;
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 1);
                break;
            case "RCLICK":
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 1, 1);
                break;
            case "ZOOM_IN":
            case "ZOOM_IN_N":
                KeyBoard.onAndroidKey(78, 1);
                Mouse.onAndroidScroll(1.0f);
                break;
            case "ZOOM_OUT":
            case "ZOOM_OUT_B":
                KeyBoard.onAndroidKey(66, 1);
                Mouse.onAndroidScroll(-1.0f);
                break;
            case "KEYBOARD":
                requestFocus();
                InputMethodManager imm = (InputMethodManager) activity.getSystemService(Context.INPUT_METHOD_SERVICE);
                if (imm != null) imm.toggleSoftInput(InputMethodManager.SHOW_FORCED, 0);
                break;
            case "HIDE_HUD":
                hudVisible = !hudVisible;
                rebuildControlsLayer();
                break;
            case "MENU":
                showInGameQuickMenu();
                break;
        }
    }

    private void handleControlUp(ControlButtonSpec spec) {
        switch (spec.actionType) {
            case "KEY":
                if (spec.modMask != 0) {
                    KeyBoard.onAndroidKeyMod(spec.keyCode, 0, spec.modMask);
                    if ((spec.modMask & 1) != 0 && !shiftLatched) KeyBoard.onAndroidKey(340, 0);
                    if ((spec.modMask & 2) != 0 && !ctrlLatched) KeyBoard.onAndroidKey(341, 0);
                    if ((spec.modMask & 4) != 0 && !altLatched) KeyBoard.onAndroidKey(342, 0);
                } else {
                    KeyBoard.onAndroidKey(spec.keyCode, 0);
                }
                break;
            case "CTRL_COMBO":
                KeyBoard.onAndroidCombo(341, spec.keyCode, 0);
                break;
            case "SHIFT_COMBO":
                KeyBoard.onAndroidCombo(340, spec.keyCode, 0);
                break;
            case "ALT_COMBO":
                KeyBoard.onAndroidKeyMod(spec.keyCode, 0, 4);
                if (!altLatched) KeyBoard.onAndroidKey(342, 0);
                break;
            case "ZOOM_IN":
            case "ZOOM_IN_N":
                KeyBoard.onAndroidKey(78, 0);
                break;
            case "ZOOM_OUT":
            case "ZOOM_OUT_B":
                KeyBoard.onAndroidKey(66, 0);
                break;
            case "LCLICK":
                lClickHeld = false;
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                break;
            case "RCLICK":
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 1, 0);
                break;
        }
    }

    private void showInGameQuickMenu() {
        String dragModeLabel = touchClickMode == 0
            ? "Touch Drag: Direct Click & Drag (Tap to change)"
            : (touchClickMode == 1
                ? "Touch Drag: Tap to Click, Drag Moves Cursor (No M1 Spam)"
                : "Touch Drag: Move Cursor Only (Use L-CLK / Mouse Pad)");
        String[] sensNames = {"Slow (Precise)", "Normal", "Fast", "Ultra"};
        String sensLabel = "Mouse Pad Speed: " + sensNames[Math.max(0, Math.min(3, mouseSensIdx))] + " (Tap to change)";
        String[] panSensNames = {"Slow (Precise)", "Normal", "Fast"};
        String panModeLabel = !tgMapDragEnabled
            ? "Map Scroll Gesture: OFF (Tap to change)"
            : (tgMapScrollMode == 0
                ? "Map Scroll Gesture: 1-Finger Drag (Tap for 2-Finger)"
                : "Map Scroll Gesture: 2-Finger Drag (Tap for 1-Finger)");
        String panSensLabel = "Map Scroll Sensitivity: " + panSensNames[Math.max(0, Math.min(2, tgPanSensIdx))] + " (Tap to change)";
        boolean gpOn = GamepadManager.isEnabled(activity);
        String[] items = {
            showFpsCounter ? "FPS Counter: ON (Tap to Hide)" : "FPS Counter: OFF (Tap to Show)",
            "Edit On-Screen Controls",
            touchGesturesEnabled ? "Screen Touch Gestures: ON (Tap to Disable)" : "Screen Touch Gestures: OFF (Tap to Enable)",
            panModeLabel,
            panSensLabel,
            gpOn ? "Physical Controller / Gamepad: ON (Tap to Disable)" : "Physical Controller / Gamepad: OFF (Tap to Enable)",
            "Customize Controller Button Bindings...",
            dragModeLabel,
            sensLabel,
            autoHideHudOnExtInput ? "External Input Auto-Hide HUD: ON" : "External Input Auto-Hide HUD: OFF",
            hideSystemMouseCursor ? "Hide Android System Pointer: ON" : "Hide Android System Pointer: OFF",
            rightClickLatched ? "Touch Button: Right-Click (Tap for Left-Click)" : "Touch Button: Left-Click (Tap for Right-Click)",
            "Take Screenshot (Print Screen)",
            "Toggle Debugger / Stats (F11)",
            "Quicksave (Ctrl + S)",
            "View Engine Console Logs",
            "Reset Controls to Songs of Syx Default"
        };
        new AlertDialog.Builder(activity)
            .setTitle("SyxDroid v1.0.6 Quick Menu")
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
                    touchGesturesEnabled = !touchGesturesEnabled;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("tg_enabled", touchGesturesEnabled).apply();
                    if (!touchGesturesEnabled) {
                        stopGestureMapPan();
                        removeCallbacks(tgLongPressRunnable);
                    }
                    if (tgHideHud) {
                        hudVisible = !touchGesturesEnabled;
                        rebuildControlsLayer();
                    }
                    Toast.makeText(activity, touchGesturesEnabled
                        ? "Screen Gestures ON"
                        : "Screen Gestures OFF (Classic Touch Controls)", Toast.LENGTH_SHORT).show();
                } else if (which == 3) {
                    if (!tgMapDragEnabled) {
                        tgMapDragEnabled = true;
                        tgMapScrollMode = 0;
                    } else if (tgMapScrollMode == 0) {
                        tgMapScrollMode = 1;
                    } else {
                        tgMapScrollMode = 0;
                    }
                    touchGesturesEnabled = true;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit()
                        .putBoolean("tg_enabled", true)
                        .putBoolean("tg_map_drag", true)
                        .putInt("tg_map_scroll_mode", tgMapScrollMode)
                        .apply();
                    Toast.makeText(activity, tgMapScrollMode == 0
                        ? "Map Scroll: 1-Finger Drag (Double-Tap+Drag to Place)"
                        : "Map Scroll: 2-Finger Drag (1-Finger Free for Click & Drag)", Toast.LENGTH_SHORT).show();
                } else if (which == 4) {
                    tgPanSensIdx = (tgPanSensIdx + 1) % 3;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putInt("tg_pan_sens", tgPanSensIdx).apply();
                    Toast.makeText(activity, "Map Scroll Sensitivity: " + panSensNames[tgPanSensIdx], Toast.LENGTH_SHORT).show();
                } else if (which == 5) {
                    boolean next = !GamepadManager.isEnabled(activity);
                    GamepadManager.setEnabled(activity, next);
                    if (gamepadSession != null) gamepadSession.reloadPrefs();
                    Toast.makeText(activity, "Physical Controller Support: " + (next ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 6) {
                    GamepadManager.showRemapDialog(activity, () -> {
                        if (gamepadSession != null) gamepadSession.reloadPrefs();
                    });
                } else if (which == 7) {
                    touchClickMode = (touchClickMode + 1) % 3;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putInt("touch_click_mode", touchClickMode).apply();
                    String msg = touchClickMode == 0
                        ? "Direct Click & Drag"
                        : (touchClickMode == 1 ? "Tap to Click (Drag Moves Cursor Only)" : "Move Cursor Only (No Touch Click)");
                    Toast.makeText(activity, "Touch Mode: " + msg, Toast.LENGTH_SHORT).show();
                } else if (which == 8) {
                    mouseSensIdx = (mouseSensIdx + 1) % 4;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putInt("mouse_pad_sens", mouseSensIdx).apply();
                    Toast.makeText(activity, "Mouse Pad Speed: " + sensNames[mouseSensIdx], Toast.LENGTH_SHORT).show();
                } else if (which == 9) {
                    autoHideHudOnExtInput = !autoHideHudOnExtInput;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("ext_autohide_hud", autoHideHudOnExtInput).apply();
                    Toast.makeText(activity, "Auto-Hide HUD on External Input: " + (autoHideHudOnExtInput ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 10) {
                    hideSystemMouseCursor = !hideSystemMouseCursor;
                    activity.getSharedPreferences("syxdroid_instances_v1", Context.MODE_PRIVATE)
                        .edit().putBoolean("ext_hide_os_cursor", hideSystemMouseCursor).apply();
                    applySystemCursorVisibility();
                    Toast.makeText(activity, "Hide System Pointer: " + (hideSystemMouseCursor ? "ON" : "OFF"), Toast.LENGTH_SHORT).show();
                } else if (which == 11) {
                    rightClickLatched = !rightClickLatched;
                    rebuildControlsLayer();
                } else if (which == 12) {
                    tapKey(283);
                    Toast.makeText(activity, "Screenshot saved!", Toast.LENGTH_SHORT).show();
                } else if (which == 13) {
                    tapKey(300);
                } else if (which == 14) {
                    KeyBoard.onAndroidCombo(341, 83, 1);
                    KeyBoard.onAndroidCombo(341, 83, 0);
                } else if (which == 15) {
                    showLogsDialog(activity, "Engine Console Logs", getLogs());
                } else if (which == 16) {
                    specs = ControlsManager.getDefaultLayout();
                    ControlsManager.saveLayout(activity, specs);
                    rebuildControlsLayer();
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }

    private void showAddControlDialog() {
        ControlCustomizer.showAddControlDialog(activity, specs, customizerListener());
    }

    private void showModifySelectedButtonDialog() {
        ControlCustomizer.showEditControlDialog(activity, selectedSpec, specs, customizerListener());
    }

    private final class GridOverlayView extends View {
        private final Paint p = new Paint();
        GridOverlayView(Context c) {
            super(c);
            p.setColor(0x335CE67C);
            p.setStrokeWidth(1f);
        }
        @Override
        protected void onDraw(Canvas canvas) {
            int step = dp(16);
            int w = getWidth();
            int h = getHeight();
            for (int x = 0; x < w; x += step) canvas.drawLine(x, 0, x, h, p);
            for (int y = 0; y < h; y += step) canvas.drawLine(0, y, w, y, p);
        }
    }

    @Override
    protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        if (w > 0 && h > 0) {
            post(this::rebuildControlsLayer);
        }
    }

    private static void tapKey(int key) {
        KeyBoard.onAndroidKey(key, 1);
        KeyBoard.onAndroidKey(key, 0);
    }

    public boolean isControlsEditMode() {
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
            Toast.makeText(activity, "External Controller / M+KB active — Touch HUD hidden (tap 👁 to show)", Toast.LENGTH_SHORT).show();
        }
    }

    private void applySystemCursorVisibility() {
        if (Build.VERSION.SDK_INT >= 24 && glSurfaceView != null) {
            int iconType = (!editMode && hideSystemMouseCursor) ? PointerIcon.TYPE_NULL : PointerIcon.TYPE_ARROW;
            glSurfaceView.setPointerIcon(PointerIcon.getSystemIcon(activity, iconType));
        }
    }

    public boolean handleExternalGenericMotionEvent(MotionEvent event) {
        if (editMode || event == null) return false;
        if (gamepadSession != null && gamepadSession.onGenericMotionEvent(event)) {
            return true;
        }
        return false;
    }

    private void cycleGameSpeed(int direction) {
        cycleGameSpeed(direction, true);
    }

    private void cycleGameSpeed(int direction, boolean showToast) {
        int[] speedKeys = {50, 51, 52}; // 1x, 5x, 25x
        String[] speedLabels = {"1x", "5x", "25x"};
        if (direction > 0) {
            currentSpeedStep = (currentSpeedStep + 1) % speedKeys.length;
        } else {
            currentSpeedStep = (currentSpeedStep + speedKeys.length - 1) % speedKeys.length;
        }
        tapKey(speedKeys[currentSpeedStep]);
        if (showToast) {
            Toast.makeText(activity, "Game Speed: " + speedLabels[currentSpeedStep], Toast.LENGTH_SHORT).show();
        }
    }

    private boolean processPinchDelta(float curDist) {
        if (pinchPrevDist <= 0f) {
            pinchPrevDist = curDist;
            return false;
        }
        float delta = curDist - pinchPrevDist;
        pinchPrevDist = curDist;
        pinchAccumPx += delta;
        float stepPx = dp(22);
        boolean zoomed = false;
        int steps = 0;
        while (Math.abs(pinchAccumPx) >= stepPx && steps < 3) {
            float dir = pinchAccumPx > 0f ? 1.0f : -1.0f;
            Mouse.onAndroidScroll(dir);
            pinchAccumPx -= dir * stepPx;
            zoomed = true;
            steps++;
        }
        return zoomed;
    }

    private void onGestureLongPress() {
        if (touchGesturesEnabled && tgLongPressRClick && !tgMoved && !tgDragClickMode && tgMaxPointers == 1 && !editMode) {
            tgLongPressFired = true;
            final float rx = lastTouchNormX;
            final float ry = lastTouchNormY;
            Mouse.onAndroidTouch(rx, ry, 1, 1);
            postDelayed(() -> Mouse.onAndroidTouch(rx, ry, 1, 0), 80);
        }
    }

    private void stopGestureMapPan() {
        if (tgPanUp) { KeyBoard.onAndroidKey(87, 0); KeyBoard.onAndroidKey(265, 0); tgPanUp = false; }
        if (tgPanDown) { KeyBoard.onAndroidKey(83, 0); KeyBoard.onAndroidKey(264, 0); tgPanDown = false; }
        if (tgPanLeft) { KeyBoard.onAndroidKey(65, 0); KeyBoard.onAndroidKey(263, 0); tgPanLeft = false; }
        if (tgPanRight) { KeyBoard.onAndroidKey(68, 0); KeyBoard.onAndroidKey(262, 0); tgPanRight = false; }
        if (tgPanShiftHeld) {
            tgPanShiftHeld = false;
            if (!shiftLatched) KeyBoard.onAndroidKey(340, 0);
        }
    }

    private void setGesturePanKeys(boolean wantUp, boolean wantDown, boolean wantLeft, boolean wantRight) {
        boolean slowCam = (tgPanSensIdx == 0) || shiftLatched;
        if (slowCam) {
            if (!tgPanShiftHeld && (wantUp || wantDown || wantLeft || wantRight)) {
                tgPanShiftHeld = true;
                KeyBoard.onAndroidKey(340, 1);
            }
            if (wantUp != tgPanUp) { KeyBoard.onAndroidKeyMod(265, wantUp ? 1 : 0, 1); KeyBoard.onAndroidKey(87, 0); tgPanUp = wantUp; }
            if (wantDown != tgPanDown) { KeyBoard.onAndroidKeyMod(264, wantDown ? 1 : 0, 1); KeyBoard.onAndroidKey(83, 0); tgPanDown = wantDown; }
            if (wantLeft != tgPanLeft) { KeyBoard.onAndroidKeyMod(263, wantLeft ? 1 : 0, 1); KeyBoard.onAndroidKey(65, 0); tgPanLeft = wantLeft; }
            if (wantRight != tgPanRight) { KeyBoard.onAndroidKeyMod(262, wantRight ? 1 : 0, 1); KeyBoard.onAndroidKey(68, 0); tgPanRight = wantRight; }
        } else {
            if (tgPanShiftHeld) {
                tgPanShiftHeld = false;
                if (!shiftLatched) KeyBoard.onAndroidKey(340, 0);
            }
            if (wantUp != tgPanUp) { KeyBoard.onAndroidKey(87, wantUp ? 1 : 0); KeyBoard.onAndroidKey(265, 0); tgPanUp = wantUp; }
            if (wantDown != tgPanDown) { KeyBoard.onAndroidKey(83, wantDown ? 1 : 0); KeyBoard.onAndroidKey(264, 0); tgPanDown = wantDown; }
            if (wantLeft != tgPanLeft) { KeyBoard.onAndroidKey(65, wantLeft ? 1 : 0); KeyBoard.onAndroidKey(263, 0); tgPanLeft = wantLeft; }
            if (wantRight != tgPanRight) { KeyBoard.onAndroidKey(68, wantRight ? 1 : 0); KeyBoard.onAndroidKey(262, 0); tgPanRight = wantRight; }
        }
    }

    private boolean applyGestureMapPan(float ddx, float ddy) {
        float step = (float) Math.hypot(ddx, ddy);
        float minStep = tgPanSensIdx == 0 ? dp(4) : (tgPanSensIdx == 2 ? dp(1) : dp(3));
        long coastMs = tgPanSensIdx == 0 ? 70L : (tgPanSensIdx == 2 ? 155L : 95L);
        if (step < minStep) return false;
        float minAxis = Math.max(dp(1), step * 0.30f);
        boolean panLeft = ddx > minAxis;
        boolean panRight = ddx < -minAxis;
        boolean panUp = ddy > minAxis;
        boolean panDown = ddy < -minAxis;
        setGesturePanKeys(panUp, panDown, panLeft, panRight);
        removeCallbacks(tgPanStopRunnable);
        postDelayed(tgPanStopRunnable, coastMs);
        return true;
    }

    private boolean handleSmartTouchGesture(MotionEvent e, int w, int h) {
        int act = e.getActionMasked();
        int pCount = e.getPointerCount();
        long now = System.currentTimeMillis();
        boolean oneFingerPanMode = tgMapDragEnabled && tgMapScrollMode == 0;
        boolean twoFingerPanMode = tgMapDragEnabled && tgMapScrollMode == 1;

        if (act == MotionEvent.ACTION_DOWN) {
            glActivePointerId = e.getPointerId(0);
            tgMaxPointers = 1;
            tgGestureStartMs = now;
            tgPinchOccurred = false;
            tgTwoFingerSwiped = false;
            tgTwoPanActive = false;
            pinchActive = false;
            pinchPrevDist = 0f;
            pinchAccumPx = 0f;
            tgMoved = false;
            tgLongPressFired = false;
            stopGestureMapPan();
            removeCallbacks(tgPanStopRunnable);
            removeCallbacks(tgLongPressRunnable);

            float px = e.getX(0);
            float py = e.getY(0);
            float nx = Math.max(0f, Math.min(1f, px / w));
            float ny = Math.max(0f, Math.min(1f, py / h));
            lastTouchNormX = nx;
            lastTouchNormY = ny;
            tgDownX = px;
            tgDownY = py;
            tgPrevX = px;
            tgPrevY = py;

            if (oneFingerPanMode && !lClickHeld) {
                boolean isDoubleTapDrag = (now - tgLastTapUpMs < 340L)
                    && Math.hypot(px - tgLastTapX, py - tgLastTapY) < dp(52);
                if (isDoubleTapDrag) {
                    tgDragClickMode = true;
                    Mouse.onAndroidTouch(nx, ny, 0, 1);
                } else {
                    tgDragClickMode = false;
                    Mouse.onAndroidTouch(nx, ny, -1, 0);
                    if (tgLongPressRClick) {
                        postDelayed(tgLongPressRunnable, 420);
                    }
                }
            } else {
                tgDragClickMode = false;
                int btn = rightClickLatched ? 1 : 0;
                if (touchClickMode == 0 && !lClickHeld) {
                    Mouse.onAndroidTouch(nx, ny, btn, 1);
                } else {
                    Mouse.onAndroidTouch(nx, ny, -1, 0);
                    if (tgLongPressRClick && !lClickHeld) {
                        postDelayed(tgLongPressRunnable, 420);
                    }
                }
            }
            return true;
        }

        if (act == MotionEvent.ACTION_POINTER_DOWN) {
            removeCallbacks(tgLongPressRunnable);
            removeCallbacks(tgPanStopRunnable);
            stopGestureMapPan();
            if (tgDragClickMode) {
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                tgDragClickMode = false;
            } else if (!oneFingerPanMode && touchClickMode == 0 && !lClickHeld && tgMaxPointers == 1) {
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, rightClickLatched ? 1 : 0, 0);
            }
            if (pCount > tgMaxPointers) tgMaxPointers = pCount;
            if (pCount == 2) {
                tgTwoStartX = (e.getX(0) + e.getX(1)) * 0.5f;
                tgTwoStartY = (e.getY(0) + e.getY(1)) * 0.5f;
                tgTwoPrevMidX = tgTwoStartX;
                tgTwoPrevMidY = tgTwoStartY;
                tgTwoStartDist = (float) Math.hypot(e.getX(1) - e.getX(0), e.getY(1) - e.getY(0));
                pinchPrevDist = tgTwoStartDist;
                pinchAccumPx = 0f;
                pinchActive = false;
                tgTwoPanActive = false;
            }
            return true;
        }

        if (act == MotionEvent.ACTION_MOVE) {
            if (pCount >= 2) {
                if (pCount == 2) {
                    float curDist = (float) Math.hypot(e.getX(1) - e.getX(0), e.getY(1) - e.getY(0));
                    float midX = (e.getX(0) + e.getX(1)) * 0.5f;
                    float midY = (e.getY(0) + e.getY(1)) * 0.5f;
                    float distFromStart = Math.abs(curDist - tgTwoStartDist);
                    float midFromStart = (float) Math.hypot(midX - tgTwoStartX, midY - tgTwoStartY);

                    if (twoFingerPanMode) {
                        if (!tgPinchOccurred && !tgTwoPanActive) {
                            if (distFromStart > dp(16) && distFromStart >= midFromStart * 0.65f) {
                                tgPinchOccurred = true;
                                pinchActive = true;
                                pinchPrevDist = tgTwoStartDist;
                                pinchAccumPx = 0f;
                            } else if (midFromStart > dp(14)) {
                                tgTwoPanActive = true;
                                tgTwoPrevMidX = midX;
                                tgTwoPrevMidY = midY;
                            }
                        }
                        if (tgPinchOccurred) {
                            processPinchDelta(curDist);
                        } else if (tgTwoPanActive) {
                            if (applyGestureMapPan(midX - tgTwoPrevMidX, midY - tgTwoPrevMidY)) {
                                tgTwoPrevMidX = midX;
                                tgTwoPrevMidY = midY;
                            }
                        }
                    } else {
                        if (!tgPinchOccurred && distFromStart > dp(14)) {
                            tgPinchOccurred = true;
                            pinchActive = true;
                            pinchPrevDist = tgTwoStartDist;
                            pinchAccumPx = 0f;
                        }
                        if (tgPinchOccurred) {
                            processPinchDelta(curDist);
                        } else if (tgTwoFingerEnabled && !tgTwoFingerSwiped) {
                            float adx = midX - tgTwoStartX;
                            float ady = midY - tgTwoStartY;
                            if (Math.abs(adx) > dp(52) && Math.abs(adx) > Math.abs(ady) * 1.5f) {
                                tgTwoFingerSwiped = true;
                                cycleGameSpeed(adx > 0 ? 1 : -1, false);
                            }
                        }
                    }
                }
                return true;
            }

            if (tgMaxPointers > 1 || glActivePointerId == MotionEvent.INVALID_POINTER_ID) return true;
            int idx = e.findPointerIndex(glActivePointerId);
            if (idx < 0) return true;
            float px = e.getX(idx);
            float py = e.getY(idx);
            float nx = Math.max(0f, Math.min(1f, px / w));
            float ny = Math.max(0f, Math.min(1f, py / h));

            if (!tgMoved && Math.hypot(px - tgDownX, py - tgDownY) > dp(10)) {
                tgMoved = true;
                removeCallbacks(tgLongPressRunnable);
            }

            if (tgDragClickMode || !oneFingerPanMode) {
                lastTouchNormX = nx;
                lastTouchNormY = ny;
                Mouse.onAndroidTouch(nx, ny, -1, 0);
            } else if (tgMoved && !tgLongPressFired) {
                if (applyGestureMapPan(px - tgPrevX, py - tgPrevY)) {
                    tgPrevX = px;
                    tgPrevY = py;
                }
            }
            return true;
        }

        if (act == MotionEvent.ACTION_POINTER_UP) {
            if (pCount <= 2) {
                pinchActive = false;
                pinchPrevDist = 0f;
                pinchAccumPx = 0f;
                stopGestureMapPan();
                removeCallbacks(tgPanStopRunnable);
            }
            return true;
        }

        if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) {
            removeCallbacks(tgLongPressRunnable);
            removeCallbacks(tgPanStopRunnable);
            stopGestureMapPan();
            pinchActive = false;
            pinchPrevDist = 0f;
            pinchAccumPx = 0f;

            int maxP = tgMaxPointers;
            tgMaxPointers = 0;
            glActivePointerId = MotionEvent.INVALID_POINTER_ID;

            if (maxP >= 2) {
                if (act == MotionEvent.ACTION_UP && tgTwoFingerEnabled && !tgPinchOccurred && !tgTwoFingerSwiped && !tgTwoPanActive && (now - tgGestureStartMs) < 380L) {
                    if (maxP == 2) {
                        tapKey(49); // Silent Pause / Resume (no toast pop-up)
                    } else {
                        cycleGameSpeed(1, false); // Silent 3-Finger Tap -> Cycle Speed
                    }
                }
                tgTwoPanActive = false;
                return true;
            }

            if (tgDragClickMode) {
                Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, 0, 0);
                tgDragClickMode = false;
                tgLastTapUpMs = 0L;
                return true;
            }

            if (oneFingerPanMode) {
                if (act == MotionEvent.ACTION_UP && !tgMoved && !tgLongPressFired && !lClickHeld) {
                    final float cx = lastTouchNormX;
                    final float cy = lastTouchNormY;
                    final int btn = rightClickLatched ? 1 : 0;
                    Mouse.onAndroidTouch(cx, cy, btn, 1);
                    postDelayed(() -> Mouse.onAndroidTouch(cx, cy, btn, 0), 75);
                    tgLastTapUpMs = now;
                    tgLastTapX = tgDownX;
                    tgLastTapY = tgDownY;
                } else {
                    tgLastTapUpMs = 0L;
                }
            } else {
                int btn = rightClickLatched ? 1 : 0;
                if (touchClickMode == 0 && !lClickHeld) {
                    Mouse.onAndroidTouch(lastTouchNormX, lastTouchNormY, btn, 0);
                } else if (touchClickMode == 1 && !tgMoved && !tgLongPressFired && !lClickHeld && act == MotionEvent.ACTION_UP) {
                    final float cx = lastTouchNormX;
                    final float cy = lastTouchNormY;
                    Mouse.onAndroidTouch(cx, cy, btn, 1);
                    postDelayed(() -> Mouse.onAndroidTouch(cx, cy, btn, 0), 90);
                }
            }
            return true;
        }
        return true;
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        stopGestureMapPan();
        removeCallbacks(tgPanStopRunnable);
        removeCallbacks(tgLongPressRunnable);
        if (gamepadSession != null) gamepadSession.stopAll();
    }

    public boolean handleExternalKeyEvent(KeyEvent event) {
        if (editMode || event == null) return false;
        if (gamepadSession != null && gamepadSession.onKeyEvent(event)) {
            return true;
        }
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
    }

    private static synchronized void appendLog(String s) {
        if (logBuffer.length() > 40000) {
            logBuffer.delete(0, 10000);
        }
        logBuffer.append(s);
    }

    public static synchronized void clearLogs() {
        logBuffer.setLength(0);
    }

    public static synchronized String getLogs() {
        return logBuffer.length() == 0 ? "(No logs yet)" : logBuffer.toString();
    }

    private static void hookStdStreams() {
        PrintStream teeOut = new PrintStream(new OutputStream() {
            private final StringBuilder line = new StringBuilder();
            @Override
            public synchronized void write(int b) {
                char c = (char) b;
                line.append(c);
                if (c == '\n') {
                    String s = line.toString();
                    line.setLength(0);
                    appendLog(s);
                    android.util.Log.i("SyxNative", s.trim());
                }
            }
        }, true);
        System.setOut(teeOut);
        System.setErr(teeOut);
    }

    @Override
    public void onSurfaceCreated(GL10 gl, EGLConfig config) {
        int w = getWidth();
        int h = getHeight();
        if (w > 0 && h > 0) {
            this.surfaceW = w;
            this.surfaceH = h;
            GraphicContext.androidSurfaceWidth = w;
            GraphicContext.androidSurfaceHeight = h;
        }
    }

    @Override
    public void onSurfaceChanged(GL10 gl, int width, int height) {
        this.surfaceW = Math.max(1, width);
        this.surfaceH = Math.max(1, height);
        GraphicContext.androidSurfaceWidth = this.surfaceW;
        GraphicContext.androidSurfaceHeight = this.surfaceH;
        if (CORE.getGraphics() != null) {
            CORE.getGraphics().updateAndroidSurfaceSize(this.surfaceW, this.surfaceH);
        }
    }

    @Override
    public void onDrawFrame(GL10 gl) {
        if (editorOnlyMode || crashed || surfaceW <= 0 || surfaceH <= 0) {
            return;
        }
        try {
            if (!started) {
                started = true;
                SyxGameImporter.repairLegacyImportIfNeeded(instanceRoot);
                System.setProperty("syx.root", instanceRoot.getAbsolutePath());
                GraphicContext.androidSurfaceWidth = this.surfaceW;
                GraphicContext.androidSurfaceHeight = this.surfaceH;
                CORE.androidLoopMode = true;

                appendLog("[SyxDroid v1.0.6 by SHAGAABI] Booting Songs of Syx PC Engine " + VERSION.VERSION_STRING + "...\n");
                appendLog("[SNAKE2D] ---Turnip Driver: " + System.getProperty("syx.turnip.active", "None (System Default)") + "\n");
                CORE.onAndroidCleanExit = () -> activity.runOnUiThread(() -> {
                    if (glSurfaceView != null) {
                        glSurfaceView.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
                        glSurfaceView.onPause();
                    }
                    activity.finishAffinity();
                    new android.os.Handler(android.os.Looper.getMainLooper()).postDelayed(() -> System.exit(0), 150);
                });
                CORE.init(new ErrorHandler());
                LSettings s = new LSettings();
                if (System.getProperty("syx.easyfont") != null) {
                    s.easy.set(Integer.parseInt(System.getProperty("syx.easyfont", "0")));
                }
                String lang = s.lang.get();
                PATHS.init(s.mods.get(), lang != null && lang.length() > 0 ? lang : null, s.easy.get() == 1);
                D.init();
                Menu.start();
            }
            CORE.onAndroidFrame();
            if (showFpsCounter) {
                fpsFrameCount++;
                long nowMs = System.currentTimeMillis();
                long diff = nowMs - fpsLastTimeMs;
                if (diff >= 500L) {
                    final int currentFps = Math.round((fpsFrameCount * 1000f) / diff);
                    fpsFrameCount = 0;
                    fpsLastTimeMs = nowMs;
                    activity.runOnUiThread(() -> fpsBadge.setText("FPS: " + currentFps));
                }
            }
        } catch (Throwable t) {
            oomEmergencyReserve = null; crashed = true;
            StringWriter sw = new StringWriter();
            t.printStackTrace(new PrintWriter(sw));
            if (CORE.updateException != null && CORE.updateException != t) {
                sw.append("\n--- Root Updater Cause ---\n");
                CORE.updateException.printStackTrace(new PrintWriter(sw));
            }
            final String trace = sw.toString();
            appendLog("\n=== ENGINE CRASH ===\n" + trace + "\n");
            CrashDetective.recordCrash(activity, "SyxEngineView.onDrawFrame", t);
            android.util.Log.e("SyxNative", "Engine crashed", t);
            String diagBanner = "";
            if (trace.contains("Errors$DataError")) {
                if (trace.contains("POPULATION_CAPACITY_MAX") || trace.contains("world/config/General.txt")) {
                    diagBanner = "=== LIKELY CAUSE: WRONG GAME VERSION ===\n"
                        + "SyxDroid v1.0.6 runs on the Songs of Syx V71 (0.71.x) engine.\n"
                        + "Your imported PC game files appear to be from an older or incompatible version (e.g. V66–V70 or the older Steam Demo).\n"
                        + "Fix: Re-import a Songs of Syx V71 PC .ZIP archive.\n\n";
                } else if (trace.contains("zipdata/data/assets/")) {
                    diagBanner = "=== LIKELY CAUSE: GAME BUILD / ASSET MISMATCH ===\n"
                        + "SyxDroid v1.0.6 runs on Songs of Syx V71 (0.71.96 + newer build compatibility).\n"
                        + "A PC asset file key did not match (either from an older pre-V71 copy or a brand-new Steam V71 patch).\n"
                        + "If you are on the latest Steam V71 build, copy & share this log on r/SyxDroid so we can patch this key.\n\n";
                } else if (trace.contains("IconMaker") || trace.contains("ModInfo")) {
                    diagBanner = "=== LIKELY CAUSE: OUTDATED MOD ===\n"
                        + "One of your enabled mods is not compatible with Songs of Syx V71.\n"
                        + "Fix: Open Mods and disable any non-V71 mods.\n\n";
                }
            }
            final String fullDiag = diagBanner + getLogs();
            activity.runOnUiThread(() -> showLogsDialog(activity, "Crash Diagnostic", fullDiag));
        }
    }

    private int dp(int v) {
        return Math.round(v * activity.getResources().getDisplayMetrics().density);
    }

    public static void showLogsDialog(Activity activity, String title, String content) {
        ScrollView scroll = new ScrollView(activity);
        TextView tv = new TextView(activity);
        tv.setText(content);
        tv.setTextSize(10);
        tv.setTextColor(0xFFE0E0E0);
        tv.setBackgroundColor(0xFF121212);
        tv.setPadding(24, 24, 24, 24);
        tv.setTextIsSelectable(true);
        scroll.addView(tv);

        new AlertDialog.Builder(activity)
            .setTitle(title)
            .setView(scroll)
            .setPositiveButton("Copy", (d, w) -> {
                ClipboardManager cm = (ClipboardManager) activity.getSystemService(Context.CLIPBOARD_SERVICE);
                if (cm != null) {
                    cm.setPrimaryClip(ClipData.newPlainText("SyxLogs", content));
                }
            })
            .setNegativeButton("Close", null)
            .show();
    }
}

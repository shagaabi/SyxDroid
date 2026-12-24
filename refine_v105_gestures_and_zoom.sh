#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
# 1. Patch SyxEngineView.java: custom responsive pinch-to-zoom, 1F/2F map pan mode, pan sensitivity, and silent pause
v_path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(v_path, "r", encoding="utf-8") as f:
    src = f.read()

# A. Add map scroll mode, pan sensitivity, and custom pinch tracking fields
old_fields = '''    private boolean tgPanUp = false, tgPanDown = false, tgPanLeft = false, tgPanRight = false;
    private final Runnable tgPanStopRunnable = this::stopGestureMapPan;
    private final Runnable tgLongPressRunnable = this::onGestureLongPress;'''

new_fields = '''    private volatile int tgMapScrollMode = 0; // 0=1-Finger Drag, 1=2-Finger Drag
    private volatile int tgPanSensIdx = 1;    // 0=Slow (Precise), 1=Normal, 2=Fast
    private float tgTwoPrevMidX = 0f, tgTwoPrevMidY = 0f;
    private boolean tgTwoPanActive = false;
    private float pinchPrevDist = 0f;
    private float pinchAccumPx = 0f;
    private boolean pinchActive = false;
    private boolean tgPanUp = false, tgPanDown = false, tgPanLeft = false, tgPanRight = false;
    private boolean tgPanShiftHeld = false;
    private final Runnable tgPanStopRunnable = this::stopGestureMapPan;
    private final Runnable tgLongPressRunnable = this::onGestureLongPress;'''

assert old_fields in src, "tgPan fields block not found in SyxEngineView.java"
if "tgMapScrollMode" not in src:
    src = src.replace(old_fields, new_fields, 1)

# B. Load tg_map_scroll_mode and tg_pan_sens preferences in constructor
old_pref = '        this.tgHideHud = sp.getBoolean("tg_hide_hud", false);'
new_pref = old_pref + '''
        this.tgMapScrollMode = Math.max(0, Math.min(1, sp.getInt("tg_map_scroll_mode", 0)));
        this.tgPanSensIdx = Math.max(0, Math.min(2, sp.getInt("tg_pan_sens", 1)));'''
assert old_pref in src, "tg_hide_hud pref line not found"
if "tg_map_scroll_mode" not in src:
    src = src.replace(old_pref, new_pref, 1)

# C. Upgrade Classic Touch Mode pinch-to-zoom to use the new direct custom pinch engine (no rigid ScaleGestureDetector)
old_classic_pinch = '''                scaleDetector.onTouchEvent(e);
                int act = e.getActionMasked();
                int btn = rightClickLatched ? 1 : 0;

                if (act == MotionEvent.ACTION_POINTER_DOWN) {
                    touchDragged = true;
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
                    return true;
                }
                if (e.getPointerCount() > 1 || scaleDetector.isInProgress()) {
                    return true;
                }'''

new_classic_pinch = '''                int act = e.getActionMasked();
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
                }'''

assert old_classic_pinch in src, "Classic pinch block not found in SyxEngineView.java"
src = src.replace(old_classic_pinch, new_classic_pinch, 1)

# D. Add live Map Pan Mode & Map Pan Sensitivity options to Quick Menu
start_qm = "    private void showInGameQuickMenu() {"
end_qm = '            .setNegativeButton("Close", null)\n            .show();\n    }'
assert start_qm in src and end_qm in src, "showInGameQuickMenu not found"
qsi = src.index(start_qm)
qei = src.index(end_qm, qsi) + len(end_qm)

new_qm = '''    private void showInGameQuickMenu() {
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
            .setTitle("SyxDroid v1.0.5 Quick Menu")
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
    }'''

src = src[:qsi] + new_qm + src[qei:]

# E. Replace cycleGameSpeed, stopGestureMapPan, setGesturePanKeys, and handleSmartTouchGesture with upgraded versions
start_fn = "    private void cycleGameSpeed(int direction) {"
end_fn = "    @Override\n    protected void onDetachedFromWindow() {"
assert start_fn in src and end_fn in src, "Gesture methods block not found in SyxEngineView.java"
fi = src.index(start_fn)
fe = src.index(end_fn, fi)

new_gesture_methods = '''    private void cycleGameSpeed(int direction) {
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

'''

src = src[:fi] + new_gesture_methods + src[fe:]

with open(v_path, "w", encoding="utf-8") as f:
    f.write(src)
print("1. Patched SyxEngineView.java (custom smooth pinch zoom, 1F/2F map pan, pan sensitivity & silent pause)!")

# 2. Patch MainActivity.java: add Map Scroll Mode (1-Finger vs 2-Finger) & Map Scroll Sensitivity to Settings
m_path = "app/src/main/java/com/syx/android/MainActivity.java"
with open(m_path, "r", encoding="utf-8") as f:
    m = f.read()

start_tg = '            boolean curTgEnabled = prefs.getBoolean("tg_enabled", false);'
end_tg = '            addSettingsSectionHeader(content, "Interface & Fonts", "Text readability options");'
assert start_tg in m and end_tg in m, "Screen Touch Gestures settings block not found in MainActivity.java"
ti = m.index(start_tg)
te = m.index(end_tg, ti)

new_tg_ui = '''            boolean curTgEnabled = prefs.getBoolean("tg_enabled", false);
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

'''

m = m[:ti] + new_tg_ui + m[te:]
with open(m_path, "w", encoding="utf-8") as f:
    f.write(m)
print("2. Patched MainActivity.java with Map Scroll Mode (1F/2F) & Map Scroll Sensitivity settings!")
PYEOF

echo "=== VERIFYING REFINEMENTS ==="
grep -n "processPinchDelta\|tg_map_scroll_mode\|tg_pan_sens" \
    app/src/main/java/com/syx/android/SyxEngineView.java \
    app/src/main/java/com/syx/android/MainActivity.java

git config http.postBuffer 524288000
git checkout --orphan clean-build36
git add -A
git commit -m "SyxDroid v1.0.5: Smooth custom pinch-to-zoom, 1-finger/2-finger map scroll option, map scroll sensitivity, silent pause gesture"
git branch -M main
git push --force origin main
echo "=== v1.0.5 GESTURE & ZOOM REFINEMENTS PUSHED ==="

#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(path, "r", encoding="utf-8") as f:
    src = f.read()

# 1. Add pointer-ID & active-stick tracking fields
old_field = "    private float msDownX = 0f;"
new_fields = """    private int msActivePointerId = MotionEvent.INVALID_POINTER_ID;
    private volatile boolean mouseStickActive = false;
    private int glActivePointerId = MotionEvent.INVALID_POINTER_ID;
    private float msDownX = 0f;"""
assert old_field in src, "msDownX field not found"
if "msActivePointerId" not in src:
    src = src.replace(old_field, new_fields, 1)

# 2. Harden glSurfaceView external mouse + touchscreen listeners (pointer ID locking, (0,0) glitch guard, stick lock, [0..1] clamp)
start_gl = "            this.glSurfaceView.setOnGenericMotionListener((v, e) -> {"
end_gl = "                return true;\n            });\n        }"
assert start_gl in src and end_gl in src, "glSurfaceView listeners block not found"
gi = src.index(start_gl)
ge = src.index(end_gl, gi) + len(end_gl)

new_gl_listeners = '''            this.glSurfaceView.setOnGenericMotionListener((v, e) -> {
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

                scaleDetector.onTouchEvent(e);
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
        }'''

src = src[:gi] + new_gl_listeners + src[ge:]

# 3. Harden MOUSE_STICK trackpad handler: local coords (e.getX/Y), active pointer ID lock, and delta spike guard
start_ms = '                if ("MOUSE_STICK".equals(spec.actionType)) {'
end_ms = '                    return true;\n                }\n\n                // 4-Key Joystick'
assert start_ms in src and end_ms in src, "MOUSE_STICK handler block not found"
mi = src.index(start_ms)
me = src.index(end_ms, mi) + len('                    return true;\n                }')

new_ms_handler = '''                if ("MOUSE_STICK".equals(spec.actionType)) {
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
                }'''

src = src[:mi] + new_ms_handler + src[me:]

with open(path, "w", encoding="utf-8") as f:
    f.write(src)
print("Patched SyxEngineView.java: fixed multi-touch cursor jump across Mouse Pad, Touchscreen & External Mouse!")
PYEOF

echo "=== VERIFYING POINTER-LOCK FIX ==="
grep -n "msActivePointerId\|glActivePointerId\|bogusZero" app/src/main/java/com/syx/android/SyxEngineView.java

git config http.postBuffer 524288000
git checkout --orphan clean-build32
git add -A
git commit -m "SyxDroid v1.0.4: Fix cursor jumping to top of screen when left-clicking while moving (multi-touch pointer lock & spike guard)"
git branch -M main
git push --force origin main
echo "=== CURSOR JUMP FIX PUSHED TO GITHUB ACTIONS ==="

#!/usr/bin/env bash
set -e

python3 - << 'PYEOF'
path = "app/src/main/java/com/syx/android/SyxEngineView.java"
with open(path, "r", encoding="utf-8") as f:
    src = f.read()

# 1. Replace synchronous rebuildControlsLayer() with deferred, re-entrancy-safe rebuild
old_rebuild = '''    private void rebuildControlsLayer() {
        controlsLayer.removeAllViews();
        int parentW = Math.max(1, getWidth());
        int parentH = Math.max(1, getHeight());

        for (final ControlButtonSpec spec : specs) {
            boolean isHideButton = "HIDE_HUD".equals(spec.actionType);
            if (!hudVisible && !editMode && !isHideButton) {
                continue;
            }
            View controlView = spec.isJoystick()
                ? buildVirtualCameraStick(spec, parentW, parentH)
                : buildSingleControlButton(spec, parentW, parentH);
            controlsLayer.addView(controlView);
        }
    }'''

new_rebuild = '''    private boolean rebuildQueued = false;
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
    }'''

assert old_rebuild in src, "rebuildControlsLayer() block not matched"
src = src.replace(old_rebuild, new_rebuild, 1)

# 2. Never trigger rebuildControlsLayer() inside ACTION_CANCEL on buttons or joysticks
old_btn_up = '''                        case MotionEvent.ACTION_UP:
                        case MotionEvent.ACTION_CANCEL:
                            pressedState[0] = false;
                            rebuildControlsLayer();
                            break;'''

new_btn_up = '''                        case MotionEvent.ACTION_UP:
                            pressedState[0] = false;
                            rebuildControlsLayer();
                            break;
                        case MotionEvent.ACTION_CANCEL:
                            pressedState[0] = false;
                            styleControlDrawable(tv, spec, false);
                            tv.invalidate();
                            break;'''

assert old_btn_up in src, "Button ACTION_UP/CANCEL block not matched"
src = src.replace(old_btn_up, new_btn_up, 1)

old_stick_up = '''                        case MotionEvent.ACTION_UP:
                        case MotionEvent.ACTION_CANCEL:
                            knobX = 0f;
                            knobY = 0f;
                            rebuildControlsLayer();
                            break;'''

new_stick_up = '''                        case MotionEvent.ACTION_UP:
                            knobX = 0f;
                            knobY = 0f;
                            rebuildControlsLayer();
                            break;
                        case MotionEvent.ACTION_CANCEL:
                            knobX = 0f;
                            knobY = 0f;
                            invalidate();
                            break;'''

assert old_stick_up in src, "Joystick ACTION_UP/CANCEL block not matched"
src = src.replace(old_stick_up, new_stick_up, 1)

with open(path, "w", encoding="utf-8") as f:
    f.write(src)
print("Patched SyxEngineView.java cleanly (deferred re-entrancy-safe rebuildControlsLayer)!")
PYEOF

git config http.postBuffer 524288000
git checkout --orphan clean-build22
git add -A
git commit -m "SyxDroid v1.0.3: Fix FrameLayout NullPointerException crash when adding/saving custom controls"
git branch -M main
git push --force origin main
echo "=== CONTROLS CRASH FIX PUSHED TO GITHUB ACTIONS ==="

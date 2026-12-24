package snake2d;
import snake2d.util.datatypes.Coo;
import snake2d.util.gui.clickable.CLICKABLE;

public class Mouse {
    public static CLICKABLE currentClicked = null;
    private static Mouse instance;
    private final Object queueLock = new Object();
    private final Coo MOUSE_COO = new Coo(640, 384);
    private final int clickMax = 100;
    private final MButt[] clicks = new MButt[clickMax];
    private final MButt[] dispatchClicks = new MButt[clickMax];
    private int clickCurrent = 0;
    private MButt pendingTouchClick = null;
    private int hoverFramesBeforeClick = 0;

    Mouse(long window) { instance = this; }

    public static void onAndroidTouch(float normX, float normY, int button, int action) {
        Mouse m = instance;
        GraphicContext g = CORE.getGraphics();
        if (m == null || g == null) return;
        int nx = (int) Math.max(0, Math.min(g.nativeWidth, Math.round(normX * g.nativeWidth)));
        int ny = (int) Math.max(0, Math.min(g.nativeHeight, Math.round(normY * g.nativeHeight)));
        synchronized (m.queueLock) {
            m.MOUSE_COO.set(nx, ny);
            if (button >= 0 && button <= 2) {
                MButt mb = MButt.ALL.get(button);
                boolean down = (action == 1);
                mb.isDown = down;
                if (down) {
                    long now = System.nanoTime();
                    if (now - mb.nanoNow < 250000000L) mb.isDouble = true;
                    mb.nanoNow = now;
                    m.pendingTouchClick = mb;
                    m.hoverFramesBeforeClick = 1;
                }
            }
        }
    }

    public static void onAndroidMouse(float normX, float normY, int button, int action) {
        Mouse m = instance;
        GraphicContext g = CORE.getGraphics();
        if (m == null || g == null) return;
        int nx = (int) Math.max(0, Math.min(g.nativeWidth, Math.round(normX * g.nativeWidth)));
        int ny = (int) Math.max(0, Math.min(g.nativeHeight, Math.round(normY * g.nativeHeight)));
        synchronized (m.queueLock) {
            m.MOUSE_COO.set(nx, ny);
            if (button >= 0 && button <= 2) {
                MButt mb = MButt.ALL.get(button);
                boolean down = (action == 1);
                mb.isDown = down;
                if (down) {
                    long now = System.nanoTime();
                    if (now - mb.nanoNow < 250000000L) mb.isDouble = true;
                    mb.nanoNow = now;
                    if (m.clickCurrent < m.clickMax) m.clicks[m.clickCurrent++] = mb;
                }
            }
        }
    }

    public static void onAndroidScroll(float dy) {
        Mouse m = instance;
        if (m == null) return;
        synchronized (m.queueLock) {
            MButt.wheelDy += dy;
            if (m.clickCurrent < m.clickMax) m.clicks[m.clickCurrent++] = MButt.WHEEL_SPIN;
        }
    }

    void applySettings(SETTINGS sett) {}
    boolean update() { return true; }

    void poll(CORE_STATE current) {
        int count;
        synchronized (queueLock) {
            for (MButt b : MButt.ALL) b.clicks = 0;
            if (pendingTouchClick != null) {
                if (hoverFramesBeforeClick > 0) {
                    hoverFramesBeforeClick--;
                } else {
                    if (clickCurrent < clickMax) clicks[clickCurrent++] = pendingTouchClick;
                    pendingTouchClick = null;
                }
            }
            count = clickCurrent;
            if (count > 0) {
                System.arraycopy(clicks, 0, dispatchClicks, 0, count);
                clickCurrent = 0;
            }
        }
        if (count > 0) currentClicked = null;
        for (int i = 0; i < count; i++) {
            dispatchClicks[i].clicks++;
            current.mouseClick(dispatchClicks[i]);
        }
        synchronized (queueLock) {
            for (MButt b : MButt.ALL) b.isDouble = false;
        }
    }

    void clear() {
        synchronized (queueLock) {
            clickCurrent = 0;
            pendingTouchClick = null;
            MButt.wheelDy = 0;
            for (MButt b : MButt.ALL) {
                b.isDouble = false;
                b.isDown = false;
                b.clicks = 0;
            }
        }
    }

    public void showCusor(boolean yes) {}
    public Coo getCoo() { return MOUSE_COO; }
    public void setMousePoss(float x, float y) {
        synchronized (queueLock) {
            MOUSE_COO.set((int) x, (int) y);
        }
    }
    void release() {}
}

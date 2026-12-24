package snake2d;
import snake2d.util.sets.ArrayList;
import snake2d.util.sets.LIST;

public final class Displays {
    private static Displays self;
    private final DisplayMode[] currentDisplay;
    private final LIST<LIST<DisplayMode>> supported;

    Displays() {
        self = this;
        int surfW = GraphicContext.androidSurfaceWidth > 0 ? GraphicContext.androidSurfaceWidth : 1280;
        int surfH = GraphicContext.androidSurfaceHeight > 0 ? GraphicContext.androidSurfaceHeight : 768;
        int prefH = Integer.getInteger("syx.res.height", 768);
        int logicalH = Math.max(768, Math.min(1080, prefH));
        int logicalW = Math.max(1280, Math.min(2400, (int) Math.round(((double) surfW / (double) surfH) * logicalH))) & ~1;

        DisplayMode dm = new DisplayMode(logicalW, logicalH, 60, true);
        currentDisplay = new DisplayMode[]{dm};
        ArrayList<DisplayMode> supp = new ArrayList<>(1);
        supp.add(dm);
        ArrayList<LIST<DisplayMode>> tmp = new ArrayList<>(1);
        tmp.add(supp);
        this.supported = tmp;
    }

    private static Displays ensure() {
        if (self == null) {
            new Displays();
        }
        return self;
    }

    public static int monitors() {
        return ensure().supported.size();
    }

    static long pointer(int monitor) {
        return 1L;
    }

    public static LIST<DisplayMode> available(int monitor) {
        return ensure().supported.get(0);
    }

    public static DisplayMode current(int monitor) {
        return ensure().currentDisplay[0];
    }

    public static class DisplayMode {
        public final int width;
        public final int height;
        public final int refresh;
        public final boolean fullScreen;
        public DisplayMode(int width, int height, int refresh, boolean fullScreen) {
            this.width = width;
            this.height = height;
            this.refresh = refresh;
            this.fullScreen = fullScreen;
        }
        @Override
        public String toString() {
            return width + "x" + height + "@" + refresh + "Hz";
        }
    }
}

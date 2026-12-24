package snake2d;
import java.io.IOException;
import java.io.OutputStream;
import java.io.PrintStream;
import java.nio.file.FileSystems;
import snake2d.util.misc.ERROR_HANDLER;

public final class Errors {
    private static Errors i;
    private static ERROR_HANDLER h;

    public static void init(ERROR_HANDLER handler) {
        h = handler;
        if (i == null) {
            i = new Errors();
        }
    }

    private Errors() {}

    public static void handle(Throwable e) {
        if (e == null) return;
        e.printStackTrace();
        if (h != null) {
            if (e instanceof DataError) h.handle((DataError) e, "");
            else if (e instanceof GameError) h.handle((GameError) e, "");
            else h.handle(e, "");
        }
    }

    public static void check() {}

    public static class DataError extends RuntimeException {
        private static final long serialVersionUID = 1L;
        public final String error;
        public final String path;
        public DataError(String error, String path) {
            super(error + " path: " + path);
            this.error = error;
            this.path = path;
        }
        public DataError(String error, java.nio.file.Path sourcePath) {
            this(error, path(sourcePath));
        }
        private static String path(java.nio.file.Path sourcePath) {
            if (sourcePath == null) return "null";
            return "" + sourcePath.toAbsolutePath();
        }
        public DataError(String error) {
            this(error, "");
        }
    }

    public static class GameError extends RuntimeException {
        private static final long serialVersionUID = 1L;
        public final String error;
        public GameError(String error) {
            super(error);
            this.error = error;
        }
    }
}

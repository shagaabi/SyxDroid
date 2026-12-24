package util.error;
import snake2d.Errors.DataError;
import snake2d.Errors.GameError;
import snake2d.util.misc.ERROR_HANDLER;
public class ErrorHandler implements ERROR_HANDLER {
    @Override
    public void handle(String output, String dump) {
        System.err.println("[SyxDroid ErrorHandler] " + output + "\n" + dump);
    }
    @Override
    public void handle(DataError e, String dump) {
        System.err.println("[SyxDroid DataError] " + e.error + " path: " + e.path);
        e.printStackTrace();
    }
    @Override
    public void handle(GameError e, String dump) {
        System.err.println("[SyxDroid GameError] " + e.error);
        e.printStackTrace();
    }
    @Override
    public void handle(Throwable e, String dump) {
        System.err.println("[SyxDroid Crash] " + e);
        if (e != null) e.printStackTrace();
    }
}

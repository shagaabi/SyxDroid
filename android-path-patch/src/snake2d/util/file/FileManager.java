package snake2d.util.file;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.regex.Pattern;
import snake2d.Errors;

public abstract class FileManager {
    public static class NAME {
        private NAME() {}
        public static String timeStampString(String original) {
            String postfix = new SimpleDateFormat("MM-dd-yyyy-HH-mm-ss-SSS").format(new Date());
            return original + postfix;
        }
        public static final String legalChars = "aA - zZ, 0-9, -, _, 'space'";
        private static final Pattern okChars = Pattern.compile("[-_ A-Za-z0-9]+");
        public static boolean okName(CharSequence filename) {
            return okChars.matcher(filename).matches();
        }
    }

    public static class FILE {
        public static boolean exists(String pathname) {
            return pathname != null && new File(pathname).exists();
        }
        public static String ensureExists(String pathname) {
            if (!exists(pathname)) {
                throw new Errors.DataError("File missing", pathname);
            }
            return pathname;
        }
        public static String toString(String path) {
            try {
                byte[] encoded = Files.readAllBytes(Paths.get(path));
                return new String(encoded, Charset.defaultCharset());
            } catch (IOException e) {
                throw new RuntimeException(e);
            }
        }
        public static String toStringRelative(Object o, String name) {
            try (InputStream in = o.getClass().getResourceAsStream(name)) {
                if (in != null) {
                    ByteArrayOutputStream bos = new ByteArrayOutputStream();
                    byte[] buf = new byte[4096];
                    int r;
                    while ((r = in.read(buf)) != -1) bos.write(buf, 0, r);
                    return new String(bos.toByteArray(), StandardCharsets.UTF_8);
                }
            } catch (IOException e) {
                throw new RuntimeException(e);
            }
            String path = new File(o.getClass().getResource(name).getPath()).getAbsolutePath();
            return toString(path);
        }
        public static boolean readWriteRights() {
            return true;
        }
    }

    public static void openDesctop(String path) {}
    public static boolean sendEmail(String mail, String mess, String title) { return false; }
}

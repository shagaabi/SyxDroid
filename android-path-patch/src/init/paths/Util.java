package init.paths;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Iterator;
import snake2d.Errors;
import snake2d.util.sets.LinkedList;

class Util {
    private Util() {}

    static String getLocal() {
        String root = System.getProperty("syx.root", ".");
        File localDir = new File(root, "local");
        if (!localDir.exists()) {
            localDir.mkdirs();
        }
        return localDir.getAbsolutePath();
    }

    static void makeDirs(Path dir) {
        if (!Files.exists(dir)) {
            try {
                Files.createDirectories(dir);
            } catch (Exception e) {
                e.printStackTrace();
            }
            if (!Files.exists(dir)) {
                throw new Errors.DataError("The game could not create a directory for game files.", dir);
            }
        }
    }

    static String abort(String missingfile) throws Errors.DataError {
        throw new Errors.DataError("The file or directory does not exist. Try to reinstall the game.", missingfile);
    }

    static Path resolveCaseInsensitive(Path path) {
        if (path == null || Files.exists(path)) return path;
        Path parent = path.getParent();
        if (parent != null && !Files.exists(parent)) {
            parent = resolveCaseInsensitive(parent);
        }
        if (parent != null && Files.isDirectory(parent) && path.getFileName() != null) {
            String target = path.getFileName().toString();
            for (Path child : listFiles(parent)) {
                if (child.getFileName() != null && child.getFileName().toString().equalsIgnoreCase(target)) {
                    return child;
                }
            }
        }
        return path;
    }

    static boolean check(Path path) {
        if (path == null) return false;
        Path r = resolveCaseInsensitive(path);
        return r != null && Files.exists(r);
    }

    static Path checkHard(Path path, String file) {
        Path p = file.isEmpty() ? path : path.resolve(file);
        Path r = resolveCaseInsensitive(p);
        if (r == null || !Files.exists(r)) {
            throw new Errors.DataError("The file or directory does not exist. Try to reinstall the game.", p);
        }
        return r;
    }

    static LinkedList<Path> listFiles(Path path) {
        LinkedList<Path> res = new LinkedList<>();
        if (path == null || !Files.exists(path)) return res;
        try {
            Iterator<Path> it = Files.list(path).iterator();
            while (it.hasNext()) {
                res.add(it.next());
            }
        } catch (IOException e) {
            e.printStackTrace();
        }
        return res;
    }
}

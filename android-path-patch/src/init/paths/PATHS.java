package init.paths;

import java.io.BufferedInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.file.FileSystems;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.HashSet;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import init.constant.C;
import init.paths.ModInfo.ModInfoException;
import snake2d.Errors;
import snake2d.LOG;
import snake2d.util.file.Json;
import snake2d.util.file.JsonE;
import snake2d.util.sets.ArrayList;
import snake2d.util.sets.ArrayListGrower;
import snake2d.util.sets.KeyMap;
import snake2d.util.sets.LIST;
import snake2d.util.sets.LinkedList;

public class PATHS {
    static PATHS i;
    static final String s = FileSystems.getDefault().getSeparator();

    final LIST<Path> paths;
    private final LIST<ModInfo> mods;
    final int modHash;
    final int textureSize;

    static PATHS_LOCAL local;
    private final PATHS_MISC misc;
    private final PATHS_BASE BASE;
    private final PATH INIT;
    private final ResFolder SETTLEMENT;
    private final ResFolder PLAYER;
    private final PATH INIT_SETTLEMENT;
    private final PATH INIT_WORLD;
    private final ResFolder WORLD;
    private final ResFolder CONFIG;
    private final PATHS_AUDIO AUDIO;
    private final PATH TEXT;
    private final PATH TEXT_MISC;
    private final PATH TEXT_NAMES;
    private final PATH TEXT_SETTLEMENT;
    private final ResFolder RACE;
    private final ResFolder EVENT;
    private final PATH TEXT_WORLD;
    private final PATH DICTIONARY;
    private final PATH SPRITE;
    private final PATH SPRITE_SETTLEMENT;
    private final PATH SPRITE_SETTLEMENT_MAP;
    private final PATH SPRITE_WORLD;
    private final PATH SPRITE_WORLD_MAP;
    private final PATH SPRITE_GAME;
    private final PATH SPRITE_UI;
    private final ResFolder STATS;
    private final Script SCRIPT;

    private static Path rootPath() {
        return Paths.get(System.getProperty("syx.root", "."));
    }

    private PATHS(String[] mm, String lang, boolean easy) {
        Path root = rootPath();
        final Path base = Util.checkHard(root, "base");
        Path res = getFromZip("data");

        local = null;
        i = this;
        LinkedList<Path> paths = new LinkedList<>();
        LinkedList<ModInfo> mods = new LinkedList<>();

        LOG.ln("INITING PATHS (Android Root: " + root.toAbsolutePath() + ")");

        int tz = 4096;
        String sss = "";
        for (String m : mm) {
            try {
                ModInfo info = new ModInfo(m);
                mods.add(info);
                sss += info.name + info.gameVersion;
                tz = Math.max(info.TEXTURE_CACHE_SIZE, tz);
                LOG.ln("MOD LOADED: " + info.name + " (V" + info.gameVersion + ") [" + m + "]");
                paths.add(info.getModFolder());
            } catch (ModInfoException e) {
                LOG.err("Mod error: " + m + " " + e.getMessage());
            }
            if (lang != null) {
                for (Path p : paths) {
                    PATH path = new VanillaOnly(p, s, false);
                    if (path.existsFolder("langs")) {
                        path = path.getFolder("langs");
                        if (path.existsFolder(lang)) {
                            paths.add(path.getFolder(lang).get());
                        }
                    }
                }
            }
        }
        modHash = sss.hashCode();
        textureSize = tz;

        BASE = new PATHS_BASE(root, base, res);

        if (lang != null) {
            Path zip = getFromZip("locale");
            PATH path = new VanillaOnly(zip, s, false);
            PATH p = path.getFolder("langs");
            if (p.exists(lang)) {
                p = p.getFolder(lang);
                Json j = new Json(p.gets("_Info.txt"));
                String fi = j.text("CHARSET");
                Path pFont = path.getFolder("chars").getFolder("" + fi).get();
                Path pLang = p.get();
                paths.add(pLang);
                paths.add(pFont);
            }
        }

        if (lang == null && easy) {
            paths.add(BASE.MODS.getFolder("easy").get());
        }

        Path data = Util.checkHard(res, "data");
        paths.add(data);

        this.paths = new ArrayList<>(paths);
        this.mods = new ArrayList<>(mods);

        misc = new PATHS_MISC();
        PATH A = new Normal("assets", s);

        INIT = A.getFolder("init", ".txt");
        INIT_SETTLEMENT = INIT.getFolder("settlement");
        INIT_WORLD = INIT.getFolder("world");
        AUDIO = new PATHS_AUDIO();

        TEXT = A.getFolder("text", ".txt");
        TEXT_MISC = TEXT.getFolder("misc");
        DICTIONARY = TEXT.getFolder("dictionary");
        TEXT_NAMES = TEXT.getFolder("names");
        TEXT_SETTLEMENT = TEXT.getFolder("settlement");
        TEXT_WORLD = TEXT.getFolder("world");

        SPRITE = A.getFolder("sprite", ".png");
        SETTLEMENT = new ResFolder("settlement", true);
        PLAYER = new ResFolder("player", false);
        SPRITE_SETTLEMENT = SPRITE.getFolder("settlement");
        CONFIG = new ResFolder("config", false);
        SPRITE_SETTLEMENT_MAP = SPRITE_SETTLEMENT.getFolder("map");
        SPRITE_WORLD = SPRITE.getFolder("world");
        SPRITE_WORLD_MAP = SPRITE_WORLD.getFolder("map");
        SPRITE_UI = SPRITE.getFolder("ui");
        SPRITE_GAME = SPRITE.getFolder("game");

        SCRIPT = new Script(base);

        WORLD = new ResFolder("world", true);
        RACE = new ResFolder("race", true);
        STATS = new ResFolder("stats", false);
        EVENT = new ResFolder("event", false);
    }

    public static boolean inited() {
        return i != null;
    }

    private static KeyMap<Path> zips = new KeyMap<>();

    private static Path getFromZip(String file) {
        if (zips.containsKey(file)) {
            return zips.get(file);
        }
        Path root = rootPath();
        Path extractedDir = root.resolve("zip" + file);
        if (Files.isDirectory(extractedDir)) {
            zips.put(file, extractedDir);
            return extractedDir;
        }
        Path base = Util.checkHard(root, "base");
        Path zipFile = Util.checkHard(base, file + ".zip");
        LOG.ln("Extracting " + zipFile + " to " + extractedDir + "...");
        try {
            extractZipArchive(zipFile.toFile(), extractedDir.toFile());
            zips.put(file, extractedDir);
            return extractedDir;
        } catch (Exception e) {
            e.printStackTrace();
            Util.abort("" + zipFile);
            return null;
        }
    }

    private static void extractZipArchive(File zipFile, File destDir) throws Exception {
        byte[] buf = new byte[65536];
        try (ZipInputStream zis = new ZipInputStream(new BufferedInputStream(new FileInputStream(zipFile)))) {
            ZipEntry entry;
            while ((entry = zis.getNextEntry()) != null) {
                String name = entry.getName().replace('\\', '/');
                while (name.startsWith("/")) name = name.substring(1);
                if (name.isEmpty() || name.contains("..")) continue;
                File out = new File(destDir, name);
                if (entry.isDirectory()) {
                    out.mkdirs();
                } else {
                    File parent = out.getParentFile();
                    if (parent != null && !parent.exists()) parent.mkdirs();
                    try (FileOutputStream fos = new FileOutputStream(out)) {
                        int n;
                        while ((n = zis.read(buf)) > 0) {
                            fos.write(buf, 0, n);
                        }
                    }
                }
            }
        }
    }

    public static String getSavePath(Path pp) {
        String path = new File("" + pp.toAbsolutePath()).getAbsolutePath();
        String sd = s + "assets" + FileSystems.getDefault().getSeparator();
        if (path.contains(sd)) {
            return path.substring(path.lastIndexOf(sd) + sd.length());
        }
        return path;
    }

    public static void init(String[] mods, String lang, boolean easy) {
        String androidMods = System.getProperty("syx.mods", null);
        if (androidMods != null) {
            if (androidMods.trim().isEmpty()) {
                mods = new String[0];
            } else {
                String[] raw = androidMods.split("\\|");
                java.util.ArrayList<String> clean = new java.util.ArrayList<>();
                for (String r : raw) {
                    String t = r.trim();
                    if (!t.isEmpty()) clean.add(t);
                }
                mods = clean.toArray(new String[0]);
            }
        }
        new PATHS(mods, lang, easy);
    }

    public static int textureSize() { return i.textureSize; }
    public static PATHS_LOCAL local() {
        if (local == null) local = new PATHS_LOCAL();
        return local;
    }
    public static PATHS_BASE BASE() { return i.BASE; }
    public static PATHS_MISC MISC() { return i.misc; }
    public static PATH INIT() { return i.INIT; }
    public static PATH INIT_SETTLEMENT() { return i.INIT_SETTLEMENT; }
    public static ResFolder SETT() { return i.SETTLEMENT; }
    public static ResFolder PLAYER() { return i.PLAYER; }
    public static ResFolder WORLD() { return i.WORLD; }
    public static ResFolder EVENT() { return i.EVENT; }
    public static PATH INIT_WORLD() { return i.INIT_WORLD; }
    public static PATH SPRITE_WORLD() { return i.SPRITE_WORLD; }
    public static PATH SPRITE_WORLD_MAP() { return i.SPRITE_WORLD_MAP; }
    public static PATH TEXT_WORLD() { return i.TEXT_WORLD; }
    public static ResFolder CONFIG() { return i.CONFIG; }
    public static PATHS_AUDIO AUDIO() { return i.AUDIO; }
    public static PATH TEXT() { return i.TEXT; }
    public static PATH TEXT_MISC() { return i.TEXT_MISC; }
    public static PATH TEXT_SETTLEMENT() { return i.TEXT_SETTLEMENT; }
    public static ResFolder RACE() { return i.RACE; }
    public static ResFolder STATS() { return i.STATS; }
    public static PATH SPRITE() { return i.SPRITE; }
    public static PATH SPRITE_UI() { return i.SPRITE_UI; }
    public static int modHash() { return i.modHash; }
    public static PATH SPRITE_SETTLEMENT() { return i.SPRITE_SETTLEMENT; }
    public static PATH SPRITE_SETTLEMENT_MAP() { return i.SPRITE_SETTLEMENT_MAP; }
    public static PATH SPRITE_GAME() { return i.SPRITE_GAME; }
    public static PATH DICTIONARY() { return i.DICTIONARY; }
    public static PATH NAMES() { return i.TEXT_NAMES; }
    public static PATH CACHE_DATA() { return local().CACHE_DATA; }
    public static PATH CACHE_TEXTURE() { return local().CACHE_TEXTURE; }
    public static Script SCRIPT() { return i.SCRIPT; }

    public static final class PATHS_AUDIO {
        private final PATH sound = new Normal("assets" + s + "audio", s);
        public final PATH mono = sound.getFolder("mono", ".wav");
        public final PATH music = sound.getFolder("music", ".ogg");
        public final PATH ambience = sound.getFolder("ambience", ".ogg");
        public final PATH config = sound.getFolder("config", ".txt");
        PATHS_AUDIO() {}
    }

    public static final class PATHS_BASE {
        public final PATH DATA;
        public final PATH TXT;
        public final PATH LAUNCHER;
        public final PATH MODS;
        public static final String FOLDER = System.getProperty("syx.root", ".") + File.separator + "base" + File.separator;
        public static final String ICON_FOLDER = FOLDER + "icons" + File.separator;
        public static final String PRELOADER = FOLDER + "PreLoader.png";

        PATHS_BASE(Path root, Path base, Path res) {
            PATH ROOT = new VanillaOnly(res.resolve("base"), s, false);
            DATA = ROOT.getFolder("data", ".txt", false);
            LAUNCHER = ROOT.getFolder("launcher", ".png", false);
            MODS = new VanillaOnly(res.resolve("mods"), s, false);
            TXT = ROOT.getFolder("txt", ".txt", false);
        }

        public static PATH langs() {
            Path zip = getFromZip("locale");
            PATH path = new VanillaOnly(zip, s, false);
            return path.getFolder("langs", ".txt");
        }
    }

    public static final class PATHS_LOCAL {
        public final PATH ROOT;
        public final PATH SETTINGS;
        public final PATH SCREENSHOT;
        public final PATH SCREENSHOT_S;
        public final PATH VIDEO;
        public final PATH LOGS;
        private PATH SAVE;
        public final PATH MODS;
        public final PATH PROFILE;
        public final PATH SAVE_CAMPAIGN;
        final PATH CACHE_DATA;
        final PATH CACHE_TEXTURE;

        PATHS_LOCAL() {
            ROOT = new VanillaOnly(Paths.get(Util.getLocal()), s, true);
            SETTINGS = ROOT.getFolder("settings", ".txt", true);
            SCREENSHOT = ROOT.getFolder("screenshots", ".png", true);
            SCREENSHOT_S = SCREENSHOT.getFolder("super", ".jpg", true);
            VIDEO = SCREENSHOT.getFolder("video", ".jpg", true);
            LOGS = ROOT.getFolder("logs", ".txt", true);
            PATH SAVES = ROOT.getFolder("saves", true);
            MODS = new Normal(new ArrayList<Path>(ROOT.getFolder("mods", true).get()), "", s);
            PROFILE = SAVES.getFolder("profile", ".txt", true);
            SAVE = SAVES.getFolder("saves", ".save", true);
            SAVE_CAMPAIGN = SAVES.getFolder("campaign", ".save", true);
            PATH cache = ROOT.getFolder("cache", s, true);
            CACHE_DATA = cache.getFolder("data", ".cachedata", true);
            CACHE_TEXTURE = cache.getFolder("texture", ".png", true);
        }

        public void setCustomSaveFolder(String folder) {
            SAVE = ROOT.getFolder(folder, ".save", true);
        }

        public PATH save() { return SAVE; }

        public HashSet<String> campaignsUnlocked() {
            HashSet<String> res = new HashSet<>();
            try {
                if (!PROFILE.exists("Campaigns")) PROFILE.create("Campaigns");
                Json j = new Json(PROFILE.gets("Campaigns"));
                String[] ss = j.has("UNLOCKED") ? j.values("UNLOCKED") : new String[0];
                for (String k : ss) res.add(k);
            } catch (Exception e) {
                res.clear();
            }
            return res;
        }

        public void campaignFinish(String key) {
            HashSet<String> res = campaignsUnlocked();
            res.add(key);
            JsonE j = new JsonE();
            String[] ss = res.toArray(new String[0]);
            j.add("UNLOCKED", ss);
            j.save(PROFILE.get("Campaigns"));
        }
    }

    public static boolean isDevelop() {
        return Files.exists(rootPath().resolve("zipdata"));
    }

    public static boolean isSteam() {
        return false;
    }

    public static final class PATHS_MISC {
        public final PATH CAMPAIGNS = new ModOnly("campaigns", ".txt", true);
        public final PATH SAVES = new ModOnly("saves", s, true);
        public final PATH EXAMPLES = SAVES.getFolder("examples", ".save", true);
        public final PATH CUSTOM = SAVES.getFolder("custom", ".save", true);
        public final PATH BATTLE = SAVES.getFolder("battles", ".save", true);
        public final PATH SAVES_CAMPAIGN = SAVES.getFolder("campaign", ".save", true);
        public final boolean hasTutorial;
        PATHS_MISC() {
            hasTutorial = SAVES.exists("_Tutorial");
        }
    }

    public static final class Script {
        public final PATH jar;
        public final ResFolder path = new ResFolder("script", false);
        public final String bb;
        Script(Path base) {
            ArrayListGrower<Path> paths = new ArrayListGrower<>();
            paths.add(base);
            bb = "" + base.toAbsolutePath();
            for (int idx = 0; idx < PATHS.i.paths.size(); idx++) {
                paths.add(PATHS.i.paths.get(idx));
            }
            VirtualFolder f = new VirtualFolder(paths, "script" + PATHS.s);
            jar = new Normal(f, ".jar");
        }
        public LIST<String> modClasspaths() {
            LinkedList<String> mm = new LinkedList<>();
            for (String m : jar.getFilesOrdered()) {
                mm.add(jar.get(m).toAbsolutePath().toString());
            }
            return mm;
        }
        public boolean hasExternal(String[] paths) {
            return external(paths).size() > 0;
        }
        public LIST<String> external(String[] paths) {
            return new LinkedList<>();
        }
    }

    public static LIST<ModInfo> currentMods() {
        return i.mods;
    }

    public static class ResFolder {
        public final PATH init;
        public final PATH text;
        public final PATH sprite;
        public ResFolder(String key, boolean spirte) {
            this.init = INIT().getFolder(key);
            this.text = TEXT().getFolder(key);
            this.sprite = spirte ? SPRITE().getFolder(key) : null;
        }
        private ResFolder(PATH init, PATH text, PATH sprite) {
            this.init = init;
            this.text = text;
            this.sprite = sprite;
        }
        public ResFolder folder(String name) {
            PATH initP = this.init != null && this.init.existsFolder(name) ? this.init.getFolder(name) : null;
            PATH textP = this.text != null && this.text.existsFolder(name) ? this.text.getFolder(name) : null;
            PATH spriteP = this.sprite != null && this.sprite.existsFolder(name) ? this.sprite.getFolder(name) : null;
            return new ResFolder(initP, textP, spriteP);
        }
    }
}

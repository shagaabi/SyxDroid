package snake2d;

import org.lwjgl.opengl.GL30;
import snake2d.util.misc.ERROR_HANDLER;
import snake2d.util.sets.ArrayList;
import snake2d.util.sets.LIST;

public class CORE {
    public static void syxLogStep(String step) {
        try {
            String root = System.getProperty("syx.root");
            if (root == null || root.isEmpty()) return;
            Runtime rt = Runtime.getRuntime();
            long usedMb = (rt.totalMemory() - rt.freeMemory()) / (1024L * 1024L);
            long maxMb = rt.maxMemory() / (1024L * 1024L);
            java.io.File f = new java.io.File(root, "syx_last_step.txt");
            try (java.io.FileOutputStream fos = new java.io.FileOutputStream(f)) {
                String line = step + " | JavaHeap=" + usedMb + "/" + maxMb + "MB\n";
                fos.write(line.getBytes(java.nio.charset.StandardCharsets.UTF_8));
            }
        } catch (Throwable ignored) {}
    }

    private CORE() {}
    public static final float UPDATE_SECONDS_MAX = 1f / 32f;
    public static final float UPDATE_SECONDS_MIN = 1f / 1024f;
    private static boolean created;
    private static GraphicContext graphics;
    private static Input input;
    private static SOUND_CORE soundCore;
    private static volatile boolean running = true;
    private static Updater updater;
    private static Thread updaterThread;
    private static volatile CORE_STATE.Constructor newState;
    public static volatile Throwable updateException;

    private static final Object jobSubmitLock = new Object();
    private static final Object jobLock = new Object();
    private static volatile GlJob glJob;
    private static final Object swapLock = new Object();
    private static volatile boolean swapping = false;
    public static int swapI = 0;

    private static Thread glThread;
    private static int FPS;
    private static ArrayList<CORE_RESOURCE> clientDisposables = new ArrayList<CORE_RESOURCE>(20);
    public static volatile boolean androidLoopMode = false;
    public static volatile boolean inMainMenu = true;
    public static volatile Runnable onAndroidCleanExit = null;
    private static long lastFrameNano = System.nanoTime();

    public static int swapI() { return swapI; }

    public static void init(ERROR_HANDLER error) {
        glThread = Thread.currentThread();
        Errors.init(error);
    }

    public static void create(SETTINGS settings) {
        glThread = Thread.currentThread();
        if (created) return;
        created = true;
        swapping = false;
        swapI = 0;
        graphics = new GraphicContext(settings);
        input = new Input(graphics, settings);
        soundCore = SOUND_CORE.create(settings);
        FPS = graphics.refreshRate;
    }

    private static void setUpdater(CORE_STATE.Constructor state) {
        updater = new Updater(state);
        updaterThread = new Thread(null, updater, "syx-updater", 8L * 1024L * 1024L);
        updaterThread.setUncaughtExceptionHandler((th, e) -> {
            running = false;
            Printer.ln("ERROR IN UPDATER DETECTED");
            e.printStackTrace();
            updateException = e;
            synchronized (swapLock) { swapLock.notifyAll(); }
            synchronized (jobLock) { jobLock.notifyAll(); }
        });
        updaterThread.setDaemon(true);
        updaterThread.start();
    }

    public static void performWork(Runnable r, String name) {
        Thread t = new Thread(null, r, name, 8L * 1024L * 1024L);
        t.setUncaughtExceptionHandler((t2, e) -> {
            running = false;
            Printer.ln("ERROR IN THREAD: " + name + " DETECTED");
            e.printStackTrace();
            updateException = e;
            synchronized (swapLock) { swapLock.notifyAll(); }
            synchronized (jobLock) { jobLock.notifyAll(); }
        });
        t.setDaemon(true);
        t.start();
    }

    public static void start(CORE_STATE.Constructor state) {
        running = true;
        swapping = false;
        newState = null;
        setUpdater(state);
        if (androidLoopMode) return;
        while (running) onAndroidFrame();
    }

    private static void executePendingGlJob() {
        GlJob job = glJob;
        if (job != null) {
            try {
                job.doJob();
            } finally {
                synchronized (jobLock) {
                    glJob = null;
                    jobLock.notifyAll();
                }
            }
        }
    }

    public static void onAndroidFrame() {
        swapI++;
        glThread = Thread.currentThread();
        if (!running) {
            if (updateException != null) {
                throw new RuntimeException("Engine updater crashed", updateException);
            }
            Runnable cb = onAndroidCleanExit;
            if (cb != null) {
                onAndroidCleanExit = null;
                cb.run();
            }
            return;
        }
        if (newState != null) {
            if (updater != null) {
                updater.dieHard();
            }
            if (updaterThread != null) {
                while (updaterThread.isAlive()) {
                    executePendingGlJob();
                    synchronized (swapLock) {
                        swapping = false;
                        swapLock.notifyAll();
                    }
                    sleep(1);
                }
                updaterThread = null;
            }
            updater = null;
            renderer().clear();
            soundCore.stopAllSounds();
            soundCore.disposeSounds();
            for (CORE_RESOURCE d : clientDisposables) d.dis();
            clientDisposables.clear();
            input.poll(System.nanoTime(), true);
            input.clearAllInput();
            System.gc();
            System.runFinalization();
            System.gc();
            CORE_STATE.Constructor target = newState;
            newState = null;
            setUpdater(target);
        }

        long deadline = System.currentTimeMillis() + 40L;
        while (running && !swapping && System.currentTimeMillis() < deadline) {
            if (glJob != null) {
                executePendingGlJob();
            } else {
                synchronized (swapLock) {
                    if (!swapping && glJob == null && running) {
                        try { swapLock.wait(2L); } catch (InterruptedException ignored) {}
                    }
                }
            }
        }
        executePendingGlJob();

        if (swapping) {
            long nowTemp = System.nanoTime();
            graphics.flushRenderer();
            CoreStats.coreFlush.set(System.nanoTime() - nowTemp);
            long nowTemp2 = System.nanoTime();
            input.poll(nowTemp2, graphics.isFocused());
            CoreStats.corePoll.set(System.nanoTime() - nowTemp2);
            synchronized (swapLock) {
                swapping = false;
                swapLock.notifyAll();
            }
        } else {
            GL30.reblitLastFboToScreen();
        }

        int fpsLimit = Integer.getInteger("syx.fps.limit", 60);
        if (fpsLimit > 0 && fpsLimit < 60) {
            long targetNanos = 1000000000L / fpsLimit;
            long elapsed = System.nanoTime() - lastFrameNano;
            long remainMs = (targetNanos - elapsed) / 1000000L;
            if (remainMs > 1L && remainMs < 100L) {
                sleep(remainMs);
            }
        }
        lastFrameNano = System.nanoTime();
    }

    private static void sleep(long ms) {
        try { Thread.sleep(ms); } catch (InterruptedException e) {}
    }

    public static void addDisposable(CORE_RESOURCE dis) {
        if (Thread.currentThread() != glThread) throw new RuntimeException("Not on GL thread");
        if (dis instanceof TextureHolder) getGraphics().setTexture((TextureHolder) dis);
        clientDisposables.add(dis);
    }

    public static LIST<CORE_RESOURCE> disposables() { return clientDisposables; }

    public static abstract class GlJob {
        protected abstract void doJob();
        public final void gc() { System.gc(); }
        public final void perform() {
            if (Thread.currentThread() == glThread && !swapping) {
                doJob();
            } else {
                synchronized (jobSubmitLock) {
                    synchronized (jobLock) {
                        glJob = this;
                        synchronized (swapLock) { swapLock.notifyAll(); }
                        while (glJob == this && running) {
                            try { jobLock.wait(2L); } catch (InterruptedException ignored) {}
                        }
                    }
                }
            }
        }
    }

    static boolean isRunning() { return running; }

    public static void annihilate(Throwable e) {
        syxLogStep("annihilate: " + String.valueOf(e));
        updateException = e;
        running = false;
        if (updater != null) updater.dieHard();
        synchronized (swapLock) { swapLock.notifyAll(); }
        synchronized (jobLock) { jobLock.notifyAll(); }
    }

    public static void annihilate() {
        running = false;
        if (updater != null) updater.dieHard();
        synchronized (swapLock) { swapLock.notifyAll(); }
        synchronized (jobLock) { jobLock.notifyAll(); }
        Runnable cb = onAndroidCleanExit;
        if (cb != null) {
            onAndroidCleanExit = null;
            cb.run();
        }
    }

    public static Input getInput() { return input; }
    public static GraphicContext getGraphics() { return graphics; }
    public static Renderer renderer() { return graphics.renderer; }
    public static SOUND_CORE getSoundCore() { return soundCore; }
    public static CoreTime getUpdateInfo() { return updater.getCoreInfo(); }

    public static void swapAndPoll() {
        if (Thread.currentThread() == glThread && !swapping) {
            graphics.flushRenderer();
            graphics.pollEvents();
            running = graphics.swapAndCheckClose();
            return;
        }
        synchronized (swapLock) {
            swapping = true;
            swapLock.notifyAll();
            while (swapping && running) {
                try { swapLock.wait(2L); } catch (InterruptedException ignored) {}
            }
        }
    }

    public static void checkIn() {
        new GlJob() {
            @Override protected void doJob() {
                if (input != null && graphics != null) {
                    input.poll(System.nanoTime(), graphics.isFocused());
                    input.clearAllInput();
                }
            }
        }.perform();
    }

    public static void setCurrentState(CORE_STATE.Constructor stateMaker) {
        syxLogStep("setCurrentState: " + (stateMaker != null ? stateMaker.getClass().getName() : "null"));
        newState = stateMaker;
        if (updater != null) updater.dieHard();
        synchronized (swapLock) { swapLock.notifyAll(); }
    }

    public static boolean isGLThread() { return glThread == Thread.currentThread(); }
    public static Thread GLThread() { return glThread; }

    public static void disposeClient() {
        new GlJob() {
            @Override protected void doJob() {
                for (CORE_RESOURCE d : clientDisposables) d.dis();
                clientDisposables.clear();
            }
        }.perform();
    }
}

package snake2d;

import android.media.MediaPlayer;
import android.media.SoundPool;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import snake2d.util.datatypes.COORDINATE;
import snake2d.util.datatypes.RECTANGLE;
import snake2d.util.misc.CLAMP;

public abstract class SOUND_CORE {
    public int cx() { return 0; }
    public int cy() { return 0; }
    public int monoSoundStateState() { return 0; }
    public int stereoSourcesAmount() { return 0; }


    public enum AUDIO_GAIN_TYPE {
        MASTER,
        MUSIC,
        AMBIENCE,
        EFFECT,
    }

    public abstract void set(int cX, int cY);
    public abstract void stopAllSounds();
    abstract void dis();
    abstract boolean requestMono(AbsBuffer buff, int x, int y, boolean prio, float gain, float pitch);
    abstract boolean requestMono(AbsBuffer buff, boolean prio, float gain, float pitch);
    abstract boolean requestStereo(AbsBuffer buff);
    public abstract void setGain(double gain, AUDIO_GAIN_TYPE type);
    public abstract void setMuteOnFocus(boolean muteOnFocus);

    static SOUND_CORE create(SETTINGS s) {
        Printer.ln("SOUND: Android Native SoundPool + MediaPlayer Active");
        return new AndroidSoundCore(s);
    }

    public abstract SoundEffect getEffect(Path path);
    public abstract SoundStream getStream(Path path, boolean music);
    public abstract SoundEffectStream getStreamMono(Path path);
    public abstract void disposeSounds();

    private static final class AndroidSoundCore extends SOUND_CORE {
        private final SoundPool soundPool;
        private final ArrayList<AndroidSoundStream> streams = new ArrayList<>();
        private final double[] gains = new double[AUDIO_GAIN_TYPE.values().length];
        private volatile int centreX = 0;
        private volatile int centreY = 0;
        private final int maxDist;

        AndroidSoundCore(SETTINGS s) {
            Arrays.fill(gains, 1.0);
            int w = s != null ? s.getCanvasWidth() : 1280;
            int h = s != null ? s.getCanvasHeight() : 768;
            this.maxDist = Math.max(w, h) * 4;
            this.soundPool = new SoundPool(16, 3, 0);
        }

        float effectiveGain(AUDIO_GAIN_TYPE type, float localGain) {
            double g = gains[AUDIO_GAIN_TYPE.MASTER.ordinal()] * gains[type.ordinal()] * localGain;
            return (float) CLAMP.d(g, 0.0, 1.0);
        }

        @Override
        public void set(int cX, int cY) {
            this.centreX = cX;
            this.centreY = cY;
        }

        @Override
        public void stopAllSounds() {
            try {
                soundPool.autoPause();
            } catch ( Throwable ignored) {}
            synchronized (streams) {
                for (AndroidSoundStream st : streams) {
                    st.stop();
                }
            }
        }

        @Override
        void dis() {
            disposeSounds();
            try {
                soundPool.release();
            } catch (Throwable ignored) {}
        }

        @Override
        boolean requestMono(AbsBuffer buff, int x, int y, boolean prio, float gain, float pitch) {
            return false;
        }

        @Override
        boolean requestMono(AbsBuffer buff, boolean prio, float gain, float pitch) {
            return false;
        }

        @Override
        boolean requestStereo(AbsBuffer buff) {
            return false;
        }

        @Override
        public void setGain(double gain, AUDIO_GAIN_TYPE type) {
            gains[type.ordinal()] = CLAMP.d(gain, 0.0, 1.0);
            synchronized (streams) {
                for (AndroidSoundStream st : streams) {
                    st.refreshVolume();
                }
            }
        }

        @Override
        public void setMuteOnFocus(boolean muteOnFocus) {}

        @Override
        public SoundEffect getEffect(Path path) {
            try {
                String p = path.toAbsolutePath().toString();
                int soundId = soundPool.load(p, 1);
                return new AndroidSoundEffect(this, soundId);
            } catch (Throwable t) {
                return new SoundEffect.Dummy();
            }
        }

        @Override
        public SoundStream getStream(Path path, boolean music) {
            AndroidSoundStream st = new AndroidSoundStream(this, path.toAbsolutePath().toString(), music);
            synchronized (streams) {
                streams.add(st);
            }
            return st;
        }

        @Override
        public SoundEffectStream getStreamMono(Path path) {
            AndroidSoundStream st = new AndroidSoundStream(this, path.toAbsolutePath().toString(), false);
            synchronized (streams) {
                streams.add(st);
            }
            return st;
        }

        @Override
        public void disposeSounds() {
            synchronized (streams) {
                for (AndroidSoundStream st : streams) {
                    st.releasePlayer();
                }
                streams.clear();
            }
        }
    }

    private static final class AndroidSoundEffect implements SoundEffect {
        @Override public int currentPlays() { return 0; }
        private final AndroidSoundCore core;
        private final int soundId;

        AndroidSoundEffect(AndroidSoundCore core, int soundId) {
            this.core = core;
            this.soundId = soundId;
        }

        @Override
        public boolean play(int x, int y, float pitch, float gain, boolean priority) {
            double d = COORDINATE.tileDistance(x, y, core.centreX, core.centreY);
            if (d > core.maxDist) return false;
            float distFactor = (float) CLAMP.d(1.0 - (d / core.maxDist), 0.1, 1.0);
            float vol = core.effectiveGain(AUDIO_GAIN_TYPE.EFFECT, gain * distFactor);
            if (vol <= 0.001f) return false;
            float pan = (float) CLAMP.d((x - core.centreX) / 1200.0, -0.7, 0.7);
            float left = vol * (pan > 0 ? (1.0f - pan) : 1.0f);
            float right = vol * (pan < 0 ? (1.0f + pan) : 1.0f);
            float rate = (float) CLAMP.d(pitch, 0.5, 2.0);
            try {
                return core.soundPool.play(soundId, left, right, priority ? 2 : 1, 0, rate) != 0;
            } catch (Throwable t) {
                return false;
            }
        }

        @Override
        public boolean play(RECTANGLE rec, float pitch, float gain, boolean priority) {
            return play(rec.cX(), rec.cY(), pitch, gain, priority);
        }

        @Override
        public boolean play(int x, int y, boolean priority) {
            return play(x, y, 1.0f, 1.0f, priority);
        }

        @Override
        public boolean play(boolean priority) {
            return play(1.0f, 1.0f, priority);
        }

        @Override
        public boolean play(float pitch, float gain, boolean priority) {
            float vol = core.effectiveGain(AUDIO_GAIN_TYPE.EFFECT, gain);
            if (vol <= 0.001f) return false;
            float rate = (float) CLAMP.d(pitch, 0.5, 2.0);
            try {
                return core.soundPool.play(soundId, vol, vol, priority ? 2 : 1, 0, rate) != 0;
            } catch (Throwable t) {
                return false;
            }
        }

        @Override
        public float lengthInSeconds() {
            return 2.0f;
        }
    }

    private static final class AndroidSoundStream implements SoundEffectStream {
        private final AndroidSoundCore core;
        private final String filePath;
        private final AUDIO_GAIN_TYPE type;
        private MediaPlayer mp;
        private boolean looping = false;
        private float localGain = 1.0f;
        private float distGain = 1.0f;
        private double cachedLengthSec = 60.0;

        AndroidSoundStream(AndroidSoundCore core, String filePath, boolean music) {
            this.core = core;
            this.filePath = filePath;
            this.type = music ? AUDIO_GAIN_TYPE.MUSIC : AUDIO_GAIN_TYPE.AMBIENCE;
        }

        private synchronized boolean ensurePlayer() {
            if (mp != null) return true;
            try {
                mp = new MediaPlayer();
                mp.setDataSource(filePath);
                mp.prepare();
                mp.setLooping(looping);
                int dur = mp.getDuration();
                if (dur > 0) cachedLengthSec = dur / 1000.0;
                refreshVolume();
                return true;
            } catch (Throwable t) {
                releasePlayer();
                return false;
            }
        }

        synchronized void refreshVolume() {
            if (mp == null) return;
            try {
                float v = core.effectiveGain(type, localGain * distGain);
                mp.setVolume(v, v);
            } catch (Throwable ignored) {}
        }

        @Override
        public synchronized boolean play() {
            if (!ensurePlayer()) return false;
            try {
                if (!mp.isPlaying()) {
                    mp.seekTo(0);
                    refreshVolume();
                    mp.start();
                }
                return true;
            } catch (Throwable t) {
                releasePlayer();
                return false;
            }
        }

        @Override
        public synchronized void playOnce() {
            setLooping(false);
            play();
        }

        @Override
        public synchronized void setGain(double gain) {
            this.localGain = (float) CLAMP.d(gain, 0.0, 1.0);
            refreshVolume();
        }

        @Override
        public synchronized void stop() {
            if (mp != null) {
                try {
                    if (mp.isPlaying()) mp.pause();
                } catch (Throwable ignored) {}
            }
        }

        @Override
        public synchronized void resume() {
            if (!ensurePlayer()) return;
            try {
                refreshVolume();
                mp.start();
            } catch (Throwable ignored) {}
        }

        @Override
        public synchronized void setLooping(boolean yes) {
            this.looping = yes;
            if (mp != null) {
                try { mp.setLooping(yes); } catch (Throwable ignored) {}
            }
        }

        @Override
        public synchronized double getProgress() {
            if (mp != null) {
                try {
                    int dur = mp.getDuration();
                    if (dur > 0) return CLAMP.d((double) mp.getCurrentPosition() / dur, 0.0, 1.0);
                } catch (Throwable ignored) {}
            }
            return 0.0;
        }

        @Override
        public synchronized boolean isPlaying() {
            if (mp != null) {
                try { return mp.isPlaying(); } catch (Throwable ignored) {}
            }
            return false;
        }

        @Override
        public double getLengthInSeconds() {
            return cachedLengthSec;
        }

        @Override
        public void setCoos(int x, int y) {
            double d = COORDINATE.tileDistance(x, y, core.centreX, core.centreY);
            this.distGain = (float) CLAMP.d(1.0 - (d / core.maxDist), 0.0, 1.0);
            refreshVolume();
        }

        synchronized void releasePlayer() {
            if (mp != null) {
                try { mp.release(); } catch (Throwable ignored) {}
                mp = null;
            }
        }
    }
}

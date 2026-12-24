package android.media;
public class SoundPool {
    public SoundPool(int maxStreams, int streamType, int srcQuality) {}
    public native int load(String path, int priority);
    public final native int play(int soundID, float leftVolume, float rightVolume, int priority, int loop, float rate);
    public final native void stop(int streamID);
    public final native void autoPause();
    public final native void release();
}

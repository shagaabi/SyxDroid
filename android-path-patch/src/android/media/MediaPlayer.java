package android.media;
import java.io.IOException;
public class MediaPlayer {
    public MediaPlayer() {}
    public native void setDataSource(String path) throws IOException;
    public native void prepare() throws IOException;
    public native void start();
    public native void pause();
    public native void stop();
    public native void seekTo(int msec);
    public native void setLooping(boolean looping);
    public native void setVolume(float leftVolume, float rightVolume);
    public native boolean isPlaying();
    public native int getCurrentPosition();
    public native int getDuration();
    public native void release();
}

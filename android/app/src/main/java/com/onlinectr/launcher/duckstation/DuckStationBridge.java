package com.onlinectr.launcher.duckstation;

import android.content.Context;
import android.view.Surface;

final class DuckStationBridge {
    static {
        System.loadLibrary("onlinectr_duckstation");
    }

    private DuckStationBridge() {
    }

    static native void initialize(Context context, String filesDir, String cacheDir);

    static native void setSurface(Surface surface, int width, int height, float density);

    static native void clearSurface();

    static native void bootGame(String gamePath, String biosPath, String playerName);

    static native String getStatus();

    static native void configure(String renderer, String audioBackend, boolean fastBoot, boolean fullscreen,
                                 boolean stretchDisplay, boolean showTouchControls, int gameLanguage, int gameRegion,
                                 int graphicsPreset, boolean showFps, String controlBindings);

    static native void applyGraphicsPreset(int graphicsPreset);

    static native void configureClient(String privateServerHost, int privateServerPort, int networkMode);

    static native void setAudioOutputVolume(int volumePercent);

    static native void reset();

    static native void stop();

    static native void saveState(int slot);

    static native void loadState(int slot);

    static native void pause();

    static native void resume();

    static native void shutdown();

    static native void onTouch(int action, int pointerId, float x, float y);

    static native void onKey(int keyCode, boolean pressed);

    static native void onButton(int button, boolean pressed);

    static native void onAnalog(float leftX, float leftY);
}

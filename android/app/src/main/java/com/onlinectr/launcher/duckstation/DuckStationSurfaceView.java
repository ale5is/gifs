package com.onlinectr.launcher.duckstation;

import android.content.Context;
import android.util.AttributeSet;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;

public final class DuckStationSurfaceView extends SurfaceView implements SurfaceHolder.Callback {
    private boolean surfaceReady;

    public DuckStationSurfaceView(Context context) {
        super(context);
        init();
    }

    public DuckStationSurfaceView(Context context, AttributeSet attrs) {
        super(context, attrs);
        init();
    }

    private void init() {
        getHolder().addCallback(this);
        setFocusable(true);
        setFocusableInTouchMode(true);
        requestFocus();
    }

    @Override
    public void surfaceCreated(SurfaceHolder holder) {
        try {
            DuckStationBridge.setSurface(holder.getSurface(), getWidth(), getHeight(), getResources().getDisplayMetrics().density);
            surfaceReady = true;
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "surfaceCreated failed", throwable);
        }
    }

    @Override
    public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {
        try {
            DuckStationBridge.setSurface(holder.getSurface(), width, height, getResources().getDisplayMetrics().density);
            surfaceReady = true;
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "surfaceChanged failed", throwable);
        }
    }

    @Override
    public void surfaceDestroyed(SurfaceHolder holder) {
        surfaceReady = false;
        try {
            DuckStationBridge.clearSurface();
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "surfaceDestroyed failed", throwable);
        }
    }

    public boolean isSurfaceReady() {
        return surfaceReady && getWidth() > 0 && getHeight() > 0;
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        final int action = event.getActionMasked();
        final int index = event.getActionIndex();
        try {
            DuckStationBridge.onTouch(action, event.getPointerId(index), event.getX(index), event.getY(index));
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "touch failed", throwable);
        }
        return true;
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (isVolumeKey(keyCode)) {
            return super.onKeyDown(keyCode, event);
        }
        try {
            DuckStationBridge.onKey(keyCode, true);
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "key down failed", throwable);
        }
        return true;
    }

    @Override
    public boolean onKeyUp(int keyCode, KeyEvent event) {
        if (isVolumeKey(keyCode)) {
            return super.onKeyUp(keyCode, event);
        }
        try {
            DuckStationBridge.onKey(keyCode, false);
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "key up failed", throwable);
        }
        return true;
    }

    private boolean isVolumeKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_VOLUME_UP
                || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN
                || keyCode == KeyEvent.KEYCODE_VOLUME_MUTE;
    }
}

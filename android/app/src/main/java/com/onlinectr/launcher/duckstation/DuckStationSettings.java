package com.onlinectr.launcher.duckstation;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;

import com.onlinectr.launcher.TouchControlSettings;

final class DuckStationSettings {
    private static final String PREFS = "duckstation_settings";

    String biosPath;
    String gamePath;
    String playerName;
    String renderer;
    String audioBackend;
    int gameLanguage;
    int gameRegion;
    int graphicsPreset;
    boolean fastBoot;
    boolean fullscreen;
    boolean stretchDisplay;
    boolean showTouchControls;
    boolean showFps;
    String touchControlMode;
    int touchSizePercent;
    int touchOpacityPercent;
    int touchMoveOffsetX;
    int touchMoveOffsetY;
    int touchFaceOffsetX;
    int touchFaceOffsetY;
    int touchShoulderOffsetX;
    int touchShoulderOffsetY;
    int touchCenterOffsetX;
    int touchCenterOffsetY;
    TouchControlSettings touchControls;
    String privateServerHost;
    int privateServerPort;
    int networkMode;
    int stateSlot;

    static DuckStationSettings load(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        DuckStationSettings settings = new DuckStationSettings();
        settings.biosPath = prefs.getString("bios_path", "");
        settings.gamePath = prefs.getString("game_path", "");
        settings.playerName = prefs.getString("player_name", "YourName");
        settings.renderer = prefs.getString("renderer", "Vulkan");
        settings.audioBackend = prefs.getString("audio_backend", "AAudio");
        String selectedLanguage = context.getSharedPreferences("onlinectr_settings", Context.MODE_PRIVATE)
                .getString("language", "es");
        // Match the PC launcher's SET_ROM_LANG: Arabic and Japanese fall back to English in-game.
        settings.gameLanguage = "es".equals(selectedLanguage) ? 1
                : "it".equals(selectedLanguage) ? 2
                : "pt".equals(selectedLanguage) ? 3
                : "de".equals(selectedLanguage) ? 4 : 0;
        settings.gameRegion = context.getSharedPreferences("onlinectr_settings", Context.MODE_PRIVATE)
                .getInt("game_region", -1);
        settings.graphicsPreset = Math.max(0, Math.min(4, prefs.getInt("graphics_preset", 1)));
        settings.fastBoot = prefs.getBoolean("fast_boot", true);
        settings.fullscreen = prefs.getBoolean("fullscreen", true);
        settings.stretchDisplay = prefs.getBoolean("stretch_display", false);
        settings.showTouchControls = prefs.getBoolean("show_touch_controls", true);
        settings.showFps = prefs.getBoolean("show_fps", false);
        settings.touchControlMode = prefs.getString("touch_control_mode", "Analog Stick");
        settings.touchSizePercent = Math.max(50, Math.min(150, prefs.getInt("touch_size_percent", 100)));
        settings.touchOpacityPercent = Math.max(10, Math.min(100, prefs.getInt("touch_opacity_percent", 78)));
        settings.touchMoveOffsetX = Math.max(-40, Math.min(40, prefs.getInt("touch_move_x", 0)));
        settings.touchMoveOffsetY = Math.max(-40, Math.min(40, prefs.getInt("touch_move_y", 0)));
        settings.touchFaceOffsetX = Math.max(-40, Math.min(40, prefs.getInt("touch_face_x", 0)));
        settings.touchFaceOffsetY = Math.max(-40, Math.min(40, prefs.getInt("touch_face_y", 0)));
        settings.touchShoulderOffsetX = Math.max(-40, Math.min(40, prefs.getInt("touch_shoulder_x", 0)));
        settings.touchShoulderOffsetY = Math.max(-40, Math.min(40, prefs.getInt("touch_shoulder_y", 0)));
        settings.touchCenterOffsetX = Math.max(-40, Math.min(40, prefs.getInt("touch_center_x", 0)));
        settings.touchCenterOffsetY = Math.max(-40, Math.min(40, prefs.getInt("touch_center_y", 0)));
        settings.touchControls = TouchControlSettings.load(prefs, settings.touchSizePercent,
                settings.touchOpacityPercent, settings.touchMoveOffsetX, settings.touchMoveOffsetY,
                settings.touchFaceOffsetX, settings.touchFaceOffsetY, settings.touchShoulderOffsetX,
                settings.touchShoulderOffsetY, settings.touchCenterOffsetX, settings.touchCenterOffsetY);
        settings.privateServerHost = prefs.getString("private_server_host", "");
        settings.privateServerPort = prefs.getInt("private_server_port", 64001);
        settings.networkMode = prefs.getInt("network_mode", 1);
        settings.stateSlot = prefs.getInt("state_slot", 1);
        return settings;
    }

    void save(Context context) {
        SharedPreferences.Editor editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString("bios_path", biosPath)
                .putString("game_path", gamePath)
                .putString("player_name", playerName)
                .putString("renderer", renderer)
                .putString("audio_backend", audioBackend)
                .putInt("graphics_preset", graphicsPreset)
                .putBoolean("fast_boot", fastBoot)
                .putBoolean("fullscreen", fullscreen)
                .putBoolean("stretch_display", stretchDisplay)
                .putBoolean("show_touch_controls", showTouchControls)
                .putBoolean("show_fps", showFps)
                .putString("touch_control_mode", touchControlMode)
                .putInt("touch_size_percent", touchSizePercent)
                .putInt("touch_opacity_percent", touchOpacityPercent)
                .putInt("touch_move_x", touchMoveOffsetX)
                .putInt("touch_move_y", touchMoveOffsetY)
                .putInt("touch_face_x", touchFaceOffsetX)
                .putInt("touch_face_y", touchFaceOffsetY)
                .putInt("touch_shoulder_x", touchShoulderOffsetX)
                .putInt("touch_shoulder_y", touchShoulderOffsetY)
                .putInt("touch_center_x", touchCenterOffsetX)
                .putInt("touch_center_y", touchCenterOffsetY)
                .putString("private_server_host", privateServerHost == null ? "" : privateServerHost)
                .putInt("private_server_port", privateServerPort <= 0 ? 64001 : privateServerPort)
                .putInt("network_mode", networkMode)
                .putInt("state_slot", stateSlot);
        if (touchControls != null) touchControls.write(editor);
        editor.apply();
    }

    DuckStationSettings copy() {
        DuckStationSettings copy = new DuckStationSettings();
        copy.biosPath = biosPath; copy.gamePath = gamePath; copy.playerName = playerName;
        copy.renderer = renderer; copy.audioBackend = audioBackend;
        copy.gameLanguage = gameLanguage; copy.gameRegion = gameRegion;
        copy.graphicsPreset = graphicsPreset; copy.fastBoot = fastBoot; copy.fullscreen = fullscreen;
        copy.stretchDisplay = stretchDisplay; copy.showTouchControls = showTouchControls;
        copy.showFps = showFps;
        copy.touchControlMode = touchControlMode; copy.touchSizePercent = touchSizePercent;
        copy.touchOpacityPercent = touchOpacityPercent; copy.touchMoveOffsetX = touchMoveOffsetX;
        copy.touchMoveOffsetY = touchMoveOffsetY; copy.touchFaceOffsetX = touchFaceOffsetX;
        copy.touchFaceOffsetY = touchFaceOffsetY; copy.touchShoulderOffsetX = touchShoulderOffsetX;
        copy.touchShoulderOffsetY = touchShoulderOffsetY; copy.touchCenterOffsetX = touchCenterOffsetX;
        copy.touchCenterOffsetY = touchCenterOffsetY;
        copy.touchControls = touchControls == null ? null : touchControls.copy();
        copy.privateServerHost = privateServerHost; copy.privateServerPort = privateServerPort;
        copy.networkMode = networkMode; copy.stateSlot = stateSlot;
        return copy;
    }

    static String uriToDisplay(Uri uri) {
        return uri == null ? "" : uri.toString();
    }
}

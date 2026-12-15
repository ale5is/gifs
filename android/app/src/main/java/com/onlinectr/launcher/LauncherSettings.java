package com.onlinectr.launcher;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;

final class LauncherSettings {
    static final String PREFS = "onlinectr_settings";
    static final String KEY_MENU_MUSIC_MUTED = "menu_music_muted";
    static final int MODE_GASMOXIAN = 1;
    private static final String[] SUPPORTED_LANGUAGES = {"en", "es", "it", "pt", "ar", "de", "ja"};

    static String normalizeLanguage(String language) {
        if (language != null) {
            for (String supported : SUPPORTED_LANGUAGES) {
                if (supported.equals(language)) return supported;
            }
        }
        return "es";
    }

    String name;
    int networkMode;
    int frameRate;
    boolean fullscreen;
    boolean fastBoot;
    String duckStationTarget;
    Uri gameRomUri;
    String gameRomName;
    String gameRomSignature;
    String biosPath;
    String biosName;
    String touchControlMode;
    String language;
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
    boolean menuMusicMuted;
    boolean showTouchControls;
    boolean showFps;
    String privateServerHost;
    int privateServerPort;
    int graphicsPreset;
    int gameRegion;
    boolean gameRegionDetected;

    static LauncherSettings load(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        LauncherSettings settings = new LauncherSettings();
        settings.name = prefs.getString("name", "YourName");
        settings.networkMode = MODE_GASMOXIAN;
        settings.frameRate = prefs.getInt("frame_rate", 0);
        settings.fullscreen = prefs.getBoolean("fullscreen", false);
        settings.fastBoot = prefs.getBoolean("fast_boot", false);
        settings.duckStationTarget = prefs.getString("duckstation_target", "embedded");

        String rom = prefs.getString("game_rom_uri", "");
        settings.gameRomUri = rom.isEmpty() ? null : Uri.parse(rom);
        settings.gameRomName = prefs.getString("game_rom_name", "");
        settings.gameRomSignature = prefs.getString("game_rom_signature", "");
        settings.biosPath = prefs.getString("bios_path", "");
        settings.biosName = prefs.getString("bios_name", "");
        settings.touchControlMode = prefs.getString("touch_control_mode", "D-Pad");
        settings.language = normalizeLanguage(prefs.getString("language", "es"));
        settings.gameRegion = prefs.getInt("game_region", -1);
        settings.gameRegionDetected = prefs.getBoolean("game_region_detected", false);
        settings.touchSizePercent = prefs.getInt("touch_size_percent", 100);
        settings.touchOpacityPercent = prefs.getInt("touch_opacity_percent", 78);
        settings.touchMoveOffsetX = prefs.getInt("touch_move_x", 0);
        settings.touchMoveOffsetY = prefs.getInt("touch_move_y", 0);
        settings.touchFaceOffsetX = prefs.getInt("touch_face_x", 0);
        settings.touchFaceOffsetY = prefs.getInt("touch_face_y", 0);
        settings.touchShoulderOffsetX = prefs.getInt("touch_shoulder_x", 0);
        settings.touchShoulderOffsetY = prefs.getInt("touch_shoulder_y", 0);
        settings.touchCenterOffsetX = prefs.getInt("touch_center_x", 0);
        settings.touchCenterOffsetY = prefs.getInt("touch_center_y", 0);
        settings.touchControls = TouchControlSettings.load(prefs, settings.touchSizePercent,
                settings.touchOpacityPercent, settings.touchMoveOffsetX, settings.touchMoveOffsetY,
                settings.touchFaceOffsetX, settings.touchFaceOffsetY, settings.touchShoulderOffsetX,
                settings.touchShoulderOffsetY, settings.touchCenterOffsetX, settings.touchCenterOffsetY);
        settings.menuMusicMuted = prefs.getBoolean(KEY_MENU_MUSIC_MUTED, false);
        settings.showTouchControls = prefs.getBoolean("show_touch_controls", true);
        settings.privateServerHost = prefs.getString("private_server_host", "");
        settings.privateServerPort = prefs.getInt("private_server_port", 64001);
        SharedPreferences duckPrefs = context.getSharedPreferences("duckstation_settings", Context.MODE_PRIVATE);
        settings.showFps = duckPrefs.getBoolean("show_fps", prefs.getBoolean("show_fps", false));
        settings.graphicsPreset = Math.max(0, Math.min(4, duckPrefs.getInt("graphics_preset", 1)));
        if (settings.biosPath.isEmpty()) {
            settings.biosPath = duckPrefs.getString("bios_path", "");
            settings.biosName = settings.biosPath.isEmpty() ? "" : "Selected in DuckStation";
        }
        return settings;
    }

    void save(Context context) {
        SharedPreferences.Editor editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString("name", name)
                .putInt("network_mode", MODE_GASMOXIAN)
                .putInt("frame_rate", frameRate)
                .putBoolean("fullscreen", fullscreen)
                .putBoolean("fast_boot", fastBoot)
                .putString("duckstation_target", duckStationTarget)
                .putString("game_rom_uri", gameRomUri == null ? "" : gameRomUri.toString())
                .putString("game_rom_name", gameRomName == null ? "" : gameRomName)
                .putString("game_rom_signature", gameRomSignature == null ? "" : gameRomSignature)
                .putString("bios_path", biosPath == null ? "" : biosPath)
                .putString("bios_name", biosName == null ? "" : biosName)
                .putString("touch_control_mode", touchControlMode == null ? "D-Pad" : touchControlMode)
                .putString("language", normalizeLanguage(language))
                .putInt("game_region", gameRegion)
                .putBoolean("game_region_detected", gameRegionDetected)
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
                .putBoolean(KEY_MENU_MUSIC_MUTED, menuMusicMuted)
                .putBoolean("show_touch_controls", showTouchControls)
                .putBoolean("show_fps", showFps)
                .putString("private_server_host", privateServerHost == null ? "" : privateServerHost)
                .putInt("private_server_port", privateServerPort <= 0 ? 64001 : privateServerPort);
        if (touchControls != null) touchControls.write(editor);
        editor.apply();
    }
}

package com.onlinectr.launcher;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;

final class LauncherSettings {
    static final String PREFS = "onlinectr_settings";
    static final String KEY_MENU_MUSIC_MUTED = "menu_music_muted";
    static final int MODE_GASMOXIAN = 1;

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
    boolean menuMusicMuted;
    String privateServerHost;
    int privateServerPort;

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
        settings.menuMusicMuted = prefs.getBoolean(KEY_MENU_MUSIC_MUTED, false);
        settings.privateServerHost = prefs.getString("private_server_host", "");
        settings.privateServerPort = prefs.getInt("private_server_port", 64001);
        if (settings.biosPath.isEmpty()) {
            SharedPreferences duckPrefs = context.getSharedPreferences("duckstation_settings", Context.MODE_PRIVATE);
            settings.biosPath = duckPrefs.getString("bios_path", "");
            settings.biosName = settings.biosPath.isEmpty() ? "" : "Selected in DuckStation";
        }
        return settings;
    }

    void save(Context context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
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
                .putBoolean(KEY_MENU_MUSIC_MUTED, menuMusicMuted)
                .putString("private_server_host", privateServerHost == null ? "" : privateServerHost)
                .putInt("private_server_port", privateServerPort <= 0 ? 64001 : privateServerPort)
                .apply();
    }
}

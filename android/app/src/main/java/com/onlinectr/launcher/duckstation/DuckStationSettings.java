package com.onlinectr.launcher.duckstation;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;

final class DuckStationSettings {
    private static final String PREFS = "duckstation_settings";

    String biosPath;
    String gamePath;
    String playerName;
    String renderer;
    String audioBackend;
    boolean fastBoot;
    boolean fullscreen;
    boolean stretchDisplay;
    boolean showTouchControls;
    String touchControlMode;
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
        settings.fastBoot = prefs.getBoolean("fast_boot", true);
        settings.fullscreen = prefs.getBoolean("fullscreen", true);
        settings.stretchDisplay = prefs.getBoolean("stretch_display", false);
        settings.showTouchControls = prefs.getBoolean("show_touch_controls", true);
        settings.touchControlMode = prefs.getString("touch_control_mode", "D-Pad");
        settings.privateServerHost = prefs.getString("private_server_host", "");
        settings.privateServerPort = prefs.getInt("private_server_port", 64001);
        settings.networkMode = prefs.getInt("network_mode", 1);
        settings.stateSlot = prefs.getInt("state_slot", 1);
        return settings;
    }

    void save(Context context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString("bios_path", biosPath)
                .putString("game_path", gamePath)
                .putString("player_name", playerName)
                .putString("renderer", renderer)
                .putString("audio_backend", audioBackend)
                .putBoolean("fast_boot", fastBoot)
                .putBoolean("fullscreen", fullscreen)
                .putBoolean("stretch_display", stretchDisplay)
                .putBoolean("show_touch_controls", showTouchControls)
                .putString("touch_control_mode", touchControlMode)
                .putString("private_server_host", privateServerHost == null ? "" : privateServerHost)
                .putInt("private_server_port", privateServerPort <= 0 ? 64001 : privateServerPort)
                .putInt("network_mode", networkMode)
                .putInt("state_slot", stateSlot)
                .apply();
    }

    static String uriToDisplay(Uri uri) {
        return uri == null ? "" : uri.toString();
    }
}

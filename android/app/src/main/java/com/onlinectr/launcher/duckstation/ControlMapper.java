package com.onlinectr.launcher.duckstation;

import android.content.Context;
import android.content.SharedPreferences;
import android.view.KeyEvent;

import java.util.LinkedHashMap;
import java.util.Map;

final class ControlMapper {
    private static final String PREFS = "duckstation_controls";

    private static final String[] BUTTONS = {
            "Up", "Down", "Left", "Right",
            "Cross", "Circle", "Square", "Triangle",
            "L1", "R1", "L2", "R2",
            "Start", "Select"
    };

    private final LinkedHashMap<String, Integer> bindings = new LinkedHashMap<>();

    static ControlMapper load(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        ControlMapper mapper = new ControlMapper();
        for (String button : BUTTONS) {
            mapper.bindings.put(button, prefs.getInt(button, defaultBinding(button)));
        }
        return mapper;
    }

    void setBinding(String button, int keyCode) {
        bindings.put(button, keyCode);
    }

    int getBinding(String button) {
        Integer value = bindings.get(button);
        return value == null ? 0 : value;
    }

    Map<String, Integer> getBindings() {
        return bindings;
    }

    void resetToDefaults() {
        for (String button : BUTTONS) {
            bindings.put(button, defaultBinding(button));
        }
    }

    private static int defaultBinding(String button) {
        if ("Up".equals(button)) return KeyEvent.KEYCODE_DPAD_UP;
        if ("Down".equals(button)) return KeyEvent.KEYCODE_DPAD_DOWN;
        if ("Left".equals(button)) return KeyEvent.KEYCODE_DPAD_LEFT;
        if ("Right".equals(button)) return KeyEvent.KEYCODE_DPAD_RIGHT;
        if ("Cross".equals(button)) return KeyEvent.KEYCODE_BUTTON_A;
        if ("Circle".equals(button)) return KeyEvent.KEYCODE_BUTTON_B;
        if ("Square".equals(button)) return KeyEvent.KEYCODE_BUTTON_X;
        if ("Triangle".equals(button)) return KeyEvent.KEYCODE_BUTTON_Y;
        if ("L1".equals(button)) return KeyEvent.KEYCODE_BUTTON_L1;
        if ("R1".equals(button)) return KeyEvent.KEYCODE_BUTTON_R1;
        if ("L2".equals(button)) return KeyEvent.KEYCODE_BUTTON_L2;
        if ("R2".equals(button)) return KeyEvent.KEYCODE_BUTTON_R2;
        if ("Start".equals(button)) return KeyEvent.KEYCODE_BUTTON_START;
        if ("Select".equals(button)) return KeyEvent.KEYCODE_BUTTON_SELECT;
        return 0;
    }

    void save(Context context) {
        SharedPreferences.Editor editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit();
        for (Map.Entry<String, Integer> entry : bindings.entrySet()) {
            editor.putInt(entry.getKey(), entry.getValue());
        }
        editor.apply();
    }

    String serialize() {
        StringBuilder builder = new StringBuilder();
        for (Map.Entry<String, Integer> entry : bindings.entrySet()) {
            if (builder.length() > 0) {
                builder.append(';');
            }
            builder.append(entry.getKey()).append('=').append(entry.getValue());
        }
        return builder.toString();
    }
}

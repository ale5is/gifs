package com.onlinectr.launcher;

import android.content.SharedPreferences;

import java.util.LinkedHashMap;
import java.util.Map;

/** Persistent per-control geometry and visibility settings shared by both activities. */
public final class TouchControlSettings {
    public static final String[] CONTROL_IDS = {
            "Move", "Up", "Down", "Left", "Right",
            "Triangle", "Circle", "Cross", "Square",
            "L1", "L2", "R1", "R2", "Select", "Start", "Menu"
    };

    public static final class Style {
        public int sizePercent = 100;
        public int opacityPercent = 78;
        public int offsetX;
        public int offsetY;

        public Style copy() {
            Style copy = new Style();
            copy.sizePercent = sizePercent;
            copy.opacityPercent = opacityPercent;
            copy.offsetX = offsetX;
            copy.offsetY = offsetY;
            return copy;
        }
    }

    private final Map<String, Style> styles = new LinkedHashMap<>();

    public static TouchControlSettings load(SharedPreferences prefs, int legacySize, int legacyOpacity,
                                            int moveX, int moveY, int faceX, int faceY,
                                            int shoulderX, int shoulderY, int centerX, int centerY) {
        TouchControlSettings result = new TouchControlSettings();
        for (String id : CONTROL_IDS) {
            Style style = new Style();
            style.sizePercent = "Menu".equals(id) ? 100 : legacySize;
            style.opacityPercent = "Menu".equals(id) ? 78 : legacyOpacity;
            if ("Move".equals(id)) {
                style.offsetX = moveX; style.offsetY = moveY;
            } else if ("Triangle".equals(id) || "Circle".equals(id)
                    || "Cross".equals(id) || "Square".equals(id)) {
                style.offsetX = faceX; style.offsetY = faceY;
            } else if ("L1".equals(id) || "L2".equals(id) || "R1".equals(id) || "R2".equals(id)) {
                style.offsetX = shoulderX; style.offsetY = shoulderY;
            } else if ("Select".equals(id) || "Start".equals(id)) {
                style.offsetX = centerX; style.offsetY = centerY;
            }
            String prefix = keyPrefix(id);
            style.sizePercent = clamp(prefs.getInt(prefix + "size", style.sizePercent), 50, 175);
            style.opacityPercent = clamp(prefs.getInt(prefix + "opacity", style.opacityPercent), 10, 100);
            style.offsetX = clamp(prefs.getInt(prefix + "x", style.offsetX), -45, 45);
            style.offsetY = clamp(prefs.getInt(prefix + "y", style.offsetY), -45, 45);
            result.styles.put(id, style);
        }
        return result;
    }

    public Style get(String id) {
        Style style = styles.get(id);
        if (style == null) {
            style = new Style();
            styles.put(id, style);
        }
        return style;
    }

    public void reset() {
        for (String id : CONTROL_IDS) {
            styles.put(id, new Style());
        }
    }

    public TouchControlSettings copy() {
        TouchControlSettings copy = new TouchControlSettings();
        for (String id : CONTROL_IDS) copy.styles.put(id, get(id).copy());
        return copy;
    }

    public void copyFrom(TouchControlSettings source) {
        for (String id : CONTROL_IDS) styles.put(id, source.get(id).copy());
    }

    public void write(SharedPreferences.Editor editor) {
        for (String id : CONTROL_IDS) {
            Style style = get(id);
            String prefix = keyPrefix(id);
            editor.putInt(prefix + "size", clamp(style.sizePercent, 50, 175));
            editor.putInt(prefix + "opacity", clamp(style.opacityPercent, 10, 100));
            editor.putInt(prefix + "x", clamp(style.offsetX, -45, 45));
            editor.putInt(prefix + "y", clamp(style.offsetY, -45, 45));
        }
    }

    private static String keyPrefix(String id) {
        return "touch_control_" + id.toLowerCase(java.util.Locale.ROOT) + "_";
    }

    private static int clamp(int value, int min, int max) {
        return Math.max(min, Math.min(max, value));
    }
}

package com.onlinectr.launcher;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;

import java.util.LinkedHashMap;
import java.util.Map;

/** A drag editor preview that uses the same layout offsets as the in-game touch overlay. */
final class TouchLayoutEditorView extends View {
    private final LauncherSettings settings;
    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Map<String, RectF> buttons = new LinkedHashMap<>();
    private float movementCenterX;
    private float movementCenterY;
    private float movementRadius;
    private float lastX;
    private float lastY;
    private float dragRemainderX;
    private float dragRemainderY;
    private String editingGroup;

    TouchLayoutEditorView(Context context, LauncherSettings settings) {
        super(context);
        this.settings = settings;
        setWillNotDraw(false);
        setBackgroundColor(0xFF17221D);
        fill.setStyle(Paint.Style.FILL);
        stroke.setStyle(Paint.Style.STROKE);
        stroke.setStrokeWidth(dp(2));
        stroke.setColor(0xDDFFFFFF);
        text.setTextAlign(Paint.Align.CENTER);
        text.setFakeBoldText(true);
    }

    @Override
    protected void onMeasure(int widthMeasureSpec, int heightMeasureSpec) {
        int width = MeasureSpec.getSize(widthMeasureSpec);
        if (MeasureSpec.getMode(widthMeasureSpec) == MeasureSpec.UNSPECIFIED) {
            width = Math.round(dp(320));
        }
        android.util.DisplayMetrics metrics = getResources().getDisplayMetrics();
        float aspect = Math.max(metrics.widthPixels, metrics.heightPixels) /
                (float) Math.max(1, Math.min(metrics.widthPixels, metrics.heightPixels));
        int desiredHeight = Math.round(width / Math.max(1.0f, aspect));
        int heightMode = MeasureSpec.getMode(heightMeasureSpec);
        if (heightMode == MeasureSpec.EXACTLY) {
            desiredHeight = MeasureSpec.getSize(heightMeasureSpec);
        } else if (heightMode == MeasureSpec.AT_MOST) {
            desiredHeight = Math.min(desiredHeight, MeasureSpec.getSize(heightMeasureSpec));
        }
        setMeasuredDimension(width, desiredHeight);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        layoutControls();
        drawMovement(canvas);
        for (Map.Entry<String, RectF> entry : buttons.entrySet()) {
            drawButton(canvas, entry.getKey(), entry.getValue());
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        int action = event.getActionMasked();
        if (action == MotionEvent.ACTION_DOWN) {
            layoutControls();
            float x = event.getX();
            float y = event.getY();
            editingGroup = null;
            for (Map.Entry<String, RectF> entry : buttons.entrySet()) {
                if (entry.getValue().contains(x, y)) {
                    String name = entry.getKey();
                    editingGroup = isFaceButton(name) ? "face"
                            : ("L1".equals(name) || "L2".equals(name) || "R1".equals(name) || "R2".equals(name))
                            ? "shoulder" : "center";
                    break;
                }
            }
            if (editingGroup == null && Math.hypot(x - movementCenterX, y - movementCenterY) < movementRadius * 1.5f) {
                editingGroup = "move";
            }
            lastX = x;
            lastY = y;
            dragRemainderX = 0.0f;
            dragRemainderY = 0.0f;
            return true;
        }
        if (action == MotionEvent.ACTION_MOVE && editingGroup != null) {
            float accumulatedX = (event.getX() - lastX) * 100f / Math.max(1, getWidth()) + dragRemainderX;
            float accumulatedY = (event.getY() - lastY) * 100f / Math.max(1, getHeight()) + dragRemainderY;
            int dx = Math.round(accumulatedX);
            int dy = Math.round(accumulatedY);
            dragRemainderX = accumulatedX - dx;
            dragRemainderY = accumulatedY - dy;
            if ("face".equals(editingGroup)) {
                settings.touchFaceOffsetX += dx;
                settings.touchFaceOffsetY += dy;
            } else if ("shoulder".equals(editingGroup)) {
                settings.touchShoulderOffsetX += dx;
                settings.touchShoulderOffsetY += dy;
            } else if ("center".equals(editingGroup)) {
                settings.touchCenterOffsetX += dx;
                settings.touchCenterOffsetY += dy;
            } else {
                settings.touchMoveOffsetX += dx;
                settings.touchMoveOffsetY += dy;
            }
            clampOffsets();
            lastX = event.getX();
            lastY = event.getY();
            invalidate();
            return true;
        }
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            editingGroup = null;
            dragRemainderX = 0.0f;
            dragRemainderY = 0.0f;
            return true;
        }
        return true;
    }

    private void layoutControls() {
        buttons.clear();
        float w = getWidth();
        float h = getHeight();
        if (w <= 0 || h <= 0) return;

        float size = Math.max(0.50f, Math.min(1.50f, settings.touchSizePercent / 100.0f));
        float shoulderX = w * settings.touchShoulderOffsetX / 100.0f;
        float shoulderY = h * settings.touchShoulderOffsetY / 100.0f;
        float edge = Math.max(dp(12) * size, w * 0.03f);
        float top = Math.max(dp(14) * size, h * 0.06f) + shoulderY;
        float shoulderW = Math.max(dp(54) * size, w * 0.082f * size);
        float shoulderH = Math.max(dp(29) * size, h * 0.065f * size);
        buttons.put("L2", new RectF(edge + shoulderX, top, edge + shoulderX + shoulderW, top + shoulderH));
        buttons.put("L1", new RectF(edge + shoulderX, top + shoulderH + dp(12) * size,
                edge + shoulderX + shoulderW, top + shoulderH * 2f + dp(12) * size));
        buttons.put("R2", new RectF(w - edge - shoulderW + shoulderX, top,
                w - edge + shoulderX, top + shoulderH));
        buttons.put("R1", new RectF(w - edge - shoulderW + shoulderX, top + shoulderH + dp(12) * size,
                w - edge + shoulderX, top + shoulderH * 2f + dp(12) * size));

        float face = Math.max(dp(43) * size, Math.min(w, h) * 0.125f * size);
        float cx = w - Math.max(dp(68) * size, w * 0.095f) + w * settings.touchFaceOffsetX / 100.0f;
        float cy = h - Math.max(dp(126) * size, h * 0.255f) + h * settings.touchFaceOffsetY / 100.0f;
        buttons.put("Triangle", square(cx, cy - face, face));
        buttons.put("Square", square(cx - face, cy, face));
        buttons.put("Circle", square(cx + face, cy, face));
        buttons.put("Cross", square(cx, cy + face, face));

        float centerX = w * settings.touchCenterOffsetX / 100.0f;
        float centerY = h * settings.touchCenterOffsetY / 100.0f;
        buttons.put("Select", new RectF(w / 2f - dp(76) * size + centerX, h - dp(52) * size + centerY,
                w / 2f - dp(24) * size + centerX, h - dp(28) * size + centerY));
        buttons.put("Start", new RectF(w / 2f + dp(24) * size + centerX, h - dp(52) * size + centerY,
                w / 2f + dp(76) * size + centerX, h - dp(28) * size + centerY));

        movementCenterX = Math.max(dp(78) * size, w * 0.095f) + w * settings.touchMoveOffsetX / 100.0f;
        movementCenterY = h - Math.max(dp(120) * size, h * 0.25f) + h * settings.touchMoveOffsetY / 100.0f;
        movementRadius = Math.max(dp(54) * size, Math.min(w, h) * 0.145f * size);
    }

    private void drawMovement(Canvas canvas) {
        float size = Math.max(0.50f, Math.min(1.50f, settings.touchSizePercent / 100.0f));
        fill.setColor(0x332A2A2A);
        stroke.setColor(0xDDFFFFFF);
        if ("Analog Stick".equals(settings.touchControlMode)) {
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius, fill);
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius, stroke);
            fill.setColor(0xAA333333);
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius * 0.56f, fill);
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius * 0.56f, stroke);
            return;
        }
        float arm = movementRadius * 0.62f;
        drawDPadButton(canvas, new RectF(movementCenterX - arm / 2f, movementCenterY - arm * 1.5f,
                movementCenterX + arm / 2f, movementCenterY - arm * 0.25f), "^", size);
        drawDPadButton(canvas, new RectF(movementCenterX - arm / 2f, movementCenterY + arm * 0.25f,
                movementCenterX + arm / 2f, movementCenterY + arm * 1.5f), "v", size);
        drawDPadButton(canvas, new RectF(movementCenterX - arm * 1.5f, movementCenterY - arm / 2f,
                movementCenterX - arm * 0.25f, movementCenterY + arm / 2f), "<", size);
        drawDPadButton(canvas, new RectF(movementCenterX + arm * 0.25f, movementCenterY - arm / 2f,
                movementCenterX + arm * 1.5f, movementCenterY + arm / 2f), ">", size);
        canvas.drawCircle(movementCenterX, movementCenterY, arm * 0.34f, fill);
        canvas.drawCircle(movementCenterX, movementCenterY, arm * 0.34f, stroke);
    }

    private void drawDPadButton(Canvas canvas, RectF rect, String symbol, float size) {
        fill.setColor(0x33101010);
        stroke.setColor(0xDDFFFFFF);
        canvas.drawRoundRect(rect, dp(5), dp(5), fill);
        canvas.drawRoundRect(rect, dp(5), dp(5), stroke);
        text.setTextSize(dp(24) * size);
        text.setColor(0xDDFFFFFF);
        canvas.drawText(symbol, rect.centerX(), rect.centerY() - (text.descent() + text.ascent()) / 2f, text);
    }

    private void drawButton(Canvas canvas, String name, RectF rect) {
        float size = Math.max(0.50f, Math.min(1.50f, settings.touchSizePercent / 100.0f));
        fill.setColor(0x22101010);
        if ("Triangle".equals(name)) stroke.setColor(0xFF18D060);
        else if ("Circle".equals(name)) stroke.setColor(0xFFFF4A4A);
        else if ("Cross".equals(name)) stroke.setColor(0xFF4A8DFF);
        else if ("Square".equals(name)) stroke.setColor(0xFFFF6DB5);
        else stroke.setColor(0xDDFFFFFF);
        if (isFaceButton(name)) {
            canvas.drawOval(rect, fill);
            canvas.drawOval(rect, stroke);
        } else {
            canvas.drawRoundRect(rect, dp(3) * size, dp(3) * size, fill);
            canvas.drawRoundRect(rect, dp(3) * size, dp(3) * size, stroke);
        }
        text.setTextSize((isFaceButton(name) ? dp(33) : dp(14)) * size);
        text.setColor(stroke.getColor());
        String symbol = "Triangle".equals(name) ? "△" : "Circle".equals(name) ? "○"
                : "Cross".equals(name) ? "×" : "Square".equals(name) ? "□"
                : "Start".equals(name) ? "▷" : "Select".equals(name) ? "▭" : name;
        canvas.drawText(symbol, rect.centerX(), rect.centerY() - (text.descent() + text.ascent()) / 2f, text);
    }

    private RectF square(float centerX, float centerY, float size) {
        float half = size / 2f;
        return new RectF(centerX - half, centerY - half, centerX + half, centerY + half);
    }

    private boolean isFaceButton(String name) {
        return "Triangle".equals(name) || "Circle".equals(name) || "Cross".equals(name) || "Square".equals(name);
    }

    private void clampOffsets() {
        settings.touchMoveOffsetX = clamp(settings.touchMoveOffsetX, -40, 40);
        settings.touchMoveOffsetY = clamp(settings.touchMoveOffsetY, -40, 40);
        settings.touchFaceOffsetX = clamp(settings.touchFaceOffsetX, -40, 40);
        settings.touchFaceOffsetY = clamp(settings.touchFaceOffsetY, -40, 40);
        settings.touchShoulderOffsetX = clamp(settings.touchShoulderOffsetX, -40, 40);
        settings.touchShoulderOffsetY = clamp(settings.touchShoulderOffsetY, -40, 40);
        settings.touchCenterOffsetX = clamp(settings.touchCenterOffsetX, -40, 40);
        settings.touchCenterOffsetY = clamp(settings.touchCenterOffsetY, -40, 40);
    }

    private int clamp(int value, int min, int max) {
        return Math.max(min, Math.min(max, value));
    }

    private float dp(float value) {
        return value * getResources().getDisplayMetrics().density;
    }
}

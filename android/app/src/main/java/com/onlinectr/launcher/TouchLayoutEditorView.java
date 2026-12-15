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
    interface OnControlSelectedListener { void onControlSelected(String controlId); }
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
    private String editingControl;
    private boolean dragged;
    private OnControlSelectedListener selectionListener;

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

    void setOnControlSelectedListener(OnControlSelectedListener listener) {
        selectionListener = listener;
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
            editingControl = findControlAt(x, y);
            double movementDistance = Math.hypot(x - movementCenterX, y - movementCenterY);
            if (editingControl == null && ("Analog Stick".equals(settings.touchControlMode)
                    ? movementDistance < movementRadius * 1.5f : movementDistance < movementRadius * 0.30f)) {
                editingControl = "Move";
            }
            lastX = x;
            lastY = y;
            dragRemainderX = 0.0f;
            dragRemainderY = 0.0f;
            dragged = false;
            return true;
        }
        if (action == MotionEvent.ACTION_MOVE && editingControl != null) {
            if (Math.hypot(event.getX() - lastX, event.getY() - lastY) > dp(5)) dragged = true;
            float accumulatedX = (event.getX() - lastX) * 100f / Math.max(1, getWidth()) + dragRemainderX;
            float accumulatedY = (event.getY() - lastY) * 100f / Math.max(1, getHeight()) + dragRemainderY;
            int dx = Math.round(accumulatedX);
            int dy = Math.round(accumulatedY);
            dragRemainderX = accumulatedX - dx;
            dragRemainderY = accumulatedY - dy;
            TouchControlSettings.Style style = settings.touchControls.get(editingControl);
            style.offsetX += dx;
            style.offsetY += dy;
            clampOffsets();
            lastX = event.getX();
            lastY = event.getY();
            invalidate();
            return true;
        }
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            if (action == MotionEvent.ACTION_UP && editingControl != null && !dragged && selectionListener != null)
                selectionListener.onControlSelected(editingControl);
            editingControl = null;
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

        float edge = Math.max(dp(12), w * 0.03f);
        float top = Math.max(dp(14), h * 0.06f);
        float shoulderW = Math.max(dp(54), w * 0.082f);
        float shoulderH = Math.max(dp(29), h * 0.065f);
        putStyledRect("L2", new RectF(edge, top, edge + shoulderW, top + shoulderH));
        putStyledRect("L1", new RectF(edge, top + shoulderH + dp(12), edge + shoulderW, top + shoulderH * 2f + dp(12)));
        putStyledRect("R2", new RectF(w - edge - shoulderW, top, w - edge, top + shoulderH));
        putStyledRect("R1", new RectF(w - edge - shoulderW, top + shoulderH + dp(12), w - edge, top + shoulderH * 2f + dp(12)));

        float face = Math.max(dp(43), Math.min(w, h) * 0.125f);
        float cx = w - Math.max(dp(68), w * 0.095f);
        float cy = h - Math.max(dp(126), h * 0.255f);
        putStyledRect("Triangle", square(cx, cy - face, face));
        putStyledRect("Square", square(cx - face, cy, face));
        putStyledRect("Circle", square(cx + face, cy, face));
        putStyledRect("Cross", square(cx, cy + face, face));
        putStyledRect("Select", new RectF(w / 2f - dp(126), h - dp(52), w / 2f - dp(74), h - dp(28)));
        putStyledRect("Start", new RectF(w / 2f + dp(74), h - dp(52), w / 2f + dp(126), h - dp(28)));
        putStyledRect("Menu", square(w / 2f, h - dp(42), dp(46)));

        TouchControlSettings.Style move = settings.touchControls.get("Move");
        float moveScale = move.sizePercent / 100.0f;
        movementRadius = Math.max(dp(54), Math.min(w, h) * 0.145f) * moveScale;
        float movementSafeRadius = movementRadius * ("Analog Stick".equals(settings.touchControlMode) ? 1.0f : 1.05f);
        movementCenterX = clampPosition(Math.max(dp(78), w * 0.095f) + w * move.offsetX / 100.0f,
                movementSafeRadius, w - movementSafeRadius);
        movementCenterY = clampPosition(h - Math.max(dp(120), h * 0.25f) + h * move.offsetY / 100.0f,
                movementSafeRadius, h - movementSafeRadius);
        if (!"Analog Stick".equals(settings.touchControlMode)) {
            float arm = movementRadius * 0.62f;
            putStyledRect("Up", new RectF(movementCenterX - arm / 2f, movementCenterY - arm * 1.5f, movementCenterX + arm / 2f, movementCenterY - arm * 0.25f));
            putStyledRect("Down", new RectF(movementCenterX - arm / 2f, movementCenterY + arm * 0.25f, movementCenterX + arm / 2f, movementCenterY + arm * 1.5f));
            putStyledRect("Left", new RectF(movementCenterX - arm * 1.5f, movementCenterY - arm / 2f, movementCenterX - arm * 0.25f, movementCenterY + arm / 2f));
            putStyledRect("Right", new RectF(movementCenterX + arm * 0.25f, movementCenterY - arm / 2f, movementCenterX + arm * 1.5f, movementCenterY + arm / 2f));
        }
    }

    private void putStyledRect(String id, RectF base) {
        TouchControlSettings.Style style = settings.touchControls.get(id);
        float scale = style.sizePercent / 100.0f;
        float halfW = base.width() * scale / 2f;
        float halfH = base.height() * scale / 2f;
        float centerX = clampPosition(base.centerX() + getWidth() * style.offsetX / 100.0f, halfW, getWidth() - halfW);
        float centerY = clampPosition(base.centerY() + getHeight() * style.offsetY / 100.0f, halfH, getHeight() - halfH);
        buttons.put(id, new RectF(centerX - halfW, centerY - halfH, centerX + halfW, centerY + halfH));
    }

    private String findControlAt(float x, float y) {
        String closest = null;
        double closestDistance = Double.MAX_VALUE;
        for (Map.Entry<String, RectF> entry : buttons.entrySet()) {
            RectF rect = entry.getValue();
            if (!rect.contains(x, y)) continue;
            double dx = x - rect.centerX();
            double dy = y - rect.centerY();
            double distance = dx * dx + dy * dy;
            if (distance < closestDistance) {
                closestDistance = distance;
                closest = entry.getKey();
            }
        }
        return closest;
    }

    private float clampPosition(float value, float min, float max) {
        if (max < min) return (min + max) * 0.5f;
        return Math.max(min, Math.min(max, value));
    }

    private void drawMovement(Canvas canvas) {
        TouchControlSettings.Style move = settings.touchControls.get("Move");
        fill.setColor(0x332A2A2A);
        stroke.setColor(0xDDFFFFFF);
        fill.setAlpha(move.opacityPercent * 255 / 100);
        stroke.setAlpha(move.opacityPercent * 255 / 100);
        if ("Analog Stick".equals(settings.touchControlMode)) {
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius, fill);
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius, stroke);
            fill.setColor(0xAA333333);
            fill.setAlpha(move.opacityPercent * 255 / 100);
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius * 0.56f, fill);
            canvas.drawCircle(movementCenterX, movementCenterY, movementRadius * 0.56f, stroke);
            return;
        }
        float arm = movementRadius * 0.62f;
        canvas.drawCircle(movementCenterX, movementCenterY, arm * 0.34f, fill);
        canvas.drawCircle(movementCenterX, movementCenterY, arm * 0.34f, stroke);
    }

    private void drawButton(Canvas canvas, String name, RectF rect) {
        TouchControlSettings.Style style = settings.touchControls.get(name);
        float size = style.sizePercent / 100.0f;
        int alpha = style.opacityPercent * 255 / 100;
        fill.setColor(0x22101010);
        fill.setAlpha(alpha);
        if ("Triangle".equals(name)) stroke.setColor(0xFF18D060);
        else if ("Circle".equals(name)) stroke.setColor(0xFFFF4A4A);
        else if ("Cross".equals(name)) stroke.setColor(0xFF4A8DFF);
        else if ("Square".equals(name)) stroke.setColor(0xFFFF6DB5);
        else stroke.setColor(0xDDFFFFFF);
        stroke.setAlpha(alpha);
        if (isFaceButton(name) || "Menu".equals(name)) {
            canvas.drawOval(rect, fill);
            canvas.drawOval(rect, stroke);
        } else {
            canvas.drawRoundRect(rect, dp(3) * size, dp(3) * size, fill);
            canvas.drawRoundRect(rect, dp(3) * size, dp(3) * size, stroke);
        }
        text.setTextSize(("Menu".equals(name) ? dp(20) : isFaceButton(name) ? dp(33) : ("Up".equals(name) || "Down".equals(name)
                || "Left".equals(name) || "Right".equals(name) ? dp(24) : dp(14))) * size);
        text.setColor(stroke.getColor());
        text.setAlpha(alpha);
        String symbol = "Menu".equals(name) ? "⚙" : "Triangle".equals(name) ? "△" : "Circle".equals(name) ? "○"
                : "Cross".equals(name) ? "×" : "Square".equals(name) ? "□"
                : "Start".equals(name) ? "▷" : "Select".equals(name) ? "▭"
                : "Up".equals(name) ? "^" : "Down".equals(name) ? "v"
                : "Left".equals(name) ? "<" : "Right".equals(name) ? ">" : name;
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
        for (String id : TouchControlSettings.CONTROL_IDS) {
            TouchControlSettings.Style style = settings.touchControls.get(id);
            style.offsetX = clamp(style.offsetX, -45, 45);
            style.offsetY = clamp(style.offsetY, -45, 45);
        }
    }

    private int clamp(int value, int min, int max) {
        return Math.max(min, Math.min(max, value));
    }

    private float dp(float value) {
        return value * getResources().getDisplayMetrics().density;
    }
}

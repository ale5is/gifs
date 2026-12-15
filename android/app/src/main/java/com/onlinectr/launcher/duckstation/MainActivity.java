package com.onlinectr.launcher.duckstation;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.content.res.AssetManager;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.hardware.input.InputManager;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.os.Build;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;
import android.text.InputFilter;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.Toast;

import com.onlinectr.launcher.CrashReporter;
import com.onlinectr.launcher.LauncherLocalizer;
import com.onlinectr.launcher.TouchControlSettings;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.Locale;

public final class MainActivity extends Activity implements InputManager.InputDeviceListener {
    private static final int PICK_GAME = 100;
    private static final int PICK_BIOS = 101;
    private static final String LAUNCHER_PREFS = "onlinectr_settings";
    private static final String DUCKSTATION_PREFS = "duckstation_settings";
    private static final String DUCKSTATION_LAUNCH_ACTIVE = "launch_active";
    private static final String DUCKSTATION_LAST_STATUS = "last_status";
    private static final String DUCKSTATION_BOOT_REACHED_GAME = "boot_reached_game";
    private static final String DUCKSTATION_RESOURCE_VERSION = "2026-05-30-gpl-font-resources-v4";
    private static final String[] REQUIRED_RESOURCE_FILES = {
            "achievement_hashlib.yaml",
            "discdb.yaml",
            "discsets.yaml",
            "gamedb.yaml",
            "gamecontrollerdb.txt",
            "no-save.png",
            "thirdparty.html",
            "fonts/Roboto-VariableFont_wdth,wght.ttf",
            "fonts/Roboto-Regular.ttf",
            "fonts/RobotoMono-Medium.ttf",
            "fonts/fa-solid-900.ttf",
            "fonts/GoogleSansCode-VariableFont_wght.ttf",
            "fonts/fa-solid-900.woff2",
            "fonts/promptfont.otf",
            "fonts/TwitterColorEmoji-SVGinOT.ttf",
            "fonts/TwitterColorEmoji-SVGinOT.ttf.zst"
    };
    private static final String EXTRA_GAME_PATH = "com.onlinectr.launcher.duckstation.GAME_PATH";
    private static final String EXTRA_BIOS_PATH = "com.onlinectr.launcher.duckstation.BIOS_PATH";

    @Override
    protected void attachBaseContext(Context newBase) {
        String language = newBase.getSharedPreferences("onlinectr_settings", Context.MODE_PRIVATE)
                .getString("language", "es");
        language = LauncherLocalizer.normalizeLanguage(language);
        Configuration configuration = new Configuration(newBase.getResources().getConfiguration());
        configuration.setLocale(new Locale(language));
        super.attachBaseContext(newBase.createConfigurationContext(configuration));
    }

    private String ui(String english, String spanish) {
        String language = getSharedPreferences("onlinectr_settings", MODE_PRIVATE).getString("language", "es");
        return LauncherLocalizer.translate(language, english, spanish);
    }

    private DuckStationSurfaceView surfaceView;
    private DuckStationSettings settings;
    private ControlMapper controlMapper;
    private View touchControls;
    private TextView inGameSettingsButton;
    private TextView statusText;
    private String pendingControlButton;
    private boolean hardwareControllerActive;
    private boolean touchControlsManuallyShown;
    private boolean pauseMenuActive;
    private AlertDialog inGameMenuDialog;
    private boolean openingSettingsFromGameMenu;
    private boolean exitingFromGameMenu;
    private OnBackInvokedCallback systemBackCallback;
    private int surfaceBootWaitAttempts;
    private boolean userRequestedFinish;
    private boolean nativeBridgeReady;
    private boolean nativeShutdownCompleted;
    private String lastPersistedStatus = "";
    private String lastLoggedStatus = "";
    private InputManager inputManager;
    private boolean hardwareUp;
    private boolean hardwareDown;
    private boolean hardwareLeft;
    private boolean hardwareRight;
    private boolean hardwareL2;
    private boolean hardwareR2;

    private static final int PAD_SELECT = 0;
    private static final int PAD_START = 3;
    private static final int PAD_UP = 4;
    private static final int PAD_RIGHT = 5;
    private static final int PAD_DOWN = 6;
    private static final int PAD_LEFT = 7;
    private static final int PAD_L2 = 8;
    private static final int PAD_R2 = 9;
    private static final int PAD_L1 = 10;
    private static final int PAD_R1 = 11;
    private static final int PAD_TRIANGLE = 12;
    private static final int PAD_CIRCLE = 13;
    private static final int PAD_CROSS = 14;
    private static final int PAD_SQUARE = 15;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (Build.VERSION.SDK_INT >= 33) {
            systemBackCallback = () -> {
                persistentLog("System back gesture callback received");
                showInGameMenu();
            };
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    OnBackInvokedDispatcher.PRIORITY_OVERLAY, systemBackCallback);
        }
        CrashReporter.install(this);
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        hideSystemUi();

        settings = DuckStationSettings.load(this);
        // The launcher preference is authoritative. Resolve it before native
        // initialization/configuration and, importantly, before handleBootIntent()
        // can start the game. onResume() is too late for the first boot.
        syncSelectedLauncherGameLanguage();
        controlMapper = ControlMapper.load(this);
        inputManager = (InputManager) getSystemService(Context.INPUT_SERVICE);
        if (inputManager != null) {
            inputManager.registerInputDeviceListener(this, null);
        }
        persistentLog("DuckStation Activity created");

        surfaceView = new DuckStationSurfaceView(this);
        FrameLayout root = new FrameLayout(this) {
            @Override
            public boolean dispatchTouchEvent(MotionEvent event) {
                if (event.getActionMasked() == MotionEvent.ACTION_DOWN
                        && settings != null
                        && settings.showTouchControls
                        && hardwareControllerActive
                        && !touchControlsManuallyShown) {
                    touchControlsManuallyShown = true;
                    updateTouchControlsVisibility();
                }
                return super.dispatchTouchEvent(event);
            }
        };
        root.setBackgroundColor(0xFF04150D);
        root.setLayoutDirection("ar".equals(getSharedPreferences("onlinectr_settings", MODE_PRIVATE).getString("language", "es"))
                ? View.LAYOUT_DIRECTION_RTL : View.LAYOUT_DIRECTION_LTR);
        root.addView(surfaceView, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT));

        // The main launcher owns boot/settings. Keep the emulator view clean and game-like.
        statusText = createStatusText();
        root.addView(statusText, statusParams());
        touchControls = createTouchControls();
        root.addView(touchControls, touchControlsParams());
        inGameSettingsButton = createInGameSettingsButton();
        FrameLayout.LayoutParams settingsButtonParams = new FrameLayout.LayoutParams(dp(46), dp(46));
        settingsButtonParams.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
        settingsButtonParams.bottomMargin = dp(18);
        root.addView(inGameSettingsButton, settingsButtonParams);
        updateInGameSettingsButtonLayout();
        setContentView(root);
        hardwareControllerActive = hasHardwareControllerConnected();
        updateTouchControlsVisibility();

        try {
            installDuckStationResources();
            DuckStationBridge.initialize(
                    this.getApplicationContext(),
                    getFilesDir().getAbsolutePath(),
                    getCacheDir().getAbsolutePath());
            nativeBridgeReady = true;
            applySettingsToNative();
            setStatus("DuckStation host ready\nWaiting for patched CTR image");
        } catch (Throwable throwable) {
            showStartupError("DuckStation native bridge failed: " + throwable.getMessage());
            return;
        }
        updateTouchControlsVisibility();
        handleBootIntent(getIntent());
    }

    private void installDuckStationResources() throws Exception {
        File resourcesDir = new File(getFilesDir(), "duckstation/resources");
        File marker = new File(resourcesDir, ".onlinectr-resource-version");
        if (resourcesAreCurrent(resourcesDir, marker)) {
            persistentLog("DuckStation resources already installed; skipping copy");
            return;
        }

        deleteRecursively(resourcesDir);
        copyAssetTree(getAssets(), "duckstation/resources", resourcesDir);
        for (String requiredFile : REQUIRED_RESOURCE_FILES) {
            File installed = new File(resourcesDir, requiredFile);
            if (!installed.exists() || installed.length() <= 0) {
                throw new IllegalStateException("Missing DuckStation resource after install: " + installed.getAbsolutePath());
            }
        }
        writeTextFile(marker, DUCKSTATION_RESOURCE_VERSION);
        persistentLog("DuckStation resources installed");
    }

    private boolean resourcesAreCurrent(File resourcesDir, File marker) {
        if (!resourcesDir.isDirectory() || !marker.isFile()) {
            return false;
        }
        try {
            String version = new String(java.nio.file.Files.readAllBytes(marker.toPath())).trim();
            if (!DUCKSTATION_RESOURCE_VERSION.equals(version)) {
                return false;
            }
            for (String requiredFile : REQUIRED_RESOURCE_FILES) {
                File installed = new File(resourcesDir, requiredFile);
                if (!installed.exists() || installed.length() <= 0) {
                    return false;
                }
            }
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }

    private void copyAssetTree(AssetManager assets, String assetPath, File outputDir) throws Exception {
        String[] entries = assets.list(assetPath);
        if (entries == null || entries.length == 0) {
            File parent = outputDir.getParentFile();
            if (parent != null && !parent.exists() && !parent.mkdirs()) {
                throw new IllegalStateException("Unable to create " + parent.getAbsolutePath());
            }
            try (InputStream in = assets.open(assetPath);
                 FileOutputStream out = new FileOutputStream(outputDir)) {
                byte[] buffer = new byte[1024 * 1024];
                int read;
                while ((read = in.read(buffer)) != -1) {
                    out.write(buffer, 0, read);
                }
            }
            return;
        }

        if (!outputDir.exists() && !outputDir.mkdirs()) {
            throw new IllegalStateException("Unable to create " + outputDir.getAbsolutePath());
        }
        for (String entry : entries) {
            copyAssetTree(assets, assetPath + "/" + entry, new File(outputDir, entry));
        }
    }

    private void writeTextFile(File file, String text) throws Exception {
        File parent = file.getParentFile();
        if (parent != null && !parent.exists() && !parent.mkdirs()) {
            throw new IllegalStateException("Unable to create " + parent.getAbsolutePath());
        }
        try (FileOutputStream out = new FileOutputStream(file)) {
            out.write((text == null ? "" : text).getBytes(StandardCharsets.UTF_8));
        }
    }

    private void deleteRecursively(File file) {
        if (file == null || !file.exists()) {
            return;
        }
        if (file.isDirectory()) {
            File[] children = file.listFiles();
            if (children != null) {
                for (File child : children) {
                    deleteRecursively(child);
                }
            }
        }
        if (!file.delete()) {
            android.util.Log.w("OnlineCTRDuckStation", "Could not delete old resource: " + file.getAbsolutePath());
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        syncSelectedLauncherGameLanguage();
        if (nativeBridgeReady) {
            applySettingsToNative();
        }
        handleBootIntent(intent);
    }

    @Override
    protected void onResume() {
        super.onResume();
        persistentLog("DuckStation Activity resumed");
        hideSystemUi();
        hardwareControllerActive = hasHardwareControllerConnected();
        if (!hardwareControllerActive) {
            touchControlsManuallyShown = false;
        }
        updateTouchControlsVisibility();
        try {
            DuckStationBridge.resume();
            if (settings != null) {
                syncSelectedLauncherGameLanguage();
                if (nativeBridgeReady) {
                    applySettingsToNative();
                }
            }
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "resume failed", throwable);
        }
    }

    @Override
    public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (isControllerSource(event.getSource())) {
            hardwareControllerActive = true;
            updateTouchControlsVisibility();
            if (handleControllerMotion(event)) {
                return true;
            }
        }
        return super.dispatchGenericMotionEvent(event);
    }

    @Override
    protected void onPause() {
        String nativeStatus = readNativeStatusSafely();
        String reason = describeActivityExit("paused", nativeStatus);
        persistentLog(reason);
        persistDuckStationStatus(reason);
        try {
            persistentLog("Activity onPause requesting DuckStation pause on the emulation thread");
            DuckStationBridge.pause();
            persistentLog("Activity onPause DuckStation pause completed");
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "pause failed", throwable);
        }
        super.onPause();
    }

    @Override
    protected void onStop() {
        String nativeStatus = readNativeStatusSafely();
        String reason = describeActivityExit("stopped", nativeStatus);
        persistentLog(reason);
        persistDuckStationStatus(reason);
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        String nativeStatus = readNativeStatusSafely();
        String reason = describeActivityExit("destroyed", nativeStatus);
        persistentLog(reason);
        persistDuckStationStatus(reason);
        if (userRequestedFinish || isFinishing()) {
            getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                    .edit()
                    .putBoolean(DUCKSTATION_LAUNCH_ACTIVE, false)
                    .putString(DUCKSTATION_LAST_STATUS, "Returned to launcher")
                    .apply();
        }
        if (shouldShutdownCoreOnDestroy()) {
            shutdownNativeBridgeForExit("onDestroy");
        } else {
            persistentLog("DuckStation core kept alive during non-final Activity destroy");
        }
        if (inputManager != null) {
            inputManager.unregisterInputDeviceListener(this);
        }
        if (Build.VERSION.SDK_INT >= 33 && systemBackCallback != null) {
            getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(systemBackCallback);
            systemBackCallback = null;
        }
        super.onDestroy();
    }

    @Override
    public void onInputDeviceAdded(int deviceId) {
        refreshHardwareControllerState();
    }

    @Override
    public void onInputDeviceRemoved(int deviceId) {
        releaseHardwareControllerState();
        refreshHardwareControllerState();
    }

    @Override
    public void onInputDeviceChanged(int deviceId) {
        refreshHardwareControllerState();
    }

    @Override
    public void finish() {
        userRequestedFinish = true;
        persistentLog(describeActivityExit("finish requested", readNativeStatusSafely()));
        // Do not rely on Android eventually delivering onDestroy() to release
        // the ENet worker and DuckStation CPU thread. The launcher may be opened
        // again immediately after this Activity finishes, so make teardown a
        // synchronous barrier before returning to it.
        shutdownNativeBridgeForExit("finish");
        super.finish();
    }

    private void shutdownNativeBridgeForExit(String source) {
        if (!nativeBridgeReady || nativeShutdownCompleted) {
            return;
        }
        persistentLog("Native shutdown started from " + source + "; stopping online client and DuckStation core");
        try {
            DuckStationBridge.shutdown();
            nativeShutdownCompleted = true;
            nativeBridgeReady = false;
            persistentLog("Native shutdown completed from " + source + "; online client and core threads joined");
        } catch (Throwable throwable) {
            persistentLog("Native shutdown failed from " + source + ": " + throwable.getMessage());
            android.util.Log.e("OnlineCTRDuckStation", "shutdown failed from " + source, throwable);
        }
    }

    @Override
    public void onBackPressed() {
        showInGameMenu();
    }

    @Override
    public boolean onKeyUp(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_BACK) {
            persistentLog("Hardware Back key received");
            showInGameMenu();
            return true;
        }
        return super.onKeyUp(keyCode, event);
    }

    private void showInGameMenu() {
        if (isFinishing()) {
            return;
        }
        if (pauseMenuActive) {
            if (inGameMenuDialog != null && inGameMenuDialog.isShowing()) {
                resumeGameFromMenu();
                inGameMenuDialog.dismiss();
            }
            return;
        }
        persistentLog("Android system Back opened the in-game menu");
        try {
            persistentLog("Requesting DuckStation pause on the emulation thread");
            DuckStationBridge.pause();
            persistentLog("DuckStation pause completed; showing in-game menu");
            pauseMenuActive = true;
        } catch (Throwable throwable) {
            persistentLog("Unable to pause core for game menu: " + throwable.getMessage());
        }

        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(20), dp(12), dp(20), dp(8));

        TextView graphicsLabel = label(ui("Graphics quality", "Calidad gráfica"));
        content.addView(graphicsLabel);
        Spinner graphicsQuality = new Spinner(this);
        String[] graphicsPresets = {
                ui("Performance (1x)", "Rendimiento (1x)"),
                ui("Balanced (2x)", "Equilibrado (2x)"),
                ui("High quality (3x)", "Alta calidad (3x)"),
                ui("Very high quality (4x)", "Calidad muy alta (4x)"),
                ui("Ultra quality (5x)", "Calidad ultra (5x)")
        };
        graphicsQuality.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, graphicsPresets));
        graphicsQuality.setSelection(Math.max(0, Math.min(4, settings.graphicsPreset)));
        content.addView(graphicsQuality);
        TextView graphicsHint = label(ui("Applied when you resume the game.",
                "Se aplica al volver al juego."));
        content.addView(graphicsHint);

        CheckBox showFps = checkBox(ui("Show FPS counter", "Mostrar contador de FPS"), settings.showFps);
        content.addView(showFps);

        android.content.SharedPreferences audioPrefs = getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE);
        int currentGameVolume = Math.max(0, Math.min(200, audioPrefs.getInt("game_audio_volume", 100)));
        TextView volumeLabel = label(ui("Game master volume", "Volumen general del juego") + ": " + currentGameVolume + "%");
        content.addView(volumeLabel);
        SeekBar volume = new SeekBar(this);
        volume.setMax(200);
        volume.setProgress(currentGameVolume);
        volume.setContentDescription(ui("Game master volume", "Volumen general del juego"));
        DuckStationBridge.setAudioOutputVolume(currentGameVolume);
        volume.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                if (fromUser) {
                    DuckStationBridge.setAudioOutputVolume(progress);
                    audioPrefs.edit().putInt("game_audio_volume", progress).apply();
                }
                volumeLabel.setText(ui("Game master volume", "Volumen general del juego") + ": " + progress + "%");
            }

            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });
        content.addView(volume);

        Button resume = new Button(this);
        resume.setText(ui("Resume game", "Volver al juego"));
        content.addView(resume);

        Button exit = new Button(this);
        exit.setText(ui("Exit to launcher", "Salir al launcher"));
        content.addView(exit);

        AlertDialog menu = new AlertDialog.Builder(this)
                .setTitle(ui("Game menu", "Menú del juego"))
                .setView(content)
                .create();
        inGameMenuDialog = menu;
        menu.setOnDismissListener(dialog -> {
            inGameMenuDialog = null;
            if (pauseMenuActive && !openingSettingsFromGameMenu && !exitingFromGameMenu && !isFinishing()) {
                resumeGameFromMenu();
            }
        });
        resume.setOnClickListener(view -> {
            saveInGameMenuSettings(graphicsQuality, showFps);
            resumeGameFromMenu();
            menu.dismiss();
        });
        exit.setOnClickListener(view -> {
            saveInGameMenuSettings(graphicsQuality, showFps);
            exitingFromGameMenu = true;
            menu.dismiss();
            returnToLauncher();
        });
        menu.show();
        Window menuWindow = menu.getWindow();
        if (menuWindow != null) {
            menuWindow.setBackgroundDrawable(new ColorDrawable(0xFF10251B));
            menuWindow.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            WindowManager.LayoutParams attributes = menuWindow.getAttributes();
            attributes.dimAmount = 0.72f;
            menuWindow.setAttributes(attributes);
            menuWindow.setLayout(Math.min(dp(440), getResources().getDisplayMetrics().widthPixels - dp(32)),
                    WindowManager.LayoutParams.WRAP_CONTENT);
        }
    }

    private TextView createInGameSettingsButton() {
        TextView button = new TextView(this);
        button.setText("\u2699");
        button.setTextColor(Color.WHITE);
        TouchControlSettings.Style style = settings.touchControls.get("Menu");
        button.setTextSize(25f * style.sizePercent / 100f);
        button.setGravity(Gravity.CENTER);
        button.setIncludeFontPadding(false);
        button.setContentDescription(ui("Open game menu", "Abrir menú del juego"));
        GradientDrawable background = new GradientDrawable();
        background.setShape(GradientDrawable.OVAL);
        background.setColor(0xDD10251B);
        background.setStroke(dp(1), 0xCC8BAA96);
        button.setBackground(background);
        button.setElevation(dp(8));
        button.setAlpha(style.opacityPercent / 100f);
        button.setOnClickListener(view -> showInGameMenu());
        return button;
    }

    private void updateInGameSettingsButtonLayout() {
        if (inGameSettingsButton == null || settings == null || settings.touchControls == null) return;
        TouchControlSettings.Style style = settings.touchControls.get("Menu");
        int size = Math.max(dp(24), dp(46) * style.sizePercent / 100);
        ViewGroup.LayoutParams rawParams = inGameSettingsButton.getLayoutParams();
        FrameLayout.LayoutParams params = rawParams instanceof FrameLayout.LayoutParams
                ? (FrameLayout.LayoutParams) rawParams : new FrameLayout.LayoutParams(size, size);
        params.width = size;
        params.height = size;
        params.gravity = Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL;
        int screenWidth = getResources().getDisplayMetrics().widthPixels;
        int screenHeight = getResources().getDisplayMetrics().heightPixels;
        params.bottomMargin = Math.max(dp(2), dp(18) - screenHeight * style.offsetY / 100);
        inGameSettingsButton.setLayoutParams(params);
        if (inGameSettingsButton.getBackground() instanceof GradientDrawable) {
            ((GradientDrawable) inGameSettingsButton.getBackground()).setCornerRadius(size / 2f);
        }
        float maxHorizontalShift = Math.max(0, (screenWidth - size) / 2f - dp(4));
        float horizontalShift = screenWidth * style.offsetX / 100f;
        inGameSettingsButton.setTranslationX(Math.max(-maxHorizontalShift, Math.min(maxHorizontalShift, horizontalShift)));
        inGameSettingsButton.setTranslationY(0f);
        inGameSettingsButton.setTextSize(25f * style.sizePercent / 100f);
        inGameSettingsButton.setAlpha(style.opacityPercent / 100f);
    }

    private void saveInGameMenuSettings(Spinner graphicsQuality, CheckBox showFps) {
        settings.graphicsPreset = Math.max(0, Math.min(4, graphicsQuality.getSelectedItemPosition()));
        settings.showFps = showFps.isChecked();
        settings.save(this);
        applySettingsToNative();
        try {
            DuckStationBridge.applyGraphicsPreset(settings.graphicsPreset);
        } catch (Throwable throwable) {
            persistentLog("Unable to apply graphics preset live: " + throwable.getMessage());
        }
        persistentLog("In-game menu settings saved: graphics=" + settings.graphicsPreset
                + ", FPS=" + settings.showFps);
    }

    private void resumeGameFromMenu() {
        pauseMenuActive = false;
        openingSettingsFromGameMenu = false;
        try {
            persistentLog("Requesting DuckStation resume on the emulation thread");
            DuckStationBridge.resume();
            persistentLog("DuckStation resume completed");
        } catch (Throwable throwable) {
            persistentLog("Unable to resume core from game menu: " + throwable.getMessage());
        }
    }

    private void returnToLauncher() {
        String nativeStatus = readNativeStatusSafely();
        persistentLog(describeActivityExit("returning to launcher from game menu", nativeStatus));
        getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                .edit()
                .putBoolean(DUCKSTATION_LAUNCH_ACTIVE, false)
                .putBoolean("preserve_log_on_return", true)
                .putString(DUCKSTATION_LAST_STATUS, "Returned to launcher by user")
                .apply();
        finish();
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        // SurfaceView is focusable and consumes key events for the emulator. Capture
        // Android Back here, before Window dispatches it to that view, otherwise the
        // Activity's onKeyUp() fallback is never reached on some navigation modes.
        if (event.getKeyCode() == KeyEvent.KEYCODE_BACK) {
            if (event.getAction() == KeyEvent.ACTION_DOWN) {
                if (event.getRepeatCount() == 0) {
                    persistentLog("Android Back key-down intercepted before emulator SurfaceView");
                }
                return true;
            }
            if (event.getAction() == KeyEvent.ACTION_UP) {
                persistentLog("Android Back key-up intercepted before emulator SurfaceView");
                if (!event.isCanceled()) {
                    showInGameMenu();
                }
                return true;
            }
            return true;
        }
        if (handleVolumeKey(event)) {
            return true;
        }
        if (isControllerSource(event.getSource())) {
            hardwareControllerActive = true;
            updateTouchControlsVisibility();
        }
        if (pendingControlButton != null && event.getAction() == KeyEvent.ACTION_DOWN) {
            controlMapper.setBinding(pendingControlButton, event.getKeyCode());
            controlMapper.save(this);
            applySettingsToNative();
            Toast.makeText(this, pendingControlButton + " " + ui("Mapped to key", "Asignado a la tecla")
                    + " " + event.getKeyCode(), Toast.LENGTH_SHORT).show();
            pendingControlButton = null;
            return true;
        }
        if (isControllerSource(event.getSource()) && handleControllerKey(event)) {
            return true;
        }
        return super.dispatchKeyEvent(event);
    }

    private boolean shouldShutdownCoreOnDestroy() {
        return userRequestedFinish || isFinishing();
    }

    private boolean handleVolumeKey(KeyEvent event) {
        int keyCode = event.getKeyCode();
        if (keyCode != KeyEvent.KEYCODE_VOLUME_UP
                && keyCode != KeyEvent.KEYCODE_VOLUME_DOWN
                && keyCode != KeyEvent.KEYCODE_VOLUME_MUTE) {
            return false;
        }

        if (event.getAction() == KeyEvent.ACTION_DOWN && event.getRepeatCount() == 0) {
            android.content.SharedPreferences prefs = getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE);
            int current = Math.max(0, Math.min(200, prefs.getInt("game_audio_volume", 100)));
            int updated;
            if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
                updated = Math.min(200, current + 10);
            } else if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
                updated = Math.max(0, current - 10);
            } else if (current == 0) {
                updated = Math.max(1, Math.min(200, prefs.getInt("game_audio_volume_before_mute", 100)));
            } else {
                prefs.edit().putInt("game_audio_volume_before_mute", current).apply();
                updated = 0;
            }
            prefs.edit().putInt("game_audio_volume", updated).apply();
            DuckStationBridge.setAudioOutputVolume(updated);
            Toast.makeText(this, ui("Game volume", "Volumen del juego") + ": " + updated + "%", Toast.LENGTH_SHORT).show();
        }
        return true;
    }

    private boolean handleControllerKey(KeyEvent event) {
        int button = buttonForKeyCode(event.getKeyCode());
        if (button < 0) {
            return false;
        }
        int action = event.getAction();
        if (action != KeyEvent.ACTION_DOWN && action != KeyEvent.ACTION_UP) {
            return false;
        }
        if (action == KeyEvent.ACTION_DOWN && event.getRepeatCount() > 0) {
            return true;
        }
        DuckStationBridge.onButton(button, action == KeyEvent.ACTION_DOWN);
        return true;
    }

    private boolean handleControllerMotion(MotionEvent event) {
        if ((event.getSource() & InputDevice.SOURCE_JOYSTICK) != InputDevice.SOURCE_JOYSTICK) {
            return false;
        }

        float hatX = getCenteredAxis(event, MotionEvent.AXIS_HAT_X);
        float hatY = getCenteredAxis(event, MotionEvent.AXIS_HAT_Y);
        float leftX = getCenteredAxis(event, MotionEvent.AXIS_X);
        float leftY = getCenteredAxis(event, MotionEvent.AXIS_Y);
        float lTrigger = Math.max(getCenteredAxis(event, MotionEvent.AXIS_LTRIGGER),
                getCenteredAxis(event, MotionEvent.AXIS_BRAKE));
        float rTrigger = Math.max(getCenteredAxis(event, MotionEvent.AXIS_RTRIGGER),
                getCenteredAxis(event, MotionEvent.AXIS_GAS));
        if (Math.abs(leftX) < 0.01f) {
            leftX = getCenteredAxis(event, MotionEvent.AXIS_Z);
        }
        if (Math.abs(leftY) < 0.01f) {
            leftY = getCenteredAxis(event, MotionEvent.AXIS_RZ);
        }

        updateHardwareDirection(PAD_LEFT, hatX < -0.45f || leftX < -0.55f);
        updateHardwareDirection(PAD_RIGHT, hatX > 0.45f || leftX > 0.55f);
        updateHardwareDirection(PAD_UP, hatY < -0.45f || leftY < -0.55f);
        updateHardwareDirection(PAD_DOWN, hatY > 0.45f || leftY > 0.55f);
        updateHardwareTrigger(PAD_L2, lTrigger > 0.45f);
        updateHardwareTrigger(PAD_R2, rTrigger > 0.45f);
        DuckStationBridge.onAnalog(clampAxis(leftX), clampAxis(leftY));
        return true;
    }

    private float getCenteredAxis(MotionEvent event, int axis) {
        InputDevice device = event.getDevice();
        if (device == null) {
            return event.getAxisValue(axis);
        }
        InputDevice.MotionRange range = device.getMotionRange(axis, event.getSource());
        if (range == null) {
            return 0f;
        }
        float value = event.getAxisValue(axis);
        return Math.abs(value) > range.getFlat() ? value : 0f;
    }

    private float clampAxis(float value) {
        return Math.max(-1f, Math.min(1f, value));
    }

    private void updateHardwareDirection(int button, boolean pressed) {
        if (button == PAD_UP && hardwareUp != pressed) {
            hardwareUp = pressed;
            DuckStationBridge.onButton(button, pressed);
        } else if (button == PAD_DOWN && hardwareDown != pressed) {
            hardwareDown = pressed;
            DuckStationBridge.onButton(button, pressed);
        } else if (button == PAD_LEFT && hardwareLeft != pressed) {
            hardwareLeft = pressed;
            DuckStationBridge.onButton(button, pressed);
        } else if (button == PAD_RIGHT && hardwareRight != pressed) {
            hardwareRight = pressed;
            DuckStationBridge.onButton(button, pressed);
        }
    }

    private void updateHardwareTrigger(int button, boolean pressed) {
        if (button == PAD_L2 && hardwareL2 != pressed) {
            hardwareL2 = pressed;
            DuckStationBridge.onButton(button, pressed);
        } else if (button == PAD_R2 && hardwareR2 != pressed) {
            hardwareR2 = pressed;
            DuckStationBridge.onButton(button, pressed);
        }
    }

    private int buttonForKeyCode(int keyCode) {
        for (java.util.Map.Entry<String, Integer> entry : controlMapper.getBindings().entrySet()) {
            if (entry.getValue() != null && entry.getValue() == keyCode) {
                int mapped = buttonCode(entry.getKey());
                if (mapped >= 0) {
                    return mapped;
                }
            }
        }
        switch (keyCode) {
            case KeyEvent.KEYCODE_DPAD_UP:
                return PAD_UP;
            case KeyEvent.KEYCODE_DPAD_DOWN:
                return PAD_DOWN;
            case KeyEvent.KEYCODE_DPAD_LEFT:
                return PAD_LEFT;
            case KeyEvent.KEYCODE_DPAD_RIGHT:
                return PAD_RIGHT;
            case KeyEvent.KEYCODE_BUTTON_A:
            case KeyEvent.KEYCODE_BUTTON_1:
                return PAD_CROSS;
            case KeyEvent.KEYCODE_BUTTON_B:
            case KeyEvent.KEYCODE_BUTTON_2:
            case KeyEvent.KEYCODE_BACK:
                return PAD_CIRCLE;
            case KeyEvent.KEYCODE_BUTTON_X:
            case KeyEvent.KEYCODE_BUTTON_3:
                return PAD_SQUARE;
            case KeyEvent.KEYCODE_BUTTON_Y:
            case KeyEvent.KEYCODE_BUTTON_4:
                return PAD_TRIANGLE;
            case KeyEvent.KEYCODE_BUTTON_L1:
            case KeyEvent.KEYCODE_BUTTON_5:
                return PAD_L1;
            case KeyEvent.KEYCODE_BUTTON_R1:
            case KeyEvent.KEYCODE_BUTTON_6:
                return PAD_R1;
            case KeyEvent.KEYCODE_BUTTON_L2:
            case KeyEvent.KEYCODE_BUTTON_7:
                return PAD_L2;
            case KeyEvent.KEYCODE_BUTTON_R2:
            case KeyEvent.KEYCODE_BUTTON_8:
                return PAD_R2;
            case KeyEvent.KEYCODE_BUTTON_START:
            case KeyEvent.KEYCODE_BUTTON_10:
            case KeyEvent.KEYCODE_MENU:
                return PAD_START;
            case KeyEvent.KEYCODE_BUTTON_SELECT:
            case KeyEvent.KEYCODE_BUTTON_9:
                return PAD_SELECT;
            default:
                return -1;
        }
    }

    private int buttonCode(String name) {
        if ("Select".equals(name)) return PAD_SELECT;
        if ("Start".equals(name)) return PAD_START;
        if ("Up".equals(name)) return PAD_UP;
        if ("Right".equals(name)) return PAD_RIGHT;
        if ("Down".equals(name)) return PAD_DOWN;
        if ("Left".equals(name)) return PAD_LEFT;
        if ("L2".equals(name)) return PAD_L2;
        if ("R2".equals(name)) return PAD_R2;
        if ("L1".equals(name)) return PAD_L1;
        if ("R1".equals(name)) return PAD_R1;
        if ("Triangle".equals(name)) return PAD_TRIANGLE;
        if ("Circle".equals(name)) return PAD_CIRCLE;
        if ("Cross".equals(name)) return PAD_CROSS;
        if ("Square".equals(name)) return PAD_SQUARE;
        return -1;
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            return;
        }

        Uri uri = data.getData();
        try {
            getContentResolver().takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
        } catch (SecurityException ignored) {
        }

        try {
            if (requestCode == PICK_GAME) {
                File game = copyUriToInternalFile(uri, "selected-game.bin");
                settings.gamePath = game.getAbsolutePath();
                settings.save(this);
                Toast.makeText(this, ui("Game selected", "Juego seleccionado"), Toast.LENGTH_SHORT).show();
            } else if (requestCode == PICK_BIOS) {
                File bios = copyUriToInternalFile(uri, "bios.bin");
                settings.biosPath = bios.getAbsolutePath();
                settings.save(this);
                saveLauncherBios(settings.biosPath, queryDisplayName(uri));
                Toast.makeText(this, ui("BIOS selected", "BIOS seleccionada"), Toast.LENGTH_SHORT).show();
            }
            applySettingsToNative();
        } catch (Exception exception) {
            Toast.makeText(this, ui("Import failed", "Error al importar") + ": " + exception.getMessage(), Toast.LENGTH_LONG).show();
        }
    }

    private View createTopBar() {
        HorizontalScrollView scrollView = new HorizontalScrollView(this);
        scrollView.setHorizontalScrollBarEnabled(false);

        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(10), dp(8), dp(10), dp(8));
        bar.setBackgroundColor(0xAA061D12);

        bar.addView(commandButton(ui("Boot", "Iniciar"), view -> bootSelectedGame(), false));
        bar.addView(commandButton(ui("Game", "Juego"), view -> openDocumentPicker(PICK_GAME), false));
        bar.addView(commandButton(ui("BIOS", "BIOS"), view -> openDocumentPicker(PICK_BIOS), false));
        bar.addView(commandButton(ui("Controls", "Controles"), view -> showControlMapper(), false));
        bar.addView(commandButton(ui("Touch Layout", "Diseño táctil"), view -> showTouchLayoutEditor(), false));
        bar.addView(commandButton(ui("Graphics", "Gráficos"), view -> showSettingsDialog(), false));
        bar.addView(commandButton(ui("Settings", "Ajustes"), view -> showSettingsDialog(), false));
        bar.addView(commandButton(ui("Save", "Guardar"), view -> DuckStationBridge.saveState(settings.stateSlot), false));
        bar.addView(commandButton(ui("Load", "Cargar"), view -> DuckStationBridge.loadState(settings.stateSlot), false));
        bar.addView(commandButton(ui("Reset", "Reiniciar"), view -> DuckStationBridge.reset(), false));
        bar.addView(commandButton(ui("Stop", "Detener"), view -> DuckStationBridge.stop(), false));
        bar.addView(commandButton(ui("Pause", "Pausar"), view -> DuckStationBridge.pause(), false));
        bar.addView(commandButton(ui("Resume", "Reanudar"), view -> DuckStationBridge.resume(), false));
        scrollView.addView(bar);
        return scrollView;
    }

    private TextView createStatusText() {
        TextView view = new TextView(this);
        view.setTextColor(0xFFFFFFFF);
        view.setTextSize(16);
        view.setGravity(Gravity.CENTER);
        view.setPadding(dp(18), dp(12), dp(18), dp(12));
        view.setBackgroundColor(0x66061D12);
        view.setText(ui("Starting DuckStation host...", "Iniciando el sistema de DuckStation..."));
        return view;
    }

    private Button commandButton(String text, View.OnClickListener listener, boolean touchButton) {
        Button button = new Button(this);
        button.setText(text);
        button.setTextColor(0xFFFFFFFF);
        button.setTextSize(touchButton ? responsiveTouchTextSize() : responsiveMenuTextSize());
        button.setAllCaps(false);
        button.setBackgroundColor(0xCC082617);
        button.setOnClickListener(listener);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                touchButton ? responsiveTouchButtonWidth() : responsiveMenuButtonWidth(),
                touchButton ? responsiveTouchButtonHeight() : responsiveMenuButtonHeight());
        params.setMargins(0, 0, dp(touchButton ? 4 : 6), 0);
        button.setLayoutParams(params);
        return button;
    }

    private View createTouchControls() {
        return new Ps1TouchOverlay(this);
    }

    private void showSettingsDialog() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(dp(18), dp(8), dp(18), 0);

        EditText playerName = new EditText(this);
        playerName.setSingleLine(true);
        playerName.setFilters(new InputFilter[]{new InputFilter.LengthFilter(11)});
        playerName.setText(settings.playerName);
        layout.addView(label(ui("Gasmoxian Player Name", "Nombre de jugador")));
        layout.addView(playerName);

        Spinner renderer = new Spinner(this);
        String[] renderers = {"Vulkan", "OpenGL", "Software"};
        renderer.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, renderers));
        for (int i = 0; i < renderers.length; i++) {
            if (renderers[i].equals(settings.renderer)) {
                renderer.setSelection(i);
            }
        }
        renderer.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override
            public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                settings.renderer = renderers[position];
            }

            @Override
            public void onNothingSelected(AdapterView<?> parent) {
            }
        });
        layout.addView(label(ui("Renderer", "Renderizador gráfico")));
        layout.addView(renderer);

        String selectedLanguage = getSharedPreferences("onlinectr_settings", MODE_PRIVATE).getString("language", "es");
        String[] gameLanguageNames = {"English", "Español", "Italiano", "Português", "العربية", "Deutsch", "日本語"};
        String gameLanguageName = "ar".equals(selectedLanguage) || "ja".equals(selectedLanguage)
                ? gameLanguageNames[0]
                : gameLanguageNames["es".equals(selectedLanguage) ? 1 : "it".equals(selectedLanguage) ? 2
                        : "pt".equals(selectedLanguage) ? 3 : "de".equals(selectedLanguage) ? 5 : 0];
        String gameLanguageDescription;
        if (settings.gameRegion != 1) {
            gameLanguageDescription = ui(
                    "The Gasmoxian language patch is verified for NTSC-U only. PAL, NTSC-J and unknown regions are not supported by this build.",
                    "El parche de idioma de Gasmoxian solo está verificado para NTSC-U. Esta compilación no admite PAL, NTSC-J ni regiones desconocidas.");
        } else if ("ar".equals(selectedLanguage) || "ja".equals(selectedLanguage)) {
            gameLanguageDescription = ui("The PC launcher uses English in-game for Arabic and Japanese.", "El launcher de PC utiliza inglés en el juego para árabe y japonés.");
        } else {
            gameLanguageDescription = ui("Linked to the application language and applied using the verified NTSC-U Gasmoxian selector.",
                    "Vinculado al idioma de la aplicación y aplicado mediante el selector Gasmoxian verificado para NTSC-U.");
        }
        layout.addView(label(ui("Game language", "Idioma del juego") + ": " + gameLanguageName));
        layout.addView(label(gameLanguageDescription));

        Spinner graphics = new Spinner(this);
        String[] graphicsPresets = {
                ui("Performance (1x)", "Rendimiento (1x)"),
                ui("Balanced (2x)", "Equilibrado (2x)"),
                ui("High quality (3x)", "Alta calidad (3x)"),
                ui("Very high quality (4x)", "Calidad muy alta (4x)"),
                ui("Ultra quality (5x)", "Calidad ultra (5x)")
        };
        graphics.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, graphicsPresets));
        graphics.setSelection(Math.max(0, Math.min(4, settings.graphicsPreset)));
        layout.addView(label(ui("Graphics quality", "Calidad gráfica")));
        layout.addView(graphics);
        layout.addView(label(ui("Raises internal resolution; higher levels use more GPU and memory.",
                "Aumenta la resolución interna; los niveles superiores consumen más GPU y memoria.")));

        Spinner audio = new Spinner(this);
        String[] audioBackendValues = {"AAudio", "OpenSLES", "Muted"};
        String[] audioBackendLabels = {"AAudio", "OpenSLES", ui("Muted", "Silenciado")};
        audio.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, audioBackendLabels));
        for (int i = 0; i < audioBackendValues.length; i++) {
            if (audioBackendValues[i].equals(settings.audioBackend)) {
                audio.setSelection(i);
            }
        }
        audio.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override
            public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                settings.audioBackend = audioBackendValues[position];
            }

            @Override
            public void onNothingSelected(AdapterView<?> parent) {
            }
        });
        layout.addView(label(ui("Audio Backend", "Sistema de audio")));
        layout.addView(audio);

        Spinner touchMode = new Spinner(this);
        String[] touchModeValues = {"D-Pad", "Analog Stick"};
        String[] touchModeLabels = {ui("D-Pad", "Cruceta"), ui("Analog Stick", "Stick analógico")};
        touchMode.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, touchModeLabels));
        for (int i = 0; i < touchModeValues.length; i++) {
            if (touchModeValues[i].equals(settings.touchControlMode)) {
                touchMode.setSelection(i);
            }
        }
        layout.addView(label(ui("Touch Movement", "Movimiento táctil")));
        layout.addView(touchMode);

        Spinner stateSlot = new Spinner(this);
        String slotLabel = ui("Slot", "Ranura");
        String[] slots = {slotLabel + " 1", slotLabel + " 2", slotLabel + " 3", slotLabel + " 4", slotLabel + " 5",
                slotLabel + " 6", slotLabel + " 7", slotLabel + " 8", slotLabel + " 9", slotLabel + " 10"};
        stateSlot.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, slots));
        int selectedSlot = Math.max(1, Math.min(10, settings.stateSlot)) - 1;
        stateSlot.setSelection(selectedSlot);
        layout.addView(label(ui("Save State Slot", "Ranura de guardado")));
        layout.addView(stateSlot);

        CheckBox fastBoot = checkBox(ui("Fast Boot", "Inicio rápido"), settings.fastBoot);
        CheckBox fullscreen = checkBox(ui("Fullscreen", "Pantalla completa"), settings.fullscreen);
        CheckBox stretch = checkBox(ui("Stretch Display", "Estirar imagen"), settings.stretchDisplay);
        CheckBox touch = checkBox(ui("Touch Controls", "Controles táctiles"), settings.showTouchControls);
        CheckBox showFps = checkBox(ui("Show FPS counter", "Mostrar contador de FPS"), settings.showFps);
        layout.addView(fastBoot);
        layout.addView(fullscreen);
        layout.addView(stretch);
        layout.addView(touch);
        layout.addView(showFps);
        Button editTouchLayout = new Button(this);
        editTouchLayout.setText(ui("Edit touch layout", "Editar posiciones y tamaño de controles"));
        editTouchLayout.setOnClickListener(view -> showTouchLayoutEditor());
        layout.addView(editTouchLayout);
        layout.addView(label(ui("Game:", "Juego:") + " " + emptyLabel(settings.gamePath)));
        layout.addView(label(ui("BIOS:", "BIOS:") + " " + emptyLabel(settings.biosPath)));

        ScrollView scrollView = new ScrollView(this);
        scrollView.addView(layout, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));

        AlertDialog settingsDialog = new AlertDialog.Builder(this)
                .setTitle(ui("DuckStation Settings", "Ajustes de DuckStation"))
                .setView(scrollView)
                .setPositiveButton(ui("Save", "Guardar"), (dialog, which) -> {
                    settings.playerName = sanitizePlayerName(playerName.getText().toString());
                    settings.graphicsPreset = graphics.getSelectedItemPosition();
                    settings.fastBoot = fastBoot.isChecked();
                    settings.fullscreen = fullscreen.isChecked();
                    settings.stretchDisplay = stretch.isChecked();
                    settings.showTouchControls = touch.isChecked();
                    settings.showFps = showFps.isChecked();
                    settings.touchControlMode = touchModeValues[touchMode.getSelectedItemPosition()];
                    settings.stateSlot = stateSlot.getSelectedItemPosition() + 1;
                    settings.save(this);
                    applySettingsToNative();
                    updateTouchControlsVisibility();
                })
                .setNegativeButton(ui("Cancel", "Cancelar"), null)
                .create();
        settingsDialog.setOnDismissListener(dialog -> {
            if (pauseMenuActive && openingSettingsFromGameMenu && !isFinishing()) {
                resumeGameFromMenu();
            }
        });
        settingsDialog.show();
    }

    private String sanitizePlayerName(String value) {
        String input = value == null ? "" : value.trim();
        StringBuilder output = new StringBuilder(11);
        for (int i = 0; i < input.length() && output.length() < 11; i++) {
            char c = input.charAt(i);
            if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                    (c >= '0' && c <= '9') || c == '_' || c == '-') {
                output.append(c);
            }
        }
        return output.length() == 0 ? "YourName" : output.toString();
    }

    private void showControlMapper() {
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(18), dp(8), dp(18), 0);

        for (Map.Entry<String, Integer> entry : controlMapper.getBindings().entrySet()) {
            Button button = new Button(this);
            button.setAllCaps(false);
            button.setText(entry.getKey() + ": " + (entry.getValue() == 0
                    ? ui("Unmapped", "Sin asignar") : ui("Key", "Tecla") + " " + entry.getValue()));
            button.setOnClickListener(view -> {
                pendingControlButton = entry.getKey();
                Toast.makeText(this, ui("Press a controller key for", "Pulsa un botón del mando para")
                        + " " + entry.getKey(), Toast.LENGTH_LONG).show();
            });
            content.addView(button);
        }

        ScrollView scrollView = new ScrollView(this);
        scrollView.addView(content);

        new AlertDialog.Builder(this)
                .setTitle(ui("Control Mapper", "Asignación de controles"))
                .setView(scrollView)
                .setPositiveButton(ui("Done", "Listo"), (dialog, which) -> {
                    controlMapper.save(this);
                    applySettingsToNative();
                })
                .setNeutralButton(ui("Clear", "Borrar"), (dialog, which) -> {
                    controlMapper.resetToDefaults();
                    controlMapper.save(this);
                    applySettingsToNative();
                })
                .show();
    }

    private void showTouchLayoutEditor() {
        DuckStationSettings original = settings.copy();
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xFF17221D);
        Ps1TouchOverlay editor = new Ps1TouchOverlay(this, true);
        root.addView(editor, new FrameLayout.LayoutParams(-1, -1));
        final Dialog[] editorDialogHolder = new Dialog[1];
        LinearLayout toolbar = new LinearLayout(this);
        toolbar.setOrientation(LinearLayout.HORIZONTAL);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.setPadding(dp(2), dp(2), dp(2), dp(2));
        toolbar.setBackgroundColor(0xDD04150D);
        Button reset = commandButton("↺", view -> {
            settings.touchControls.reset();
            settings.touchMoveOffsetX = settings.touchMoveOffsetY = 0;
            settings.touchFaceOffsetX = settings.touchFaceOffsetY = 0;
            settings.touchShoulderOffsetX = settings.touchShoulderOffsetY = 0;
            settings.touchCenterOffsetX = settings.touchCenterOffsetY = 0;
            settings.touchSizePercent = 100; settings.touchOpacityPercent = 78;
            editor.invalidate();
        }, false);
        reset.setContentDescription(ui("Reset layout", "Restablecer diseño"));
        Button cancel = commandButton("×", view -> { settings = original; editorDialogHolder[0].dismiss(); }, false);
        cancel.setContentDescription(ui("Cancel", "Cancelar"));
        Button save = commandButton("✓", view -> {
            settings.save(this);
            saveTouchControlsToLauncherPreferences();
            if (touchControls != null) touchControls.invalidate();
            updateInGameSettingsButtonLayout();
            editorDialogHolder[0].dismiss();
        }, false);
        save.setContentDescription(ui("Save", "Guardar"));
        for (Button action : new Button[]{reset, cancel, save}) {
            action.setMinWidth(0);
            action.setPadding(0, 0, 0, 0);
            action.setTextSize(16);
            toolbar.addView(action, new LinearLayout.LayoutParams(dp(28), dp(40)));
        }
        FrameLayout.LayoutParams toolbarParams = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        root.addView(toolbar, toolbarParams);

        Dialog editorDialog = new Dialog(this);
        editorDialogHolder[0] = editorDialog;
        editorDialog.setContentView(root);
        editorDialog.setCancelable(true);
        editorDialog.setCanceledOnTouchOutside(false);
        editorDialog.setOnCancelListener(dialog -> {
            settings = original;
            if (touchControls != null) touchControls.invalidate();
            updateInGameSettingsButtonLayout();
        });
        editorDialog.show();
        Window window = editorDialog.getWindow();
        if (window != null) {
            window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT);
            window.setBackgroundDrawable(new ColorDrawable(0xFF17221D));
            window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
            window.getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        }
    }

    private void showTouchControlPropertiesDialog(Ps1TouchOverlay editor, String controlId) {
        TouchControlSettings.Style style = settings.touchControls.get(controlId);
        TouchControlSettings.Style original = style.copy();
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setGravity(Gravity.TOP);
        page.setPadding(dp(18), dp(18), dp(18), dp(14));
        page.setBackgroundColor(0xFF061D12);
        String controlName = "Menu".equals(controlId) ? ui("Game menu button", "Botón del menú del juego")
                : ui(controlId, controlId);
        TextView title = label(ui("Control settings", "Configuración del control") + " · " + controlName);
        title.setTextSize(18);
        page.addView(title);
        page.addView(label(ui("Drag the control in the preview to change its position. Size and opacity apply only to this control.",
                "Arrastrá el control en la vista previa para cambiar su posición. El tamaño y la opacidad solo afectan a este control.")));

        TextView sizeLabel = label(ui("Size", "Tamaño") + ": " + style.sizePercent + "%");
        page.addView(sizeLabel);
        SeekBar size = new SeekBar(this); size.setMax(125); size.setProgress(style.sizePercent - 50); page.addView(size);
        size.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                style.sizePercent = progress + 50;
                sizeLabel.setText(ui("Size", "Tamaño") + ": " + style.sizePercent + "%");
                editor.invalidate();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });

        TextView opacityLabel = label(ui("Opacity", "Opacidad") + ": " + style.opacityPercent + "%");
        page.addView(opacityLabel);
        SeekBar opacity = new SeekBar(this); opacity.setMax(90); opacity.setProgress(style.opacityPercent - 10); page.addView(opacity);
        opacity.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                style.opacityPercent = progress + 10;
                opacityLabel.setText(ui("Opacity", "Opacidad") + ": " + style.opacityPercent + "%");
                editor.invalidate();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });

        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        page.addView(actions);
        Button back = commandButton("Back", view -> { copyTouchStyle(style, original); editor.invalidate(); }, false);
        Button apply = commandButton("Apply", view -> editor.invalidate(), false);
        actions.addView(back, new LinearLayout.LayoutParams(0, -2, 1f));
        actions.addView(apply, new LinearLayout.LayoutParams(0, -2, 1f));

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(false);
        scroll.addView(page, new ScrollView.LayoutParams(-1, -2));
        Dialog properties = new Dialog(this);
        properties.setContentView(scroll);
        properties.setCancelable(true);
        properties.setOnCancelListener(dialog -> { copyTouchStyle(style, original); editor.invalidate(); });
        back.setOnClickListener(view -> {
            copyTouchStyle(style, original);
            editor.invalidate();
            properties.dismiss();
        });
        apply.setOnClickListener(view -> {
            editor.invalidate();
            properties.dismiss();
        });
        properties.show();
        Window window = properties.getWindow();
        if (window != null) {
            int compactWidth = Math.min(dp(360), Math.max(dp(260), getResources().getDisplayMetrics().widthPixels - dp(40)));
            int compactHeight = Math.min(dp(280), Math.max(dp(180), getResources().getDisplayMetrics().heightPixels - dp(96)));
            window.setLayout(compactWidth, compactHeight);
            window.setBackgroundDrawable(new ColorDrawable(0xFF061D12));
            window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            WindowManager.LayoutParams attributes = window.getAttributes();
            attributes.dimAmount = 0.62f;
            window.setAttributes(attributes);
        }
    }

    private void copyTouchStyle(TouchControlSettings.Style target, TouchControlSettings.Style source) {
        target.sizePercent = source.sizePercent;
        target.opacityPercent = source.opacityPercent;
        target.offsetX = source.offsetX;
        target.offsetY = source.offsetY;
    }

    private void saveTouchControlsToLauncherPreferences() {
        android.content.SharedPreferences.Editor editor = getSharedPreferences("onlinectr_settings", MODE_PRIVATE).edit();
        if (settings.touchControls != null) settings.touchControls.write(editor);
        editor.apply();
    }

    private CheckBox checkBox(String text, boolean checked) {
        CheckBox box = new CheckBox(this);
        box.setText(text);
        box.setChecked(checked);
        return box;
    }

    private TextView label(String text) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setPadding(0, dp(8), 0, dp(4));
        return view;
    }

    private String emptyLabel(String value) {
        return value == null || value.isEmpty() ? ui("Not selected", "No seleccionado") : value;
    }

    private FrameLayout.LayoutParams topBarParams() {
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT);
        params.gravity = Gravity.TOP | Gravity.CENTER_HORIZONTAL;
        return params;
    }

    private FrameLayout.LayoutParams touchControlsParams() {
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT);
        return params;
    }

    private FrameLayout.LayoutParams statusParams() {
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT);
        params.gravity = Gravity.CENTER;
        params.setMargins(dp(18), 0, dp(18), 0);
        return params;
    }

    private void bootSelectedGame() {
        if (settings.gamePath == null || settings.gamePath.isEmpty()) {
            Toast.makeText(this, ui("Select a game first", "Primero selecciona un juego"), Toast.LENGTH_SHORT).show();
            setStatus(ui("No game selected", "No hay ningún juego seleccionado"));
            return;
        }
        File game = new File(settings.gamePath);
        if (!game.exists()) {
            Toast.makeText(this, ui("Patched game missing", "Falta el juego parcheado"), Toast.LENGTH_SHORT).show();
            setStatus(ui("Patched game missing", "Falta el juego parcheado") + ":\n" + settings.gamePath);
            return;
        }
        if (settings.biosPath == null || settings.biosPath.isEmpty() || !new File(settings.biosPath).exists()) {
            Toast.makeText(this, ui("Select a PS1 BIOS first", "Primero selecciona una BIOS de PS1"), Toast.LENGTH_LONG).show();
            setStatus(ui("A PS1 BIOS is required for this DuckStation core path. Tap BIOS and select your own dumped PS1 BIOS file.",
                    "Esta versión de DuckStation requiere una BIOS de PS1. Pulsa BIOS y selecciona un archivo BIOS extraído de tu propia consola."));
            return;
        }
        try {
            File coreBios = prepareBiosForCore(new File(settings.biosPath));
            persistDuckStationStatus("Boot requested for " + game.getName());
            persistentLog("DuckStation boot requested: game=" + settings.gamePath + " bios=" + coreBios.getAbsolutePath());
            DuckStationBridge.bootGame(settings.gamePath, coreBios.getAbsolutePath(), settings.playerName);
            setStatus(ui("Booting patched image:", "Iniciando la imagen parcheada:") + "\n" + game.getName()
                    + "\n\n" + ui("DuckStation core is linked inside this app.", "El núcleo de DuckStation está integrado en esta aplicación."));
            statusText.postDelayed(() -> {
                if (statusText != null && statusText.getText().toString().startsWith(ui("Booting patched image:", "Iniciando la imagen parcheada:"))) {
                    String nativeStatus = "Unknown";
                    try {
                        nativeStatus = DuckStationBridge.getStatus();
                    } catch (Throwable throwable) {
                        nativeStatus = throwable.getMessage();
                    }
                    if (isNativeExecutionStatus(nativeStatus)) {
                        persistDuckStationBootReachedGame(nativeStatus);
                        hideStatus();
                    } else {
                        setStatus(ui("DuckStation is still starting.", "DuckStation todavía se está iniciando.")
                                + "\n" + ui("Native status:", "Estado nativo:") + " " + nativeStatus
                                + "\n\n" + ui("If the screen remains black, export the log from the launcher after returning.",
                                "Si la pantalla sigue negra, vuelve al launcher y exporta el registro."));
                    }
                }
            }, 4000);
            scheduleNativeStatusPersistence();
        } catch (Throwable throwable) {
            persistentLog("DuckStation boot failed: " + throwable.getMessage());
            Toast.makeText(this, ui("Boot failed", "Error al iniciar") + ": " + throwable.getMessage(), Toast.LENGTH_LONG).show();
            setStatus(ui("Boot failed:", "Error al iniciar:") + "\n" + throwable.getMessage());
            android.util.Log.e("OnlineCTRDuckStation", "bootGame failed", throwable);
        }
    }

    private void scheduleNativeStatusPersistence() {
        if (statusText == null) {
            return;
        }
        statusText.postDelayed(() -> {
            String nativeStatus;
            try {
                nativeStatus = DuckStationBridge.getStatus();
            } catch (Throwable throwable) {
                nativeStatus = "Unable to read native status: " + throwable.getMessage();
            }
            persistDuckStationStatusQuiet(nativeStatus);
            if (isNativeExecutionStatus(nativeStatus)
                    && statusText != null
                    && statusText.getVisibility() == View.VISIBLE
                    && statusText.getText().toString().contains(ui("DuckStation is still starting.", "DuckStation todavía se está iniciando."))) {
                persistDuckStationBootReachedGame(nativeStatus);
                hideStatus();
            }
            if (statusText != null && !"core thread stopped by request".equals(nativeStatus)) {
                scheduleNativeStatusPersistence();
            }
        }, 1000);
    }

    private File prepareBiosForCore(File selectedBios) throws Exception {
        File biosDir = new File(getFilesDir(), "duckstation/bios");
        if (!biosDir.exists() && !biosDir.mkdirs()) {
            throw new IllegalStateException("Unable to create BIOS folder: " + biosDir.getAbsolutePath());
        }

        File stagedBios = new File(biosDir, "ps1_bios.bin");
        if (!stagedBios.exists() || stagedBios.length() != selectedBios.length()) {
            copyFile(selectedBios, stagedBios);
        }
        return stagedBios;
    }

    private void copyFile(File source, File destination) throws Exception {
        try (FileInputStream in = new FileInputStream(source);
             FileOutputStream out = new FileOutputStream(destination)) {
            byte[] buffer = new byte[1024 * 1024];
            int read;
            while ((read = in.read(buffer)) != -1) {
                out.write(buffer, 0, read);
            }
        }
    }

    private void applySettingsToNative() {
        try {
            String[] gameLanguages = {"English", "Spanish", "Italian", "Portuguese", "German"};
            int selectedLanguage = Math.max(0, Math.min(gameLanguages.length - 1, settings.gameLanguage));
            persistentLog("Gasmoxian selected in-game language: " + gameLanguages[selectedLanguage]
                    + " (index=" + selectedLanguage + ", appLanguage="
                    + getSharedPreferences(LAUNCHER_PREFS, MODE_PRIVATE).getString("language", "es") + ")");
            DuckStationBridge.configure(
                    settings.renderer,
                    settings.audioBackend,
                    settings.fastBoot,
                    settings.fullscreen,
                    settings.stretchDisplay,
                    settings.showTouchControls,
                    settings.gameLanguage,
                    settings.gameRegion,
                    settings.graphicsPreset,
                    settings.showFps,
                    controlMapper.serialize());
            int gameVolume = Math.max(0, Math.min(200,
                    getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE).getInt("game_audio_volume", 100)));
            DuckStationBridge.setAudioOutputVolume(gameVolume);
            DuckStationBridge.configureClient(
                    settings.privateServerHost == null ? "" : settings.privateServerHost,
                    settings.privateServerPort <= 0 ? 64001 : settings.privateServerPort,
                    settings.networkMode);
        } catch (Throwable throwable) {
            android.util.Log.e("OnlineCTRDuckStation", "configure failed", throwable);
        }
    }

    private void syncSelectedLauncherGameLanguage() {
        String selectedLanguage = getSharedPreferences(LAUNCHER_PREFS, MODE_PRIVATE)
                .getString("language", "es");
        settings.gameLanguage = "es".equals(selectedLanguage) ? 1
                : "it".equals(selectedLanguage) ? 2
                : "pt".equals(selectedLanguage) ? 3
                : "de".equals(selectedLanguage) ? 4 : 0;
        persistentLog("Launcher language selected before game boot: " + selectedLanguage
                + " (game index=" + settings.gameLanguage + ")");
    }

    private void updateTouchControlsVisibility() {
        if (!settings.showTouchControls) {
            touchControlsManuallyShown = false;
        }
        boolean controlsVisible = settings.showTouchControls
                && (!hardwareControllerActive || touchControlsManuallyShown);
        if (touchControls != null) {
            touchControls.setAlpha(1.0f);
            touchControls.setVisibility(controlsVisible ? View.VISIBLE : View.GONE);
        }
        if (inGameSettingsButton != null) {
            inGameSettingsButton.setVisibility(controlsVisible ? View.VISIBLE : View.GONE);
        }
    }

    private void refreshHardwareControllerState() {
        runOnUiThread(() -> {
            hardwareControllerActive = hasHardwareControllerConnected();
            if (!hardwareControllerActive) {
                touchControlsManuallyShown = false;
            }
            if (!hardwareControllerActive) {
                releaseHardwareControllerState();
            }
            updateTouchControlsVisibility();
        });
    }

    private void releaseHardwareControllerState() {
        if (hardwareUp) DuckStationBridge.onButton(PAD_UP, false);
        if (hardwareDown) DuckStationBridge.onButton(PAD_DOWN, false);
        if (hardwareLeft) DuckStationBridge.onButton(PAD_LEFT, false);
        if (hardwareRight) DuckStationBridge.onButton(PAD_RIGHT, false);
        if (hardwareL2) DuckStationBridge.onButton(PAD_L2, false);
        if (hardwareR2) DuckStationBridge.onButton(PAD_R2, false);
        hardwareUp = false;
        hardwareDown = false;
        hardwareLeft = false;
        hardwareRight = false;
        hardwareL2 = false;
        hardwareR2 = false;
        DuckStationBridge.onAnalog(0f, 0f);
    }

    private boolean hasHardwareControllerConnected() {
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice device = InputDevice.getDevice(id);
            if (device != null && isControllerSource(device.getSources())) {
                return true;
            }
        }
        return false;
    }

    private boolean isControllerSource(int source) {
        return (source & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD
                || (source & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK;
    }

    private void hideSystemUi() {
        View decorView = getWindow().getDecorView();
        if (decorView == null) {
            return;
        }

        if (android.os.Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController controller = decorView.getWindowInsetsController();
            if (controller != null) {
                controller.hide(WindowInsets.Type.statusBars() | WindowInsets.Type.navigationBars());
                controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        } else {
            decorView.setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
        }
    }

    private void handleBootIntent(Intent intent) {
        if (intent == null) {
            return;
        }

        try {
            File rom;
            String embeddedGamePath = intent.getStringExtra(EXTRA_GAME_PATH);
            if (embeddedGamePath != null && !embeddedGamePath.isEmpty()) {
                rom = new File(embeddedGamePath);
                if (!rom.exists()) {
                    throw new IllegalStateException("Patched ROM not found: " + embeddedGamePath);
                }
            } else if (intent.getData() != null) {
                rom = copyUriToInternalFile(intent.getData(), "boot.bin");
            } else {
                return;
            }
            settings.gamePath = rom.getAbsolutePath();
            String embeddedBiosPath = intent.getStringExtra(EXTRA_BIOS_PATH);
            if (embeddedBiosPath != null && !embeddedBiosPath.isEmpty()) {
                settings.biosPath = embeddedBiosPath;
            }
            settings.save(this);
            scheduleBootWhenSurfaceReady();
        } catch (Exception exception) {
            android.util.Log.e("OnlineCTRDuckStation", "Failed to import boot ROM", exception);
            Toast.makeText(this, ui("Boot failed", "Error al iniciar") + ": " + exception.getMessage(), Toast.LENGTH_LONG).show();
        }
    }

    private void scheduleBootWhenSurfaceReady() {
        surfaceBootWaitAttempts = 0;
        setStatus(ui("Preparing video surface...", "Preparando la superficie de video..."));
        waitForSurfaceAndBoot();
    }

    private void waitForSurfaceAndBoot() {
        if (surfaceView != null && surfaceView.isSurfaceReady()) {
            bootSelectedGame();
            return;
        }
        surfaceBootWaitAttempts++;
        if (surfaceBootWaitAttempts > 30) {
            setStatus(ui("Video surface did not become ready.\nReturn to the launcher and export the log.",
                    "La superficie de video no estuvo lista.\nVuelve al launcher y exporta el registro."));
            return;
        }
        if (statusText != null) {
            statusText.postDelayed(this::waitForSurfaceAndBoot, 100);
        }
    }

    private void showStartupError(String message) {
        TextView error = new TextView(this);
        error.setText(message == null ? ui("DuckStation failed to start", "DuckStation no pudo iniciarse")
                : LauncherLocalizer.translate(getSharedPreferences("onlinectr_settings", MODE_PRIVATE)
                .getString("language", "es"), message, message));
        error.setTextColor(0xFFFFFFFF);
        error.setTextSize(16);
        error.setGravity(Gravity.CENTER);
        error.setPadding(dp(18), dp(18), dp(18), dp(18));
        setContentView(error);
        Toast.makeText(this, error.getText(), Toast.LENGTH_LONG).show();
        android.util.Log.e("OnlineCTRDuckStation", String.valueOf(error.getText()));
    }

    private void setStatus(String text) {
        if (statusText != null) {
            statusText.setVisibility(View.VISIBLE);
            statusText.setText(text == null ? "" : text);
        }
        persistDuckStationStatus(text);
    }

    private void hideStatus() {
        if (statusText != null) {
            statusText.setVisibility(View.GONE);
            statusText.setText("");
        }
    }

    private void persistDuckStationStatus(String text) {
        String value = text == null ? "" : text;
        if (shouldLogStatus(value)) {
            persistentLog("DuckStation status: " + value);
            lastLoggedStatus = value;
        }
        persistDuckStationStatusQuiet(value);
    }

    private void persistDuckStationStatusQuiet(String text) {
        String value = text == null ? "" : text;
        if (value.equals(lastPersistedStatus)) {
            return;
        }
        lastPersistedStatus = value;
        getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                .edit()
                .putBoolean(DUCKSTATION_LAUNCH_ACTIVE, true)
                .putString(DUCKSTATION_LAST_STATUS, value)
                .apply();
    }

    private boolean shouldLogStatus(String status) {
        if (status == null || status.isEmpty() || status.equals(lastLoggedStatus)) {
            return false;
        }
        return !"executing system".equals(status);
    }

    private boolean isNativeExecutionStatus(String status) {
        return status != null
                && (status.contains("executing system") || status.contains("System::BootSystem succeeded"));
    }

    private void persistDuckStationBootReachedGame(String status) {
        String value = status == null ? "executing system" : status;
        if (!value.equals(lastLoggedStatus)) {
            persistentLog("DuckStation reached game execution: " + value);
            lastLoggedStatus = value;
        }
        getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                .edit()
                .putBoolean(DUCKSTATION_LAUNCH_ACTIVE, true)
                .putBoolean(DUCKSTATION_BOOT_REACHED_GAME, true)
                .putString(DUCKSTATION_LAST_STATUS, value)
                .apply();
    }

    private String readNativeStatusSafely() {
        try {
            return DuckStationBridge.getStatus();
        } catch (Throwable throwable) {
            return "Unable to read native status: " + throwable.getMessage();
        }
    }

    private String describeActivityExit(String event, String nativeStatus) {
        return "DuckStation Activity " + event
                + ". finishing=" + isFinishing()
                + " changingConfig=" + isChangingConfigurations()
                + " userRequestedFinish=" + userRequestedFinish
                + " taskRoot=" + isTaskRoot()
                + " nativeStatus=" + nativeStatus;
    }

    private void persistentLog(String text) {
        CrashReporter.appendLog(this, text + "\n");
    }

    private void openDocumentPicker(int requestCode) {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        startActivityForResult(intent, requestCode);
    }

    private File copyUriToInternalFile(Uri uri, String fileName) throws Exception {
        File outFile = new File(getFilesDir(), fileName);
        try (InputStream in = getContentResolver().openInputStream(uri);
             FileOutputStream out = new FileOutputStream(outFile)) {
            if (in == null) {
                throw new IllegalStateException("Unable to open URI: " + uri);
            }

            byte[] buffer = new byte[1024 * 1024];
            int read;
            while ((read = in.read(buffer)) != -1) {
                out.write(buffer, 0, read);
            }
        }
        return outFile;
    }

    private void saveLauncherBios(String biosPath, String biosName) {
        getSharedPreferences(LAUNCHER_PREFS, MODE_PRIVATE)
                .edit()
                .putString("bios_path", biosPath == null ? "" : biosPath)
                .putString("bios_name", biosName == null ? "" : biosName)
                .apply();
    }

    private String queryDisplayName(Uri uri) {
        if (uri == null) {
            return "";
        }

        try (android.database.Cursor cursor = getContentResolver().query(
                uri,
                new String[]{android.provider.OpenableColumns.DISPLAY_NAME},
                null,
                null,
                null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int column = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME);
                if (column >= 0) {
                    String name = cursor.getString(column);
                    if (name != null && !name.isEmpty()) {
                        return name;
                    }
                }
            }
        } catch (Exception ignored) {
        }

        String path = uri.getLastPathSegment();
        if (path == null) {
            return "";
        }
        int slash = path.lastIndexOf('/');
        return slash >= 0 ? path.substring(slash + 1) : path;
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + 0.5f);
    }

    private int screenWidthDp() {
        return (int) (getResources().getDisplayMetrics().widthPixels / getResources().getDisplayMetrics().density);
    }

    private int screenHeightDp() {
        return (int) (getResources().getDisplayMetrics().heightPixels / getResources().getDisplayMetrics().density);
    }

    private int responsiveMenuButtonWidth() {
        return dp(screenWidthDp() < 380 ? 72 : 88);
    }

    private int responsiveMenuButtonHeight() {
        return dp(screenHeightDp() < 620 ? 36 : 42);
    }

    private float responsiveMenuTextSize() {
        return screenWidthDp() < 380 ? 10f : 12f;
    }

    private int responsiveTouchButtonWidth() {
        return dp(screenWidthDp() < 380 ? 58 : 72);
    }

    private int responsiveTouchButtonHeight() {
        return dp(screenHeightDp() < 620 ? 38 : 46);
    }

    private float responsiveTouchTextSize() {
        return screenWidthDp() < 380 ? 9f : 11f;
    }

    private final class Ps1TouchOverlay extends View {
        private final Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final java.util.Map<String, RectF> buttons = new java.util.LinkedHashMap<>();
        private final java.util.Map<Integer, java.util.Set<String>> pointerButtons = new java.util.HashMap<>();
        private final java.util.Set<String> activeButtons = new java.util.HashSet<>();
        private final java.util.Set<String> activeAnalogDirections = new java.util.HashSet<>();
        private float movementCenterX;
        private float movementCenterY;
        private float analogKnobX;
        private float analogKnobY;
        private float analogRadius;
        private int analogPointerId = -1;
        private final boolean editorMode;
        private String editingControl;
        private boolean editDragged;
        private float editLastX, editLastY;

        Ps1TouchOverlay(Context context) {
            this(context, false);
        }

        Ps1TouchOverlay(Context context, boolean editorMode) {
            super(context);
            this.editorMode = editorMode;
            setWillNotDraw(false);
            setFocusable(false);
            stroke.setStyle(Paint.Style.STROKE);
            stroke.setStrokeWidth(dp(2));
            stroke.setColor(0xDDFFFFFF);
            fill.setStyle(Paint.Style.FILL);
            text.setTextAlign(Paint.Align.CENTER);
            text.setFakeBoldText(true);
        }

        @Override
        protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            layoutButtons();
            drawMovementControl(canvas);
            for (java.util.Map.Entry<String, RectF> entry : buttons.entrySet()) {
                drawButton(canvas, entry.getKey(), entry.getValue());
            }
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            if (editorMode) {
                int action = event.getActionMasked();
                if (action == MotionEvent.ACTION_DOWN) {
                    layoutButtons();
                    float x = event.getX(), y = event.getY();
                    editingControl = findButton(x, y);
                    double movementDistance = Math.hypot(x - movementCenterX, y - movementCenterY);
                    if (editingControl == null && (useAnalogStick()
                            ? movementDistance < analogRadius * 1.5f : movementDistance < analogRadius * 0.30f))
                        editingControl = "Move";
                    editDragged = false;
                    editLastX = x; editLastY = y; return true;
                } else if (action == MotionEvent.ACTION_MOVE && editingControl != null) {
                    if (Math.hypot(event.getX() - editLastX, event.getY() - editLastY) > dp(5)) editDragged = true;
                    int dx = Math.round((event.getX() - editLastX) * 100f / Math.max(1, getWidth()));
                    int dy = Math.round((event.getY() - editLastY) * 100f / Math.max(1, getHeight()));
                    TouchControlSettings.Style style = settings.touchControls.get(editingControl);
                    style.offsetX = Math.max(-45, Math.min(45, style.offsetX + dx));
                    style.offsetY = Math.max(-45, Math.min(45, style.offsetY + dy));
                    editLastX = event.getX(); editLastY = event.getY(); invalidate(); return true;
                } else if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                    if (action == MotionEvent.ACTION_UP && editingControl != null && !editDragged)
                        showTouchControlPropertiesDialog(this, editingControl);
                    editingControl = null; return true;
                }
                return true;
            }
            int action = event.getActionMasked();
            int index = event.getActionIndex();
            if (action == MotionEvent.ACTION_DOWN || action == MotionEvent.ACTION_POINTER_DOWN) {
                handlePointerDown(event.getPointerId(index), event.getX(index), event.getY(index));
            } else if (action == MotionEvent.ACTION_MOVE) {
                for (int i = 0; i < event.getPointerCount(); i++) {
                    handlePointerMove(event.getPointerId(i), event.getX(i), event.getY(i));
                }
            } else if (action == MotionEvent.ACTION_CANCEL) {
                cancelAllPointers();
            } else if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_POINTER_UP) {
                handlePointerUp(event.getPointerId(index));
            }
            return true;
        }

        private void layoutButtons() {
            buttons.clear();
            float w = getWidth();
            float h = getHeight();
            float edge = Math.max(dp(12), w * 0.03f);
            float top = Math.max(dp(14), h * 0.06f);
            float shoulderW = Math.max(dp(54), w * 0.082f);
            float shoulderH = Math.max(dp(29), h * 0.065f);
            putStyledButton("L2", new RectF(edge, top, edge + shoulderW, top + shoulderH));
            putStyledButton("L1", new RectF(edge, top + shoulderH + dp(12), edge + shoulderW, top + shoulderH * 2f + dp(12)));
            putStyledButton("R2", new RectF(w - edge - shoulderW, top, w - edge, top + shoulderH));
            putStyledButton("R1", new RectF(w - edge - shoulderW, top + shoulderH + dp(12), w - edge, top + shoulderH * 2f + dp(12)));

            float face = Math.max(dp(43), Math.min(w, h) * 0.125f);
            float cx = w - Math.max(dp(68), w * 0.095f);
            float cy = h - Math.max(dp(126), h * 0.255f);
            putStyledButton("Triangle", square(cx, cy - face, face));
            putStyledButton("Square", square(cx - face, cy, face));
            putStyledButton("Circle", square(cx + face, cy, face));
            putStyledButton("Cross", square(cx, cy + face, face));
            // Leave a clear gap around the centered gear/menu button.
            putStyledButton("Select", new RectF(w / 2f - dp(126), h - dp(52), w / 2f - dp(74), h - dp(28)));
            putStyledButton("Start", new RectF(w / 2f + dp(74), h - dp(52), w / 2f + dp(126), h - dp(28)));
            if (editorMode)
                putStyledButton("Menu", square(w / 2f, h - dp(42), dp(46)));

            TouchControlSettings.Style move = settings.touchControls.get("Move");
            float moveScale = move.sizePercent / 100.0f;
            analogRadius = Math.max(dp(54), Math.min(w, h) * 0.145f) * moveScale;
            float movementSafeRadius = analogRadius * (useAnalogStick() ? 1.0f : 1.05f);
            movementCenterX = clampPosition(Math.max(dp(78), w * 0.095f) + w * move.offsetX / 100.0f,
                    movementSafeRadius, w - movementSafeRadius);
            movementCenterY = clampPosition(h - Math.max(dp(120), h * 0.25f) + h * move.offsetY / 100.0f,
                    movementSafeRadius, h - movementSafeRadius);
            if (!useAnalogStick()) {
                float arm = analogRadius * 0.62f;
                putStyledButton("Up", new RectF(movementCenterX - arm / 2f, movementCenterY - arm * 1.5f, movementCenterX + arm / 2f, movementCenterY - arm * 0.25f));
                putStyledButton("Down", new RectF(movementCenterX - arm / 2f, movementCenterY + arm * 0.25f, movementCenterX + arm / 2f, movementCenterY + arm * 1.5f));
                putStyledButton("Left", new RectF(movementCenterX - arm * 1.5f, movementCenterY - arm / 2f, movementCenterX - arm * 0.25f, movementCenterY + arm / 2f));
                putStyledButton("Right", new RectF(movementCenterX + arm * 0.25f, movementCenterY - arm / 2f, movementCenterX + arm * 1.5f, movementCenterY + arm / 2f));
            }
            if (analogPointerId < 0) {
                analogKnobX = movementCenterX;
                analogKnobY = movementCenterY;
            }
        }

        private void putStyledButton(String id, RectF base) {
            TouchControlSettings.Style style = settings.touchControls.get(id);
            float scale = style.sizePercent / 100.0f;
            float halfW = base.width() * scale / 2f;
            float halfH = base.height() * scale / 2f;
            float centerX = clampPosition(base.centerX() + getWidth() * style.offsetX / 100.0f,
                    halfW, getWidth() - halfW);
            float centerY = clampPosition(base.centerY() + getHeight() * style.offsetY / 100.0f,
                    halfH, getHeight() - halfH);
            buttons.put(id, new RectF(centerX - halfW, centerY - halfH, centerX + halfW, centerY + halfH));
        }

        private float clampPosition(float value, float min, float max) {
            if (max < min) return (min + max) * 0.5f;
            return Math.max(min, Math.min(max, value));
        }

        private RectF square(float centerX, float centerY, float size) {
            float half = size / 2f;
            return new RectF(centerX - half, centerY - half, centerX + half, centerY + half);
        }

        private void drawButton(Canvas canvas, String name, RectF rect) {
            TouchControlSettings.Style style = settings.touchControls.get(name);
            float size = style.sizePercent / 100.0f;
            int alpha = style.opacityPercent * 255 / 100;
            boolean pressed = activeButtons.contains(name);
            RectF drawRect = scaledRect(rect, pressed ? 1.16f : 1.0f);
            fill.setColor(pressed ? 0x77333333 : 0x22101010);
            fill.setAlpha(alpha);
            if (name.equals("Triangle")) stroke.setColor(0xFF18D060);
            else if (name.equals("Circle")) stroke.setColor(0xFFFF4A4A);
            else if (name.equals("Cross")) stroke.setColor(0xFF4A8DFF);
            else if (name.equals("Square")) stroke.setColor(0xFFFF6DB5);
            else stroke.setColor(0xDDFFFFFF);
            stroke.setAlpha(alpha);

            if (isFaceButton(name) || "Menu".equals(name)) {
                canvas.drawOval(drawRect, fill);
                canvas.drawOval(drawRect, stroke);
            } else {
                canvas.drawRoundRect(drawRect, dp(3) * size, dp(3) * size, fill);
                canvas.drawRoundRect(drawRect, dp(3) * size, dp(3) * size, stroke);
            }

            text.setTextSize(("Menu".equals(name) ? dp(20) : isFaceButton(name) ? dp(33) : ("Up".equals(name) || "Down".equals(name)
                    || "Left".equals(name) || "Right".equals(name) ? dp(24) : dp(14))) * size);
            text.setColor(stroke.getColor());
            text.setAlpha(alpha);
            canvas.drawText(symbolFor(name), drawRect.centerX(), drawRect.centerY() - ((text.descent() + text.ascent()) / 2f), text);
        }

        private RectF scaledRect(RectF rect, float scale) {
            float halfW = rect.width() * scale / 2f;
            float halfH = rect.height() * scale / 2f;
            return new RectF(rect.centerX() - halfW, rect.centerY() - halfH, rect.centerX() + halfW, rect.centerY() + halfH);
        }

        private void drawMovementControl(Canvas canvas) {
            if (useAnalogStick()) {
                drawAnalog(canvas);
            } else {
                drawDPad(canvas);
            }
        }

        private void drawAnalog(Canvas canvas) {
            TouchControlSettings.Style move = settings.touchControls.get("Move");
            int alpha = move.opacityPercent * 255 / 100;
            fill.setColor(0x332A2A2A);
            fill.setAlpha(alpha);
            stroke.setColor(0xDDFFFFFF);
            stroke.setAlpha(alpha);
            canvas.drawCircle(movementCenterX, movementCenterY, analogRadius, fill);
            canvas.drawCircle(movementCenterX, movementCenterY, analogRadius, stroke);
            fill.setColor(activeAnalogDirections.isEmpty() ? 0xAA333333 : 0xDD444444);
            fill.setAlpha(alpha);
            float knobRadius = analogRadius * (activeAnalogDirections.isEmpty() ? 0.56f : 0.64f);
            canvas.drawCircle(analogKnobX, analogKnobY, knobRadius, fill);
            canvas.drawCircle(analogKnobX, analogKnobY, knobRadius, stroke);
        }

        private void drawDPad(Canvas canvas) {
            float arm = analogRadius * 0.62f;
            TouchControlSettings.Style move = settings.touchControls.get("Move");
            fill.setColor(0x332A2A2A);
            fill.setAlpha(move.opacityPercent * 255 / 100);
            stroke.setColor(0xDDFFFFFF);
            stroke.setAlpha(move.opacityPercent * 255 / 100);
            canvas.drawCircle(movementCenterX, movementCenterY, arm * 0.34f, fill);
            canvas.drawCircle(movementCenterX, movementCenterY, arm * 0.34f, stroke);
        }

        private boolean isFaceButton(String name) {
            return name.equals("Triangle") || name.equals("Circle") || name.equals("Cross") || name.equals("Square");
        }

        private String symbolFor(String name) {
            if (name.equals("Menu")) return "⚙";
            if (name.equals("Triangle")) return "△";
            if (name.equals("Circle")) return "○";
            if (name.equals("Cross")) return "×";
            if (name.equals("Square")) return "□";
            if (name.equals("Start")) return "▷";
            if (name.equals("Select")) return "▭";
            if (name.equals("Up")) return "^";
            if (name.equals("Down")) return "v";
            if (name.equals("Left")) return "<";
            if (name.equals("Right")) return ">";
            return name;
        }

        private String findButton(float x, float y) {
            String closest = null;
            double closestDistance = Double.MAX_VALUE;
            for (java.util.Map.Entry<String, RectF> entry : buttons.entrySet()) {
                RectF rect = entry.getValue();
                if (!rect.contains(x, y)) continue;
                double dx = x - rect.centerX();
                double dy = y - rect.centerY();
                double distance = dx * dx + dy * dy;
                if (distance < closestDistance) { closestDistance = distance; closest = entry.getKey(); }
            }
            return closest;
        }

        private java.util.Set<String> findButtons(float x, float y) {
            java.util.Set<String> hits = new java.util.HashSet<>();
            String closest = null;
            double closestDistance = Double.MAX_VALUE;
            for (java.util.Map.Entry<String, RectF> entry : buttons.entrySet()) {
                RectF rect = entry.getValue();
                RectF hitbox = scaledRect(rect, isFaceButton(entry.getKey()) ? 1.42f : 1.28f);
                if (hitbox.contains(x, y)) {
                    double dx = x - rect.centerX();
                    double dy = y - rect.centerY();
                    double distance = dx * dx + dy * dy;
                    if (distance < closestDistance) { closestDistance = distance; closest = entry.getKey(); }
                }
            }
            if (closest != null) hits.add(closest);
            return hits;
        }

        private void handlePointerDown(int pointerId, float x, float y) {
            layoutButtons();
            if (useAnalogStick() && isInsideAnalog(x, y) && analogPointerId < 0) {
                analogPointerId = pointerId;
                updateAnalog(x, y);
                invalidate();
                return;
            }
            java.util.Set<String> hits = findButtons(x, y);
            if (!hits.isEmpty()) {
                pointerButtons.put(pointerId, hits);
                refreshPointerButtonStates();
            }
        }

        private void handlePointerMove(int pointerId, float x, float y) {
            if (pointerId == analogPointerId) {
                updateAnalog(x, y);
                invalidate();
                return;
            }
            java.util.Set<String> previous = pointerButtons.get(pointerId);
            java.util.Set<String> next = findButtons(x, y);
            if (previous == null) {
                previous = new java.util.HashSet<>();
            }
            if (previous.equals(next)) {
                return;
            }
            if (next.isEmpty()) {
                pointerButtons.remove(pointerId);
            } else {
                pointerButtons.put(pointerId, next);
            }
            refreshPointerButtonStates();
        }

        private void handlePointerUp(int pointerId) {
            if (pointerId == analogPointerId) {
                analogPointerId = -1;
                analogKnobX = movementCenterX;
                analogKnobY = movementCenterY;
                setAnalogDirections(new java.util.HashSet<>());
                DuckStationBridge.onAnalog(0f, 0f);
                invalidate();
                return;
            }
            java.util.Set<String> hits = pointerButtons.remove(pointerId);
            if (hits != null) {
                refreshPointerButtonStates();
            }
        }

        private void cancelAllPointers() {
            pointerButtons.clear();
            activeAnalogDirections.clear();
            analogPointerId = -1;
            analogKnobX = movementCenterX;
            analogKnobY = movementCenterY;
            refreshPointerButtonStates();
            DuckStationBridge.onAnalog(0f, 0f);
        }

        private boolean isInsideAnalog(float x, float y) {
            float dx = x - movementCenterX;
            float dy = y - movementCenterY;
            return Math.sqrt(dx * dx + dy * dy) <= analogRadius * 1.45f;
        }

        private void updateAnalog(float x, float y) {
            float dx = x - movementCenterX;
            float dy = y - movementCenterY;
            float distance = (float) Math.sqrt(dx * dx + dy * dy);
            float max = analogRadius * 0.82f;
            if (distance > max) {
                dx = dx / distance * max;
                dy = dy / distance * max;
            }
            analogKnobX = movementCenterX + dx;
            analogKnobY = movementCenterY + dy;
            DuckStationBridge.onAnalog(dx / max, dy / max);
            java.util.Set<String> directions = new java.util.HashSet<>();
            if (dy < -analogRadius * 0.24f) directions.add("Up");
            if (dy > analogRadius * 0.24f) directions.add("Down");
            if (dx < -analogRadius * 0.24f) directions.add("Left");
            if (dx > analogRadius * 0.24f) directions.add("Right");
            setAnalogDirections(directions);
        }

        private void setAnalogDirections(java.util.Set<String> directions) {
            activeAnalogDirections.clear();
            activeAnalogDirections.addAll(directions);
            refreshPointerButtonStates();
        }

        private void refreshPointerButtonStates() {
            java.util.Set<String> desired = new java.util.HashSet<>(activeAnalogDirections);
            for (java.util.Set<String> pointerNames : pointerButtons.values()) {
                desired.addAll(pointerNames);
            }
            for (String name : new java.util.HashSet<>(activeButtons)) {
                if (!desired.contains(name)) press(name, false);
            }
            for (String name : desired) {
                if (!activeButtons.contains(name)) press(name, true);
            }
            invalidate();
        }

        private boolean useAnalogStick() {
            return "Analog Stick".equals(settings.touchControlMode);
        }

        private void press(String name, boolean pressed) {
            if (pressed) {
                if (!activeButtons.add(name)) {
                    return;
                }
            } else if (!activeButtons.remove(name)) {
                return;
            }
            int code = buttonCode(name);
            if (code >= 0) {
                DuckStationBridge.onButton(code, pressed);
            }
            invalidate();
        }
    }
}

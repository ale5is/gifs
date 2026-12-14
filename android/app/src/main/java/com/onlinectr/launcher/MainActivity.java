package com.onlinectr.launcher;

import android.animation.ObjectAnimator;
import android.animation.ValueAnimator;
import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.ContentValues;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ActivityInfo;
import android.database.Cursor;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.content.res.Configuration;
import android.provider.DocumentsContract;
import android.provider.MediaStore;
import android.provider.OpenableColumns;
import android.provider.Settings;
import android.text.InputFilter;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.view.WindowInsets;
import android.view.animation.AccelerateDecelerateInterpolator;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageButton;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.Toast;

import androidx.core.content.FileProvider;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import com.lenovo.leos.xdelta3.Patch;

public final class MainActivity extends Activity {
    private static final int PICK_ROM = 42;
    private static final int PICK_BIOS = 43;
    private static final String DUCKSTATION_PREFS = "duckstation_settings";
    private static final String DUCKSTATION_LAUNCH_ACTIVE = "launch_active";
    private static final String DUCKSTATION_LAST_STATUS = "last_status";
    private static final String DUCKSTATION_BOOT_REACHED_GAME = "boot_reached_game";
    private static final String EXTRA_DUCKSTATION_GAME_PATH = "com.onlinectr.launcher.duckstation.GAME_PATH";
    private static final String EXTRA_DUCKSTATION_BIOS_PATH = "com.onlinectr.launcher.duckstation.BIOS_PATH";
    private static final Pattern CUE_FILE_PATTERN = Pattern.compile("(?im)^\\s*FILE\\s+\"([^\"]+)\"\\s+BINARY\\s*$");
    private static final long MIN_PS1_BIOS_SIZE = 512L * 1024L;
    private static final long MAX_PS1_BIOS_SIZE = 4L * 1024L * 1024L;
    private static final long MIN_PS1_DISC_SIZE = 100L * 1024L * 1024L;
    private static final int CTR_SCAN_LIMIT = 96 * 1024 * 1024;
    private static final int BIOS_SCAN_LIMIT = 4 * 1024 * 1024;
    private static final String[] PS1_BIOS_MARKERS = {
            "Sony Computer Entertainment",
            "Licensed by Sony",
            "PlayStation"
    };
    private static final String[] CTR_DISC_MARKERS = {
            "SCUS_944.26",
            "SCES_021.05",
            "SCPS_101.18",
            "Crash Team Racing",
            "CRASH TEAM RACING"
    };

    private final ExecutorService executor = Executors.newSingleThreadExecutor();
    private LauncherSettings settings;
    private TextView logsText;
    private TextView settingsBiosPathText;
    private ProgressBar progressBar;
    private OnlineCtrUpdater updater;
    private MediaPlayer menuMusicPlayer;
    private ObjectAnimator logoAnimator;
    private ImageButton muteMusicButton;
    private int rootBasePadding;
    private volatile boolean skipNextUpdateDownload;
    private boolean checkedPreviousDuckStationState;

    @Override
    protected void attachBaseContext(Context newBase) {
        String language = newBase.getSharedPreferences(LauncherSettings.PREFS, Context.MODE_PRIVATE)
                .getString("language", "es");
        Configuration configuration = new Configuration(newBase.getResources().getConfiguration());
        configuration.setLocale(new Locale(language));
        super.attachBaseContext(newBase.createConfigurationContext(configuration));
    }

    private String tr(String english, String spanish) {
        String language = settings == null ? "es" : settings.language;
        if ("en".equals(language)) return english;
        if ("es".equals(language)) return spanish;
        String[][] translations = {
                {"Options", "Opzioni", "Opções", "خيارات", "Optionen", "オプション"},
                {"Start", "Avvia", "Iniciar", "ابدأ", "Starten", "開始"},
                {"Exit", "Esci", "Sair", "خروج", "Beenden", "終了"},
                {"Player Name:", "Nome giocatore:", "Nome do jogador:", "اسم اللاعب:", "Spielername:", "プレイヤー名:"},
                {"Touch Movement:", "Movimento touch:", "Movimento tátil:", "حركة اللمس:", "Touch-Steuerung:", "タッチ操作:"},
                {"Application language:", "Lingua dell'app:", "Idioma do aplicativo:", "لغة التطبيق:", "App-Sprache:", "アプリの言語:"},
                {"Show touch controls", "Mostra controlli touch", "Mostrar controles táteis", "إظهار عناصر التحكم باللمس", "Touch-Steuerung anzeigen", "タッチ操作を表示"},
                {"Configure touch controls", "Configura controlli touch", "Configurar controles táteis", "إعداد عناصر التحكم باللمس", "Touch-Steuerung konfigurieren", "タッチ操作を設定"},
                {"Fast Boot", "Avvio rapido", "Inicialização rápida", "تشغيل سريع", "Schnellstart", "高速起動"},
                {"Fullscreen", "Schermo intero", "Tela cheia", "ملء الشاشة", "Vollbild", "全画面"},
                {"Gasmoxian Settings", "Impostazioni Gasmoxian", "Configurações Gasmoxian", "إعدادات Gasmoxian", "Gasmoxian-Einstellungen", "Gasmoxian設定"},
                {"Save and Close", "Salva e chiudi", "Salvar e fechar", "حفظ وإغلاق", "Speichern und schließen", "保存して閉じる"},
                {"Cancel", "Annulla", "Cancelar", "إلغاء", "Abbrechen", "キャンセル"},
                {"Button size", "Dimensione pulsanti", "Tamanho dos botões", "حجم الأزرار", "Tastengröße", "ボタンサイズ"},
                {"Button opacity", "Opacità pulsanti", "Opacidade dos botões", "شفافية الأزرار", "Tastendeckkraft", "ボタンの不透明度"},
                {"Touch controls", "Controlli touch", "Controles táteis", "عناصر التحكم باللمس", "Touch-Steuerung", "タッチ操作"},
                {"Save", "Salva", "Salvar", "حفظ", "Speichern", "保存"},
                {"Close", "Chiudi", "Fechar", "إغلاق", "Schließen", "閉じる"},
                {"Private Server", "Server privato", "Servidor privado", "خادم خاص", "Privater Server", "プライベートサーバー"},
                {"Credits", "Crediti", "Créditos", "الاعتمادات", "Mitwirkende", "クレジット"},
                {"The current Gasmoxian patch supports clean NTSC-U ROMs only; PAL and NTSC-J need separate patches. Arabic and Japanese use English in-game.",
                        "La modifica Gasmoxian attuale supporta solo ROM NTSC-U pulite; PAL e NTSC-J richiedono patch separate. Arabo e giapponese usano l'inglese nel gioco.",
                        "O patch atual do Gasmoxian aceita apenas ROMs NTSC-U limpas; PAL e NTSC-J precisam de patches separados. Árabe e japonês usam inglês no jogo.",
                        "يدعم تصحيح Gasmoxian الحالي ملفات ROM النظيفة NTSC-U فقط؛ تحتاج PAL وNTSC-J إلى تصحيحات منفصلة. تستخدم العربية واليابانية الإنجليزية داخل اللعبة.",
                        "Der aktuelle Gasmoxian-Patch unterstützt nur saubere NTSC-U-ROMs; PAL und NTSC-J benötigen separate Patches. Arabisch und Japanisch verwenden Englisch im Spiel.",
                        "現在のGasmoxianパッチはクリーンなNTSC-U ROMのみ対応します。PALとNTSC-Jには別のパッチが必要です。アラビア語と日本語はゲーム内で英語になります。"}
        };
        String[] keys = {"Options", "Start", "Exit", "Player Name:", "Touch Movement:", "Application language:",
                "Show touch controls", "Configure touch controls", "Fast Boot", "Fullscreen", "Gasmoxian Settings",
                "Save and Close", "Cancel", "Button size", "Button opacity", "Touch controls", "Save", "Close", "Private Server", "Credits",
                "The current Gasmoxian patch supports clean NTSC-U ROMs only; PAL and NTSC-J need separate patches. Arabic and Japanese use English in-game."};
        for (int i = 0; i < keys.length; i++) {
            if (keys[i].equals(english)) {
                // Translation rows are [English, Italian, Portuguese, Arabic,
                // German, Japanese]; English and Spanish are handled above.
                int languageIndex = "it".equals(language) ? 1 : "pt".equals(language) ? 2
                        : "ar".equals(language) ? 3 : "de".equals(language) ? 4 : 5;
                return translations[i][languageIndex];
            }
        }
        return english;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        CrashReporter.install(this);
        if (savedInstanceState == null) {
            CrashReporter.clearLog(this);
        }
        settings = LauncherSettings.load(this);
        updater = new OnlineCtrUpdater(this, new UiListener());
        cleanupLargeAppData(null);
        buildMainUi();
        restorePersistentLog();
        settings.networkMode = LauncherSettings.MODE_GASMOXIAN;
        log("Gasmoxian Android Version: 1.3b2");
        showCapturedCrashIfAny();
        startMenuMusic();
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        // Keep the launcher Activity (and its executor/current settings) alive
        // across rotation, then rebuild the programmatic layout for the new size.
        buildMainUi();
        restorePersistentLog();
    }

    private void showCapturedCrashIfAny() {
        if (!checkedPreviousDuckStationState) {
            checkedPreviousDuckStationState = true;
            String lastCrash = CrashReporter.readAndClear(this);
            if (!lastCrash.isEmpty()) {
                log("Previous crash captured:", true);
                log(lastCrash, true);
                showStartError("DuckStation Crashed", lastCrash);
            }
        }
        boolean launchActive = getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                .getBoolean(DUCKSTATION_LAUNCH_ACTIVE, false);
        if (launchActive) {
            String lastStatus = getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                    .getString(DUCKSTATION_LAST_STATUS, "No DuckStation status was saved before returning.");
            boolean bootReachedGame = getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                    .getBoolean(DUCKSTATION_BOOT_REACHED_GAME, false);
            getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                    .edit()
                    .putBoolean(DUCKSTATION_LAUNCH_ACTIVE, false)
                    .putBoolean(DUCKSTATION_BOOT_REACHED_GAME, false)
                    .apply();
            if (isBenignDuckStationReturnStatus(lastStatus)) {
                log("Last DuckStation status: " + lastStatus);
            } else if (isDuckStationErrorStatus(lastStatus)) {
                log("DuckStation returned with an error.", true);
                log("Last DuckStation status: " + lastStatus, true);
                showStartError("DuckStation Error", lastStatus);
            } else if (bootReachedGame) {
                log("DuckStation returned after CTR started. Last status: " + lastStatus);
            } else if (lastStatus != null && !lastStatus.isEmpty()) {
                log("Last DuckStation status: " + lastStatus);
            }
        }
    }

    private boolean isDuckStationErrorStatus(String status) {
        if (status == null || status.trim().isEmpty()) {
            return false;
        }
        String normalized = status.toLowerCase(Locale.US);
        return normalized.contains("failed")
                || normalized.contains("failure")
                || normalized.contains("error")
                || normalized.contains("crash")
                || normalized.contains("exception")
                || normalized.contains("missing")
                || normalized.contains("not found")
                || normalized.contains("no such file")
                || normalized.contains("unable to")
                || normalized.contains("required")
                || normalized.contains("mismatch")
                || normalized.contains("outdated")
                || normalized.contains("timed out")
                || normalized.contains("rejected")
                || normalized.contains("could not")
                || normalized.contains("did not become ready")
                || normalized.contains("core execution ended unexpectedly")
                || normalized.contains("native fatal signal");
    }

    private boolean isBenignDuckStationReturnStatus(String status) {
        if (status == null || status.trim().isEmpty()) {
            return false;
        }
        String normalized = status.toLowerCase(Locale.US);
        return normalized.contains("server disconnected")
                || normalized.contains("server unavailable")
                || normalized.contains("choose another server")
                || normalized.contains("server full or offline")
                || normalized.contains("connection dropped")
                || normalized.contains("finish requested")
                || normalized.contains("back pressed")
                || normalized.contains("activity paused")
                || normalized.contains("activity stopped")
                || normalized.contains("activity destroyed")
                || normalized.contains("shutdown")
                || normalized.contains("stopped by request")
                || normalized.contains("userrequestedfinish=true")
                || normalized.contains("changingconfig=true");
    }

    @Override
    protected void onResume() {
        super.onResume();
        syncMenuMusicMutedFromPrefs();
        updateMuteMusicButton();
        showCapturedCrashIfAny();
        startMenuMusic();
    }

    @Override
    protected void onPause() {
        saveMenuMusicMuted();
        pauseMenuMusic();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        saveMenuMusicMuted();
        releaseMenuMusic();
        if (logoAnimator != null) {
            logoAnimator.cancel();
            logoAnimator = null;
        }
        executor.shutdownNow();
        super.onDestroy();
    }

    private void buildMainUi() {
        if (logoAnimator != null) {
            logoAnimator.cancel();
            logoAnimator = null;
        }
        boolean landscape = getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setLayoutDirection("ar".equals(settings.language) ? View.LAYOUT_DIRECTION_RTL : View.LAYOUT_DIRECTION_LTR);
        root.setGravity(Gravity.CENTER_HORIZONTAL);
        rootBasePadding = responsivePadding();
        root.setPadding(rootBasePadding, rootBasePadding, rootBasePadding, rootBasePadding);
        applySystemBarPadding(root);
        root.setBackgroundColor(Color.rgb(4, 21, 13));
        if (landscape) {
            ScrollView rootScroll = new ScrollView(this);
            rootScroll.setFillViewport(false);
            rootScroll.setBackgroundColor(Color.rgb(4, 21, 13));
            rootScroll.addView(root, new ScrollView.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
            setContentView(rootScroll);
        } else {
            setContentView(root);
        }

        FrameLayout headerFrame = new FrameLayout(this);
        root.addView(headerFrame, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        ImageView header = new ImageView(this);
        header.setImageResource(getResources().getIdentifier("launcher", "drawable", getPackageName()));
        header.setAdjustViewBounds(true);
        header.setScaleType(ImageView.ScaleType.FIT_CENTER);
        int logoWidth = Math.min(screenWidthPx() - (rootBasePadding * 2), dp(340));
        header.setMaxHeight(Math.min(dp(170), screenHeightPx() / 5));
        FrameLayout.LayoutParams headerParams = new FrameLayout.LayoutParams(
                logoWidth,
                ViewGroup.LayoutParams.WRAP_CONTENT);
        headerParams.gravity = Gravity.CENTER;
        headerFrame.addView(header, headerParams);
        startLogoFloatAnimation(header);

        Button privateServer = new Button(this);
        privateServer.setText(tr("PRVT Server", "Servidor privado"));
        privateServer.setTextSize(9);
        privateServer.setAllCaps(false);
        privateServer.setTextColor(Color.WHITE);
        privateServer.setBackgroundResource(getResources().getIdentifier("log_action_button", "drawable", getPackageName()));
        privateServer.setPadding(dp(4), 0, dp(4), 0);
        privateServer.setOnClickListener(view -> showPrivateServerDialog());
        FrameLayout.LayoutParams privateParams = new FrameLayout.LayoutParams(dp(76), dp(34));
        privateParams.gravity = Gravity.TOP | Gravity.START;
        privateParams.setMargins(dp(6), dp(6), 0, 0);
        headerFrame.addView(privateServer, privateParams);

        muteMusicButton = new ImageButton(this);
        muteMusicButton.setContentDescription(tr("Mute music track", "Silenciar música"));
        muteMusicButton.setImageResource(getResources().getIdentifier("ic_megaphone", "drawable", getPackageName()));
        muteMusicButton.setBackgroundResource(getResources().getIdentifier("log_action_button", "drawable", getPackageName()));
        muteMusicButton.setPadding(dp(9), dp(9), dp(9), dp(9));
        muteMusicButton.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        muteMusicButton.setOnClickListener(view -> toggleMenuMusicMute());
        FrameLayout.LayoutParams muteParams = new FrameLayout.LayoutParams(dp(48), dp(48));
        muteParams.gravity = Gravity.TOP | Gravity.END;
        muteParams.setMargins(0, dp(6), dp(6), 0);
        headerFrame.addView(muteMusicButton, muteParams);
        updateMuteMusicButton();

        logsText = new TextView(this);
        logsText.setTextColor(Color.WHITE);
        logsText.setTextSize(12);
        logsText.setBackgroundResource(getResources().getIdentifier("log_panel", "drawable", getPackageName()));
        logsText.setGravity(Gravity.START | Gravity.TOP);
        logsText.setTextIsSelectable(true);

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(false);
        scroll.setVerticalScrollBarEnabled(true);
        scroll.setNestedScrollingEnabled(true);
        scroll.setOnTouchListener((view, event) -> {
            view.getParent().requestDisallowInterceptTouchEvent(true);
            return false;
        });
        scroll.addView(logsText, new ScrollView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams logParams = landscape
                ? new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(150))
                : new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
        logParams.setMargins(0, dp(12), 0, dp(12));
        root.addView(scroll, logParams);

        progressBar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        progressBar.setMax(100);
        progressBar.setVisibility(View.GONE);
        root.addView(progressBar, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(18)));

        LinearLayout buttons = new LinearLayout(this);
        buttons.setOrientation(LinearLayout.VERTICAL);
        buttons.setGravity(Gravity.CENTER_HORIZONTAL);
        buttons.setClipChildren(false);
        buttons.setClipToPadding(false);
        buttons.setPadding(0, dp(10), 0, 0);
        root.addView(buttons, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        ImageButton start = imageButton(tr("Start", "Iniciar"), getResources().getIdentifier("start", "drawable", getPackageName()));
        start.setOnClickListener(view -> launchGame());
        buttons.addView(start, buttonParams());

        ImageButton options = imageButton(tr("Options", "Opciones"), getResources().getIdentifier("options", "drawable", getPackageName()));
        options.setOnClickListener(view -> showSettingsDialog());
        buttons.addView(options, buttonParams());

        ImageButton exit = imageButton(tr("Exit", "Salir"), getResources().getIdentifier("exit", "drawable", getPackageName()));
        exit.setOnClickListener(view -> finish());
        buttons.addView(exit, buttonParams());

        LinearLayout logActions = new LinearLayout(this);
        logActions.setOrientation(LinearLayout.HORIZONTAL);
        logActions.setGravity(Gravity.CENTER);
        logActions.setClipChildren(false);
        logActions.setClipToPadding(false);
        LinearLayout.LayoutParams logActionParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
        logActionParams.setMargins(dp(10), 0, dp(10), dp(10));
        buttons.addView(logActions, logActionParams);

        Button copyLog = actionButton(tr("Copy Log", "Copiar registro"));
        copyLog.setOnClickListener(view -> copyLogToClipboard());
        logActions.addView(copyLog, halfActionButtonParams());

        Button exportLog = actionButton(tr("Export Log", "Exportar registro"));
        exportLog.setOnClickListener(view -> exportLogToStorage());
        LinearLayout.LayoutParams exportParams = halfActionButtonParams();
        exportParams.setMargins(dp(8), 0, 0, 0);
        logActions.addView(exportLog, exportParams);
    }

    private ImageButton imageButton(String label, int drawableId) {
        ImageButton button = new ImageButton(this);
        button.setContentDescription(label);
        button.setBackgroundResource(getResources().getIdentifier("button_shell", "drawable", getPackageName()));
        button.setPadding(dp(18), dp(8), dp(18), dp(8));
        button.setScaleType(ImageView.ScaleType.FIT_CENTER);
        button.setAdjustViewBounds(false);
        if (drawableId != 0) {
            button.setImageResource(drawableId);
        }
        return button;
    }

    private void startLogoFloatAnimation(View logo) {
        logo.setLayerType(View.LAYER_TYPE_HARDWARE, null);
        logoAnimator = ObjectAnimator.ofFloat(logo, "translationY", -dp(4), dp(7));
        logoAnimator.setDuration(3400L);
        logoAnimator.setInterpolator(new AccelerateDecelerateInterpolator());
        logoAnimator.setRepeatMode(ValueAnimator.REVERSE);
        logoAnimator.setRepeatCount(ValueAnimator.INFINITE);
        logoAnimator.start();
    }

    private Button actionButton(String label) {
        Button button = new Button(this);
        button.setText(label);
        button.setTextColor(Color.WHITE);
        button.setTextSize(16);
        button.setAllCaps(false);
        button.setMinHeight(0);
        button.setMinimumHeight(0);
        button.setPadding(dp(12), dp(8), dp(12), dp(8));
        button.setBackgroundResource(getResources().getIdentifier("log_action_button", "drawable", getPackageName()));
        return button;
    }

    private LinearLayout.LayoutParams buttonParams() {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, responsiveButtonHeight());
        params.setMargins(dp(10), 0, dp(10), dp(10));
        return params;
    }

    private LinearLayout.LayoutParams actionButtonParams() {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(54));
        params.setMargins(dp(10), 0, dp(10), dp(10));
        return params;
    }

    private LinearLayout.LayoutParams halfActionButtonParams() {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, dp(60), 1f);
        params.setMargins(0, 0, dp(8), 0);
        return params;
    }

    private void startMenuMusic() {
        if (settings == null || settings.menuMusicMuted) {
            return;
        }
        try {
            if (menuMusicPlayer == null) {
                menuMusicPlayer = MediaPlayer.create(this, getResources().getIdentifier("unrelated", "raw", getPackageName()));
                if (menuMusicPlayer != null) {
                    menuMusicPlayer.setLooping(true);
                    menuMusicPlayer.setVolume(0.65f, 0.65f);
                }
            }
            if (menuMusicPlayer != null && !menuMusicPlayer.isPlaying()) {
                menuMusicPlayer.start();
            }
        } catch (Exception exception) {
            log("Menu music failed: " + exception.getMessage(), true);
        }
    }

    private void pauseMenuMusic() {
        try {
            if (menuMusicPlayer != null && menuMusicPlayer.isPlaying()) {
                menuMusicPlayer.pause();
            }
        } catch (Exception ignored) {
        }
    }

    private void releaseMenuMusic() {
        try {
            if (menuMusicPlayer != null) {
                menuMusicPlayer.release();
                menuMusicPlayer = null;
            }
        } catch (Exception ignored) {
        }
    }

    private void toggleMenuMusicMute() {
        settings.menuMusicMuted = !settings.menuMusicMuted;
        saveMenuMusicMuted();
        if (settings.menuMusicMuted) {
            pauseMenuMusic();
        } else {
            startMenuMusic();
        }
        updateMuteMusicButton();
    }

    private void syncMenuMusicMutedFromPrefs() {
        if (settings == null) {
            return;
        }
        settings.menuMusicMuted = getSharedPreferences(LauncherSettings.PREFS, MODE_PRIVATE)
                .getBoolean(LauncherSettings.KEY_MENU_MUSIC_MUTED, settings.menuMusicMuted);
    }

    private void saveMenuMusicMuted() {
        if (settings == null) {
            return;
        }
        getSharedPreferences(LauncherSettings.PREFS, MODE_PRIVATE)
                .edit()
                .putBoolean(LauncherSettings.KEY_MENU_MUSIC_MUTED, settings.menuMusicMuted)
                .apply();
    }

    private void updateMuteMusicButton() {
        if (muteMusicButton == null || settings == null) {
            return;
        }
        if (settings.menuMusicMuted) {
            muteMusicButton.setColorFilter(0xFFFF3B30);
            muteMusicButton.setContentDescription(tr("Music track muted", "Música silenciada"));
        } else {
            muteMusicButton.setColorFilter(0xFFFFFFFF);
            muteMusicButton.setContentDescription(tr("Mute music track", "Silenciar música"));
        }
    }

    private void showSettingsDialog() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(dp(18), dp(8), dp(18), 0);
        layout.setBackgroundColor(Color.rgb(6, 29, 18));

        EditText nameInput = textInput(settings.name);
        nameInput.setFilters(new InputFilter[]{new InputFilter.LengthFilter(11)});
        layout.addView(label(tr("Player Name:", "Nombre del jugador:")));
        layout.addView(nameInput);

        settings.networkMode = LauncherSettings.MODE_GASMOXIAN;
        layout.addView(label(tr("Mod:", "Mod:")));
        layout.addView(label("Gasmoxian"));

        Spinner touchMovement = spinner("D-Pad", "Analog Stick");
        touchMovement.setSelection("Analog Stick".equals(settings.touchControlMode) ? 1 : 0);
        layout.addView(label(tr("Touch Movement:", "Movimiento táctil:")));
        layout.addView(touchMovement);
        String[] languageCodes = {"en", "es", "it", "pt", "ar", "de", "ja"};
        String[] languageNames = {"English", "Español", "Italiano", "Português", "العربية", "Deutsch", "日本語"};
        Spinner language = new Spinner(this);
        language.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, languageNames));
        int selectedLanguage = 0;
        for (int i = 0; i < languageCodes.length; i++) if (languageCodes[i].equals(settings.language)) selectedLanguage = i;
        language.setSelection(selectedLanguage);
        layout.addView(label(tr("Application language:", "Idioma de la aplicación:")));
        layout.addView(language);
        layout.addView(label(tr("The current Gasmoxian patch supports clean NTSC-U ROMs only; PAL and NTSC-J need separate patches. Arabic and Japanese use English in-game.",
                "El parche actual de Gasmoxian solo admite ROM NTSC-U limpias; PAL y NTSC-J necesitan parches separados. Árabe y japonés usan inglés en el juego.")));

        Spinner graphicsQuality = new Spinner(this);
        String[] graphicsPresets = "es".equals(settings.language)
                ? new String[]{"Rendimiento (1x)", "Equilibrado (2x)", "Alta calidad (3x)"}
                : new String[]{"Performance (1x)", "Balanced (2x)", "High quality (3x)"};
        graphicsQuality.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, graphicsPresets));
        graphicsQuality.setSelection(Math.max(0, Math.min(2, settings.graphicsPreset)));
        layout.addView(label(tr("Graphics quality", "Calidad gráfica")));
        layout.addView(graphicsQuality);
        layout.addView(label(tr("Higher quality increases GPU and memory use. Applied on next game start.",
                "La calidad alta consume más GPU y memoria. Se aplica al iniciar el juego.")));
        layout.addView(label(tr("Detected game region", "Región detectada del juego") + ": " + gameRegionLabel()));

        CheckBox showTouch = checkBox(tr("Show touch controls", "Mostrar controles táctiles"), settings.showTouchControls);
        layout.addView(showTouch);

        Button touchLayout = new Button(this);
        touchLayout.setText(tr("Edit touch layout", "Editar diseño táctil"));
        touchLayout.setOnClickListener(view -> showTouchControlsDialog());
        layout.addView(touchLayout);

        CheckBox fastBoot = checkBox(tr("Fast Boot", "Inicio rápido"), settings.fastBoot);
        layout.addView(fastBoot);

        CheckBox fullscreen = checkBox(tr("Fullscreen", "Pantalla completa"), settings.fullscreen);
        layout.addView(fullscreen);

        settings.duckStationTarget = "embedded";
        layout.addView(label(tr("DuckStation Core:", "Núcleo DuckStation:")));
        layout.addView(label(tr("Built into this app", "Integrado en esta aplicación")));

        TextView romPath = label(selectedRomLabel());
        layout.addView(label(tr("Game ROM Path:", "Ruta de la ROM:")));
        layout.addView(romPath);
        Button browseRom = new Button(this);
        browseRom.setText(tr("Change CTR BIN/CUE", "Cambiar CTR BIN/CUE"));
        browseRom.setOnClickListener(view -> openRomPicker());
        layout.addView(browseRom);

        TextView biosPath = label(selectedBiosLabel());
        settingsBiosPathText = biosPath;
        layout.addView(label(tr("PS1 BIOS:", "BIOS de PS1:")));
        layout.addView(biosPath);
        Button browseBios = new Button(this);
        browseBios.setText(tr("Change PS1 BIOS", "Cambiar BIOS de PS1"));
        browseBios.setOnClickListener(view -> openBiosPicker());
        layout.addView(browseBios);

        Button credits = new Button(this);
        credits.setText(tr("Credits", "Créditos"));
        credits.setOnClickListener(view -> showCreditsDialog());
        layout.addView(credits);

        ScrollView scrollView = new ScrollView(this);
        scrollView.addView(layout, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));

        new AlertDialog.Builder(this)
                .setTitle(tr("Gasmoxian Options", "Opciones de Gasmoxian"))
                .setView(scrollView)
                .setPositiveButton(tr("Save and Close", "Guardar y cerrar"), (dialog, which) -> {
                    settings.name = sanitizePlayerName(nameInput.getText().toString());
                    settings.networkMode = LauncherSettings.MODE_GASMOXIAN;
                    settings.touchControlMode = touchMovement.getSelectedItemPosition() == 1 ? "Analog Stick" : "D-Pad";
                    String previousLanguage = settings.language;
                    settings.language = languageCodes[language.getSelectedItemPosition()];
                    settings.fastBoot = fastBoot.isChecked();
                    settings.fullscreen = fullscreen.isChecked();
                    settings.showTouchControls = showTouch.isChecked();
                    settings.graphicsPreset = graphicsQuality.getSelectedItemPosition();
                    settings.duckStationTarget = "embedded";
                    settings.save(this);
                    saveEmbeddedDuckStationSettings();
                    log(tr("Settings saved", "Ajustes guardados"));
                    if (!previousLanguage.equals(settings.language)) {
                        recreate();
                    }
                })
                .setNegativeButton(tr("Cancel", "Cancelar"), null)
                .setOnDismissListener(dialog -> settingsBiosPathText = null)
                .show();
    }

    private void showTouchControlsDialog() {
        TouchControlSettings originalControls = settings.touchControls.copy();
        final int[] originalLegacy = {settings.touchSizePercent, settings.touchOpacityPercent,
                settings.touchMoveOffsetX, settings.touchMoveOffsetY, settings.touchFaceOffsetX,
                settings.touchFaceOffsetY, settings.touchShoulderOffsetX, settings.touchShoulderOffsetY,
                settings.touchCenterOffsetX, settings.touchCenterOffsetY};
        Runnable restoreOriginal = () -> {
            settings.touchControls.copyFrom(originalControls);
            settings.touchSizePercent = originalLegacy[0]; settings.touchOpacityPercent = originalLegacy[1];
            settings.touchMoveOffsetX = originalLegacy[2]; settings.touchMoveOffsetY = originalLegacy[3];
            settings.touchFaceOffsetX = originalLegacy[4]; settings.touchFaceOffsetY = originalLegacy[5];
            settings.touchShoulderOffsetX = originalLegacy[6]; settings.touchShoulderOffsetY = originalLegacy[7];
            settings.touchCenterOffsetX = originalLegacy[8]; settings.touchCenterOffsetY = originalLegacy[9];
        };
        FrameLayout content = new FrameLayout(this);
        content.setBackgroundColor(Color.rgb(6, 29, 18));
        TouchLayoutEditorView editor = new TouchLayoutEditorView(this, settings);
        content.addView(editor, new FrameLayout.LayoutParams(-1, -1));

        LinearLayout toolbar = new LinearLayout(this);
        toolbar.setOrientation(LinearLayout.HORIZONTAL);
        toolbar.setGravity(Gravity.CENTER_VERTICAL);
        toolbar.setPadding(dp(2), dp(2), dp(2), dp(2));
        toolbar.setBackgroundColor(Color.argb(220, 4, 21, 13));
        TextView title = label(tr("Tap", "Tocá"));
        title.setTextColor(Color.WHITE);
        title.setTextSize(10);
        toolbar.addView(title, new LinearLayout.LayoutParams(dp(36), ViewGroup.LayoutParams.WRAP_CONTENT));
        Button reset = new Button(this);
        reset.setText("↺");
        reset.setContentDescription(tr("Reset layout", "Restablecer diseño"));
        reset.setTextSize(16);
        reset.setMinWidth(0); reset.setPadding(0, 0, 0, 0);
        toolbar.addView(reset, new LinearLayout.LayoutParams(dp(32), dp(40)));
        Button cancel = new Button(this);
        cancel.setText("×");
        cancel.setContentDescription(tr("Cancel", "Cancelar"));
        cancel.setTextSize(18);
        cancel.setMinWidth(0); cancel.setPadding(0, 0, 0, 0);
        toolbar.addView(cancel, new LinearLayout.LayoutParams(dp(32), dp(40)));
        Button save = new Button(this);
        save.setText("✓");
        save.setContentDescription(tr("Save", "Guardar"));
        save.setTextSize(16);
        save.setMinWidth(0); save.setPadding(0, 0, 0, 0);
        toolbar.addView(save, new LinearLayout.LayoutParams(dp(32), dp(40)));
        FrameLayout.LayoutParams toolbarParams = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        content.addView(toolbar, toolbarParams);

        int previousOrientation = getRequestedOrientation();
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        Dialog editorDialog = new Dialog(this);
        editorDialog.setContentView(content);
        editorDialog.setCancelable(true);
        editorDialog.setCanceledOnTouchOutside(false);
        editorDialog.setOnCancelListener(dialog -> restoreOriginal.run());
        editorDialog.setOnDismissListener(dialog -> setRequestedOrientation(previousOrientation));
        editor.setOnControlSelectedListener(controlId -> showTouchControlPropertiesDialog(editor, controlId));
        reset.setOnClickListener(view -> {
            settings.touchControls.reset();
            settings.touchMoveOffsetX = settings.touchMoveOffsetY = 0;
            settings.touchFaceOffsetX = settings.touchFaceOffsetY = 0;
            settings.touchShoulderOffsetX = settings.touchShoulderOffsetY = 0;
            settings.touchCenterOffsetX = settings.touchCenterOffsetY = 0;
            settings.touchSizePercent = 100;
            settings.touchOpacityPercent = 78;
            editor.invalidate();
        });
        cancel.setOnClickListener(view -> {
            restoreOriginal.run();
            editorDialog.dismiss();
        });
        save.setOnClickListener(view -> {
            settings.save(this);
            saveEmbeddedDuckStationSettings();
            Toast.makeText(this, tr("Touch layout saved", "Diseño táctil guardado"), Toast.LENGTH_SHORT).show();
            editorDialog.dismiss();
        });
        editorDialog.show();
        Window window = editorDialog.getWindow();
        if (window != null) {
            window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT);
            window.setBackgroundDrawable(new ColorDrawable(Color.rgb(6, 29, 18)));
            window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
            window.getDecorView().setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        }
    }

    private void showTouchControlPropertiesDialog(TouchLayoutEditorView editor, String controlId) {
        TouchControlSettings.Style style = settings.touchControls.get(controlId);
        TouchControlSettings.Style original = style.copy();
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setGravity(Gravity.TOP);
        page.setPadding(dp(24), dp(24), dp(24), dp(24));
        page.setBackgroundColor(Color.rgb(6, 29, 18));
        TextView title = label(tr("Control settings", "Configuración del control") + " · " + controlId);
        title.setTextSize(22);
        page.addView(title);
        page.addView(label(tr("Changes apply only to this control.", "Los cambios se aplican solo a este control.")));

        TextView sizeLabel = label(tr("Size", "Tamaño") + ": " + style.sizePercent + "%");
        page.addView(sizeLabel);
        SeekBar size = new SeekBar(this);
        size.setMax(125);
        size.setProgress(style.sizePercent - 50);
        page.addView(size);
        size.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                style.sizePercent = progress + 50;
                sizeLabel.setText(tr("Size", "Tamaño") + ": " + style.sizePercent + "%");
                editor.invalidate();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });

        TextView opacityLabel = label(tr("Opacity", "Opacidad") + ": " + style.opacityPercent + "%");
        page.addView(opacityLabel);
        SeekBar opacity = new SeekBar(this);
        opacity.setMax(90);
        opacity.setProgress(style.opacityPercent - 10);
        page.addView(opacity);
        opacity.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                style.opacityPercent = progress + 10;
                opacityLabel.setText(tr("Opacity", "Opacidad") + ": " + style.opacityPercent + "%");
                editor.invalidate();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });

        TextView horizontalLabel = label(tr("Horizontal position", "Posición horizontal") + ": " + style.offsetX);
        page.addView(horizontalLabel);
        SeekBar horizontal = new SeekBar(this);
        horizontal.setMax(90);
        horizontal.setProgress(style.offsetX + 45);
        page.addView(horizontal);
        horizontal.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                style.offsetX = progress - 45;
                horizontalLabel.setText(tr("Horizontal position", "Posición horizontal") + ": " + style.offsetX);
                editor.invalidate();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });

        TextView verticalLabel = label(tr("Vertical position", "Posición vertical") + ": " + style.offsetY);
        page.addView(verticalLabel);
        SeekBar vertical = new SeekBar(this);
        vertical.setMax(90);
        vertical.setProgress(style.offsetY + 45);
        page.addView(vertical);
        vertical.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                style.offsetY = progress - 45;
                verticalLabel.setText(tr("Vertical position", "Posición vertical") + ": " + style.offsetY);
                editor.invalidate();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });

        LinearLayout actions = new LinearLayout(this);
        actions.setOrientation(LinearLayout.HORIZONTAL);
        page.addView(actions);
        Button back = new Button(this);
        back.setText(tr("Back", "Volver"));
        actions.addView(back, new LinearLayout.LayoutParams(0, -2, 1f));
        Button save = new Button(this);
        save.setText(tr("Apply", "Aplicar"));
        actions.addView(save, new LinearLayout.LayoutParams(0, -2, 1f));

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.addView(page, new ScrollView.LayoutParams(-1, -2));
        Dialog properties = new Dialog(this);
        properties.setContentView(scroll);
        properties.setCancelable(true);
        properties.setOnCancelListener(dialog -> { copyTouchStyle(style, original); editor.invalidate(); });
        properties.setOnDismissListener(dialog -> { });
        back.setOnClickListener(view -> {
            copyTouchStyle(style, original);
            editor.invalidate();
            properties.dismiss();
        });
        save.setOnClickListener(view -> {
            editor.invalidate();
            properties.dismiss();
        });
        properties.show();
        Window window = properties.getWindow();
        if (window != null) {
            window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.MATCH_PARENT);
            window.setBackgroundDrawable(new ColorDrawable(Color.rgb(6, 29, 18)));
            window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
            window.getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN
                    | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        }
    }

    private void copyTouchStyle(TouchControlSettings.Style target, TouchControlSettings.Style source) {
        target.sizePercent = source.sizePercent;
        target.opacityPercent = source.opacityPercent;
        target.offsetX = source.offsetX;
        target.offsetY = source.offsetY;
    }

    private void showPrivateServerDialog() {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(dp(18), dp(8), dp(18), 0);
        layout.setBackgroundColor(Color.rgb(6, 29, 18));

        EditText endpointInput = textInput(privateServerEndpointLabel());
        endpointInput.setHint("192.168.1.50:64001");
        endpointInput.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        settings.networkMode = LauncherSettings.MODE_GASMOXIAN;
        layout.addView(label(tr("Current mod: Gasmoxian", "Mod actual: Gasmoxian")));
        layout.addView(label(tr("Private server IP/host and port:", "IP/dirección y puerto del servidor privado:")));
        layout.addView(endpointInput);

        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle(tr("Private Server", "Servidor privado"))
                .setView(layout)
                .setPositiveButton(tr("Save", "Guardar"), (dlg, which) -> savePrivateServerEndpoint(endpointInput.getText().toString()))
                .setNeutralButton(tr("Clear", "Borrar"), null)
                .setNegativeButton(tr("Cancel", "Cancelar"), null)
                .show();
        dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener(view -> endpointInput.setText(""));
    }

    private String privateServerEndpointLabel() {
        if (settings.privateServerHost == null || settings.privateServerHost.trim().isEmpty()) {
            return "";
        }
        return settings.privateServerHost + ":" + (settings.privateServerPort <= 0 ? 64001 : settings.privateServerPort);
    }

    private void savePrivateServerEndpoint(String endpoint) {
        String trimmed = endpoint == null ? "" : endpoint.trim();
        if (trimmed.isEmpty()) {
            settings.privateServerHost = "";
            settings.privateServerPort = 64001;
            settings.save(this);
            saveEmbeddedDuckStationSettings();
            log("Private server cleared");
            return;
        }

        int port = 64001;
        String host = trimmed;
        int lastColon = trimmed.lastIndexOf(':');
        if (lastColon > 0 && lastColon < trimmed.length() - 1 && trimmed.indexOf(']') < lastColon) {
            host = trimmed.substring(0, lastColon).trim();
            try {
                port = Integer.parseInt(trimmed.substring(lastColon + 1).trim());
            } catch (NumberFormatException exception) {
                showStartError("Private Server", "Port must be a number from 1 to 65535.");
                return;
            }
        }
        if (host.startsWith("[") && host.endsWith("]")) {
            host = host.substring(1, host.length() - 1);
        }
        if (host.isEmpty() || port <= 0 || port > 65535) {
            showStartError("Private Server", "Enter a valid IP/host. Port must be 1 to 65535.");
            return;
        }

        settings.privateServerHost = host;
        settings.privateServerPort = port;
        settings.save(this);
        saveEmbeddedDuckStationSettings();
        log("Private server saved: " + settings.privateServerHost + ":" + settings.privateServerPort);
    }

    private void showCreditsDialog() {
        TextView credits = new TextView(this);
        credits.setTextColor(Color.WHITE);
        credits.setBackgroundColor(Color.rgb(6, 29, 18));
        credits.setTextSize(15);
        credits.setPadding(dp(18), dp(12), dp(18), dp(12));
        credits.setText(
                "Gasmoxian\n"
                        + "kkv0n\n"
                        + "Penta3\n"
                        + "Anzu\n"
                        + "Anfrost\n\n"
                        + "Creator of this whole launcher for Android\n"
                        + "BannedPenta AKA Jan Michael 🇵🇷\n\n"
                        + "I ported this with an AI (Codex GPT 5.5). The people listed above me are the real MVPs and GOATs for creating the actual Gasmoxian project. AI cannot do that by itself.\n\n"
                        + "The track heard in this UI was also made by me, BannedPenta.");

        ScrollView scrollView = new ScrollView(this);
        scrollView.setBackgroundColor(Color.rgb(6, 29, 18));
        scrollView.addView(credits, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));

        new AlertDialog.Builder(this)
                .setTitle(tr("Credits", "Créditos"))
                .setView(scrollView)
                .setPositiveButton(tr("Close", "Cerrar"), null)
                .show();
    }

    private TextView label(String text) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setTextColor(Color.WHITE);
        view.setPadding(0, dp(8), 0, dp(4));
        return view;
    }

    private EditText textInput(String value) {
        EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setInputType(InputType.TYPE_CLASS_TEXT);
        input.setText(value == null ? "" : value);
        input.setTextColor(Color.WHITE);
        input.setHintTextColor(Color.rgb(150, 190, 165));
        return input;
    }

    private Spinner spinner(String... values) {
        Spinner spinner = new Spinner(this);
        ArrayAdapter<String> adapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, values);
        spinner.setAdapter(adapter);
        return spinner;
    }

    private CheckBox checkBox(String text, boolean checked) {
        CheckBox box = new CheckBox(this);
        box.setText(text);
        box.setChecked(checked);
        return box;
    }

    private void openRomPicker() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        intent.putExtra(Intent.EXTRA_TITLE, "Select CTR .bin or .cue");
        intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{
                "application/octet-stream",
                "application/x-cue",
                "application/x-cd-image",
                "application/bin",
                "text/plain"
        });
        startActivityForResult(intent, PICK_ROM);
    }

    private void openBiosPicker() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("*/*");
        intent.putExtra(Intent.EXTRA_TITLE, "Select PS1 BIOS .bin");
        intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{
                "application/octet-stream",
                "application/bin"
        });
        startActivityForResult(intent, PICK_BIOS);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == PICK_ROM && resultCode == RESULT_OK && data != null && data.getData() != null) {
            try {
                Uri gameUri = resolvePatchableRomUri(data.getData());
                validateCtrDisc(gameUri);
                String romSignature = romSignature(data.getData(), gameUri);
                boolean sameRom = romSignature.equals(settings.gameRomSignature) && hasCtrBackup();
                if (!sameRom) {
                    deleteCtrBackup();
                    backupCtrDiscForPatching(data.getData(), gameUri);
                    deletePatchedRoms();
                } else {
                    log("Same CTR disc selected; keeping existing backup and patched images");
                }
                settings.gameRomUri = data.getData();
                settings.gameRomName = queryDisplayName(settings.gameRomUri);
                settings.gameRomSignature = romSignature;
                try {
                    getContentResolver().takePersistableUriPermission(settings.gameRomUri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
                } catch (SecurityException ignored) {
                }
                settings.save(this);
                Toast.makeText(this, "CTR disc accepted", Toast.LENGTH_SHORT).show();
                log("CTR ROM selected: " + selectedRomLabel());
            } catch (Exception exception) {
                showStartError("CTR ROM Not Accepted", exception.getMessage());
            }
        } else if (requestCode == PICK_BIOS && resultCode == RESULT_OK && data != null && data.getData() != null) {
            try {
                File bios = copyUriToInternalFile(data.getData(), "ps1_bios.bin");
                validatePs1Bios(bios);
                settings.biosPath = bios.getAbsolutePath();
                settings.biosName = queryDisplayName(data.getData());
                settings.save(this);
                saveEmbeddedDuckStationBios(settings.biosPath);
                if (settingsBiosPathText != null) {
                    settingsBiosPathText.setText(selectedBiosLabel());
                }
                Toast.makeText(this, "PS1 BIOS accepted", Toast.LENGTH_SHORT).show();
                log("PS1 BIOS selected: " + selectedBiosLabel());
            } catch (Exception exception) {
                showStartError("BIOS Not Accepted", exception.getMessage());
            }
        }
    }

    private void launchGame() {
        launchGame(false);
    }

    private void launchGame(boolean updateAccepted) {
        executor.execute(() -> {
            if (settings.gameRomUri == null) {
                showStartError("CTR ROM Required", "Select your Crash Team Racing .bin or .cue in Options before pressing Start.");
                return;
            }

            if (settings.biosPath == null || settings.biosPath.isEmpty() || !new File(settings.biosPath).exists()) {
                showStartError("PS1 BIOS Required", "Select your own dumped PS1 BIOS file in Options before pressing Start.");
                return;
            }

            try {
                if (!hasCtrBackup()) {
                    validateCtrDisc(resolvePatchableRomUri(settings.gameRomUri));
                    settings.save(this);
                } else if (!settings.gameRegionDetected) {
                    File backupBin = new File(new File(getFilesDir(), "ctr_backup"), "CTR.bin");
                    updateGameRegion(scanFile(backupBin, CTR_SCAN_LIMIT));
                    settings.save(this);
                }
                requireSupportedGasmoxianRegion();
                validatePs1Bios(new File(settings.biosPath));
            } catch (Exception exception) {
                showStartError("Selected Files Not Accepted", exception.getMessage());
                return;
            }

            try {
                OnlineCtrUpdater.UpdateInfo updateInfo = updater.checkForUpdate(settings);
                boolean skipUpdate = skipNextUpdateDownload;
                skipNextUpdateDownload = false;
                if (updateInfo.available && !updateAccepted) {
                    promptForUpdate(updateInfo);
                    return;
                }
                if (updateInfo.available && !skipUpdate) {
                    updater.checkAndDownload(settings);
                } else if (updateInfo.available) {
                    log("Skipped " + updateInfo.label + " update");
                } else {
                    log("No " + updateInfo.label + " updates found...");
                }
            } catch (Exception exception) {
                log("Error checking for updates: " + exception.getMessage(), true);
            }

            try {
                updater.ensurePatchFile(settings);
            } catch (Exception exception) {
                log("Error downloading patch: " + exception.getMessage(), true);
                return;
            }

            File patchedFile = updater.expectedPatchedFile(settings);
            cleanupLargeAppData(patchedFile);
            String patchKey = buildPatchKey(settings, patchedFile);
            if (!isPatchedImageCurrent(patchedFile, patchKey)) {
                File patchFile = updater.expectedPatchFile(settings);
                if (patchedFile.exists()) {
                    log("Patched image is from a different ROM/mod/patch; rebuilding " + patchedFile.getName());
                } else {
                    log("Patched game not found...");
                }
                if (!patchGame(patchFile, patchedFile, patchKey)) {
                    return;
                }
            } else {
                log("Using existing patched image for " + networkModeLabel());
            }
            cleanupLargeAppData(patchedFile);

            log("Launching embedded DuckStation...");
            launchDuckStation(patchedFile);
        });
    }

    private void promptForUpdate(OnlineCtrUpdater.UpdateInfo updateInfo) {
        runOnUiThread(() -> {
            AlertDialog.Builder builder = new AlertDialog.Builder(this)
                    .setTitle(updateInfo.label + (updateInfo.mandatory ? " Update Required" : " Update Available"))
                    .setMessage("Local version: " + updateInfo.localVersion + "\nOnline version: " + updateInfo.currentVersion
                            + (updateInfo.mandatory
                            ? "\n\nThis protocol update is required to connect to current Gasmoxian servers. The old patch cannot be used online."
                            : "\n\nDownload this update before patching?"))
                    .setPositiveButton("Update", (dialog, which) -> launchGame(true));
            if (!updateInfo.mandatory) {
                builder.setNegativeButton("Skip", (dialog, which) -> {
                    skipNextUpdateDownload = true;
                    launchGame(true);
                });
            }
            builder.show();
        });
    }

    private boolean patchGame(File patchFile, File patchedFile, String patchKey) {
        if (!Patch.isSoLoaded()) {
            log("Android xdelta library failed to load", true);
            return false;
        }
        if (!patchFile.exists()) {
            log("xdelta patch not found: " + patchFile.getAbsolutePath(), true);
            return false;
        }

        try {
            log("Patching game...");
            int result = applyPatchToTemporaryOutput(patchFile, patchedFile);
            if (result != 0 && settings.gameRomUri != null) {
                log("Patch failed once; refreshing internal CTR backup and retrying");
                deleteCtrBackup();
                Uri patchableUri = resolvePatchableRomUri(settings.gameRomUri);
                backupCtrDiscForPatching(settings.gameRomUri, patchableUri);
                settings.gameRomSignature = romSignature(settings.gameRomUri, patchableUri);
                settings.save(this);
                result = applyPatchToTemporaryOutput(patchFile, patchedFile);
            }

            if (result == 0 && patchedFile.exists()) {
                writePatchMarker(patchedFile, patchKey);
                log("Game patched successfully");
                return true;
            }

            log("Error patching the game. xdelta result: " + result, true);
            showStartError("Patch Failed",
                    "The selected CTR disc was accepted, but the Gasmoxian patch did not apply to it.\n\n"
                            + "Select a clean CTR BIN/CUE, then press Start again.");
            return false;
        } catch (Exception exception) {
            log("Error patching the game: " + exception.getMessage(), true);
            showStartError("CTR ROM Error", exception.getMessage());
            return false;
        }
    }

    private int applyPatchToTemporaryOutput(File patchFile, File patchedFile) throws Exception {
        File sourceRom = importRomForPatching();
        File tempFile = new File(patchedFile.getParentFile(), patchedFile.getName() + ".tmp");
        if (tempFile.exists() && !tempFile.delete()) {
            throw new IllegalStateException("Could not clear old temporary patch file");
        }
        int result = Patch.applyPatch(patchFile.getAbsolutePath(), sourceRom.getAbsolutePath(), tempFile.getAbsolutePath());
        if (result != 0 || !tempFile.exists()) {
            if (tempFile.exists()) {
                tempFile.delete();
            }
            return result;
        }
        if (patchedFile.exists() && !patchedFile.delete()) {
            throw new IllegalStateException("Could not replace old patched ROM");
        }
        if (!tempFile.renameTo(patchedFile)) {
            throw new IllegalStateException("Could not move patched ROM into place");
        }
        return 0;
    }

    private String buildPatchKey(LauncherSettings settings, File patchedFile) {
        File patchFile = updater.expectedPatchFile(settings);
        return "mode=" + settings.networkMode
                + ";fps=" + settings.frameRate
                + ";rom=" + (settings.gameRomSignature == null ? "" : settings.gameRomSignature)
                + ";patch=" + patchFile.getName()
                + ";patchSize=" + (patchFile.exists() ? patchFile.length() : -1)
                + ";patchTime=" + (patchFile.exists() ? patchFile.lastModified() : -1)
                + ";out=" + patchedFile.getName();
    }

    private boolean isPatchedImageCurrent(File patchedFile, String patchKey) {
        if (!patchedFile.exists() || patchedFile.length() < MIN_PS1_DISC_SIZE) {
            return false;
        }
        File marker = patchMarkerFile(patchedFile);
        if (!marker.exists()) {
            return false;
        }
        try {
            return patchKey.equals(new String(java.nio.file.Files.readAllBytes(marker.toPath()), StandardCharsets.UTF_8));
        } catch (Exception ignored) {
            return false;
        }
    }

    private void writePatchMarker(File patchedFile, String patchKey) throws Exception {
        writeTextFile(patchMarkerFile(patchedFile), patchKey);
    }

    private File patchMarkerFile(File patchedFile) {
        return new File(patchedFile.getParentFile(), patchedFile.getName() + ".patchmeta");
    }

    private File copyUriToInternalFile(Uri uri, String fileName) throws Exception {
        File output = new File(getFilesDir(), fileName);
        copyUriToFile(uri, output);
        return output;
    }

    private void copyUriToFile(Uri uri, File output) throws Exception {
        File parent = output.getParentFile();
        if (parent != null && !parent.exists() && !parent.mkdirs()) {
            throw new IllegalStateException("Unable to create " + parent.getAbsolutePath());
        }
        try (InputStream in = getContentResolver().openInputStream(uri);
             FileOutputStream out = new FileOutputStream(output)) {
            if (in == null) {
                throw new IllegalStateException("Unable to open selected file");
            }

            byte[] buffer = new byte[1024 * 1024];
            int read;
            while ((read = in.read(buffer)) != -1) {
                out.write(buffer, 0, read);
            }
        }
    }

    private File importRomForPatching() throws Exception {
        File backupBin = new File(new File(getFilesDir(), "ctr_backup"), "CTR.bin");
        if (hasCtrBackup()) {
            log("Using backed up CTR BIN for patching");
            return backupBin;
        }

        Uri sourceUri = resolvePatchableRomUri(settings.gameRomUri);
        validateCtrDisc(sourceUri);
        return backupCtrDiscForPatching(settings.gameRomUri, sourceUri);
    }

    private File backupCtrDiscForPatching(Uri selectedUri, Uri binUri) throws Exception {
        File backupDir = new File(getFilesDir(), "ctr_backup");
        if (!backupDir.exists() && !backupDir.mkdirs()) {
            throw new IllegalStateException("Unable to create CTR backup folder");
        }

        File backupBin = new File(backupDir, "CTR.bin");
        copyUriToFile(binUri, backupBin);
        log("Original CTR BIN backed up: " + backupBin.getAbsolutePath());

        String selectedName = queryDisplayName(selectedUri);
        if (hasExtension(selectedName, ".cue")) {
            backupCueFile(selectedUri, new File(backupDir, "CTR.cue"));
        } else {
            backupSiblingCueIfAvailable(selectedUri, selectedName, backupDir);
        }
        return backupBin;
    }

    private String romSignature(Uri selectedUri, Uri binUri) {
        String selectedName = queryDisplayName(selectedUri);
        String binName = queryDisplayName(binUri);
        long binSize = queryFileSize(binUri);
        return "selected=" + selectedName
                + ";bin=" + binName
                + ";size=" + binSize
                + ";uri=" + selectedUri;
    }

    private void backupCueFile(Uri cueUri, File outputCue) throws Exception {
        String cueText = readSmallTextFile(cueUri);
        Matcher matcher = CUE_FILE_PATTERN.matcher(cueText);
        if (matcher.find()) {
            cueText = matcher.replaceFirst("FILE \"CTR.bin\" BINARY");
        }
        writeTextFile(outputCue, cueText);
        log("Original CTR CUE backed up: " + outputCue.getAbsolutePath());
    }

    private void backupSiblingCueIfAvailable(Uri binUri, String binName, File backupDir) {
        if (binName == null || !hasExtension(binName, ".bin")) {
            return;
        }
        String cueName = binName.substring(0, binName.length() - 4) + ".cue";
        Uri cueUri = buildSiblingUri(binUri, cueName);
        if (cueUri == null) {
            return;
        }
        try (InputStream test = getContentResolver().openInputStream(cueUri)) {
            if (test == null) {
                return;
            }
        } catch (Exception ignored) {
            return;
        }
        try {
            backupCueFile(cueUri, new File(backupDir, "CTR.cue"));
        } catch (Exception exception) {
            log("Could not back up matching CUE: " + exception.getMessage(), true);
        }
    }

    private void deleteCtrBackup() {
        File backupDir = new File(getFilesDir(), "ctr_backup");
        deleteRecursively(backupDir);
    }

    private boolean hasCtrBackup() {
        File backupBin = new File(new File(getFilesDir(), "ctr_backup"), "CTR.bin");
        return backupBin.exists() && backupBin.length() >= MIN_PS1_DISC_SIZE;
    }

    private void validatePs1Bios(File bios) throws Exception {
        if (bios == null || !bios.exists()) {
            throw new IllegalStateException("Select a PS1 BIOS file that exists on this device.");
        }

        long size = bios.length();
        if (size < MIN_PS1_BIOS_SIZE || size > MAX_PS1_BIOS_SIZE || (size % MIN_PS1_BIOS_SIZE) != 0) {
            throw new IllegalStateException("That file does not look like a PS1 BIOS. Use a dumped PS1 BIOS such as SCPH1001, SCPH5501, SCPH5500, or SCPH5502. Most are 512 KB .bin files.");
        }

        ScanResult scan = scanFile(bios, BIOS_SCAN_LIMIT);
        if (scan.bytesRead <= 0 || scan.allSameByte || scan.uniqueByteCount < 16) {
            throw new IllegalStateException("That file was copied, but it does not look like a real BIOS dump. Pick a working PlayStation BIOS, not an empty or filler .bin.");
        }

        if (scan.containsAny(PS1_BIOS_MARKERS)) {
            log("PS1 BIOS accepted by BIOS marker check");
        } else {
            log("PS1 BIOS accepted by PS1 BIOS size/sanity check");
        }
    }

    private void validateCtrDisc(Uri binUri) throws Exception {
        String name = queryDisplayName(binUri);
        long size = queryFileSize(binUri);
        if (size > 0 && size < MIN_PS1_DISC_SIZE) {
            throw new IllegalStateException("That file is too small to be a Crash Team Racing PlayStation disc image.");
        }

        ScanResult scan = scanUri(binUri, CTR_SCAN_LIMIT);
        if (scan.bytesRead <= 0 || scan.allSameByte || scan.uniqueByteCount < 32) {
            throw new IllegalStateException("That file does not look like a real PlayStation disc image. Select a clean CTR BIN or a CUE that points to its matching BIN.");
        }

        int detectedRegion = scan.detectCtrRegion();
        if (detectedRegion != 1) {
            throw new IllegalStateException(gasmoxianRegionRequirement(detectedRegion));
        }
        updateGameRegion(scan);

        if (scan.containsAny(CTR_DISC_MARKERS)) {
            log("CTR disc accepted by CTR marker check: " + name);
        } else {
            log("PS1 disc accepted for CTR patch test: " + name);
        }
    }

    private void updateGameRegion(ScanResult scan) {
        settings.gameRegion = scan == null ? -1 : scan.detectCtrRegion();
        settings.gameRegionDetected = settings.gameRegion >= 1 && settings.gameRegion <= 3;
        if (settings.gameRegion == 1) log("Detected CTR region: NTSC-U (SCUS_944.26)");
        else if (settings.gameRegion == 2) log("Detected CTR region: PAL (SCES_021.05); current Gasmoxian patch does not support PAL", true);
        else if (settings.gameRegion == 3) log("Detected CTR region: NTSC-J (SCPS_101.18); current Gasmoxian patch does not support NTSC-J", true);
        else log("CTR region could not be identified safely; current Gasmoxian patch requires NTSC-U", true);
    }

    private void requireSupportedGasmoxianRegion() {
        if (!settings.gameRegionDetected || settings.gameRegion != 1) {
            throw new IllegalStateException(gasmoxianRegionRequirement(settings.gameRegion));
        }
    }

    private String gasmoxianRegionRequirement(int region) {
        if (region == 2) {
            return "The current Gasmoxian xdelta patch targets a clean NTSC-U CTR ROM (SCUS_944.26). PAL ROMs need a separate verified patch and are not supported by this build.";
        }
        if (region == 3) {
            return "The current Gasmoxian xdelta patch targets a clean NTSC-U CTR ROM (SCUS_944.26). NTSC-J ROMs need a separate verified patch and are not supported by this build.";
        }
        return "The current Gasmoxian xdelta patch requires a clean, identifiable NTSC-U CTR ROM (SCUS_944.26). The selected disc region could not be verified.";
    }

    private Uri resolvePatchableRomUri(Uri uri) throws Exception {
        String name = queryDisplayName(uri);
        if (hasExtension(name, ".bin")) {
            log("Using selected BIN: " + name);
            return uri;
        }

        if (!hasExtension(name, ".cue")) {
            throw new IllegalStateException("Select a CTR .bin file or its matching .cue file");
        }

        String cueText = readSmallTextFile(uri);
        Matcher matcher = CUE_FILE_PATTERN.matcher(cueText);
        if (!matcher.find()) {
            throw new IllegalStateException("Cue file does not reference a BIN track");
        }

        String binName = matcher.group(1);
        Uri binUri = buildSiblingUri(uri, binName);
        if (binUri == null) {
            throw new IllegalStateException("Cue references " + binName + ". Android could not access that sibling file; select the BIN directly");
        }

        try (InputStream test = getContentResolver().openInputStream(binUri)) {
            if (test == null) {
                throw new IllegalStateException("Cue references " + binName + ", but the BIN could not be opened; select the BIN directly");
            }
        }

        log("Cue resolved to BIN: " + binName);
        return binUri;
    }

    private Uri buildSiblingUri(Uri uri, String siblingName) {
        if (!DocumentsContract.isDocumentUri(this, uri)) {
            return null;
        }

        String documentId = DocumentsContract.getDocumentId(uri);
        int slash = documentId.lastIndexOf('/');
        int colon = documentId.lastIndexOf(':');
        int separator = Math.max(slash, colon);
        if (separator < 0) {
            return null;
        }

        String siblingDocumentId = documentId.substring(0, separator + 1) + siblingName;
        return DocumentsContract.buildDocumentUri(uri.getAuthority(), siblingDocumentId);
    }

    private String readSmallTextFile(Uri uri) throws Exception {
        try (InputStream in = getContentResolver().openInputStream(uri)) {
            if (in == null) {
                throw new IllegalStateException("Unable to open cue file");
            }

            byte[] buffer = new byte[64 * 1024];
            int read = in.read(buffer);
            if (read <= 0) {
                return "";
            }
            return new String(buffer, 0, read, StandardCharsets.UTF_8);
        }
    }

    private boolean hasExtension(String name, String extension) {
        return name != null && name.toLowerCase(Locale.US).endsWith(extension);
    }

    private long queryFileSize(Uri uri) {
        try (Cursor cursor = getContentResolver().query(uri, new String[]{OpenableColumns.SIZE}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int index = cursor.getColumnIndex(OpenableColumns.SIZE);
                if (index >= 0 && !cursor.isNull(index)) {
                    return cursor.getLong(index);
                }
            }
        } catch (Exception ignored) {
        }
        return -1;
    }

    private ScanResult scanFile(File file, int maxBytes) throws Exception {
        try (InputStream in = new java.io.FileInputStream(file)) {
            return scanStream(in, maxBytes);
        }
    }

    private ScanResult scanUri(Uri uri, int maxBytes) throws Exception {
        try (InputStream in = getContentResolver().openInputStream(uri)) {
            if (in == null) {
                throw new IllegalStateException("Unable to open selected file");
            }
            return scanStream(in, maxBytes);
        }
    }

    private ScanResult scanStream(InputStream in, int maxBytes) throws Exception {
        byte[] buffer = new byte[1024 * 1024];
        String[] markers = new String[PS1_BIOS_MARKERS.length + CTR_DISC_MARKERS.length];
        System.arraycopy(PS1_BIOS_MARKERS, 0, markers, 0, PS1_BIOS_MARKERS.length);
        System.arraycopy(CTR_DISC_MARKERS, 0, markers, PS1_BIOS_MARKERS.length, CTR_DISC_MARKERS.length);
        int maxMarkerLength = 1;
        for (String marker : markers) maxMarkerLength = Math.max(maxMarkerLength, marker.length());
        Set<String> foundMarkers = new HashSet<>();
        String markerTail = "";
        boolean[] seenBytes = new boolean[256];
        int first = -1;
        boolean allSame = true;
        int total = 0;
        int uniqueByteCount = 0;
        while (total < maxBytes) {
            int toRead = Math.min(buffer.length, maxBytes - total);
            int read = in.read(buffer, 0, toRead);
            if (read == -1) {
                break;
            }
            StringBuilder chunkAscii = new StringBuilder(read);
            for (int i = 0; i < read; i++) {
                int value = buffer[i] & 0xFF;
                if (first < 0) {
                    first = value;
                } else if (value != first) {
                    allSame = false;
                }
                if (!seenBytes[value]) {
                    seenBytes[value] = true;
                    uniqueByteCount++;
                }
                if (value >= 32 && value <= 126) {
                    chunkAscii.append((char) value);
                } else {
                    chunkAscii.append(' ');
                }
            }
            String combined = markerTail + chunkAscii;
            String lower = combined.toLowerCase(Locale.US);
            for (String marker : markers) {
                String normalized = marker.toLowerCase(Locale.US);
                if (!foundMarkers.contains(normalized) && lower.contains(normalized)) {
                    foundMarkers.add(normalized);
                }
            }
            int keep = Math.max(0, maxMarkerLength - 1);
            markerTail = combined.substring(Math.max(0, combined.length() - keep));
            total += read;
        }
        return new ScanResult(total, first >= 0 && allSame, uniqueByteCount, foundMarkers);
    }

    private static final class ScanResult {
        final int bytesRead;
        final boolean allSameByte;
        final int uniqueByteCount;
        final Set<String> foundMarkers;

        ScanResult(int bytesRead, boolean allSameByte, int uniqueByteCount, Set<String> foundMarkers) {
            this.bytesRead = bytesRead;
            this.allSameByte = allSameByte;
            this.uniqueByteCount = uniqueByteCount;
            this.foundMarkers = foundMarkers == null ? new HashSet<>() : new HashSet<>(foundMarkers);
        }

        boolean containsAny(String[] markers) {
            for (String marker : markers) {
                if (foundMarkers.contains(marker.toLowerCase(Locale.US))) {
                    return true;
                }
            }
            return false;
        }

        int detectCtrRegion() {
            boolean usa = foundMarkers.contains("scus_944.26");
            boolean europe = foundMarkers.contains("sces_021.05");
            boolean japan = foundMarkers.contains("scps_101.18");
            int matches = (usa ? 1 : 0) + (europe ? 1 : 0) + (japan ? 1 : 0);
            if (matches != 1) return -1;
            return usa ? 1 : europe ? 2 : 3;
        }
    }

    private String selectedRomLabel() {
        if (settings.gameRomUri == null) {
            return "No CTR ROM selected";
        }
        if (settings.gameRomName != null && !settings.gameRomName.isEmpty()) {
            return settings.gameRomName;
        }
        return settings.gameRomUri.toString();
    }

    private String gameRegionLabel() {
        if (!settings.gameRegionDetected) return tr("Not detected yet", "Todavía no detectada");
        if (settings.gameRegion == 1) return "NTSC-U / SCUS — Gasmoxian patch supported";
        if (settings.gameRegion == 2) return "PAL / SCES — unsupported by current patch";
        if (settings.gameRegion == 3) return "NTSC-J / SCPS — unsupported by current patch";
        return tr("Unknown; current patch requires NTSC-U", "Desconocida; el parche actual requiere NTSC-U");
    }

    private String selectedBiosLabel() {
        if (settings.biosPath == null || settings.biosPath.isEmpty()) {
            return "No PS1 BIOS selected";
        }
        if (settings.biosName != null && !settings.biosName.isEmpty()) {
            return settings.biosName;
        }
        return settings.biosPath;
    }

    private void saveEmbeddedDuckStationBios(String biosPath) {
        getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                .edit()
                .putString("bios_path", biosPath == null ? "" : biosPath)
                .apply();
    }

    private String sanitizePlayerName(String value) {
        String input = value == null ? "" : value.trim();
        StringBuilder output = new StringBuilder();
        for (int i = 0; i < input.length() && output.length() < 11; i++) {
            char c = input.charAt(i);
            if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
                output.append(c);
            } else if (c == '_' || c == '-') {
                output.append(c);
            }
        }
        return output.length() == 0 ? "YourName" : output.toString();
    }

    private void saveEmbeddedDuckStationSettings() {
        android.content.SharedPreferences.Editor editor = getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                .edit()
                .putString("touch_control_mode", settings.touchControlMode == null ? "D-Pad" : settings.touchControlMode)
                .putString("language", settings.language == null ? "es" : settings.language)
                .putBoolean("show_touch_controls", settings.showTouchControls)
                .putInt("touch_size_percent", settings.touchSizePercent)
                .putInt("touch_opacity_percent", settings.touchOpacityPercent)
                .putInt("touch_move_x", settings.touchMoveOffsetX)
                .putInt("touch_move_y", settings.touchMoveOffsetY)
                .putInt("touch_face_x", settings.touchFaceOffsetX)
                .putInt("touch_face_y", settings.touchFaceOffsetY)
                .putInt("touch_shoulder_x", settings.touchShoulderOffsetX)
                .putInt("touch_shoulder_y", settings.touchShoulderOffsetY)
                .putInt("touch_center_x", settings.touchCenterOffsetX)
                .putInt("touch_center_y", settings.touchCenterOffsetY)
                .putBoolean("fast_boot", settings.fastBoot)
                .putBoolean("fullscreen", settings.fullscreen)
                .putInt("graphics_preset", settings.graphicsPreset)
                .putString("player_name", sanitizePlayerName(settings.name))
                .putInt("game_region", settings.gameRegion)
                .putString("private_server_host", settings.privateServerHost == null ? "" : settings.privateServerHost)
                .putInt("private_server_port", settings.privateServerPort <= 0 ? 64001 : settings.privateServerPort)
                .putInt("network_mode", settings.networkMode);
        if (settings.touchControls != null) settings.touchControls.write(editor);
        editor.apply();
    }

    private void showStartError(String title, String message) {
        String safeTitle = title == null || title.isEmpty() ? "Start Failed" : title;
        String safeMessage = message == null || message.isEmpty() ? "The launcher could not start the game." : message;
        log(safeTitle + ": " + safeMessage.replace('\n', ' '), true);
        runOnUiThread(() -> new AlertDialog.Builder(this)
                .setTitle(safeTitle)
                .setMessage(safeMessage)
                .setPositiveButton("OK", null)
                .show());
    }

    private String queryDisplayName(Uri uri) {
        if (uri == null) {
            return "";
        }

        try (Cursor cursor = getContentResolver().query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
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
            return uri.toString();
        }
        int slash = path.lastIndexOf('/');
        return slash >= 0 ? path.substring(slash + 1) : path;
    }

    private void deletePatchedRoms() {
        File gasmoxian = new File(getFilesDir(), "CTR_Gasmoxian.bin");
        if (gasmoxian.exists()) gasmoxian.delete();
        patchMarkerFile(gasmoxian).delete();
    }

    private void cleanupLargeAppData(File keepPatchedFile) {
        File[] largeFiles = new File[]{
                new File(getFilesDir(), "CTR_Gasmoxian.bin"),
                new File(getFilesDir(), "CTR.bin")
        };
        String keepPath = keepPatchedFile == null ? "" : keepPatchedFile.getAbsolutePath();
        for (File file : largeFiles) {
            if (file.exists() && !file.getAbsolutePath().equals(keepPath) && !file.delete()) {
                log("Could not delete stale large file: " + file.getName(), true);
            }
            if (!file.getAbsolutePath().equals(keepPath)) {
                patchMarkerFile(file).delete();
            }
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
            log("Could not delete old file: " + file.getAbsolutePath(), true);
        }
    }

    private void launchDuckStation(File patchedFile) {
        runOnUiThread(() -> {
            Intent intent = new Intent(Intent.ACTION_VIEW);
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            intent.setClassName(this, "com.onlinectr.launcher.duckstation.MainActivity");
            intent.putExtra(EXTRA_DUCKSTATION_GAME_PATH, patchedFile.getAbsolutePath());
            intent.putExtra(EXTRA_DUCKSTATION_BIOS_PATH, settings.biosPath);

            try {
                pauseMenuMusic();
                saveEmbeddedDuckStationSettings();
                getSharedPreferences(DUCKSTATION_PREFS, MODE_PRIVATE)
                        .edit()
                        .putBoolean(DUCKSTATION_LAUNCH_ACTIVE, true)
                        .putBoolean(DUCKSTATION_BOOT_REACHED_GAME, false)
                        .putString(DUCKSTATION_LAST_STATUS, "Launcher requested DuckStation start for " + patchedFile.getName())
                        .apply();
                startActivity(intent);
                log("DuckStation launch requested");
                log("Mod: Gasmoxian");
                log("Player name for Gasmoxian client: " + settings.name);
                if (settings.fullscreen) log("Fullscreen requested");
                if (settings.fastBoot) log("Fast boot requested");
                log("Android Gasmoxian client service will attach after DuckStation boots.");
                log("If the game still asks for the Windows client, export the log so the Android client state can be checked.", true);
            } catch (Exception exception) {
                log("Embedded DuckStation launch failed: " + exception.getMessage(), true);
                showStartError("DuckStation Launch Failed", exception.getMessage());
            }
        });
    }

    private String networkModeLabel() {
        return "Gasmoxian";
    }

    private void log(String text) {
        log(text, false);
    }

    private void log(String text, boolean error) {
        String prefix = error ? "[!] " : "";
        String line = prefix + text + "\n";
        CrashReporter.appendLog(this, line);
        runOnUiThread(() -> {
            if (logsText == null) {
                return;
            }
            String current = logsText.getText().toString().replace(line, "");
            logsText.setText(current + line);
        });
    }

    private void restorePersistentLog() {
        String savedLog = CrashReporter.readLog(this);
        if (!savedLog.isEmpty() && logsText != null) {
            logsText.setText(savedLog);
        }
    }

    private void copyLogToClipboard() {
        ClipboardManager clipboard = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        if (clipboard == null) {
            Toast.makeText(this, "Clipboard unavailable", Toast.LENGTH_SHORT).show();
            return;
        }
        String logText = CrashReporter.readLog(this);
        if (logText.isEmpty() && logsText != null) {
            logText = logsText.getText().toString();
        }
        clipboard.setPrimaryClip(ClipData.newPlainText("Gasmoxian log", logText));
        Toast.makeText(this, "Log copied", Toast.LENGTH_SHORT).show();
    }

    private void exportLogToStorage() {
        String logText = CrashReporter.readLog(this);
        if (logText.isEmpty() && logsText != null) {
            logText = logsText.getText().toString();
        }
        if (logText.isEmpty()) {
            Toast.makeText(this, "Log is empty", Toast.LENGTH_SHORT).show();
            return;
        }

        try {
            String location = exportLogToDownloads(logText);
            Toast.makeText(this, "Log exported to " + location, Toast.LENGTH_LONG).show();
        } catch (Exception exception) {
            log("Downloads export failed: " + exception.getMessage(), true);
            Toast.makeText(this, "Export failed: " + exception.getMessage(), Toast.LENGTH_LONG).show();
        }
    }

    private String exportLogToDownloads(String logText) throws Exception {
        String fileName = "Gasmoxian-log.txt";
        if (Build.VERSION.SDK_INT >= 29) {
            Uri uri = findOrCreateDownloadsLog(fileName);
            if (uri == null) {
                throw new IllegalStateException("Could not create Downloads file");
            }

            try (OutputStream stream = getContentResolver().openOutputStream(uri, "wt")) {
                if (stream == null) {
                    throw new IllegalStateException("Could not open Downloads file");
                }
                stream.write(logText.getBytes(StandardCharsets.UTF_8));
            }
            return "Downloads/" + fileName;
        }

        File target = new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), fileName);
        writeTextFile(target, logText);
        return target.getAbsolutePath();
    }

    private Uri findOrCreateDownloadsLog(String fileName) {
        Uri collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI;
        Uri exactMatch = null;
        String[] projection = new String[]{MediaStore.Downloads._ID, MediaStore.Downloads.DISPLAY_NAME};
        String selection = MediaStore.Downloads.DISPLAY_NAME + " LIKE ? OR " + MediaStore.Downloads.DISPLAY_NAME + " LIKE ?";
        String[] args = new String[]{"Gasmoxian-log%", "Gasmoxian-log%"};

        try (Cursor cursor = getContentResolver().query(collection, projection, selection, args, null)) {
            while (cursor != null && cursor.moveToNext()) {
                long id = cursor.getLong(0);
                String displayName = cursor.getString(1);
                Uri uri = Uri.withAppendedPath(collection, String.valueOf(id));
                if (fileName.equals(displayName) && exactMatch == null) {
                    exactMatch = uri;
                } else {
                    try {
                        getContentResolver().delete(uri, null, null);
                    } catch (Exception ignored) {
                    }
                }
            }
        } catch (Exception ignored) {
        }

        if (exactMatch != null) {
            return exactMatch;
        }

        ContentValues values = new ContentValues();
        values.put(MediaStore.Downloads.DISPLAY_NAME, fileName);
        values.put(MediaStore.Downloads.MIME_TYPE, "text/plain");
        values.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
        return getContentResolver().insert(collection, values);
    }

    private void writeTextFile(File file, String text) throws Exception {
        File parent = file.getParentFile();
        if (parent != null && !parent.exists() && !parent.mkdirs()) {
            throw new IllegalStateException("Unable to create " + parent.getAbsolutePath());
        }
        try (OutputStreamWriter writer = new OutputStreamWriter(new FileOutputStream(file), StandardCharsets.UTF_8)) {
            writer.write(text == null ? "" : text);
        }
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + 0.5f);
    }

    private int responsivePadding() {
        int widthDp = (int) (screenWidthPx() / getResources().getDisplayMetrics().density);
        if (widthDp < 360) {
            return dp(10);
        }
        if (widthDp < 480) {
            return dp(14);
        }
        return dp(18);
    }

    private int responsiveButtonHeight() {
        int heightDp = (int) (screenHeightPx() / getResources().getDisplayMetrics().density);
        if (heightDp < 620) {
            return dp(58);
        }
        if (heightDp < 760) {
            return dp(68);
        }
        return dp(78);
    }

    private int screenWidthPx() {
        return getResources().getDisplayMetrics().widthPixels;
    }

    private int screenHeightPx() {
        return getResources().getDisplayMetrics().heightPixels;
    }

    private void applySystemBarPadding(View root) {
        if (Build.VERSION.SDK_INT < 20) {
            return;
        }

        root.setOnApplyWindowInsetsListener((view, insets) -> {
            int left = 0;
            int top = 0;
            int right = 0;
            int bottom = 0;

            if (Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars());
                left = bars.left;
                top = bars.top;
                right = bars.right;
                bottom = bars.bottom;
            } else {
                left = insets.getSystemWindowInsetLeft();
                top = insets.getSystemWindowInsetTop();
                right = insets.getSystemWindowInsetRight();
                bottom = insets.getSystemWindowInsetBottom();
            }

            view.setPadding(
                    rootBasePadding + left,
                    rootBasePadding + top,
                    rootBasePadding + right,
                    rootBasePadding + Math.max(bottom, dp(20)));
            return insets;
        });
        root.requestApplyInsets();
    }

    private final class UiListener implements OnlineCtrUpdater.Listener {
        @Override
        public void log(String text) {
            MainActivity.this.log(text);
        }

        @Override
        public void progress(int value) {
            runOnUiThread(() -> {
                progressBar.setVisibility(value <= 0 ? View.GONE : View.VISIBLE);
                progressBar.setProgress(value);
            });
        }
    }
}

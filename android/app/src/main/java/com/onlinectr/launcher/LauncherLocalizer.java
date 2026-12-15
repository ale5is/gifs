package com.onlinectr.launcher;

import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

/** Shared UI translations for the launcher and the embedded-game activity. */
public final class LauncherLocalizer {
    private static final String[] LANGUAGES = {"es", "it", "pt", "ar", "de", "ja"};
    private static final Map<String, String[]> TEXT = new HashMap<>();

    static {
        add("PRVT Server", "Servidor privado", "Server privato", "Servidor privado", "الخادم الخاص", "Privater Server", "プライベートサーバー");
        add("Start", "Iniciar", "Avvia", "Iniciar", "ابدأ", "Starten", "開始");
        add("Options", "Opciones", "Opzioni", "Opções", "خيارات", "Optionen", "オプション");
        add("Exit", "Salir", "Esci", "Sair", "خروج", "Beenden", "終了");
        add("Copy Log", "Copiar registro", "Copia log", "Copiar registro", "نسخ السجل", "Protokoll kopieren", "ログをコピー");
        add("Export Log", "Exportar registro", "Esporta log", "Exportar registro", "تصدير السجل", "Protokoll exportieren", "ログをエクスポート");
        add("Player Name:", "Nombre del jugador:", "Nome giocatore:", "Nome do jogador:", "اسم اللاعب:", "Spielername:", "プレイヤー名:");
        add("Mod:", "Mod:", "Mod:", "Mod:", "التعديل:", "Mod:", "Mod:");
        add("Touch movement saved", "Movimiento táctil guardado", "Movimento touch salvato", "Movimento tátil salvo", "تم حفظ حركة اللمس", "Touch-Bewegung gespeichert", "タッチ移動を保存しました");
        add("Touch Movement:", "Movimiento táctil:", "Movimento touch:", "Movimento tátil:", "حركة اللمس:", "Touch-Steuerung:", "タッチ操作:");
        add("Application language:", "Idioma de la aplicación:", "Lingua dell'app:", "Idioma do aplicativo:", "لغة التطبيق:", "App-Sprache:", "アプリの言語:");
        add("The selected language is also applied to the game. Arabic and Japanese follow the PC launcher and use English in-game.", "El idioma seleccionado también se aplica al juego. Árabe y japonés siguen el launcher de PC y usan inglés dentro del juego.", "La lingua selezionata viene applicata anche al gioco. Arabo e giapponese seguono il launcher PC e usano l'inglese nel gioco.", "O idioma selecionado também é aplicado ao jogo. Árabe e japonês seguem o launcher para PC e usam inglês no jogo.", "يتم تطبيق اللغة المحددة على اللعبة أيضًا. تتبع العربية واليابانية مشغل الكمبيوتر وتستخدمان الإنجليزية داخل اللعبة.", "Die ausgewählte Sprache wird auch im Spiel verwendet. Arabisch und Japanisch folgen dem PC-Launcher und verwenden Englisch im Spiel.", "選択した言語はゲームにも適用されます。アラビア語と日本語ではPCランチャーと同様にゲーム内で英語を使用します。");
        add("Detected game region", "Región detectada del juego", "Regione di gioco rilevata", "Região do jogo detectada", "منطقة اللعبة المكتشفة", "Erkannte Spielregion", "検出されたゲーム地域");
        add("Graphics quality", "Calidad gráfica", "Qualità grafica", "Qualidade gráfica", "جودة الرسومات", "Grafikqualität", "グラフィック品質");
        add("Higher quality increases GPU and memory use. Applied on next game start.", "Una calidad mayor aumenta el uso de GPU y memoria. Se aplica al iniciar el juego nuevamente.", "Una qualità superiore aumenta l'uso di GPU e memoria. Applicata al prossimo avvio del gioco.", "Uma qualidade maior aumenta o uso da GPU e da memória. Aplicada na próxima inicialização do jogo.", "تزيد الجودة الأعلى من استخدام وحدة الرسومات والذاكرة. تُطبق عند بدء اللعبة التالية.", "Höhere Qualität benötigt mehr GPU-Leistung und Speicher. Wird beim nächsten Spielstart angewendet.", "高品質ではGPUとメモリの使用量が増えます。次回のゲーム起動時に適用されます。");
        add("Show FPS counter", "Mostrar contador de FPS", "Mostra contatore FPS", "Mostrar contador de FPS", "إظهار عداد الإطارات", "FPS-Zähler anzeigen", "FPSカウンターを表示");
        add("Show touch controls", "Mostrar controles táctiles", "Mostra controlli touch", "Mostrar controles táteis", "إظهار عناصر التحكم باللمس", "Touch-Steuerung anzeigen", "タッチ操作を表示");
        add("Configure touch controls", "Configurar controles táctiles", "Configura controlli touch", "Configurar controles táteis", "إعداد عناصر التحكم باللمس", "Touch-Steuerung konfigurieren", "タッチ操作を設定");
        add("Fast Boot", "Inicio rápido", "Avvio rapido", "Inicialização rápida", "تشغيل سريع", "Schnellstart", "高速起動");
        add("Fullscreen", "Pantalla completa", "Schermo intero", "Tela cheia", "ملء الشاشة", "Vollbild", "全画面");
        add("DuckStation Core:", "Núcleo DuckStation:", "Core DuckStation:", "Núcleo DuckStation:", "نواة DuckStation:", "DuckStation-Kern:", "DuckStationコア:");
        add("Built into this app", "Integrado en esta aplicación", "Integrato in questa app", "Integrado neste aplicativo", "مدمج في هذا التطبيق", "In diese App integriert", "このアプリに内蔵");
        add("Game ROM Path:", "Ruta de la ROM:", "Percorso ROM:", "Caminho da ROM:", "مسار ملف اللعبة:", "ROM-Pfad:", "ゲームROMのパス:");
        add("Change CTR BIN/CUE", "Cambiar CTR BIN/CUE", "Cambia CTR BIN/CUE", "Alterar CTR BIN/CUE", "تغيير ملف CTR BIN/CUE", "CTR BIN/CUE ändern", "CTR BIN/CUEを変更");
        add("PS1 BIOS:", "BIOS de PS1:", "BIOS PS1:", "BIOS do PS1:", "BIOS لجهاز PS1:", "PS1-BIOS:", "PS1 BIOS:");
        add("Change PS1 BIOS", "Cambiar BIOS de PS1", "Cambia BIOS PS1", "Alterar BIOS do PS1", "تغيير BIOS لجهاز PS1", "PS1-BIOS ändern", "PS1 BIOSを変更");
        add("Credits", "Créditos", "Crediti", "Créditos", "الاعتمادات", "Mitwirkende", "クレジット");
        add("Gasmoxian Settings", "Ajustes de Gasmoxian", "Impostazioni Gasmoxian", "Configurações Gasmoxian", "إعدادات Gasmoxian", "Gasmoxian-Einstellungen", "Gasmoxian設定");
        add("Save and Close", "Guardar y cerrar", "Salva e chiudi", "Salvar e fechar", "حفظ وإغلاق", "Speichern und schließen", "保存して閉じる");
        add("Cancel", "Cancelar", "Annulla", "Cancelar", "إلغاء", "Abbrechen", "キャンセル");
        add("Reset layout", "Restablecer diseño", "Ripristina layout", "Redefinir layout", "إعادة ضبط التخطيط", "Layout zurücksetzen", "レイアウトをリセット");
        add("Save", "Guardar", "Salva", "Salvar", "حفظ", "Speichern", "保存");
        add("Touch layout saved", "Diseño táctil guardado", "Layout touch salvato", "Layout tátil salvo", "تم حفظ تخطيط اللمس", "Touch-Layout gespeichert", "タッチレイアウトを保存しました");
        add("Control settings", "Configuración del control", "Impostazioni controlli", "Configurações do controle", "إعدادات التحكم", "Steuerungseinstellungen", "コントロール設定");
        add("Drag the control in the preview to change its position. Size and opacity apply only to this control.", "Arrastra el control en la vista previa para cambiar su posición. El tamaño y la opacidad solo afectan a este control.", "Trascina il controllo nell'anteprima per cambiarne la posizione. Dimensione e opacità si applicano solo a questo controllo.", "Arraste o controle na prévia para mudar sua posição. Tamanho e opacidade afetam apenas este controle.", "اسحب عنصر التحكم في المعاينة لتغيير موضعه. ينطبق الحجم والعتامة على عنصر التحكم هذا فقط.", "Ziehe das Steuerelement in der Vorschau, um seine Position zu ändern. Größe und Deckkraft gelten nur für dieses Steuerelement.", "プレビュー内のコントロールをドラッグして位置を変更します。サイズと不透明度はこのコントロールのみに適用されます。");
        add("Size", "Tamaño", "Dimensione", "Tamanho", "الحجم", "Größe", "サイズ");
        add("Opacity", "Opacidad", "Opacità", "Opacidade", "الشفافية", "Deckkraft", "不透明度");
        add("Back", "Volver", "Indietro", "Voltar", "رجوع", "Zurück", "戻る");
        add("Apply", "Aplicar", "Applica", "Aplicar", "تطبيق", "Anwenden", "適用");
        add("Current mod: Gasmoxian", "Mod actual: Gasmoxian", "Mod attuale: Gasmoxian", "Mod atual: Gasmoxian", "التعديل الحالي: Gasmoxian", "Aktueller Mod: Gasmoxian", "現在のMod: Gasmoxian");
        add("Private server IP/host and port:", "IP/dirección y puerto del servidor privado:", "IP/host e porta del server privato:", "IP/host e porta do servidor privado:", "عنوان/مضيف الخادم الخاص والمنفذ:", "IP/Host und Port des privaten Servers:", "プライベートサーバーのIP/ホストとポート:");
        add("Private Server", "Servidor privado", "Server privato", "Servidor privado", "الخادم الخاص", "Privater Server", "プライベートサーバー");
        add("Clear", "Borrar", "Cancella", "Limpar", "مسح", "Löschen", "クリア");
        add("Close", "Cerrar", "Chiudi", "Fechar", "إغلاق", "Schließen", "閉じる");
        add("Not detected", "No detectada", "Non rilevata", "Não detectada", "غير مكتشفة", "Nicht erkannt", "未検出");
        add("Unknown — online disabled", "Desconocida — online desactivado", "Sconosciuta — online disattivato", "Desconhecida — modo online desativado", "غير معروفة — اللعب عبر الإنترنت معطل", "Unbekannt — Online deaktiviert", "不明 — オンライン無効");
        add("Game volume", "Volumen del juego", "Volume del gioco", "Volume do jogo", "مستوى صوت اللعبة", "Spiellautstärke", "ゲーム音量");
        add("Done", "Listo", "Fatto", "Concluído", "تم", "Fertig", "完了");
        add("OK", "Aceptar", "OK", "OK", "موافق", "OK", "OK");
        add("Applied when the game starts again.", "Se aplica la próxima vez que inicies el juego.", "Applicato al prossimo avvio del gioco.", "Aplicado quando o jogo for iniciado novamente.", "يُطبق عند بدء اللعبة مرة أخرى.", "Wird beim nächsten Spielstart angewendet.", "次回のゲーム起動時に適用されます。");
        add("Game master volume", "Volumen general del juego", "Volume generale del gioco", "Volume geral do jogo", "مستوى صوت اللعبة العام", "Gesamtlautstärke des Spiels", "ゲーム全体の音量");
        add("Resume game", "Volver al juego", "Riprendi gioco", "Retomar jogo", "استئناف اللعبة", "Spiel fortsetzen", "ゲームに戻る");
        add("Exit to launcher", "Salir al launcher", "Esci al launcher", "Sair para o launcher", "العودة إلى المشغل", "Zum Launcher zurückkehren", "ランチャーに戻る");
        add("Game menu", "Menú del juego", "Menu di gioco", "Menu do jogo", "قائمة اللعبة", "Spielmenü", "ゲームメニュー");
        add("Open game menu", "Abrir menú del juego", "Apri menu di gioco", "Abrir menu do jogo", "فتح قائمة اللعبة", "Spielmenü öffnen", "ゲームメニューを開く");
        add("Game language", "Idioma del juego", "Lingua del gioco", "Idioma do jogo", "لغة اللعبة", "Spielsprache", "ゲーム言語");
        add("The PC launcher uses English in-game for Arabic and Japanese.", "El launcher de PC utiliza inglés dentro del juego para árabe y japonés.", "Il launcher PC usa l'inglese nel gioco per arabo e giapponese.", "O launcher para PC usa inglês no jogo para árabe e japonês.", "يستخدم مشغل الكمبيوتر الإنجليزية داخل اللعبة للعربية واليابانية.", "Der PC-Launcher verwendet für Arabisch und Japanisch Englisch im Spiel.", "PCランチャーではアラビア語と日本語のゲーム内表示に英語を使用します。");
        add("Linked to the application language and applied using the verified NTSC-U Gasmoxian selector.", "Vinculado al idioma de la aplicación y aplicado mediante el selector Gasmoxian NTSC-U verificado.", "Collegato alla lingua dell'app e applicato tramite il selettore Gasmoxian NTSC-U verificato.", "Vinculado ao idioma do aplicativo e aplicado pelo seletor Gasmoxian NTSC-U verificado.", "مرتبط بلغة التطبيق ويُطبق باستخدام محدد Gasmoxian NTSC-U الذي تم التحقق منه.", "An die App-Sprache gekoppelt und über den verifizierten Gasmoxian-NTSC-U-Selektor angewendet.", "アプリの言語に連動し、検証済みのNTSC-U Gasmoxianセレクターで適用されます。");
        add("Performance (1x)", "Rendimiento (1x)", "Prestazioni (1x)", "Desempenho (1x)", "الأداء (1x)", "Leistung (1x)", "パフォーマンス (1x)");
        add("Balanced (2x)", "Equilibrado (2x)", "Bilanciato (2x)", "Equilibrado (2x)", "متوازن (2x)", "Ausgewogen (2x)", "バランス (2x)");
        add("High quality (3x)", "Alta calidad (3x)", "Alta qualità (3x)", "Alta qualidade (3x)", "جودة عالية (3x)", "Hohe Qualität (3x)", "高画質 (3x)");
        add("Very high quality (4x)", "Calidad muy alta (4x)", "Qualità molto alta (4x)", "Qualidade muito alta (4x)", "جودة عالية جدًا (4x)", "Sehr hohe Qualität (4x)", "超高画質 (4x)");
        add("Ultra quality (5x)", "Calidad ultra (5x)", "Qualità ultra (5x)", "Qualidade ultra (5x)", "جودة فائقة (5x)", "Ultraqualität (5x)", "最高画質 (5x)");
        add("Raises internal resolution; higher levels use more GPU and memory.", "Aumenta la resolución interna; los niveles superiores usan más GPU y memoria.", "Aumenta la risoluzione interna; i livelli superiori usano più GPU e memoria.", "Aumenta a resolução interna; níveis maiores usam mais GPU e memória.", "يرفع الدقة الداخلية؛ وتستخدم المستويات الأعلى موارد أكبر من وحدة الرسومات والذاكرة.", "Erhöht die interne Auflösung; höhere Stufen benötigen mehr GPU-Leistung und Speicher.", "内部解像度を上げます。高い設定ほどGPUとメモリを多く使用します。");
        add("Audio Backend", "Sistema de audio", "Backend audio", "Sistema de áudio", "نظام الصوت", "Audio-Backend", "オーディオバックエンド");
        add("Touch Movement", "Movimiento táctil", "Movimento touch", "Movimento tátil", "حركة اللمس", "Touch-Steuerung", "タッチ操作");
        add("Save State Slot", "Ranura de guardado", "Slot salvataggio", "Slot de estado salvo", "فتحة حفظ الحالة", "Speicherstand-Slot", "ステートセーブスロット");
        add("Slot", "Ranura", "Slot", "Slot", "فتحة", "Slot", "スロット");
        add("Muted", "Silenciado", "Disattivato", "Mudo", "كتم الصوت", "Stumm", "ミュート");
        add("Stretch Display", "Estirar imagen", "Adatta schermo", "Esticar imagem", "تمديد العرض", "Bild strecken", "画面を引き伸ばす");
        add("Touch Controls", "Controles táctiles", "Controlli touch", "Controles táteis", "عناصر التحكم باللمس", "Touch-Steuerung", "タッチ操作");
        add("Edit touch layout", "Editar posiciones y tamaño de controles", "Modifica layout touch", "Editar layout dos controles", "تعديل تخطيط اللمس", "Touch-Layout bearbeiten", "タッチレイアウトを編集");
        add("DuckStation Settings", "Ajustes de DuckStation", "Impostazioni DuckStation", "Configurações do DuckStation", "إعدادات DuckStation", "DuckStation-Einstellungen", "DuckStation設定");
        add("Gasmoxian Player Name", "Nombre de jugador de Gasmoxian", "Nome giocatore Gasmoxian", "Nome do jogador Gasmoxian", "اسم لاعب Gasmoxian", "Gasmoxian-Spielername", "Gasmoxianプレイヤー名");
        add("Renderer", "Renderizador gráfico", "Renderer", "Renderizador", "محرك الرسومات", "Renderer", "レンダラー");
        add("The Gasmoxian language patch is verified for NTSC-U only. PAL, NTSC-J and unknown regions are not supported by this build.", "El parche de idioma de Gasmoxian solo está verificado para NTSC-U. Esta compilación no admite PAL, NTSC-J ni regiones desconocidas.", "La patch linguistica Gasmoxian è verificata solo per NTSC-U. Questa build non supporta PAL, NTSC-J o regioni sconosciute.", "O patch de idioma Gasmoxian foi verificado apenas para NTSC-U. Esta versão não oferece suporte a PAL, NTSC-J ou regiões desconhecidas.", "تم التحقق من تصحيح لغة Gasmoxian لمنطقة NTSC-U فقط. هذا الإصدار لا يدعم PAL أو NTSC-J أو المناطق غير المعروفة.", "Der Gasmoxian-Sprachpatch ist nur für NTSC-U verifiziert. Dieser Build unterstützt PAL, NTSC-J und unbekannte Regionen nicht.", "Gasmoxianの言語パッチはNTSC-Uのみで検証済みです。このビルドはPAL、NTSC-J、未知の地域に対応していません。");
        add("Game:", "Juego:", "Gioco:", "Jogo:", "اللعبة:", "Spiel:", "ゲーム:");
        add("BIOS:", "BIOS:", "BIOS:", "BIOS:", "BIOS:", "BIOS:", "BIOS:");
        add("Could not save application language", "No se pudo guardar el idioma de la aplicación", "Impossibile salvare la lingua dell'app", "Não foi possível salvar o idioma do aplicativo", "تعذر حفظ لغة التطبيق", "App-Sprache konnte nicht gespeichert werden", "アプリの言語を保存できませんでした");
        add("Starting DuckStation host...", "Iniciando el sistema de DuckStation...", "Avvio host DuckStation...", "Iniciando o host DuckStation...", "جارٍ بدء مضيف DuckStation...", "DuckStation-Host wird gestartet...", "DuckStationホストを起動しています...");
        add("BIOS selected", "BIOS seleccionada", "BIOS selezionato", "BIOS selecionada", "تم تحديد BIOS", "BIOS ausgewählt", "BIOSを選択しました");
        add("Boot", "Iniciar", "Avvia", "Iniciar", "تشغيل", "Starten", "起動");
        add("Game", "Juego", "Gioco", "Jogo", "اللعبة", "Spiel", "ゲーム");
        add("BIOS", "BIOS", "BIOS", "BIOS", "BIOS", "BIOS", "BIOS");
        add("Controls", "Controles", "Controlli", "Controles", "عناصر التحكم", "Steuerung", "操作");
        add("Touch Layout", "Diseño táctil", "Layout touch", "Layout tátil", "تخطيط اللمس", "Touch-Layout", "タッチレイアウト");
        add("Graphics", "Gráficos", "Grafica", "Gráficos", "الرسومات", "Grafik", "グラフィック");
        add("Settings", "Ajustes", "Impostazioni", "Configurações", "الإعدادات", "Einstellungen", "設定");
        add("Load", "Cargar", "Carica", "Carregar", "تحميل", "Laden", "ロード");
        add("Reset", "Reiniciar", "Reimposta", "Redefinir", "إعادة ضبط", "Zurücksetzen", "リセット");
        add("Stop", "Detener", "Ferma", "Parar", "إيقاف", "Stopp", "停止");
        add("Pause", "Pausar", "Pausa", "Pausar", "إيقاف مؤقت", "Pause", "一時停止");
        add("Resume", "Reanudar", "Riprendi", "Retomar", "استئناف", "Fortsetzen", "再開");
        add("D-Pad", "Cruceta", "Croce direzionale", "Direcional", "لوحة الاتجاهات", "Steuerkreuz", "方向キー");
        add("Analog Stick", "Stick analógico", "Levetta analogica", "Analógico", "العصا التناظرية", "Analogstick", "アナログスティック");
        add("Game menu button", "Botón del menú del juego", "Pulsante menu di gioco", "Botão do menu do jogo", "زر قائمة اللعبة", "Spielmenü-Schaltfläche", "ゲームメニューボタン");
        add("Menu", "Menú", "Menu", "Menu", "القائمة", "Menü", "メニュー");
        add("Move", "Movimiento", "Movimento", "Movimento", "الحركة", "Bewegen", "移動");
        add("Up", "Arriba", "Su", "Cima", "أعلى", "Oben", "上");
        add("Down", "Abajo", "Giù", "Baixo", "أسفل", "Unten", "下");
        add("Left", "Izquierda", "Sinistra", "Esquerda", "يسار", "Links", "左");
        add("Right", "Derecha", "Destra", "Direita", "يمين", "Rechts", "右");
        add("Select", "Seleccionar", "Seleziona", "Selecionar", "تحديد", "Auswählen", "選択");
        add("Start", "Iniciar", "Avvia", "Iniciar", "ابدأ", "Starten", "開始");
        add("Volume changes are saved and applied the next time the game starts.", "El volumen se guarda y se aplica la próxima vez que inicies el juego.", "Il volume viene salvato e applicato al prossimo avvio del gioco.", "O volume é salvo e aplicado na próxima vez que o jogo for iniciado.", "يتم حفظ مستوى الصوت وتطبيقه عند بدء اللعبة في المرة القادمة.", "Die Lautstärke wird gespeichert und beim nächsten Spielstart angewendet.", "音量は保存され、次回ゲーム起動時に適用されます。");
        add("Game selected", "Juego seleccionado", "Gioco selezionato", "Jogo selecionado", "تم تحديد اللعبة", "Spiel ausgewählt", "ゲームを選択しました");
        add("Select a game first", "Primero selecciona un juego", "Seleziona prima un gioco", "Selecione um jogo primeiro", "حدد لعبة أولاً", "Wähle zuerst ein Spiel aus", "先にゲームを選択してください");
        add("Patched game missing", "Falta el juego parcheado", "Gioco patchato mancante", "Jogo corrigido ausente", "ملف اللعبة المعدل مفقود", "Gepatchtes Spiel fehlt", "パッチ済みゲームがありません");
        add("Select a PS1 BIOS first", "Primero selecciona una BIOS de PS1", "Seleziona prima un BIOS PS1", "Selecione primeiro um BIOS de PS1", "حدد BIOS لجهاز PS1 أولاً", "Wähle zuerst ein PS1-BIOS aus", "先にPS1 BIOSを選択してください");
        add("DuckStation failed to start", "DuckStation no pudo iniciarse", "DuckStation non è riuscito ad avviarsi", "O DuckStation não conseguiu iniciar", "تعذر بدء DuckStation", "DuckStation konnte nicht gestartet werden", "DuckStationを起動できませんでした");
        add("Control Mapper", "Asignación de controles", "Mappatura controlli", "Mapeamento de controles", "تعيين عناصر التحكم", "Steuerungszuordnung", "コントロール割り当て");
        add("Unmapped", "Sin asignar", "Non assegnato", "Não atribuído", "غير معين", "Nicht zugewiesen", "未割り当て");
        add("Press a controller key for", "Pulsa un botón del mando para", "Premi un tasto del controller per", "Pressione um botão do controle para", "اضغط زرًا في وحدة التحكم من أجل", "Drücke eine Controller-Taste für", "割り当てるコントローラーボタンを押してください:");
        add("Key", "Tecla", "Tasto", "Tecla", "مفتاح", "Taste", "キー");
        add("Mapped to key", "Asignado a la tecla", "Associato al tasto", "Atribuído à tecla", "تم تعيينه إلى المفتاح", "Taste zugeordnet", "キーに割り当てました");
        add("No game selected", "No hay ningún juego seleccionado", "Nessun gioco selezionato", "Nenhum jogo selecionado", "لم يتم تحديد لعبة", "Kein Spiel ausgewählt", "ゲームが選択されていません");
        add("A PS1 BIOS is required for this DuckStation core path. Tap BIOS and select your own dumped PS1 BIOS file.", "Esta versión de DuckStation requiere una BIOS de PS1. Pulsa BIOS y selecciona un archivo BIOS extraído de tu propia consola.", "Questo core DuckStation richiede un BIOS PS1. Tocca BIOS e seleziona un file BIOS estratto dalla tua console.", "Este núcleo DuckStation requer um BIOS de PS1. Toque em BIOS e selecione um arquivo BIOS extraído do seu próprio console.", "يتطلب هذا الإصدار من DuckStation ملف BIOS لجهاز PS1. اضغط على BIOS وحدد ملف BIOS الذي استخرجته بنفسك.", "Für diesen DuckStation-Kern ist ein PS1-BIOS erforderlich. Tippe auf BIOS und wähle deine selbst ausgelesene BIOS-Datei aus.", "このDuckStationコアにはPS1 BIOSが必要です。BIOSをタップし、自分で吸い出したPS1 BIOSファイルを選択してください。");
        add("Booting patched image:", "Iniciando la imagen parcheada:", "Avvio dell'immagine patchata:", "Iniciando a imagem corrigida:", "جارٍ تشغيل الصورة المعدلة:", "Gepatchtes Image wird gestartet:", "パッチ済みイメージを起動中:");
        add("DuckStation core is linked inside this app.", "El núcleo de DuckStation está integrado en esta aplicación.", "Il core DuckStation è integrato in questa app.", "O núcleo DuckStation está integrado neste aplicativo.", "نواة DuckStation مدمجة داخل هذا التطبيق.", "Der DuckStation-Kern ist in diese App integriert.", "DuckStationコアはこのアプリに組み込まれています。");
        add("DuckStation is still starting.", "DuckStation todavía se está iniciando.", "DuckStation è ancora in avvio.", "O DuckStation ainda está iniciando.", "لا يزال DuckStation قيد التشغيل.", "DuckStation wird noch gestartet.", "DuckStationはまだ起動中です。");
        add("If the screen remains black, export the log from the launcher after returning.", "Si la pantalla sigue negra, vuelve al launcher y exporta el registro.", "Se lo schermo rimane nero, torna al launcher ed esporta il log.", "Se a tela continuar preta, volte ao launcher e exporte o registro.", "إذا ظلت الشاشة سوداء، فارجع إلى المشغل وصدر السجل.", "Wenn der Bildschirm schwarz bleibt, kehre zum Launcher zurück und exportiere das Protokoll.", "画面が黒いままの場合は、ランチャーに戻ってログをエクスポートしてください。");
        add("Preparing video surface...", "Preparando la superficie de video...", "Preparazione della superficie video...", "Preparando a superfície de vídeo...", "جارٍ تجهيز سطح الفيديو...", "Videooberfläche wird vorbereitet...", "ビデオサーフェスを準備しています...");
        add("Boot failed:", "Error al iniciar:", "Avvio non riuscito:", "Falha ao iniciar:", "فشل التشغيل:", "Start fehlgeschlagen:", "起動に失敗しました:");
        add("Native status:", "Estado nativo:", "Stato nativo:", "Status nativo:", "الحالة الأصلية:", "Nativer Status:", "ネイティブ状態:");
        add("Not selected", "No seleccionado", "Non selezionato", "Não selecionado", "غير محدد", "Nicht ausgewählt", "未選択");
        add("Import failed", "Error al importar", "Importazione non riuscita", "Falha na importação", "فشل الاستيراد", "Import fehlgeschlagen", "インポートに失敗しました");
        add("Boot failed", "Error al iniciar", "Avvio non riuscito", "Falha ao iniciar", "فشل التشغيل", "Start fehlgeschlagen", "起動に失敗しました");
        add("Clipboard unavailable", "Portapapeles no disponible", "Appunti non disponibili", "Área de transferência indisponível", "الحافظة غير متاحة", "Zwischenablage nicht verfügbar", "クリップボードを利用できません");
        add("Log copied", "Registro copiado", "Log copiato", "Registro copiado", "تم نسخ السجل", "Protokoll kopiert", "ログをコピーしました");
        add("Log is empty", "El registro está vacío", "Il log è vuoto", "O registro está vazio", "السجل فارغ", "Protokoll ist leer", "ログは空です");
        add("CTR disc accepted", "Disco de CTR aceptado", "Disco CTR accettato", "Disco CTR aceito", "تم قبول قرص CTR", "CTR-Datenträger akzeptiert", "CTRディスクを確認しました");
        add("PS1 BIOS accepted", "BIOS de PS1 aceptada", "BIOS PS1 accettato", "BIOS do PS1 aceita", "تم قبول BIOS لجهاز PS1", "PS1-BIOS akzeptiert", "PS1 BIOSを確認しました");
        add("Start Failed", "No se pudo iniciar", "Avvio non riuscito", "Falha ao iniciar", "فشل البدء", "Start fehlgeschlagen", "起動できませんでした");
        add("The launcher could not start the game.", "El launcher no pudo iniciar el juego.", "Il launcher non è riuscito ad avviare il gioco.", "O launcher não conseguiu iniciar o jogo.", "تعذر على المشغل بدء اللعبة.", "Der Launcher konnte das Spiel nicht starten.", "ランチャーでゲームを起動できませんでした。");
        add("DuckStation Crashed", "DuckStation se cerró inesperadamente", "DuckStation si è arrestato", "O DuckStation travou", "تعطل DuckStation", "DuckStation ist abgestürzt", "DuckStationがクラッシュしました");
        add("DuckStation Error", "Error de DuckStation", "Errore DuckStation", "Erro do DuckStation", "خطأ في DuckStation", "DuckStation-Fehler", "DuckStationエラー");
        add("CTR ROM Not Accepted", "ROM de CTR no aceptada", "ROM CTR non accettata", "ROM de CTR não aceita", "لم يتم قبول ROM الخاصة بـ CTR", "CTR-ROM nicht akzeptiert", "CTR ROMが受け入れられません");
        add("BIOS Not Accepted", "BIOS no aceptada", "BIOS non accettato", "BIOS não aceita", "لم يتم قبول BIOS", "BIOS nicht akzeptiert", "BIOSが受け入れられません");
        add("CTR ROM Required", "Se requiere una ROM de CTR", "È necessaria una ROM CTR", "É necessária uma ROM de CTR", "يلزم ملف ROM للعبة CTR", "CTR-ROM erforderlich", "CTR ROMが必要です");
        add("PS1 BIOS Required", "Se requiere una BIOS de PS1", "È necessario un BIOS PS1", "É necessário um BIOS de PS1", "يلزم BIOS لجهاز PS1", "PS1-BIOS erforderlich", "PS1 BIOSが必要です");
        add("DuckStation Launch Failed", "No se pudo iniciar DuckStation", "Avvio di DuckStation non riuscito", "Falha ao iniciar o DuckStation", "فشل تشغيل DuckStation", "DuckStation-Start fehlgeschlagen", "DuckStationの起動に失敗しました");
        add("Select your Crash Team Racing .bin or .cue in Options before pressing Start.", "Selecciona el archivo .bin o .cue de Crash Team Racing en Opciones antes de pulsar Iniciar.", "Seleziona il file .bin o .cue di Crash Team Racing in Opzioni prima di premere Avvia.", "Selecione o arquivo .bin ou .cue de Crash Team Racing em Opções antes de tocar em Iniciar.", "حدد ملف Crash Team Racing بصيغة .bin أو .cue في الخيارات قبل الضغط على بدء.", "Wähle unter Optionen die Crash-Team-Racing-Datei .bin oder .cue aus, bevor du auf Starten tippst.", "開始を押す前に、オプションでCrash Team Racingの.binまたは.cueファイルを選択してください。");
        add("Select your own dumped PS1 BIOS file in Options before pressing Start.", "Selecciona tu propio archivo BIOS de PS1 extraído en Opciones antes de pulsar Iniciar.", "Seleziona il tuo file BIOS PS1 estratto in Opzioni prima di premere Avvia.", "Selecione seu próprio arquivo BIOS de PS1 extraído em Opções antes de tocar em Iniciar.", "حدد ملف BIOS الخاص بجهاز PS1 الذي استخرجته بنفسك في الخيارات قبل الضغط على بدء.", "Wähle unter Optionen deine selbst ausgelesene PS1-BIOS-Datei aus, bevor du auf Starten tippst.", "開始を押す前に、オプションで自分で吸い出したPS1 BIOSファイルを選択してください。");
        add("Select CTR .bin or .cue", "Seleccionar .bin o .cue de CTR", "Seleziona .bin o .cue CTR", "Selecionar .bin ou .cue de CTR", "حدد ملف CTR بصيغة .bin أو .cue", "CTR-.bin oder .cue auswählen", "CTRの.binまたは.cueを選択");
        add("Select PS1 BIOS .bin", "Seleccionar BIOS de PS1 .bin", "Seleziona BIOS PS1 .bin", "Selecionar BIOS de PS1 .bin", "حدد ملف BIOS لجهاز PS1 بصيغة .bin", "PS1-BIOS .bin auswählen", "PS1 BIOSの.binを選択");
        add("Log exported to", "Registro exportado a", "Log esportato in", "Registro exportado para", "تم تصدير السجل إلى", "Protokoll exportiert nach", "ログのエクスポート先:");
        add("Export failed", "Error al exportar", "Esportazione non riuscita", "Falha na exportação", "فشل التصدير", "Export fehlgeschlagen", "エクスポートに失敗しました");
        add("Update Available", "Actualización disponible", "Aggiornamento disponibile", "Atualização disponível", "يتوفر تحديث", "Update verfügbar", "アップデートがあります");
        add("Local version:", "Versión local:", "Versione locale:", "Versão local:", "الإصدار المحلي:", "Lokale Version:", "ローカルバージョン:");
        add("Online version:", "Versión en línea:", "Versione online:", "Versão online:", "الإصدار عبر الإنترنت:", "Online-Version:", "オンラインバージョン:");
        add("Download this update before patching?", "¿Descargar esta actualización antes de aplicar el parche?", "Scaricare questo aggiornamento prima di applicare la patch?", "Baixar esta atualização antes de aplicar o patch?", "هل تريد تنزيل هذا التحديث قبل تطبيق التصحيح؟", "Dieses Update vor dem Patchen herunterladen?", "パッチを適用する前にこのアップデートをダウンロードしますか？");
        add("Update", "Actualizar", "Aggiorna", "Atualizar", "تحديث", "Aktualisieren", "更新");
        add("Skip", "Omitir", "Salta", "Pular", "تخطي", "Überspringen", "スキップ");
        add("Creator of this whole launcher for Android", "Creador de todo este launcher para Android", "Creatore di questo launcher per Android", "Criador de todo este launcher para Android", "مبتكر هذا المشغل بالكامل لنظام Android", "Entwickler dieses gesamten Android-Launchers", "このAndroidランチャー全体の制作者");
        add("I ported this with an AI (Codex GPT 5.5). The people listed above me are the real MVPs and GOATs for creating the actual Gasmoxian project. AI cannot do that by itself.", "Hice este port con ayuda de una IA (Codex GPT 5.5). Las personas mencionadas arriba son quienes realmente hicieron posible el proyecto Gasmoxian. La IA no podría hacerlo por sí sola.", "Ho realizzato questo port con un'IA (Codex GPT 5.5). Le persone elencate sopra sono i veri artefici del progetto Gasmoxian. L'IA non può farlo da sola.", "Fiz esta adaptação com uma IA (Codex GPT 5.5). As pessoas listadas acima são as verdadeiras responsáveis pelo projeto Gasmoxian. A IA não consegue fazer isso sozinha.", "قمت بنقل المشروع بمساعدة الذكاء الاصطناعي (Codex GPT 5.5). الأشخاص المذكورون أعلاه هم أصحاب الفضل الحقيقي في إنشاء مشروع Gasmoxian. لا يستطيع الذكاء الاصطناعي فعل ذلك بمفرده.", "Ich habe diesen Port mit einer KI (Codex GPT 5.5) erstellt. Die oben genannten Personen haben das eigentliche Gasmoxian-Projekt geschaffen. Eine KI kann das nicht allein leisten.", "この移植はAI（Codex GPT 5.5）の助けを借りて行いました。上記の方々こそがGasmoxianプロジェクトを作り上げた本当の功労者です。AIだけでは実現できません。");
        add("The track heard in this UI was also made by me, BannedPenta.", "La música que se escucha en esta interfaz también fue creada por mí, BannedPenta.", "La traccia audio di questa interfaccia è stata creata da me, BannedPenta.", "A música desta interface também foi criada por mim, BannedPenta.", "المقطوعة الموسيقية في هذه الواجهة من تأليفي أيضًا، BannedPenta.", "Die Musik in dieser Oberfläche wurde ebenfalls von mir, BannedPenta, erstellt.", "このUIで流れる楽曲も、BannedPentaである私が制作しました。");
        add("Video surface did not become ready.\nReturn to the launcher and export the log.", "La superficie de video no estuvo lista.\nVuelve al launcher y exporta el registro.", "La superficie video non è diventata pronta.\nTorna al launcher ed esporta il log.", "A superfície de vídeo não ficou pronta.\nVolte ao launcher e exporte o registro.", "لم تصبح واجهة الفيديو جاهزة.\nارجع إلى المشغل وصدر السجل.", "Die Videooberfläche wurde nicht bereit.\nKehre zum Launcher zurück und exportiere das Protokoll.", "ビデオサーフェスの準備ができませんでした。\nランチャーに戻ってログをエクスポートしてください。");
    }

    private LauncherLocalizer() { }

    private static void add(String key, String es, String it, String pt, String ar, String de, String ja) {
        TEXT.put(key, new String[]{es, it, pt, ar, de, ja});
    }

    public static String normalizeLanguage(String language) {
        if (language == null) return "es";
        String normalized = language.toLowerCase(Locale.ROOT);
        if ("en".equals(normalized) || "es".equals(normalized) || "it".equals(normalized)
                || "pt".equals(normalized) || "ar".equals(normalized) || "de".equals(normalized)
                || "ja".equals(normalized)) return normalized;
        return "es";
    }

    public static String translate(String language, String english, String spanish) {
        String selected = normalizeLanguage(language);
        if ("en".equals(selected)) return english;
        String[] translations = TEXT.get(english);
        if (translations != null) {
            for (int i = 0; i < LANGUAGES.length; i++) {
                if (LANGUAGES[i].equals(selected)) return translations[i];
            }
        }
        if ("es".equals(selected)) return spanish;
        return english;
    }
}

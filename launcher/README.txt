CTR GASMOXIAN LAUNCHER - WINDOWS X64

INICIO
1. Extraé el ZIP completo en una carpeta normal (no ejecutes desde dentro del ZIP).
2. Ejecutá CTR-Gasmoxian-Launcher.exe. Si Windows bloquea el EXE, podés usar Start-GasmoxianLauncher.bat como alternativa.
3. Seleccioná tu respaldo BIN o CUE NTSC-U y la carpeta de destino en "1. Parchear el juego".
4. En "2. Jugar online", escribí tu nombre y pulsá "PLAY — preparar y jugar". No hace falta seleccionar DuckStation.
5. Si todavía no existe una copia parcheada, PLAY prepara automáticamente Python portable, sus módulos, PSX Modding Toolchain, CTR-tools r14 y las pistas Hasty Hedges/Wumpa World; después reconstruye CTR con los segmentos Gasmoxian.
6. PLAY descarga DuckStation oficial Windows x64 release 9630c98, verifica el ZIP por SHA256 y lo instala en %LOCALAPPDATA%\PavoGasmoxianLauncher\Runtime. No usa instaladores de terceros.
7. Instala el perfil por juego `SCUS-94426.ini`: `Console.Enable8MBRAM=true`, overclock CPU 4x (400%, recomendado por OnlineCTR: 300–400%) y `Hacks.ExportSharedMemory=true`. La RAM extendida y el overclock solo se aplican a CTR; las preferencias globales de vídeo, audio y controles se conservan.
8. El orden automático es: inicia GServer y comprueba UDP 64001; abre DuckStation con el CUE parcheado; espera a que el propio módulo Gasmoxian termine `StateZero` y marque `IsBootedPS1=1` en la memoria compartida; recién entonces inicia Gasmoxian Client. Ya no se confunde la creación temprana del mapa de DuckStation con el arranque real del juego.
9. En el menú Gasmoxian de CTR, elegí PRIVATE SERVER. No hace falta confirmar ventanas entre pasos.

IMPORTANTE
- Solo se admite una copia propia NTSC-U (SCUS_944.26) en BIN/CUE. No se admite PAL, NTSC-J ni ISO suelta.
- El respaldo original nunca se modifica. El launcher trabaja sobre una copia y guarda una imagen nueva.
- Las pistas Hasty Hedges y Wumpa World se descargan localmente desde Project Saphi y se verifican por SHA256. No se incluyen en el paquete porque sus permisos de redistribución no están especificados.
- El launcher instala el perfil por juego de CTR en `gamesettings\SCUS-94426.ini` y conserva una copia `SCUS-94426.ini.gasmoxian-backup` si ya existía. La configuración global solo activa la exportación de memoria compartida y guarda `settings.ini.gasmoxian-backup` antes del primer cambio.
- El perfil se basa en la configuración publicada por OnlineCTR: https://www.online-ctr.com/download/duckstation-config/ (SCUS-94426.INI, adaptada aquí para cambiar solo las opciones de compatibilidad necesarias).
- DuckStation oficial x64 release 9630c98: SHA256 del ZIP `C6053AEB3070496333321BF512E25D9C1A75094625005F904182E20053C54D84`.
- La primera preparación necesita Internet y espacio libre; las dependencias se descargan automáticamente y quedan en %LOCALAPPDATA%\PavoGasmoxianLauncher para reutilizarlas. No necesitás instalar Python ni CTR-tools manualmente.
- El servidor privado local usa UDP 64001. Para que se conecten otros equipos de tu LAN, deben usar la IPv4 LAN del host en su propio data/host/host.txt.
- No se debe compartir ni redistribuir el BIN/CUE original ni la imagen parcheada comercial.

REGISTRO
%LOCALAPPDATA%\PavoGasmoxianLauncher\logs\patch.log
También se guardan builder.stdout.log, builder.stderr.log y local-host.log en esa misma carpeta. La pestaña de parcheado abre patch.log; la pestaña online abre local-host.log.

La conexión ENet del servidor fue probada automáticamente. El launcher espera el marcador `IsBootedPS1=1` del módulo PS1 antes de abrir el cliente. La carrera real y la carga de las dos pistas deben validarse en DuckStation.

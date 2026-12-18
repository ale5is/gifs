CTR GASMOXIAN LAUNCHER - WINDOWS X64

INICIO
1. Extraé el ZIP completo en una carpeta normal (no ejecutes desde dentro del ZIP).
2. Ejecutá CTR-Gasmoxian-Launcher.exe. Si Windows bloquea el EXE, podés usar Start-GasmoxianLauncher.bat como alternativa.
3. Seleccioná tu respaldo BIN o CUE NTSC-U y la carpeta de destino en "1. Parchear el juego".
4. En "2. Jugar online", escribí tu nombre y pulsá "PLAY — preparar y jugar". No hace falta seleccionar DuckStation.
5. Si todavía no existe una copia parcheada, PLAY prepara automáticamente Python portable, sus módulos, PSX Modding Toolchain, CTR-tools r14 y las pistas Hasty Hedges/Wumpa World; después reconstruye CTR con los segmentos Gasmoxian.
6. PLAY descarga DuckStation oficial Windows x64 release 9630c98, verifica el ZIP por SHA256 y lo instala en %LOCALAPPDATA%\PavoGasmoxianLauncher\Runtime. No usa instaladores de terceros.
7. Configura DuckStation con 8 MiB de RAM y memoria compartida. Conserva la configuración y BIOS del perfil de usuario de DuckStation.
8. El orden automático es: inicia GServer y comprueba UDP 64001; abre DuckStation directamente con el CUE parcheado; espera a que DuckStation cree duckstation_PID; recién entonces inicia Gasmoxian Client.
9. En el menú Gasmoxian de CTR, elegí PRIVATE SERVER. No hace falta confirmar ventanas entre pasos.

IMPORTANTE
- Solo se admite una copia propia NTSC-U (SCUS_944.26) en BIN/CUE. No se admite PAL, NTSC-J ni ISO suelta.
- El respaldo original nunca se modifica. El launcher trabaja sobre una copia y guarda una imagen nueva.
- Las pistas Hasty Hedges y Wumpa World se descargan localmente desde Project Saphi y se verifican por SHA256. No se incluyen en el paquete porque sus permisos de redistribución no están especificados.
- El launcher configura DuckStation para 8 MiB de RAM y exportación de memoria compartida. Guarda un respaldo settings.ini.gasmoxian-backup antes del primer cambio.
- DuckStation oficial x64 release 9630c98: SHA256 del ZIP `C6053AEB3070496333321BF512E25D9C1A75094625005F904182E20053C54D84`.
- La primera preparación necesita Internet y espacio libre; las dependencias se descargan automáticamente y quedan en %LOCALAPPDATA%\PavoGasmoxianLauncher para reutilizarlas. No necesitás instalar Python ni CTR-tools manualmente.
- El servidor privado local usa UDP 64001. Para que se conecten otros equipos de tu LAN, deben usar la IPv4 LAN del host en su propio data/host/host.txt.
- No se debe compartir ni redistribuir el BIN/CUE original ni la imagen parcheada comercial.

REGISTRO
%LOCALAPPDATA%\PavoGasmoxianLauncher\logs\patch.log
También se guardan builder.stdout.log, builder.stderr.log y local-host.log en esa misma carpeta. La pestaña de parcheado abre patch.log; la pestaña online abre local-host.log.

La conexión ENet del servidor fue probada automáticamente. El launcher también espera el objeto de memoria compartida duckstation_PID antes de abrir el cliente. La carrera real y la carga de las dos pistas deben validarse en DuckStation.

CTR GASMOXIAN LAUNCHER - WINDOWS X64

INICIO
1. Extraé el ZIP completo en una carpeta normal (no ejecutes desde dentro del ZIP).
2. Ejecutá CTR-Gasmoxian-Launcher.exe. Si Windows bloquea el EXE, podés usar Start-GasmoxianLauncher.bat como alternativa.
3. Seleccioná tu respaldo BIN o CUE NTSC-U y la carpeta de destino en "1. Parchear el juego".
4. En "2. Jugar online", escribí tu nombre. Si todavía no elegiste DuckStation, PLAY te abrirá el selector de DuckStation.exe y guardará la ruta.
5. Cerrá DuckStation si ya estaba abierto y pulsá "PLAY — preparar y jugar".
6. Si todavía no existe una copia parcheada, PLAY prepara automáticamente Python portable, instala y verifica sus módulos, prepara PSX Modding Toolchain y CTR-tools r14, descarga/verifica Hasty Hedges y Wumpa World, y reconstruye la imagen con los segmentos Gasmoxian incluidos.
7. PLAY configura DuckStation (CPU.RAMSize=8MB y Hacks.ExportSharedMemory=true), guarda una copia de settings.ini y abre el CTR parcheado.
8. Cuando veas CTR cargado, confirmá el aviso del launcher. Se inician automáticamente el servidor privado UDP 64001 y Gasmoxian Client.
9. En el menú Gasmoxian de CTR, elegí PRIVATE SERVER.

IMPORTANTE
- Solo se admite una copia propia NTSC-U (SCUS_944.26) en BIN/CUE. No se admite PAL, NTSC-J ni ISO suelta.
- El respaldo original nunca se modifica. El launcher trabaja sobre una copia y guarda una imagen nueva.
- Las pistas Hasty Hedges y Wumpa World se descargan localmente desde Project Saphi y se verifican por SHA256. No se incluyen en el paquete porque sus permisos de redistribución no están especificados.
- El launcher configura DuckStation para 8 MiB de RAM y exportación de memoria compartida. Si usás una instalación portable, settings.ini debe estar en una carpeta donde tengas permiso de escritura.
- La primera preparación necesita Internet y espacio libre; las dependencias se descargan automáticamente y quedan en %LOCALAPPDATA%\PavoGasmoxianLauncher para reutilizarlas. No necesitás instalar Python ni CTR-tools manualmente.
- El servidor privado local usa UDP 64001. Para que se conecten otros equipos de tu LAN, deben usar la IPv4 LAN del host en su propio data/host/host.txt.
- No se debe compartir ni redistribuir el BIN/CUE original ni la imagen parcheada comercial.

REGISTRO
%LOCALAPPDATA%\PavoGasmoxianLauncher\logs\patch.log
También se guardan builder.stdout.log y builder.stderr.log en esa misma carpeta. En la pestaña de parcheado podés abrir patch.log con el botón "Abrir archivo de log".

La conexión ENet del servidor fue probada automáticamente, pero la carrera real y la carga de las dos pistas deben validarse en DuckStation.

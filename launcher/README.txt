CTR GASMOXIAN LAUNCHER - WINDOWS X64

INICIO
1. Extraé el ZIP completo en una carpeta normal (no ejecutes desde dentro del ZIP).
2. Ejecutá CTR-Gasmoxian-Launcher.exe. Si Windows bloquea el EXE, podés usar Start-GasmoxianLauncher.bat como alternativa.
3. En "1. Parchear el juego", elegí tu respaldo BIN o CUE de Crash Team Racing NTSC-U.
4. Elegí la carpeta de destino y pulsá "Preparar y parchear".
5. Esperá a que termine. La primera ejecución descarga Python portable y herramientas; puede tardar.
6. En "2. Jugar online", seleccioná DuckStation.exe y escribí tu nombre.
7. Cerrá DuckStation si ya estaba abierto y pulsá "Abrir CTR parcheado". El launcher activa automáticamente CPU.RAMSize=8MB y Hacks.ExportSharedMemory=true, guardando una copia de settings.ini antes de cambiarlo.
8. Esperá a que el juego cargue y pulsá "Conectar al servidor privado".
9. En el menú Gasmoxian de CTR, elegí PRIVATE SERVER.

IMPORTANTE
- Solo se admite una copia propia NTSC-U (SCUS_944.26) en BIN/CUE. No se admite PAL, NTSC-J ni ISO suelta.
- El respaldo original nunca se modifica. El launcher trabaja sobre una copia y guarda una imagen nueva.
- Las pistas Hasty Hedges y Wumpa World se descargan localmente desde Project Saphi y se verifican por SHA256. No se incluyen en el paquete porque sus permisos de redistribución no están especificados.
- El launcher configura DuckStation para 8 MiB de RAM y exportación de memoria compartida. Si usás una instalación portable, settings.ini debe estar en una carpeta donde tengas permiso de escritura.
- El servidor privado local usa UDP 64001. Para que se conecten otros equipos de tu LAN, deben usar la IPv4 LAN del host en su propio data/host/host.txt.
- No se debe compartir ni redistribuir el BIN/CUE original ni la imagen parcheada comercial.

REGISTRO
%LOCALAPPDATA%\PavoGasmoxianLauncher\logs\patch.log

La conexión ENet del servidor fue probada automáticamente, pero la carrera real y la carga de las dos pistas deben validarse en DuckStation.

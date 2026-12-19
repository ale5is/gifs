# CTR Online + Custom Tracks (PS1)

Rama de trabajo independiente para reconstruir el proyecto CTR PS1 con el cliente online Gasmoxian y pistas personalizadas. `main` continúa reservado para PavoKick; esta rama no debe mezclarse con el proyecto Android ni con el host Android LAN.

## Base técnica

- Base de código: `kkv0n/Penguin-MODSK`, rama `gasmoxian`, snapshot `27726063fc6a7ba1259f8141387df33d9d448e79`.
- ENet: submódulo fijado en `2662c0de09e36f2a2030ccc2c528a3e4c9e8138a`.
- Cliente de PC y servidor: `mods/Windows/Gasmoxian/Network_PC/`.
- Código PS1: `decompile/General/AltMods/Gasmoxian/`.
- Mod de carga de pistas: `mods/Levels/PS1_TrackROM/`.
- Protocolo Gasmoxian: versión 3, ENet/UDP.
- Servidor: 16 salas; 8 jugadores por sala normal y 4 en torneo.

Se conserva el código fuente y sus avisos de autoría. Gasmoxian identifica en su código a Penta3, Anzu y Anfrost como autores del mod. El ModSDK original está publicado bajo GPL-3.0; ver `LICENSE`.

## Servidor local en el mismo PC

El servidor oficial de Gasmoxian ya permite elegir el puerto con `-p`. El cliente tiene un modo de servidor privado que lee `data/host/host.txt`. El paquete Windows x64 generado por GitHub Actions une ambos programas con un lanzador local.

1. Descargá el artefacto `gasmoxian-local-host-windows-x64` de la ejecución de **Build Gasmoxian local host (Windows x64)** y extraé el ZIP completo.
2. Abrí DuckStation, cargá la ROM con el mod Gasmoxian y asegurate de que el cliente pueda acceder a la memoria compartida de DuckStation (el cliente inspecciona un mapa de memoria de 8 MiB).
3. Ejecutá desde PowerShell:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\Start-LocalHost.ps1 -Nickname Player
   ```

4. En el menú de servidores de Gasmoxian elegí **PRIVATE SERVER / SERVIDOR PRIVADO**. El lanzador configura `127.0.0.1` y UDP `64001`, inicia `GServer.exe` y abre `GClient.exe`.
5. Cuando cerrás Gasmoxian Client, el lanzador detiene el servidor. Si necesitás detenerlo manualmente, ejecutá `Stop-LocalHost.ps1`.

El servidor escucha en todas las interfaces de red; el cliente del mismo PC usa `127.0.0.1`. Para que entren otros equipos de la misma LAN, compartiles la IP LAN que muestra el lanzador y configurá esa IP en su propio `data/host/host.txt`, manteniendo el puerto UDP `64001`. Para jugar desde Internet se necesita además permitir/reenviar ese puerto UDP en el router y el firewall; no se configura automáticamente.

El modo `-ServerOnly` inicia el servidor sin abrir el cliente:

```powershell
powershell -ExecutionPolicy Bypass -File .\Start-LocalHost.ps1 -ServerOnly
```

## Launcher de Windows: parchear y jugar

El workflow también genera el artefacto `ctr-gasmoxian-launcher-windows-x64`, un paquete para usuarios finales que incluye el launcher gráfico, el cliente/servidor Gasmoxian, los segmentos PS1 ya compilados y las herramientas de reconstrucción. No incluye el juego comercial ni los archivos de las pistas.

1. Descargá ese artefacto desde la ejecución exitosa de **Build Gasmoxian local host** y extraé el ZIP completo.
2. Ejecutá `CTR-Gasmoxian-Launcher.exe`. Si Windows bloquea el EXE, `Start-GasmoxianLauncher.bat` sirve como alternativa.
3. En **Parchear el juego**, seleccioná tu copia propia de CTR NTSC-U (`SCUS_944.26`) en BIN o CUE y elegí una carpeta de salida. Los CUE que contienen varios BIN no están admitidos.
4. Pulsá **Preparar y parchear**. La primera ejecución descarga Python portable y sus dependencias; también verifica CTR-tools y descarga Hasty Hedges/Wumpa World localmente. El launcher usa los segmentos compilados incluidos en el ZIP, por lo que no compila código MIPS en tu PC.
5. El resultado se guarda como `CTR-Gasmoxian-LGP.bin` y `CTR-Gasmoxian-LGP.cue`. El BIN original se copia al espacio de trabajo y nunca se modifica.
6. En **Jugar online**, escribí tu nickname y pulsá **PLAY**. El launcher descarga y configura DuckStation automáticamente, abre el CUE parcheado y espera a que Gasmoxian esté inicializado. Después abre Gasmoxian Client; en el menú del juego, elegí **PRIVATE SERVER**.

Al pulsar **Abrir CTR parcheado**, el launcher configura DuckStation automáticamente con un perfil por juego `gamesettings/SCUS-94426.ini`: `Console.Enable8MBRAM=true`, overclock de CPU 4× (400%, dentro del rango recomendado por OnlineCTR: 300–400%) y `Hacks.ExportSharedMemory=true`. La RAM ampliada y el overclock se aplican solo a CTR; las preferencias globales de vídeo, audio y controles se conservan. El perfil está basado en la configuración publicada por [OnlineCTR](https://www.online-ctr.com/download/duckstation-config/). El launcher espera a que el módulo Gasmoxian complete `StateZero` y marque `IsBootedPS1=1` antes de iniciar Gasmoxian Client; crear el mapa de memoria compartida por sí solo ya no se considera suficiente. Cerrá DuckStation antes de pulsar PLAY. La primera preparación puede tardar varios minutos y necesita conexión a Internet. El registro se guarda en `%LOCALAPPDATA%\PavoGasmoxianLauncher\logs\patch.log`.

El launcher validó el serial NTSC-U y reconstruyó una imagen desde un respaldo real sin modificar el original. La corrección que elimina la llamada prematura a `MainInit_JitPoolsNew(gGT)` en stage 0 permite avanzar hasta `LoadingStage=6`; la prueba actual queda esperando durante `Music_AsyncParseBanks` mientras procesa el primer banco HOWL. La lectura de memoria muestra `bankLoadStage=2`, `howlChainState=0` y `audioAllocSize=0x154F0`. El cliente Gasmoxian no se inicia durante esta prueba. Se añadieron marcadores temporales `0xD0`–`0xDA` en `Bank_AssignSpuAddrs` para localizar si el bloqueo ocurre en la lectura HOWL, `SpuWrite` o la transferencia SPU. El manifiesto está en `%LOCALAPPDATA%\\PavoGasmoxianLauncher\\last-build.json`.

## Compilación del cliente y servidor

El workflow `build-gasmoxian-local-host.yml` compila `GServer.vcxproj` y `GClient.vcxproj` en Windows x64, comprueba que el servidor reserve UDP `64001` y publica un artefacto de CI (no una Release). No compila PavoKick.

Para compilar manualmente desde Visual Studio 2022:

```powershell
msbuild mods/Windows/Gasmoxian/Network_PC/GServer/GServer.vcxproj /m /p:Configuration=Release /p:Platform=x64
msbuild mods/Windows/Gasmoxian/Network_PC/GClient/GClient.vcxproj /m /p:Configuration=Release /p:Platform=x64
```

## ROM y pistas LGP

El objetivo inicial sigue siendo integrar **Hasty Hedges** y **Wumpa World**, y no añadir otras pistas hasta validar esas dos. Ambas versiones publicadas en Project Saphi declaran compatibilidad de modo **Time Trial**; por eso el cliente online fuerza ese modo (sin objetos) para estos dos IDs, manteniendo el sincronizado de jugadores. Todavía falta validar la carrera dentro de DuckStation.

Descargá los cuatro archivos `.lev` y `.vrm` en `src/tracks/` y verificá sus SHA256 con:

```powershell
powershell -ExecutionPolicy Bypass -File .\Download-LgpTracks.ps1
```

El `.sca` de Saphi no se inyecta: la guía de CTR Custom Tracks usa el par LEV/VRM para construir la pista de PS1. Los assets descargados quedan ignorados por Git porque sus permisos de redistribución no están especificados.

El estado técnico y las validaciones pendientes están en [`TRACK-VALIDATION.md`](TRACK-VALIDATION.md).

## Gasmoxian PS1 y servidor local

`rebuild_PS1/buildList.txt` compila el módulo Gasmoxian como `GASMODSC.BIN` en `0x80700000`, la dirección desde la que `StateZero` lo carga. `rebuild_PS1/main.c` usa el cargador de pistas LGP, y el mismo build list incorpora los cuatro recursos LEV/VRM y los hooks de compatibilidad para los IDs `0x14` y `0x15`. El flag `USE_GASMOXIAN` se activa desde `config.json` para que los hooks del ejecutable y el módulo externo se compilen juntos.

El job `compile-ps1` del workflow **Build Gasmoxian local host (Windows x64)** ya compila y enlaza los segmentos MIPS, incluido `GASMODSC.bin`; no necesita incluir una copia del juego ni redistribuir los assets. Para construir la ISO final se necesita una copia propia NTSC-U en `build/ctr-u.bin` y los cuatro archivos LEV/VRM en `mods/Levels/PS1_TrackROM/src/tracks/`.

El workflow **Build Gasmoxian local host (Windows x64)** genera el servidor y cliente de PC. Su prueba ENet se conecta al servidor y verifica la respuesta `SG_ROOMS` v3 con 16 salas. El host espera `IsBootedPS1=1` (marcador de `octr_entryHook` dentro de `OnlineCTR`) antes de abrir `GClient.exe`. `Start-LocalHost.bat -ServerOnly` permite dejar solo el servidor activo para otros jugadores de la LAN.

Para el flujo manual del toolchain, el build final requiere una copia propia de CTR NTSC-U (`ctr-u.bin`) en `build/`, los cuatro archivos LEV/VRM y el entorno `psx-modding-toolchain`. El launcher gráfico automatiza esa preparación usando los segmentos compilados del artefacto. No se incluye ni se redistribuye una ROM comercial. Tampoco se publican los assets LGP: Project Saphi muestra los permisos como no especificados.

## Separación de proyectos

- `main`: PavoKick. No modificar desde esta rama.
- `work/pavo-ctr-online`: host Android LAN separado. No mezclar.
- `work/ctr-online-customtracks`: CTR PS1 + Gasmoxian + servidor PC local + pistas LGP.

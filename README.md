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

El workflow **Build Gasmoxian local host (Windows x64)** genera el servidor y cliente de PC. Su prueba ENet se conecta al servidor y verifica la respuesta `SG_ROOMS` v3 con 16 salas. Tras extraer el paquete, abrí la ROM Gasmoxian en DuckStation y ejecutá `Start-LocalHost.bat`; inicia `GServer.exe` en UDP `64001`, configura `data/host/host.txt` a `127.0.0.1`, abre `GClient.exe` y detiene el servidor al cerrar el cliente. `Start-LocalHost.bat -ServerOnly` permite dejar solo el servidor activo para otros jugadores de la LAN.

El build final de la ROM requiere una copia propia de CTR NTSC-U (`ctr-u.bin`) en el directorio `build/` y el entorno `psx-modding-toolchain`. No se incluye ni se redistribuye una ROM comercial. Tampoco se publicarán los assets LGP hasta aclarar sus permisos de redistribución: Project Saphi muestra los permisos como no especificados.

## Separación de proyectos

- `main`: PavoKick. No modificar desde esta rama.
- `work/pavo-ctr-online`: host Android LAN separado. No mezclar.
- `work/ctr-online-customtracks`: CTR PS1 + Gasmoxian + servidor PC local + pistas LGP.

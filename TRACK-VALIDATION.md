# Estado de las pistas LGP

## Assets obtenidos

Los cuatro archivos descargados localmente coinciden con los SHA256 publicados por Project Saphi. Los binarios se guardan en `mods/Levels/PS1_TrackROM/src/tracks/`, pero están excluidos de Git porque las páginas de ambas pistas indican que los permisos de redistribución no están especificados.

| Pista | Archivo | Tamaño | Verificación |
|---|---|---:|---|
| Hasty Hedges | `hastyhedges.lev` | 1,086,808 bytes | `35604E3C299AD6DBB8E67EBA43A659646A3CEFC4FF80BA0005CD2074704EDC51`; coincide con Saphi. `model_reader` r14 termina con `EndOfStreamException` en `SceneHeader.Read`. |
| Hasty Hedges | `hastyhedges.vrm` | 458,808 bytes | `D58A44CB6E32D7A924AB55767B65006954D87FE0A0264DCE2CBE7299C397AFB8`; coincide con Saphi. |
| Wumpa World | `wumpaworld.lev` | 1,027,048 bytes | `BBAB52F2C65C9C1AD7B697E168013FD849D7FE6AE8F0911AE361999F7C37A132`; coincide con Saphi. `model_reader` r14 termina con `Done!`. |
| Wumpa World | `wumpaworld.vrm` | 458,808 bytes | `27FE7959A7798C42EAD15015A78C9A38F3212507A154F66BEC9BC79B79C11CA9`; coincide con Saphi. |

El error del parser de Hasty Hedges no demuestra por sí solo que el juego no pueda cargar el LEV, pero impide darlo por validado. Hace falta probarlo en DuckStation con una ROM construida o conseguir una exportación corregida del autor.

## Compatibilidad de modo

Project Saphi publica ambas pistas con modo `Time Trial` solamente. La integración las fuerza a `TIME_TRIAL` para evitar tratarlas como arenas de batalla; el cliente online seguirá sincronizando los jugadores, pero esta configuración es sin objetos. La carrera multijugador real todavía debe probarse.

El formato `.sca` de Saphi no se usa en la carga de niveles de PS1: la guía de CTR Custom Tracks documenta el par `.lev` + `.vrm` para importar una pista.

## Pendiente antes de declarar terminado

- El módulo Gasmoxian ya está conectado al punto de carga del ejecutable: `Gasmods.c` se compila como el archivo externo `GASMODSC.BIN` en `0x80700000`, y el cargador LGP reemplaza `LOAD_A45_TenStages.c` en la build PS1. El job MIPS `compile-ps1` terminó correctamente en el run `50359725296`: produjo `mainc.bin`, `GASMODSC.bin`, `battle_runtimec.bin` y los demás segmentos, además de un ELF MIPS-I enlazado. Esta validación es de compilación/enlace; no es una ISO ejecutada.
- Confirmar el LEV de Hasty Hedges con el juego o una herramienta/parser compatible; el parser CTR-tools r14 no lo puede leer por completo.
- La imagen propia NTSC-U ya fue reconstruida: `CTR-Gasmoxian-LGP-20261218-183602.bin` (609,835,968 bytes, SHA256 `651770B11BC49C91E6A6E6AFC7DAC50629E4960AF72FBBF5C42DEEFF1E0A4A41`). El manifiesto local confirma que el BIN original quedó intacto (`originalPreserved=true`, SHA256 `F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0`).
- Probar ambas pistas dentro de DuckStation y confirmar salida, checkpoints, vueltas y fin de carrera.
- Probar al menos dos clientes contra el servidor local, incluido el host que también juega.

## Servidor local de PC

El workflow Windows x64 `Build Gasmoxian local host` compiló `GServer.exe`, `GClient.exe` y un cliente ENet de prueba. El run `50359725296` confirmó que el servidor reserva UDP `64001`, acepta la conexión de prueba y responde `SG_ROOMS` con protocolo v3 y 16 salas. El artefacto incluye ambos ejecutables, `data/host/host.txt` y los scripts PowerShell/BAT de inicio y cierre. Esto valida el handshake ENet y la lista de salas, no todavía una sesión de carrera desde DuckStation entre dos clientes reales.

## DuckStation y arranque Gasmoxian

- DuckStation instalado desde el release oficial Windows x64 `9630c98`, versión de archivo `0.1.13282`. El ZIP se verificó con SHA256 `C6053AEB3070496333321BF512E25D9C1A75094625005F904182E20053C54D84`.
- El perfil anterior escribía `CPU.RAMSize=8MB`, clave obsoleta para DuckStation actual. Se sustituyó por el perfil específico `gamesettings/SCUS-94426.ini` con `Console.Enable8MBRAM=true`, overclock CPU 4× (400%, dentro del rango recomendado por OnlineCTR: 300–400%) y `Hacks.ExportSharedMemory=true`, basado en el perfil publicado por OnlineCTR. Las opciones se aplican solo a CTR; el perfil global conserva vídeo, audio y controles.
- El host ya no inicia `GClient.exe` cuando solo aparece el mapa de memoria de DuckStation. Espera a que `StateZero` cargue `GASMODSC.BIN` y `octr_entryHook` escriba `OnlineCTR.IsBootedPS1=1` en el offset compartido `0xC00C`.
- La prueba de control con el BIN original avanza a la introducción (`GameLevelID=31`) y el contador de frames sigue aumentando. Las primeras ROM parcheadas quedaban en stage 0; después de quitar la inicialización JIT prematura, una ROM nueva avanza hasta `GameLevelID=38`, `LoadingStage=6`. Esto confirma que se superó el bloqueo inicial, pero todavía no se llega al menú ni al selector de servidores. `IsBootedPS1=1` y `ver_psx=3` siguen siendo marcadores tempranos y no prueban que el lobby esté listo.
- La última prueba de la ROM parcheada (Run70) queda en stage 6, dentro de `Music_AsyncParseBanks`, con el marcador `0xB1` al regresar al cargador. La lectura de `sdata` muestra `bankLoadStage=2`, `howlChainState=0`, `numAudioBanks=1`, `audioAllocSize=0x154F0`, `songLoadStage=3` y `XA_State=0`. El cliente Gasmoxian no estaba iniciado. El commit siguiente instrumenta `Bank_AssignSpuAddrs` con marcadores `0xD0`–`0xDA` para determinar si el avance se detiene al cerrar la cadena HOWL, al iniciar `SpuWrite` o al consultar la transferencia SPU.
- La inicialización JIT prematura en stage 0 quedó eliminada; la reserva de primitivas se mantiene en `0xA000` (dos buffers de 20 KiB, con el hueco `0x4400`) y los JIT pools se inicializan después de cargar el LEV. La prueba Run70 superó stage 0 y llegó a stage 6, por lo que el problema pendiente ya no es el bloqueo inicial. La reserva anterior de `0x200000` se descarta: no se demostró que el módulo se estuviera sobrescribiendo.

## Launcher de usuario final

`launcher/` contiene el frontend Windows PowerShell/WinForms y el helper de parcheado. El workflow empaqueta el launcher junto con los ejecutables Gasmoxian, los segmentos PS1 generados en el job MIPS, CTR-tools r14 y el runtime mínimo de `psx-modding-toolchain`. El juego original y los assets LGP no se distribuyen.

El helper trabaja sobre una copia aislada del proyecto y copia el BIN original a `build/ctr-u.bin`; el constructor produce un BIN/CUE nuevo. Descarga/verifica las pistas por SHA256, comprueba que el disco extraído contenga `SCUS_944.26`, y verifica que el hash del BIN de entrada no cambie. El launcher no necesita compilar MIPS localmente porque utiliza los segmentos del mismo run de Actions.

Se corrigió `plugins/plugin.py` para validar la presencia y salida de `bigtool.exe`, ejecutar la reconstrucción desde el directorio extraído (donde conviven `bigfile.txt` y `bigfile/`) y volver a extraer/verificar el `BIGFILE.BIG` resultante. `launcher/tests/test_ctr_plugin.py` cubre esa secuencia con un bigtool simulado. Aún falta ejecutar el launcher con un respaldo real y probar el resultado en DuckStation.
# NTSC-U custom-track image layout (Gasmoxian)

The NTSC-U retail `BIGFILE.BIG` extracted by CTR-tools has **608 entries**, indexed
0 through 607. The retail entries 221-224 are not spare track slots: `disc.json`
maps them to the Crystal Challenge, Arcade Adventure, Relic and Time Trial end-race
overlays. Putting `.lev`/`.vrm` files in `rebuild_PS1/buildList.txt` with those IDs
causes the ISO patcher to overwrite retail overlays, while the game loader still
tries to interpret those indices as track data. That layout is invalid and can
leave the game black-screening during startup/loading.

The correct NTSC-U layout is to preserve every retail entry and append four new
BIGFILE entries in this exact order:

| BIGFILE index | Asset | Track |
|---:|---|---|
| 608 | `levels\\tracks\\gasmoxian\\hastyhedges\\data.lev` | Hasty Hedges LEV |
| 609 | `levels\\tracks\\gasmoxian\\hastyhedges\\data.vrm` | Hasty Hedges VRM |
| 610 | `levels\\tracks\\gasmoxian\\wumpaworld\\data.lev` | Wumpa World LEV |
| 611 | `levels\\tracks\\gasmoxian\\wumpaworld\\data.vrm` | Wumpa World VRM |

`plugins/plugin.py` performs the insertion after CTR-tools extracts the retail
BIGFILE, checks the four source SHA-256 values, copies the assets, and appends
their paths to `bigfile.txt`. After rebuilding BIGFILE.BIG it extracts the new
archive again and verifies that the count is 612, indices 608-611 have the exact
path order in the source file list, and all four extracted files match their
expected hashes. CTR-tools reports the modified BIGFILE signature as unknown and
exports generic names (`file_0608.bin` through `file_0611.bin`) on re-extraction;
the verifier therefore checks those numeric positions and their bytes. ISO output
is not allowed to proceed if any of those checks fail.

`mods/Levels/PS1_TrackROM/src/LOAD_TenStages.c` loads LEV from 608/610 and VRM
from 609/611. The four retail overlay entries remain untouched. The `.lev` and
`.vrm` files must not be added as overlay records in either buildList.

The original NTSC-U BIN remains a separate, read-only input. A successful ISO
rebuild alone is not proof of a correct custom-track patch: verify the rebuilt
BIGFILE entry count/order/content first, then boot the image in DuckStation and
confirm the game reaches its menu and both custom tracks load.

## Estado de verificacion actual (2026-12-19)

- El workflow `Build Gasmoxian local host` del run `50515544958` termino con exito en sus tres trabajos: compilacion PS1, GClient/GServer Windows x64 y paquete del launcher. Los artefactos publicados incluyen los 15 segmentos PS1, el host local y el launcher.
- El loader normal LEV_SWAP marca el slot LEV con `flags |= 2` antes de encolar PTR. El callback LEV conserva `load_inProgress` y el callback PTR aplica la relocacion antes de permitir stage 7. Los casts de direcciones PS1 de 32 bits estan explicitos.
- La primera imagen local `Run79` se reconstruyo correctamente desde el BIN original y verifico el BIGFILE de 612 entradas, pero la prueba en DuckStation quedo en stage 5 con `queueReady == 2` y `load_inProgress == 1`. El cliente seguia esperando que cargara el binario Gasmoxian; esa imagen no se considera validada.
- La causa encontrada es la espera de `XA_boolFinished`: `DECOMP_CDSYS_XAPauseAtEnd` depende del IRQ SPU de fin de XA, que DuckStation puede no entregar. Mientras `XA_State` no vuelva a cero, `LOAD_NextQueuedFile` no inicia el siguiente bloque CD de 64 sectores. El loader de arranque ahora usa `DECOMP_CDSYS_XAPauseForce` durante las esperas de stage 5 y el parse HOWL de stage 6; el audio normal del juego conserva `XAPauseAtEnd` fuera de esa ruta de arranque.
- El BIN original de entrada es `Downloads/CTR - Crash Team Racing (USA)/CTR - Crash Team Racing (USA).bin`, SHA256 `F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0`. La reconstruccion anterior comprobo que el hash permanecio igual. La siguiente imagen debe reconstruirse con el nuevo force-pause y volver a probarse antes de declarar resuelto el arranque.
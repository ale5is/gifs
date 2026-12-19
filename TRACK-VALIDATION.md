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
- La prueba visual inicial se interpretó mal: `IsBootedPS1=1` y `ver_psx=3` solo prueban que se ejecutó el hook temprano de `StateZero`; no demuestran que el juego haya terminado de cargar el lobby. La ROM parcheada se queda en el segundo logo de PS1 incluso sin `GClient.exe`. La lectura compartida fue `GameLevelID=38`, `LoadingStage=0` y `readyToSend=0`; no se alcanzó el selector de servidores. En una prueba de control con el BIN original, el juego sí avanzó a `LoadingStage=-1`, `GameLevelID=31` y el contador de frames siguió aumentando; esa sesión aún estaba en la secuencia de introducción y no se usó para afirmar que el menú ya estuviera visible.
- La comparación del cargador encontró una diferencia concreta respecto al `LOAD_A45_TenStages.c` de referencia: el loader de pistas ejecutaba `MainInit_JitPoolsNew(gGT)` durante stage 0 para cutscenes/Adventure Arena/créditos, aunque la referencia deja ese bloque deshabilitado (`#if 0`) y la inicialización de JIT pools se realiza después de cargar el LEV, en stage 7. Con `USE_GASMOXIAN`, esa llamada crea pools para ocho jugadores y un pool de 1.200 partículas antes de que el LEV esté listo; además duplica la inicialización posterior. La revisión actual vuelve a la reserva de primitivas `0xA000` (dos buffers de 20 KiB, con el hueco `0x4400`) y elimina esa inicialización prematura. Es una hipótesis de bloqueo más sólida, pero todavía necesita recompilación y prueba visual. La reserva anterior de `0x200000` se descarta; no se demostró que el módulo se estuviera sobrescribiendo.

## Launcher de usuario final

`launcher/` contiene el frontend Windows PowerShell/WinForms y el helper de parcheado. El workflow empaqueta el launcher junto con los ejecutables Gasmoxian, los segmentos PS1 generados en el job MIPS, CTR-tools r14 y el runtime mínimo de `psx-modding-toolchain`. El juego original y los assets LGP no se distribuyen.

El helper trabaja sobre una copia aislada del proyecto y copia el BIN original a `build/ctr-u.bin`; el constructor produce un BIN/CUE nuevo. Descarga/verifica las pistas por SHA256, comprueba que el disco extraído contenga `SCUS_944.26`, y verifica que el hash del BIN de entrada no cambie. El launcher no necesita compilar MIPS localmente porque utiliza los segmentos del mismo run de Actions.

Se corrigió `plugins/plugin.py` para validar la presencia y salida de `bigtool.exe`, copiar temporalmente el directorio `bigfile/` al CWD que requiere bigtool y abortar si `BIGFILE.BIG` no se reconstruye. `launcher/tests/test_ctr_plugin.py` cubre esa secuencia con un bigtool simulado. Aún falta ejecutar el launcher con un respaldo real y probar el resultado en DuckStation.

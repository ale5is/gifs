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
- Ejecutar el launcher con una copia propia BIN/CUE NTSC-U y comprobar la creación de la imagen parcheada.
- Probar ambas pistas dentro de DuckStation y confirmar salida, checkpoints, vueltas y fin de carrera.
- Probar al menos dos clientes contra el servidor local, incluido el host que también juega.

## Servidor local de PC

El workflow Windows x64 `Build Gasmoxian local host` compiló `GServer.exe`, `GClient.exe` y un cliente ENet de prueba. El run `50359725296` confirmó que el servidor reserva UDP `64001`, acepta la conexión de prueba y responde `SG_ROOMS` con protocolo v3 y 16 salas. El artefacto incluye ambos ejecutables, `data/host/host.txt` y los scripts PowerShell/BAT de inicio y cierre. Esto valida el handshake ENet y la lista de salas, no todavía una sesión de carrera desde DuckStation entre dos clientes reales.

## Launcher de usuario final

`launcher/` contiene el frontend Windows PowerShell/WinForms y el helper de parcheado. El workflow empaqueta el launcher junto con los ejecutables Gasmoxian, los segmentos PS1 generados en el job MIPS, CTR-tools r14 y el runtime mínimo de `psx-modding-toolchain`. El juego original y los assets LGP no se distribuyen.

El helper trabaja sobre una copia aislada del proyecto y copia el BIN original a `build/ctr-u.bin`; el constructor produce un BIN/CUE nuevo. Descarga/verifica las pistas por SHA256, comprueba que el disco extraído contenga `SCUS_944.26`, y verifica que el hash del BIN de entrada no cambie. El launcher no necesita compilar MIPS localmente porque utiliza los segmentos del mismo run de Actions.

Se corrigió `plugins/plugin.py` para validar la presencia y salida de `bigtool.exe`, copiar temporalmente el directorio `bigfile/` al CWD que requiere bigtool y abortar si `BIGFILE.BIG` no se reconstruye. `launcher/tests/test_ctr_plugin.py` cubre esa secuencia con un bigtool simulado. Aún falta ejecutar el launcher con un respaldo real y probar el resultado en DuckStation.

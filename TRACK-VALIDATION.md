# Estado de las pistas LGP

## Assets obtenidos

Los cuatro archivos descargados localmente coinciden con los SHA256 publicados por Project Saphi. Los binarios se guardan en `mods/Levels/PS1_TrackROM/src/tracks/`, pero están excluidos de Git porque las páginas de ambas pistas indican que los permisos de redistribución no están especificados.

| Pista | Archivo | Tamaño | Verificación |
|---|---|---:|---|
| Hasty Hedges | `hastyhedges.lev` | 1,086,808 bytes | SHA256 coincide con Saphi; `model_reader` r14 termina con `EndOfStreamException` en `SceneHeader.Read`. |
| Hasty Hedges | `hastyhedges.vrm` | 458,808 bytes | SHA256 coincide con Saphi. |
| Wumpa World | `wumpaworld.lev` | 1,027,048 bytes | SHA256 coincide con Saphi; `model_reader` r14 termina con `Done!`. |
| Wumpa World | `wumpaworld.vrm` | 458,808 bytes | SHA256 coincide con Saphi. |

El error del parser de Hasty Hedges no demuestra por sí solo que el juego no pueda cargar el LEV, pero impide darlo por validado. Hace falta probarlo en DuckStation con una ROM construida o conseguir una exportación corregida del autor.

## Compatibilidad de modo

Project Saphi publica ambas pistas con modo `Time Trial` solamente. La integración las fuerza a `TIME_TRIAL` para evitar tratarlas como arenas de batalla; el cliente online seguirá sincronizando los jugadores, pero esta configuración es sin objetos. La carrera multijugador real todavía debe probarse.

El formato `.sca` de Saphi no se usa en la carga de niveles de PS1: la guía de CTR Custom Tracks documenta el par `.lev` + `.vrm` para importar una pista.

## Pendiente antes de declarar terminado

- El módulo Gasmoxian ya está conectado al punto de carga del ejecutable: `Gasmods.c` se compila como el archivo externo `GASMODSC.BIN` en `0x80700000`, y el cargador LGP reemplaza `LOAD_A45_TenStages.c` en la build PS1. El workflow de compilación MIPS debe confirmar que todos los símbolos y secciones enlazan.
- Confirmar el LEV de Hasty Hedges con el juego o una herramienta/parser compatible; el parser CTR-tools r14 no lo puede leer por completo.
- Compilar la ISO NTSC-U con una copia propia de `ctr-u.bin`, `psx-modding-toolchain` y los cuatro recursos de pista locales.
- Probar ambas pistas dentro de DuckStation y confirmar salida, checkpoints, vueltas y fin de carrera.
- Probar al menos dos clientes contra el servidor local, incluido el host que también juega.

## Servidor local de PC

El workflow Windows x64 `Build Gasmoxian local host` terminó correctamente en el run `50356265373`: compilaron `GServer.exe` y `GClient.exe`, y el smoke test confirmó que el servidor reserva UDP `64001`. El artefacto incluye ambos ejecutables, `data/host/host.txt` y los scripts PowerShell/BAT de inicio y cierre. Esto valida compilación y apertura del socket, no todavía una sesión de carrera entre dos clientes.

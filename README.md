# CTR Online Custom Tracks (NTSC-U)

Proyecto de integración de 19 pistas LRPG2 y dos pistas LGP (Hasty Hedges y Wumpa World) en CTR NTSC-U para Gasmoxian/OnlineCTR, con servidor local de PC y launcher Windows.

## Objetivo y estado

- Base: Crash Team Racing NTSC-U, serial SCUS-94426.
- Layout LGP: cuatro assets LEV/VRM anexados al BIGFILE, índices 608-611.
- Layout LRPG2: 38 assets LEV/VRM sustituyen slots retail auditados en índices 0-607.
- IDs candidatos: LRPG2 0-18 y LGP 20-21; los 19 mappings LRPG2 siguen `inferred` hasta confirmación en DuckStation.
- No reemplazar el BIN original del usuario.
- La compuerta de cola VRAM está incluida en la compilación PS1 de GitHub Actions run #231 (`37e91fc`); los tres trabajos de CI terminaron correctamente. La imagen ensamblada desde ese artefacto contiene 612 entradas, 38 reemplazos LRPG2, 574 entradas no objetivo idénticas y conserva LGP 608–611; el CUE apunta al BIN final correcto. En DuckStation, la excepción inicial `Cause=0x20` es una ruta BIOS `syscall` que retorna; el PC `0x80059D84` se explica por la reubicacion del BIOS shell: `0xBFC41D84` se copia desde `0xBFC18000` a RAM base `0x80030000`; el ejecutable del juego sobrescribe esa zona al cargarse. Es un wait pre-juego, distinto del wait GPUSTAT del juego en `0x8007545C-0x8007546C`. El wait del juego está condicionado por GPUSTAT bit 22 (interlace) y por un precheck de bit 31: en 240p salta a `0x80075474`; solo entra al loop en interlaced si el bit 31 aún no cambió. El loading-screen de stage7 activa `renderFlags & 0x1000`; `RenderVSYNC` llama `VSync(0)` mientras ese bit siga activo, por lo que el gate puede alcanzarse durante la carga. `B0070019` marca que el shared VRM inicial ya cargo y las VSync tempranas retornaron; no descarta una espera posterior en modo interlaced. La auditoria del codigo exacto DuckStation 0.1.13282 (`9630c98`) confirma que display-disable no detiene el CRTC. En el BIOS, la entrada al wait depende de `t0` (no del bit19). El init BIOS configura GP1(07h) inicialmente con Y1=16/Y2=256. El helper de rango del shell calcula Y1 desde el descriptor y Y2=Y1+altura (altura cero usa 240), con clamps; solo puede producir Y1=Y2 en casos límite, no por diseño para todos los argumentos. No se ha demostrado que se invoque antes del wait. En captura aislada run232 con el BIN/CUE run231 y BIOS SCPH-5501 v3.0A, el branch `0x80059D58` tuvo `t0=0`, `v1=0x14802000` (240p no entrelazado) y saltó a `0x80059D9C`: el wait BIOS se omitió en ese arranque. En fastboot aislado, el primer VSync del juego llegó a `0x80075474` con `s0=0x14002000` (bit 22=0), consistente con omitir también el wait del juego en ese frame temprano; todavía falta capturar el modo durante stage7. El trace viejo tenía `v1=0x14CE220A` (480i), por lo que corresponde a otro modo/contexto. En la sesión fastboot run232 posterior, el CPU quedó en `PC=0x80000080` (vector de excepción RAM), con `Cause=0x20000428` (Reserved Instruction) y luego `0x28040020` (Syscall); los primeros opcodes del vector (`68801FFF 9C800775 0000000C`) no son un handler R3000 válido. DuckStation GDB no expone EPC, por lo que el PC original que provocó la excepción sigue desconocido; esa sesión no llegó a stage7. `StartPaused` detuvo run232 después del BIOS init; la cola GP1 previa no se capturó. El helper `tools/diagnostics/capture_bios_gpustat_wait.ps1` registra branch y muestras BIOS/juego sin trace nativo; hace falta reiniciar con breakpoints ya armados para recuperar la historia GP1 inicial. El trace bruto viejo no se conserva; tampoco se descartan otros bloqueos de CD/cola. El selector/carga de pistas aún no se alcanzan. No promover mappings ni declarar compatibilidad hasta cargar pistas y completar carreras.

## Launcher Windows

El workflow Build Gasmoxian local host genera el paquete ctr-gasmoxian-launcher-windows-x64. Incluye launcher WinForms, GClient/GServer, segmentos PS1 compilados, CTR-tools r14, toolchain y un manifiesto CI con commit, workflow run, tamaños y SHA256.

1. Descargá el artefacto completo del último workflow exitoso y extraé el ZIP.
2. Ejecutá CTR-Gasmoxian-Launcher.exe. Start-GasmoxianLauncher.bat es una alternativa si Windows bloquea el EXE.
3. En Parchear el juego, seleccioná tu BIN NTSC-U propio o el CUE que referencia un único BIN.
4. Seleccioná tu `NEWUPDATE.xdelta` propio. Es obligatorio para poblar las 19 entradas LRPG2 del menú; el launcher valida su SHA256 y no distribuye el parche.
5. Elegí la carpeta de salida y pulsá Preparar e integrar 21 pistas.
6. El launcher valida el manifiesto CI, los 15 segmentos MIPS, GClient/GServer, CTR-tools r14 y el mapa de memoria. No compila MIPS en el PC del usuario.
7. Construye Gasmoxian+LGP desde el BIN limpio, verifica la base y luego importa los 19 pares LRPG2. La publicación exige 38 reemplazos, 574 entradas no objetivo intactas y los cuatro recursos LGP 608-611 protegidos.
8. La salida se publica mediante un único rename de directorio dentro de la carpeta elegida: `CTR-Gasmoxian-LRPG2/` contiene `CTR-Gasmoxian-LRPG2.bin`, `CTR-Gasmoxian-LRPG2.cue` y `CTR-Gasmoxian-LRPG2-import-report.json`. Un resultado LGP-only antiguo no habilita PLAY.
9. En Jugar online, escribí tu nickname y pulsá PLAY. El host inicia GServer, abre DuckStation con fastboot, espera el mapa compartido y después inicia GClient. En el menú Gasmoxian de CTR elegí PRIVATE SERVER.

DuckStation usa un perfil específico para SCUS-94426 con 8 MiB de RAM, overclock CPU 4× y exportación de memoria compartida. Los cambios son por juego y conservan BIOS, vídeo, audio y controles globales. El perfil parte de la configuración publicada por OnlineCTR.

GClient mantiene su propia compuerta de boot/versión. Si GClient termina, el host cierra DuckStation para no dejar una ventana negra huérfana. Detener sesión cierra cliente, servidor y emulador con PID/rutas validados.

## Parcheo de pistas LGP

El flujo original de CTR-ModSDK/Gasmoxian y su adaptación a este proyecto se
documentan paso a paso en [GASMOXIAN-CUSTOM-TRACK-PATCH-FLOW.md](docs/GASMOXIAN-CUSTOM-TRACK-PATCH-FLOW.md).

La fuente es el parche completo Lolo Racing GP:

- Página: https://www.mediafire.com/file/hm4lpcredjqwagn/LoloRacingGP.xdelta/file
- XDELTA: 85,740,124 bytes.
- SHA256 XDELTA: A26B20D8A93518A2A32112B5B8120DCBE3AE19B97F4D29E94111402D5617448D.
- SHA256 BIN original esperado: F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0.
- BIN LGP temporal: 573,584,592 bytes, SHA256 E16F47C4A1028940995CD50EFEFB1BFAC3AE1941F3B4B0A25B7CD9F6631B3EB0.
- BIGFILE.BIG: 278,501,376 bytes, 608 entradas, SHA256 F2F87BEDBF355DD307AE3CF4A01680DD17CEC8DADC50D0EBDBFF5A54465BD9FA.

El extractor toma los archivos 1P de island1 y temple1:

| Pista | Archivo | Tamaño | SHA256 |
|---|---|---:|---|
| Hasty Hedges | hastyhedges.lev | 1,154,660 | CB3F11A9E457E92CD118D28661923291E65C980B0F757A164FF71AA4425ADD0A |
| Hasty Hedges | hastyhedges.vrm | 458,808 | 6DC4DFBCE2BA1F380EC80FC1EF97AA7F0D0980885888A4E780AC0F7825C11CBB |
| Wumpa World | wumpaworld.lev | 1,194,264 | A0D91706532B52EA177505B5E5D575F3270B78621CAEAF7871E885CC80BDA647 |
| Wumpa World | wumpaworld.vrm | 458,808 | 161262F9EBC8B306E3D8FD83EEB66D427E438A9EFE7E1FDA672142A806651EA5 |

El script mods/Levels/PS1_TrackROM/Download-LgpTracks.ps1 aplica el parche completo en un directorio temporal, extrae BIGFILE con pydumpsxiso/bigtool, valida los cuatro SHA256 y guarda un manifiesto local. El XDELTA y los assets quedan en Downloads/CTR-Gasmoxian-Launcher-Windows-x64/cache y tracks/LGP1P. El autor no especifica permisos de redistribución: no subir el parche ni los assets a Git o a artefactos públicos.

## Integridad del BIGFILE

La base retail tiene 608 entradas. El layout final conserva el orden original y añade:

| Índice | Contenido |
|---:|---|
| 608 | Hasty Hedges LEV |
| 609 | Hasty Hedges VRM |
| 610 | Wumpa World LEV |
| 611 | Wumpa World VRM |

Los overlays 230 y 232 se recompilan intencionalmente para el código PS1. Las otras 606 entradas retail deben ser byte-identical. plugins/plugin.py captura tamaños/SHA256 antes de insertar los assets y verifica la reconstrucción. Build-GasmoxianBackup.ps1 hace una segunda comparación independiente antes de publicar.

La muestra pública CTR-ModSDK PS1_TrackROM reutiliza overlays 221/222 junto con un cargador y flujo de menú específicos para una pista custom. No es un layout intercambiable con Gasmoxian. Este proyecto preserva las entradas retail y usa 608-611.

## Loader y memoria PS1

GASMODSC.BIN se carga como módulo externo en 0x80700000. MEMPACK queda limitado a esa dirección para no sobrescribir el módulo. CI calcula el tamaño enlazado desde __mod_end, lo compara con el tamaño real del BIN y reserva el máximo de ambos (incluyendo BSS y cualquier cola del BIN); la reserva debe caber en 0xA0000. Dos buffers PrimMem externos de 0x1E000 bytes viven desde 0x807A0000 hasta 0x807DC000 y se reserva 0x24000 para stack. El build debe fallar si hay solapamiento.

- Stage 0 configura buffers PrimMem e inicializa JIT pools temprano para cutscenes, arena y créditos.
- Las carreras inicializan JIT pools después del LEV, en stage 7.
- Stage 8 restaura PrimMem dinámica.
- El LEV custom se reserva en MEMPACK a partir del tamaño real de su entrada BIGFILE, alineado a sector y con 0x20000 bytes extra para el último bloque CD asíncrono de 64 sectores. No usa una dirección fija que pueda ser pisada por los JIT pools de ocho jugadores; el bookmark del nivel recupera esa memoria en la siguiente carga.
- DriverMPK, HOWL, LEV y VRM avanzan por frame desde MainMain; LOAD_TenStages no drena la cola con bucles VSync bloqueantes.
- MainMain fuerza la pausa XA durante la carga si XA_State sigue activo, antes de bombear la cola CD.
- Stage 7 valida el puntero LEV antes de dereferenciarlo.
- Los IDs custom 20/21 reservan el clip buffer de 0x4000 words por jugador, como la muestra PS1_TrackROM de CTR-ModSDK; los demás niveles conservan su capacidad retail.
- VehBirth_TeleportSelf usa el scratchpad PS1 0x1F800108 y no reserva 4 KiB en la pila.
- Itemless desactiva pickups, pero las pistas custom mantienen ocho posiciones de spawn distintas.

## Servidor local

El workflow Windows x64 compila GServer.exe y GClient.exe y prueba ENet/SG_ROOMS v3 con 16 salas. Esto valida handshake y lista de salas, no una carrera real.

Start-LocalHost.ps1 inicia servidor, DuckStation y GClient en ese orden. local-server.pid registra PID y rutas exactas. Stop-LocalHost.ps1 valida el nombre y la ruta de cada proceso antes de detenerlo; CloseDuckStation permite cerrar la sesión completa. ServerOnly permite levantar solo GServer para otros clientes LAN.

## Herramientas y validación pendiente

- Creación de mapas: Blender/OBJ, CrashTeamEditor para geometría/colisión/rutas LEV, CTR-tools para VRM y CTR-ModSDK para buildList/BIN/CUE.
- Herramientas de reconstrucción fijadas: pydumpsxiso (se extraen solo su extensión y DLL de runtime del wheel pymkpsxiso 0.3.0, sin instalar/importar el wrapper inestable), CTR-tools bigtool r14 y el ejecutable oficial mkpsxiso 2.30.
- El parser CTR-tools puede no comprender todas las extensiones LEV; un error de parser no demuestra por sí solo que el juego no pueda cargarlo.

~~~powershell
python -m unittest discover -s launcher/tests -p 'test_*.py' -v
~~~

Pendiente antes de declarar terminado:

1. Ejecutar toda la suite Python y el workflow CI con los cambios actuales.
2. Descargar el nuevo paquete CI y construir una imagen desde el BIN original.
3. Confirmar 606 entradas retail intactas, overlays 230/232 reconstruidos y cuatro assets LGP anexados.
4. Probar que DuckStation llega al selector Gasmoxian y carga Hasty Hedges y Wumpa World.
5. Probar dos clientes y completar una carrera.

Hasta completar las pruebas runtime, no declarar resuelta la pantalla negra ni distribuir la imagen como validada.

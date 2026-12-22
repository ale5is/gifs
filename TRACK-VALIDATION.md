# CTR NTSC-U / Gasmoxian / custom LGP tracks

## Estado actual

La revisión actual incluye la corrección de liberación de la cola CD asíncrona, compilada por GitHub Actions #225 desde `d4ccc51`. El constructor generó una imagen base Gasmoxian+LGP y la segunda etapa importó los 19 pares LRPG2. Ambas imágenes superan la verificación estructural; la validación de arranque, selector y carga de pistas en DuckStation sigue pendiente. Las imágenes anteriores que mostraron pantalla negra no se consideran válidas para distribución.

No modificar ni sobrescribir el BIN original del usuario. El constructor trabaja sobre una copia y solo publica una nueva imagen después de validar el BIGFILE, el CUE y el hash del original.

## BIN original y parche oficial Gasmoxian

- BIN original NTSC-U: CTR - Crash Team Racing (USA).bin.
- Tamaño observado: 605,698,800 bytes.
- SHA256 original: F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0.
- Parche oficial: https://github.com/kkv0n/Penguin-MODSK/releases/download/Patch/octr_gasmoxian.xdelta
- SHA256 del parche oficial: D4E9BA448369B9AC6CB179D16E19052C74763D0ECA619599ECBE9529C9485AE8.
- xdelta3 oficial fijado: Gasmox-Launcher commit b796ab884e4248b7e8242f03e671bedb5cabd82f, versión 3.0.11.1, SHA256 00DD3399D8D7B16F2D1670733285F4C1BBA2C9B1A143FCA9C538C6BB9F01C279.
- BIN base oficial Gasmoxian reconstruido: 606,366,768 bytes, SHA256 CC03EEB8EB36E848A978564A53C073234E07544E0E0B94A762DD81561B7C4E07.

El launcher aplica el parche oficial al BIN limpio. No usa una ISO ya parcheada como entrada y no agrega dos registros XML para GASMODSC.BIN: reemplaza el registro del módulo raíz que ya viene en la base oficial.

## Pistas: comparación con Lolo Racing GP

La fuente de las pistas es el parche completo de Lolo Racing GP:

- Página del parche: https://www.mediafire.com/file/hm4lpcredjqwagn/LoloRacingGP.xdelta/file
- Tamaño del XDELTA: 85,740,124 bytes.
- SHA256 del XDELTA: A26B20D8A93518A2A32112B5B8120DCBE3AE19B97F4D29E94111402D5617448D.
- BIN temporal reconstruido desde el BIN original: 573,584,592 bytes.
- SHA256 de ese BIN temporal: E16F47C4A1028940995CD50EFEFB1BFAC3AE1941F3B4B0A25B7CD9F6631B3EB0.
- BIGFILE.BIG extraído: 278,501,376 bytes, 608 entradas, SHA256 F2F87BEDBF355DD307AE3CF4A01680DD17CEC8DADC50D0EBDBFF5A54465BD9FA.

El constructor extrae las variantes 1P de island1 y temple1. No utiliza los assets Time Trial de Project Saphi, cuyos LEV no son los mismos.

| Pista | Archivo | Tamaño | SHA256 |
|---|---|---:|---|
| Hasty Hedges | hastyhedges.lev | 1,154,660 | CB3F11A9E457E92CD118D28661923291E65C980B0F757A164FF71AA4425ADD0A |
| Hasty Hedges | hastyhedges.vrm | 458,808 | 6DC4DFBCE2BA1F380EC80FC1EF97AA7F0D0980885888A4E780AC0F7825C11CBB |
| Wumpa World | wumpaworld.lev | 1,194,264 | A0D91706532B52EA177505B5E5D575F3270B78621CAEAF7871E885CC80BDA647 |
| Wumpa World | wumpaworld.vrm | 458,808 | 161262F9EBC8B306E3D8FD83EEB66D427E438A9EFE7E1FDA672142A806651EA5 |

Las variantes 1P contienen las ocho posiciones DriverSpawn y las cabeceras de navegación necesarias para los ocho jugadores online. El archivo SCA no se inyecta: el juego carga el par LEV/VRM.

Además de tamaño/SHA256, el extractor valida que cada LEV use mapa de punteros PSX embebido, que la tabla de relocación cierre exactamente al final del archivo, que todos sus offsets estén alineados/dentro del LEV y que existan ocho posiciones DriverSpawn distintas. El detalle de la comparación de la imagen LGP completa está en docs/LGP-PORT-AUDIT.md.

El script mods/Levels/PS1_TrackROM/Download-LgpTracks.ps1:

1. Comprueba el SHA256 del BIN original antes de aplicar el parche.
2. Resuelve el enlace de descarga desde la página estable de MediaFire.
3. Verifica tamaño y SHA256 del XDELTA.
4. Aplica el parche en un directorio temporal con xdelta3.
5. Verifica el BIN temporal completo y el BIGFILE extraído.
6. Extrae con pydumpsxiso y bigtool las cuatro variantes 1P.
7. Verifica cada archivo y escribe un manifiesto local con procedencia y hashes.
8. Copia los cuatro archivos al directorio de trabajo del constructor.

El XDELTA y los assets se guardan localmente en Downloads/CTR-Gasmoxian-Launcher-Windows-x64/cache y tracks/LGP1P. El autor no especifica permisos de redistribución: no subir esos archivos al repositorio ni incluirlos en artefactos públicos.

## Segunda etapa: LRPG2

El parche `NEWUPDATE.xdelta` es una transformación independiente desde el mismo BIN retail limpio; no se aplica en cadena sobre el BIN LGP. `tools/lrpg2_tracks/import_tracks.py build` reconstruye su BIGFILE y sustituye 19 pares LEV/VRM dentro de las posiciones retail 0-607 de una imagen Gasmoxian+LGP ya construida.

- SHA256 de `NEWUPDATE.xdelta`: `917ABDF79AE8EDEAE3DBE26FE85EDC8E3AE60E360D2118E44A9616F0A7140500`.
- BIN LRPG2 reconstruido desde retail: 647,183,376 bytes, SHA256 `B74C0CE0153C69572A410F72753C0F845401FAE01276EE8E0A3843265218DA7B`.
- La segunda etapa reemplaza 38 entradas (19 pares), verifica 574 entradas no objetivo y protege los recursos LGP anexados en 608-611.
- La imagen run225 resultante mide 617,992,704 bytes y tiene SHA256 `8866F0C0002662C322694978688AC4F1410743A3EDF4CF827478158EB931E5A1`.
- Los 19 nombres y candidatos `game_level_id` continúan con `mapping_status=inferred`; no se deben promover a confirmados sin ver el selector y cargar cada pista.

La orquestación del launcher exige `NEWUPDATE.xdelta`, valida su hash contra `source_profiles.json`, ejecuta `import_tracks.py build` después de verificar la base Gasmoxian+LGP y publica `CTR-Gasmoxian-LRPG2.bin/.cue` junto con `import-report.json` dentro de una carpeta `CTR-Gasmoxian-LRPG2` bajo el destino elegido. Los tres archivos se hacen visibles juntos mediante un único rename de directorio en el mismo volumen; una carpeta de versión existente no se sobrescribe. La prueba completa de este nuevo flujo del launcher todavía está pendiente; el run225 descrito arriba se construyó con el flujo de dos etapas anterior.

## Layout BIGFILE de la imagen final

CTR NTSC-U contiene 608 entradas retail, índices 0-607. El layout custom de este proyecto conserva ese orden y anexa cuatro recursos:

| Índice | Asset |
|---:|---|
| 608 | Hasty Hedges LEV |
| 609 | Hasty Hedges VRM |
| 610 | Wumpa World LEV |
| 611 | Wumpa World VRM |

Los overlays 230 y 232 se recompilan intencionalmente para el código PS1 del proyecto. Las otras 606 entradas retail deben permanecer byte-identical. El plugin CTR-tools captura un manifiesto de tamaño/SHA256 de las 608 entradas antes de anexar las pistas y verifica la reconstrucción; el constructor del launcher hace además una comparación independiente entre la base oficial Gasmoxian y el BIN final.

La muestra pública CTR-ModSDK PS1_TrackROM reutiliza los overlays 221/222 y cambia conjuntamente el cargador, las direcciones fijas y el flujo de menú para un modo custom de una sola pista. Es una muestra coordinada, no un layout intercambiable con Gasmoxian. Este proyecto conserva las entradas retail y utiliza 608-611.

Los parches públicos de una pista de Lolo inspeccionados reemplazan recursos retail del grupo island1 y pueden modificar ejecutable/overlays/audio. Esos parches individuales no demuestran por sí solos el layout interno del LGP completo. Para esta integración se inspeccionó y extrajo el parche completo, sin asumir que las variantes TT/AI individuales sean equivalentes.

## Mapa de memoria PS1

GASMODSC.BIN se carga como módulo externo en 0x80700000. Por eso ResetPsxGlobals no puede ampliar MEMPACK hasta 0x807FF800: el heap se limita a 0x80700000 para no sobrescribir código del módulo.

| Región | Dirección |
|---|---|
| Fin de MEMPACK | 0x80700000 |
| Base del módulo Gasmoxian | 0x80700000 |
| Ventana máxima reservada al módulo | 0x000A0000 bytes |
| Inicio de buffers PrimMem externos | 0x807A0000 |
| Tamaño de cada buffer PrimMem | 0x0001E000 bytes |
| Fin de los dos buffers | 0x807DC000 |
| Reserva de stack | 0x00024000 bytes, hasta 0x80800000 |

El build debe fallar si la reserva real de GASMODSC supera 0xA0000 o si invade el área PrimMem. CI calcula el tamaño enlazado desde __mod_end en debug/mod.elf, lo compara con el tamaño del BIN y reserva el máximo de ambos; registra por separado BSS y bytes finales del BIN fuera de __mod_end. Los buffers externos permiten que el lobby use primitivas antes de cargar una pista; stage 8 vuelve a crear PrimMem dinámica para las carreras.

Para el bloqueo anterior a IsBootedPS1, StateZero registra 0xB0070001 antes de leer GASMODSC.BIN, 0xB0070002 al terminar la lectura, 0xB00700FF si devuelve null y octr_entryHook registra 0xB0070003 al alcanzar el hook. GClient informa el marcador, tamaño del módulo, estado principal y estado de drivers; mientras IsBootedPS1 siga en cero repite el diagnóstico cada cinco segundos. Es diagnóstico, no una declaración de que el arranque ya esté corregido.

## Loader y orden de inicialización

- Stage 0 limpia los punteros LEV/PatchMem de la carga anterior, configura los buffers PrimMem externos y crea JIT pools temprano para cutscenes, Adventure Arena y créditos. El lobby Gasmoxian es una cutscene.
- Las carreras conservan la inicialización JIT después de cargar el LEV, en stage 7.
- Stage 8 restaura MainInit_PrimMem dinámica para los IDs de carrera.
- MainDB_GetClipSize conserva las capacidades retail y reserva 0x4000 words para los IDs custom 20/21, siguiendo el clip_buffer.c de CTR-ModSDK PS1_TrackROM. MainInit_JitPoolsNew multiplica ese valor por cuatro por jugador (64 KiB por jugador custom).
- Stage 4 encola DriverMPK. Stage 5 espera el callback mediante la compuerta común de carga y después continúa con HOWL; no drena la cola con un bucle bloqueante.
- Stage 6 avanza Music_AsyncParseBanks por frame y encola LEV/VRM. MainMain bombea la cola una vez por frame.
- Los LEV custom se alojan en MEMPACK con tamaño tomado del BIGFILE, redondeo a 0x800 y 0x20000 bytes de margen para la lectura asíncrona en bloques de 64 sectores. El buffer queda retenido por el bookmark de la carga y se recupera al iniciar el siguiente nivel.
- Durante mainGameState 3, MainMain usa XAPauseForce si XA_State sigue activo antes de procesar la cola CD. Fuera de esa ruta de carga, se conserva el comportamiento normal de XAPauseAtEnd.
- Stage 7 valida que ptrLEV_DuringLoading sea una dirección PS1 alineada y dentro de RAM antes de asignarla a level1 o llamar Load_Gasmox.
- VehBirth_TeleportSelf usa el scratchpad PS1 en 0x1F800108 en lugar de reservar 4 KiB en la pila del hilo principal.
- USE_ITEMLESS desactiva pickups, pero no colapsa los ocho spawn slots de las pistas custom: los IDs 20/21 conservan el orden 0-7.

El diagnóstico de boot se limpia en cada octr_entryHook. Los marcadores fuera de OnlineCTR no se deben interpretar como prueba de una etapa alcanzada si no fueron reiniciados en el arranque actual.

## Launcher, CI y servidor local

El workflow Build Gasmoxian local host genera los segmentos PS1, GClient.exe y GServer.exe. Actions #225 (`50927856741`, commit `d4ccc51`) compiló/linkó el código MIPS, compiló GClient/GServer y publicó el paquete Windows x64. `build-info.json` contiene schema_version 2, commit, workflow run, tamaño/SHA256 de cada segmento, hashes de los ejecutables y mapa de memoria. El launcher rechaza paquetes antiguos o archivos que no coincidan con ese manifiesto.

El constructor aplica el parche oficial Gasmoxian al BIN limpio, extrae el LGP completo para obtener las variantes 1P, reconstruye la imagen y verifica el BIGFILE antes de publicarla. En run225 la salida base fue `CTR-Gasmoxian-LGP.bin` (610,127,616 bytes, SHA256 `2F53DA9AD76FB77E81A5061F567E26526CB150CF3E6FE1C9A6EE7A915560B048`): 606 entradas retail intactas, overlays 230/232 reconstruidos y cuatro assets LGP anexados. El importador LRPG2 produjo después la imagen de 612 entradas descrita arriba. El BIN original permaneció intacto.

Start-LocalHost.ps1 inicia GServer, abre DuckStation con fastboot, espera el mapa compartido y luego inicia GClient. GClient conserva su propia compuerta de boot/versión. El archivo local-server.pid registra PID y rutas exactas de cliente, servidor y DuckStation. Stop-LocalHost.ps1 valida nombre/ruta antes de detenerlos; la opción CloseDuckStation cierra la sesión completa. Si GClient termina, el host cierra DuckStation para no dejar una ventana negra huérfana.

El test ENet del workflow valida la respuesta SG_ROOMS v3 con 16 salas. Esto no sustituye una prueba real de carrera con dos clientes.

## Herramientas de mapas y límites

- Flujo de creación documentado: Blender/OBJ, CrashTeamEditor para geometría/colisión/rutas LEV, CTR-tools para preparar/exportar VRM, y CTR-ModSDK/Crash Team Modding para buildList y BIN/CUE.
- El parser CTR-tools r14 puede no comprender todas las extensiones de algunos LEV; un error del parser no demuestra por sí solo que el juego no pueda cargarlo.
- El constructor usa pydumpsxiso para extracción y el ejecutable oficial mkpsxiso 2.30 (SHA256 fijado) para reconstruir. El módulo Python del toolchain se parchea para invocar ese ejecutable y no importa ni instala el wrapper pymkpsxiso 0.3.0. CTR-tools bigtool r14 y xdelta3 3.0.11.1 también quedan fijados por versión/hash.
- No asumir que la herramienta VRM Replacement mencionada en créditos de Lolo es equivalente al flujo VRAM/VRM de CTR-tools sin una versión verificable.

## Verificación y pendientes

Comprobado en la revisión run225:

- 110/110 pruebas Python y los siete contratos PowerShell locales pasaron.
- Actions #225 compiló/linkó el código MIPS y compiló GClient/GServer; el paquete Windows x64 pasó su validación de manifiesto.
- El constructor verificó las 606 entradas retail, los overlays 230/232 y los cuatro recursos LGP 608-611; el importador LRPG2 verificó 38 reemplazos y 574 entradas no objetivo sin alterar 608-611.
- El módulo `GASMODSC.BIN` del paquete tiene 576,812 bytes y SHA256 `627D26B7665A3AAF140E77A08251031063A41AE4938AB333F2202F31AF874A38`; coincide con el pin `gasmoxian_module_sha256` del perfil LRPG2.
- El BIN original conserva el SHA256 `F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0`.

Pendiente:

1. Registrar el resultado completo de la sesión DuckStation run225 actualmente abierta con la imagen LRPG2. No reutilizar los valores GDB de imágenes anteriores: el BIN y el módulo de run225 tienen hashes distintos.
2. Confirmar visualmente el selector Gasmoxian y cargar individualmente Hasty Hedges, Wumpa World y las 19 pistas LRPG2; sus asignaciones siguen inferidas.
3. Ejecutar el constructor integrado con el BIN y `NEWUPDATE.xdelta` reales; verificar que publica el mismo hash LRPG2 run225 y que falta/parche incorrecto no deja `last-build.json` ni habilita PLAY.
4. Iniciar GClient/GServer con el perfil oficial y probar al menos dos clientes hasta completar una carrera.

Hasta completar los pasos runtime y la prueba end-to-end del nuevo launcher, no declarar resuelta la pantalla negra ni distribuir la imagen como validada.

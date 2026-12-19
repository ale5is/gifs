# CTR NTSC-U / Gasmoxian / custom LGP tracks

## Estado actual

La integración está en una nueva revisión estructural del loader y del constructor de imágenes. Las pruebas estáticas locales pasan, pero la compilación MIPS de estos últimos cambios y el arranque real en DuckStation todavía están pendientes. Las imágenes de pruebas anteriores que mostraron pantalla negra no se consideran válidas para distribución.

No modificar ni sobrescribir el BIN original del usuario. El constructor trabaja sobre una copia y solo publica una nueva imagen después de validar el BIGFILE, el CUE y el hash del original.

## BIN original y parche oficial Gasmoxian

- BIN original NTSC-U: CTR - Crash Team Racing (USA).bin.
- Tamaño observado: 606,366,768 bytes.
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

El workflow Build Gasmoxian local host genera los segmentos PS1, GClient.exe y GServer.exe. build-info.json contiene schema_version 2, commit, workflow run, tamaño/SHA256 de cada segmento, hashes de los ejecutables y mapa de memoria. El launcher rechaza paquetes antiguos o archivos que no coincidan con ese manifiesto.

El constructor aplica el parche oficial Gasmoxian al BIN limpio, extrae el LGP completo para obtener las variantes 1P, reconstruye la imagen y verifica el BIGFILE antes de publicarla. La salida usa CTR-Gasmoxian-LGP.bin y CTR-Gasmoxian-LGP.cue; después de una publicación correcta elimina las imágenes timestamped anteriores de este launcher. El BIN original permanece intacto.

Start-LocalHost.ps1 inicia GServer, abre DuckStation con fastboot, espera el mapa compartido y luego inicia GClient. GClient conserva su propia compuerta de boot/versión. El archivo local-server.pid registra PID y rutas exactas de cliente, servidor y DuckStation. Stop-LocalHost.ps1 valida nombre/ruta antes de detenerlos; la opción CloseDuckStation cierra la sesión completa. Si GClient termina, el host cierra DuckStation para no dejar una ventana negra huérfana.

El test ENet del workflow valida la respuesta SG_ROOMS v3 con 16 salas. Esto no sustituye una prueba real de carrera con dos clientes.

## Herramientas de mapas y límites

- Flujo de creación documentado: Blender/OBJ, CrashTeamEditor para geometría/colisión/rutas LEV, CTR-tools para preparar/exportar VRM, y CTR-ModSDK/Crash Team Modding para buildList y BIN/CUE.
- El parser CTR-tools r14 puede no comprender todas las extensiones de algunos LEV; un error del parser no demuestra por sí solo que el juego no pueda cargarlo.
- El constructor usa pydumpsxiso para extracción y el ejecutable oficial mkpsxiso 2.30 (SHA256 fijado) para reconstruir. El módulo Python del toolchain se parchea para invocar ese ejecutable y no importa ni instala el wrapper pymkpsxiso 0.3.0. CTR-tools bigtool r14 y xdelta3 3.0.11.1 también quedan fijados por versión/hash.
- No asumir que la herramienta VRM Replacement mencionada en créditos de Lolo es equivalente al flujo VRAM/VRM de CTR-tools sin una versión verificable.

## Verificación y pendientes

Comprobado localmente en esta revisión:

- 53 pruebas Python de loader, BIGFILE, parche base, estructura LEV y launcher pasaron; también pasaron los seis scripts PowerShell de DuckStation, mkpsxiso, orden del host, CD asíncrono, attach temprano de GClient e intro skip.
- GClient ahora lee el tail de diagnóstico `0x8000C3F0..0x8000C3FC` fuera de `OnlineCTR`: marcador de arranque, tamaño del módulo, estado principal y estado de inicialización de drivers. Esto permite distinguir fallo de lectura CD, hook no alcanzado y bloqueo posterior sin escribir en la estructura de red.
- Los cinco scripts PowerShell modificados pasaron el parser de PowerShell.
- xdelta3 3.0.11.1 aplicó el parche completo LGP y produjo exactamente el tamaño y SHA256 esperados.
- Los cuatro assets LGP 1P en src/tracks coinciden con el manifiesto y los hashes fijados.
- El BIN original conserva el SHA256 esperado.

Pendiente:

1. Confirmar el workflow Actions #128: compilación/link MIPS, cliente/servidor Windows, prueba ENet y validación del manifiesto schema 2. El #127 compiló MIPS y GServer/GClient, pero el empaquetado detectó aritmética PowerShell con direcciones hexadecimales de 32 bits; ahora se convierten a Int64 antes de comparar.
2. Descargar el nuevo paquete CI y construir una imagen nueva desde el BIN original.
3. Confirmar que la comparación BIGFILE da 606 entradas intactas, overlays 230/232 reconstruidos y cuatro assets anexados.
4. Probar en DuckStation que el loader llega al selector Gasmoxian, inicia GClient y permite cargar Hasty Hedges y Wumpa World.
6. Probar al menos dos clientes contra el servidor local y completar una carrera.

Hasta completar los pasos runtime, no declarar corregida la pantalla negra ni distribuir la imagen como validada.

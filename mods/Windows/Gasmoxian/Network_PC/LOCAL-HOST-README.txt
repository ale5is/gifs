SERVIDOR LOCAL GASMOXIAN - WINDOWS X64

El cliente y el servidor incluidos están compilados con el runtime estático de MSVC.

1. Ejecutá Start-LocalHost.bat. El nombre predeterminado es Player; podés cambiarlo:
   Start-LocalHost.bat -Nickname Ale
2. Para iniciar la partida automáticamente, pasá también -DuckStationExe y -GameCue
   con las rutas al ejecutable de DuckStation y al CUE parcheado.
3. El script inicia GServer, comprueba UDP 64001, abre DuckStation y espera el mapeo
   duckstation_<PID>. En cuanto existe, inicia GClient; no espera a que CTR termine
   de arrancar porque ese gate lo gestiona el propio cliente.
4. En el selector de servidor de la PS1 elegí PRIVATE SERVER / SERVIDOR PRIVADO.
5. El cliente local se conecta a 127.0.0.1 por UDP 64001.
6. Al cerrar GClient, el script detiene GServer. También podés usar Stop-LocalHost.bat.

El servidor escucha en todas las interfaces de red. Para que entren otras PC de tu
LAN, usá la IPv4 LAN de esta PC en su archivo data/host/host.txt y mantené el puerto
UDP 64001. Windows Firewall puede pedir permiso para GServer. Para jugar por Internet
también necesitás permitir y redirigir UDP 64001 en el router; este paquete no cambia
el firewall ni el router automáticamente.

Modo solo servidor: Start-LocalHost.bat -ServerOnly. Abrí DuckStation y GClient.exe
manualmente desde esta misma carpeta; iniciá GClient cuando exista duckstation_<PID>.

GClient necesita que DuckStation exporte su memoria compartida y use 8 MiB de RAM.
En settings.ini se requieren estos valores:

[CPU]
RAMSize=8MB

[Hacks]
ExportSharedMemory=true

El launcher integrado configura estos valores automáticamente y guarda una copia de
seguridad de settings.ini. Si usás solo este paquete de servidor, agregalos manualmente
en el settings.ini de DuckStation. GClient busca el mapeo duckstation_<PID>; si no existe,
no podrá leer la RAM del juego.

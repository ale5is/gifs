SERVIDOR LOCAL GASMOXIAN - WINDOWS X64

El cliente y el servidor incluidos están compilados con el runtime estático de MSVC.

1. Ejecutá Start-LocalHost.bat. El nombre predeterminado es Player; podés cambiarlo:
   Start-LocalHost.bat -Nickname Ale
2. Para iniciar la partida automáticamente, pasá también -DuckStationExe y -GameCue
   con las rutas al ejecutable de DuckStation y al CUE parcheado.
3. Por defecto inicia un cliente. Para una carrera local de dos jugadores usá
   Start-LocalHost.bat -ClientCount 2 -DuckStationExe "C:\DuckStation\duckstation-qt-x64-ReleaseLTCG.exe" -GameCue "C:\CTR\SCUS-94426.cue".
   El launcher inicia un único GServer y dos procesos DuckStation independientes con
   el mismo CUE parcheado; espera duckstation_<PID> para cada proceso y arranca
   GClient Player1 y GClient Player2 con sus PIDs explícitos. Ambos usan el mismo
   endpoint de data/host/host.txt. El modo predeterminado conserva el nickname -Nickname.
4. El launcher no espera a que CTR termine de arrancar porque ese gate lo gestiona
   cada GClient.
5. En el selector de servidor de cada PS1 elegí PRIVATE SERVER / SERVIDOR PRIVADO.
6. Los clientes locales se conectan al mismo host (127.0.0.1 por UDP 64001).
7. Al cerrar cualquiera de los clientes, el launcher finaliza la sesión completa y
   limpia ambos GClient, ambos DuckStation y el único GServer. También podés usar
   Stop-LocalHost.bat.

El launcher inicia el host local ligado exclusivamente a 127.0.0.1 para que una
prueba local no exponga el servidor a la LAN. La seleccion de servidores remotos
omite el proceso GServer local y escribe el endpoint remoto en data/host/host.txt.
El navegador usa GServerProbe.exe para comprobar el handshake ENet v3 y la respuesta
de 16 salas antes de habilitar la conexion remota.

Modo solo servidor: Start-LocalHost.bat -ServerOnly. Abri DuckStation y GClient.exe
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

GClient.exe mantiene compatibilidad con `GClient.exe [Nickname]` y acepta además
`GClient.exe [Nickname] --duckstation-pid <PID>` (también `--duckstation-pid=<PID>`).
Con un PID explícito valida que el proceso sea DuckStation y se conecta directamente
a `duckstation_<PID>` sin mostrar el selector interactivo. El PID debe ser decimal,
positivo y corresponder a un proceso DuckStation accesible.

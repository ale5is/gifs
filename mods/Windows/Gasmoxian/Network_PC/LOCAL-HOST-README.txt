SERVIDOR LOCAL GASMOXIAN - WINDOWS X64

El cliente y el servidor incluidos están compilados con el runtime estático de MSVC.

1. Abrí DuckStation y cargá primero tu imagen de CTR con Gasmoxian.
2. Ejecutá Start-LocalHost.bat. El nombre predeterminado es Player; podés cambiarlo:
   Start-LocalHost.bat -Nickname Ale
3. En el selector de servidor de la PS1 elegí PRIVATE SERVER / SERVIDOR PRIVADO.
4. El cliente local se conecta a 127.0.0.1 por UDP 64001.
5. Al cerrar GClient, el script detiene GServer. También podés usar Stop-LocalHost.bat.

El servidor escucha en todas las interfaces de red. Para que entren otras PC de tu
LAN, usá la IPv4 LAN de esta PC en su archivo data/host/host.txt y mantené el puerto
UDP 64001. Windows Firewall puede pedir permiso para GServer. Para jugar por Internet
también necesitás permitir y redirigir UDP 64001 en el router; este paquete no cambia
el firewall ni el router automáticamente.

Modo solo servidor: Start-LocalHost.bat -ServerOnly. Luego abrí GClient.exe manualmente
desde esta misma carpeta cuando DuckStation ya esté ejecutando la partida.

GClient necesita el mapeo de memoria compartida de DuckStation (8 MiB) y detecta el
proceso por su nombre. Si dice que DuckStation no está disponible, comprobá que el
juego esté iniciado y que el emulador exponga la interfaz de memoria compartida esperada.

GASMOXIAN LOCAL HOST - WINDOWS X64

The bundled server and client are built with the static MSVC runtime.

1. Start DuckStation and load your Gasmoxian-enabled CTR image first.
2. Double-click Start-LocalHost.bat. Add a nickname if desired:
   Start-LocalHost.bat -Nickname Player
3. In the PS1 server selector, choose PRIVATE SERVER.
4. The local client connects to 127.0.0.1 on UDP port 64001.
5. Closing GClient stops the local server. If needed, use Stop-LocalHost.bat.

The server listens on all network interfaces. For other PCs on your LAN,
use the host PC's LAN IPv4 address in their data/host/host.txt and keep UDP
port 64001. Internet play additionally requires firewall and router UDP
port forwarding. This package does not configure those settings.

GClient needs DuckStation's shared memory mapping (8 MiB) and detects the
DuckStation process by name. If it reports that DuckStation is not available,
check that the game is already running and that the emulator exposes the
expected shared-memory interface.

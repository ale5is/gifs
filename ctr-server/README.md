# Pavo CTR Server (Android)

Standalone Android app module for locally hosting the Gasmoxian ENet server.
The host runs on the phone itself; no always-on PC or public VPS is required
for LAN testing.

## LAN test

1. Connect the phone and the PC running DuckStation/GClient to the same Wi-Fi.
2. Start the local host and note the phone's LAN IPv4 address and UDP port.
3. Set the two lines in GClient's `data/host/host.txt` to the phone IP and port.
4. Connect from the patched game. Keep the app's foreground notification active.
5. The server stops after the configured empty period (default 10 minutes).

This is a LAN host, not an Internet relay. For players outside the same LAN,
a reachable VPS or a separately configured VPN/tunnel is still required.

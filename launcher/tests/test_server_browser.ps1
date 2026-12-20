$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$launcherRoot = Split-Path -Parent $PSScriptRoot
$catalogPath = Join-Path $launcherRoot 'servers.json'
$catalog = Get-Content -LiteralPath $catalogPath -Raw | ConvertFrom-Json
if ($catalog.schemaVersion -ne 1) { throw 'Server catalog schema version must be 1.' }
$servers = @($catalog.servers)
if ($servers.Count -ne 6) { throw "Expected six known Gasmoxian endpoints, found $($servers.Count)." }
if (@($servers | Select-Object -ExpandProperty id -Unique).Count -ne $servers.Count) { throw 'Server IDs must be unique.' }
foreach ($server in $servers) {
    if ($server.host -notmatch '^[A-Za-z0-9.-]{1,253}$' -or [int]$server.port -lt 1 -or [int]$server.port -gt 65535) {
        throw "Invalid endpoint in server catalog: $($server.id)."
    }
}
$local = $servers | Where-Object { $_.id -eq 'local-host' } | Select-Object -First 1
if (-not $local -or $local.host -ne '127.0.0.1' -or [int]$local.port -ne 64001 -or $local.local -ne $true) {
    throw 'The local host must use loopback UDP 64001.'
}

$launcher = Get-Content -LiteralPath (Join-Path $launcherRoot 'GasmoxianLauncher.ps1') -Raw
$launcherSettings = $launcher.Substring(0, $launcher.IndexOf('function Save-Settings'))
if ($launcherSettings -notmatch 'foreach\s*\(\$key\s+in\s+@\(\$settings\.Keys\)\)') {
    throw 'Launcher settings must iterate over a stable key snapshot while updating the hashtable.'
}
foreach ($required in @('System.Windows.Forms.ListView', 'GServerProbe.exe', 'Online (v3)', 'INICIAR CARRERA', 'ServerAddress', '-RemoteServer')) {
    if (-not $launcher.Contains($required)) { throw "Server browser launcher contract is missing: $required" }
}
if ($launcher -match '\$job\.Process\.ExitCode') { throw 'The async UI probe must trust validated JSON, not an unavailable Process.ExitCode.' }
if ($launcher -notmatch '@\(\$result\.hostManifest\)\.Count -lt 2 -or @\(\$result\.hostManifest\)\.Count -gt 3') {
    throw 'The launcher must accept older verified images and current three-binary manifests.'
}

$start = Get-Content -LiteralPath (Join-Path $projectRoot 'mods\Windows\Gasmoxian\Network_PC\Start-LocalHost.ps1') -Raw
foreach ($required in @('[switch]$RemoteServer', "'-b', '127.0.0.1'", 'if ($serverProcess -and $serverProcess.HasExited)', 'GServerProbe.exe', 'protocolVersion -ne 3')) {
    if (-not $start.Contains($required)) { throw "Local host lifecycle contract is missing: $required" }
}
if (-not $start.Contains('[IO.File]::Replace($temporaryPidFile, $pidFile, $backupPidFile)') -or $start -match 'Set-Content\s+-LiteralPath\s+\$pidFile') {
    throw 'Session state must be replaced atomically so the launcher can poll it during startup.'
}
if ($start -notmatch 'if \(-not \$RemoteServer\)\s*\{\s*Write-Host "Iniciando servidor') {
    throw 'Remote server sessions must not start a local GServer.'
}

$probe = Get-Content -LiteralPath (Join-Path $projectRoot 'mods\Windows\Gasmoxian\Network_PC\GServer\GServerProbe.c') -Raw
foreach ($required in @('data[1] == 16', 'data[2] == 3', 'protocolVersion', 'roomStates')) {
    if (-not $probe.Contains($required)) { throw "ENet probe contract is missing: $required" }
}
$serverSource = Get-Content -LiteralPath (Join-Path $projectRoot 'mods\Windows\Gasmoxian\Network_PC\GServer\GASMOX_SV.c') -Raw
foreach ($required in @('--bind', 'bindAddress', 'enet_address_set_host(&address, bindAddress)')) {
    if (-not $serverSource.Contains($required)) { throw "Loopback bind support is missing: $required" }
}
if ($serverSource -notmatch 'RemovePeerLPL\(peer\);\s*enet_peer_disconnect_now\(peer, 0\);\s*//printf\("Disconnection from Room Selection') {
    throw 'Unjoined lobby peers must be removed when the ENet probe disconnects.'
}

$workflow = Get-Content -LiteralPath (Join-Path $projectRoot '.github\workflows\build-gasmoxian-local-host.yml') -Raw
foreach ($required in @('feature/ctr-server-browser-race', 'GServerProbe.exe')) {
    if (-not $workflow.Contains($required)) { throw "CI packaging is missing: $required" }
}
$builder = Get-Content -LiteralPath (Join-Path $launcherRoot 'Build-GasmoxianBackup.ps1') -Raw
if (-not $builder.Contains("@('GServer.exe','GClient.exe','GServerProbe.exe')")) {
    throw 'The image builder must verify and package GServerProbe.exe.'
}

foreach ($path in @(
    (Join-Path $launcherRoot 'GasmoxianLauncher.ps1'),
    (Join-Path $launcherRoot 'Build-GasmoxianBackup.ps1'),
    (Join-Path $projectRoot 'mods\Windows\Gasmoxian\Network_PC\Start-LocalHost.ps1')
)) {
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw "PowerShell syntax error in $path : $($errors[0].Message)" }
}

Write-Host 'Server browser and local/remote launch contract tests passed.'

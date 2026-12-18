$ErrorActionPreference = 'Stop'
$pidFile = Join-Path $PSScriptRoot 'local-server.pid'

if (-not (Test-Path -LiteralPath $pidFile)) {
    Write-Host 'No hay un servidor local registrado.'
    exit 0
}

$serverPid = 0
if (-not [int]::TryParse((Get-Content -LiteralPath $pidFile -Raw).Trim(), [ref]$serverPid) -or $serverPid -le 0) {
    Remove-Item -LiteralPath $pidFile -Force
    throw 'El archivo local-server.pid no contiene un PID válido.'
}

$serverProcess = Get-Process -Id $serverPid -ErrorAction SilentlyContinue
if ($serverProcess) {
    if ($serverProcess.ProcessName -ne 'GServer') {
        throw "El PID $serverPid ya no pertenece a GServer; no se cerró ningún proceso."
    }
    Stop-Process -Id $serverPid -Force
    Write-Host 'Servidor Gasmoxian local detenido.' -ForegroundColor Green
}
else {
    Write-Host 'El proceso del servidor ya no estaba activo.'
}

Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue

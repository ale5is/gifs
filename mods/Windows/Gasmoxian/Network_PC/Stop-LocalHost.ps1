[CmdletBinding()]
param(
    [switch]$CloseDuckStation
)

$ErrorActionPreference = 'Stop'
$pidFile = Join-Path $PSScriptRoot 'local-server.pid'
$stopFile = Join-Path $PSScriptRoot 'local-server.stop'

if (-not (Test-Path -LiteralPath $pidFile -PathType Leaf)) {
    Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue
    Write-Host 'No hay una sesión local registrada.'
    exit 0
}

$raw = Get-Content -LiteralPath $pidFile -Raw
$session = $null
try { $session = $raw | ConvertFrom-Json } catch { }

if (-not ($session -and $session.PSObject.Properties['serverPid'])) {
    # Backward compatibility with older launcher packages that stored only
    # the GServer PID as a plain integer.
    $legacyPid = 0
    if ([int]::TryParse($raw.Trim(), [ref]$legacyPid) -and $legacyPid -gt 0) {
        $legacyProcess = Get-Process -Id $legacyPid -ErrorAction SilentlyContinue
        if ($legacyProcess -and $legacyProcess.ProcessName -eq 'GServer') {
            Stop-Process -Id $legacyPid -Force
            Write-Host "Servidor Gasmoxian local detenido (PID $legacyPid)." -ForegroundColor Green
        }
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue
    exit 0
}

Set-Content -LiteralPath $stopFile -Value (Get-Date).ToString('o') -Encoding Ascii

$targets = @(
    @{ Label = 'Gasmoxian Client'; Pid = [int]$session.clientPid; Name = 'GClient'; Path = [string]$session.clientPath; Enabled = $true },
    @{ Label = 'DuckStation'; Pid = [int]$session.duckStationPid; Name = [string]$session.duckStationProcessName; Path = [string]$session.duckStationPath; Enabled = [bool]$CloseDuckStation },
    @{ Label = 'Gasmoxian Server'; Pid = [int]$session.serverPid; Name = 'GServer'; Path = [string]$session.serverPath; Enabled = $true }
)
$unverifiedProcess = $false

foreach ($target in $targets) {
    if (-not $target.Enabled -or $target.Pid -le 0) { continue }
    $process = Get-Process -Id $target.Pid -ErrorAction SilentlyContinue
    if (-not $process) {
        Write-Host "$($target.Label) ya no estaba activo."
        continue
    }
    if ($process.ProcessName -ne $target.Name) {
        Write-Warning "El PID $($target.Pid) ahora pertenece a $($process.ProcessName), no a $($target.Name); no se cerró."
        $unverifiedProcess = $true
        continue
    }
    $processInfo = Get-CimInstance Win32_Process -Filter "ProcessId=$($target.Pid)" -ErrorAction SilentlyContinue
    if (-not $processInfo -or -not $processInfo.ExecutablePath -or
        -not [string]::Equals([IO.Path]::GetFullPath([string]$processInfo.ExecutablePath), [IO.Path]::GetFullPath($target.Path), [StringComparison]::OrdinalIgnoreCase)) {
        Write-Warning "No se pudo verificar la ruta de $($target.Label) (PID $($target.Pid)); no se cerró."
        $unverifiedProcess = $true
        continue
    }
    Stop-Process -Id $target.Pid -Force
    Write-Host "$($target.Label) detenido (PID $($target.Pid))." -ForegroundColor Green
}

if ($unverifiedProcess) {
    throw 'Quedó un PID sin verificar. Se conserva local-server.pid para no perder el registro de la sesión.'
}
$hostPid = [int]$session.hostPid
$hostProcess = if ($hostPid -gt 0) { Get-Process -Id $hostPid -ErrorAction SilentlyContinue } else { $null }
if ($hostProcess) {
    $hostInfo = Get-CimInstance Win32_Process -Filter "ProcessId=$hostPid" -ErrorAction SilentlyContinue
    if (-not $hostInfo -or -not $hostInfo.CommandLine -or
        $hostInfo.CommandLine -notlike ('*' + [string]$session.hostScriptPath + '*')) {
        throw 'El PID del host sigue activo pero su línea de comandos no coincide; se conserva el registro de sesión.'
    }
    Write-Host 'Solicitud de cierre enviada al host; terminará de limpiar la sesión y sus archivos PID.'
}
else {
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue
}

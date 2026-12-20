[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z0-9_-]{1,11}$')]
    [string]$Nickname = 'Player',

    [ValidateRange(1, 65535)]
    [int]$Port = 64001,

    [ValidatePattern('^[A-Za-z0-9.-]{1,253}$')]
    [string]$ServerAddress = '127.0.0.1',

    [switch]$RemoteServer,

    [string]$DuckStationExe = '',

    [string]$GameCue = '',

    [switch]$ServerOnly
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$serverExe = Join-Path $root 'GServer.exe'
$clientExe = Join-Path $root 'GClient.exe'
$hostDirectory = Join-Path $root 'data\host'
$hostFile = Join-Path $hostDirectory 'host.txt'
$pidFile = Join-Path $root 'local-server.pid'
$stopFile = Join-Path $root 'local-server.stop'
$logDirectory = Join-Path $env:LOCALAPPDATA 'PavoGasmoxianLauncher\logs'
$logPath = Join-Path $logDirectory 'local-host.log'
$serverProcess = $null
$clientProcess = $null
$duckProcess = $null
$closeDuckStation = $false
$transcriptStarted = $false
$duckStationProcessName = ''
if ($DuckStationExe) { $duckStationProcessName = [IO.Path]::GetFileNameWithoutExtension($DuckStationExe) }
$sessionServerPath = $serverExe
if ($RemoteServer) { $sessionServerPath = '' }
$sessionState = [ordered]@{
    hostPid = $PID
    hostScriptPath = $PSCommandPath
    serverPid = 0
    clientPid = 0
    duckStationPid = 0
    port = $Port
    serverPath = $sessionServerPath
    clientPath = $clientExe
    duckStationPath = $DuckStationExe
    duckStationProcessName = $duckStationProcessName
    startedAt = (Get-Date).ToString('o')
}

function Save-SessionState {
    if (Test-Path -LiteralPath $stopFile) {
        throw 'Se solicitó detener la sesión durante el arranque.'
    }
    $temporaryPidFile = "$pidFile.$PID.tmp"
    $backupPidFile = "$pidFile.$PID.bak"
    $sessionJson = $sessionState | ConvertTo-Json -Depth 4
    [IO.File]::WriteAllText($temporaryPidFile, $sessionJson, (New-Object Text.UTF8Encoding($false)))
    try {
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            try {
                if (Test-Path -LiteralPath $pidFile) {
                    [IO.File]::Replace($temporaryPidFile, $pidFile, $backupPidFile)
                    Remove-Item -LiteralPath $backupPidFile -Force -ErrorAction SilentlyContinue
                }
                else {
                    [IO.File]::Move($temporaryPidFile, $pidFile)
                }
                return
            }
            catch [IO.IOException] {
                if ($attempt -eq 19) { throw }
                Start-Sleep -Milliseconds 50
            }
        }
    }
    finally {
        Remove-Item -LiteralPath $temporaryPidFile, $backupPidFile -Force -ErrorAction SilentlyContinue
    }
}

if (-not $RemoteServer -and -not (Test-Path -LiteralPath $serverExe -PathType Leaf)) {
    throw "No se encontró GServer.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
}

if ($ServerOnly -and $RemoteServer) {
    throw '-ServerOnly solo es valido para el host local.'
}

if (-not $ServerOnly -and -not (Test-Path -LiteralPath $clientExe -PathType Leaf)) {
    throw "No se encontró GClient.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
}

if (-not $ServerOnly -and (($DuckStationExe -and -not $GameCue) -or ($GameCue -and -not $DuckStationExe))) {
    throw 'DuckStationExe y GameCue deben proporcionarse juntos.'
}
if (-not $ServerOnly -and (-not $DuckStationExe -or -not $GameCue)) {
    throw 'El modo PLAY requiere DuckStationExe y GameCue; usá -ServerOnly para levantar solo el servidor.'
}

if (Test-Path -LiteralPath $pidFile) {
    $oldContent = Get-Content -LiteralPath $pidFile -Raw
    $oldSession = $null
    try { $oldSession = $oldContent | ConvertFrom-Json } catch { }
    if ($oldSession -and $oldSession.PSObject.Properties['serverPid']) {
        foreach ($record in @(
            @{ Pid = [int]$oldSession.clientPid; Name = 'GClient'; Path = [string]$oldSession.clientPath },
            @{ Pid = [int]$oldSession.duckStationPid; Name = [string]$oldSession.duckStationProcessName; Path = [string]$oldSession.duckStationPath },
            @{ Pid = [int]$oldSession.serverPid; Name = 'GServer'; Path = [string]$oldSession.serverPath }
        )) {
            if ($record.Pid -gt 0) {
                $oldProcess = Get-Process -Id $record.Pid -ErrorAction SilentlyContinue
                if ($oldProcess -and $oldProcess.ProcessName -eq $record.Name) {
                    $oldInfo = Get-CimInstance Win32_Process -Filter "ProcessId=$($record.Pid)" -ErrorAction SilentlyContinue
                    if ($oldInfo -and $oldInfo.ExecutablePath -and
                        [string]::Equals([IO.Path]::GetFullPath([string]$oldInfo.ExecutablePath), [IO.Path]::GetFullPath($record.Path), [StringComparison]::OrdinalIgnoreCase)) {
                        throw "Ya hay una sesión Gasmoxian activa ($($record.Name), PID $($record.Pid)). Usá Stop-LocalHost.ps1 antes de iniciar otra."
                    }
                    throw "El PID $($record.Pid) pertenece a un proceso llamado $($record.Name), pero no se pudo validar su ruta. No se inició otra sesión ni se cerró ese proceso."
                }
            }
        }
    }
    else {
        $oldPid = 0
        [void][int]::TryParse($oldContent.Trim(), [ref]$oldPid)
        if ($oldPid -gt 0 -and (Get-Process -Id $oldPid -ErrorAction SilentlyContinue)) {
            throw "Ya hay un servidor local registrado (PID $oldPid). Usá Stop-LocalHost.ps1 antes de iniciar otro."
        }
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue
}

Remove-Item -LiteralPath $stopFile -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $hostDirectory -Force | Out-Null
Set-Content -LiteralPath $hostFile -Value @($ServerAddress, [string]$Port) -Encoding Ascii

try {
    Save-SessionState
    New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    Start-Transcript -LiteralPath $logPath -Append -Force | Out-Null
    $transcriptStarted = $true

    if (-not $RemoteServer) {
        Write-Host "Iniciando servidor Gasmoxian local en 127.0.0.1 UDP $Port ..." -ForegroundColor Cyan
        $serverStdout = Join-Path $logDirectory 'gserver.stdout.log'
        $serverStderr = Join-Path $logDirectory 'gserver.stderr.log'
        Remove-Item -LiteralPath $serverStdout, $serverStderr -Force -ErrorAction SilentlyContinue
        $serverProcess = Start-Process -FilePath $serverExe -ArgumentList @('-p', [string]$Port, '-b', '127.0.0.1') -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $serverStdout -RedirectStandardError $serverStderr -PassThru
        $sessionState.serverPid = $serverProcess.Id
        Save-SessionState

        $bound = $false
        for ($attempt = 0; $attempt -lt 40; $attempt++) {
            if ($serverProcess.HasExited) {
                $serverError = if (Test-Path -LiteralPath $serverStderr) { Get-Content -LiteralPath $serverStderr -Raw } else { 'sin detalle' }
                throw "GServer terminó al iniciar (código $($serverProcess.ExitCode)): $serverError"
            }
            $endpoint = Get-NetUDPEndpoint -LocalPort $Port -ErrorAction SilentlyContinue |
                Where-Object { $_.OwningProcess -eq $serverProcess.Id -and $_.LocalAddress -eq '127.0.0.1' } |
                Select-Object -First 1
            if ($endpoint) { $bound = $true; break }
            Start-Sleep -Milliseconds 250
        }
        if (-not $bound) { throw "GServer no confirmó el bind exclusivo a 127.0.0.1 UDP $Port." }
        $probeExe = Join-Path $root 'GServerProbe.exe'
        if (-not (Test-Path -LiteralPath $probeExe -PathType Leaf)) { throw 'No se encontro GServerProbe.exe para validar el host local.' }
        $probeStdout = Join-Path $logDirectory 'local-probe.json'
        $probeStderr = Join-Path $logDirectory 'local-probe.err'
        Remove-Item -LiteralPath $probeStdout, $probeStderr -Force -ErrorAction SilentlyContinue
        $probeProcess = Start-Process -FilePath $probeExe -ArgumentList @('127.0.0.1', [string]$Port, '--json') -WorkingDirectory $root -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput $probeStdout -RedirectStandardError $probeStderr
        if ($probeProcess.ExitCode -ne 0) {
            $probeError = if (Test-Path -LiteralPath $probeStderr) { Get-Content -LiteralPath $probeStderr -Raw } else { 'sin detalle' }
            throw "GServer no supero el handshake ENet v3 local: $probeError"
        }
        $probeResult = Get-Content -LiteralPath $probeStdout -Raw | ConvertFrom-Json
        if ($probeResult.online -ne $true -or $probeResult.protocolVersion -ne 3 -or @($probeResult.roomStates).Count -ne 16) {
            throw 'GServer respondio con un protocolo o una lista de salas incompatible.'
        }
        Write-Host "Servidor local activo y validado por ENet v3 en 127.0.0.1:$Port." -ForegroundColor Green
    }
    else {
        Write-Host "Conectando a servidor remoto $ServerAddress`:$Port; GServer local desactivado." -ForegroundColor Cyan
    }

    if ($ServerOnly) {
        Write-Host 'Modo servidor solamente. Ejecutá GClient.exe desde esta carpeta cuando DuckStation esté listo.'
        Wait-Process -Id $serverProcess.Id
        return
    }

    if ($DuckStationExe) {
        if (Test-Path -LiteralPath $stopFile) { throw 'Se solicitó detener la sesión antes de abrir DuckStation.' }
        if (-not (Test-Path -LiteralPath $DuckStationExe -PathType Leaf)) { throw "No se encontró DuckStation: $DuckStationExe" }
        if (-not (Test-Path -LiteralPath $GameCue -PathType Leaf)) { throw "No se encontró la imagen CUE parcheada: $GameCue" }
        Write-Host 'Abriendo DuckStation con el CUE parcheado...' -ForegroundColor Cyan
        # Skip the PS1 BIOS splash on every test boot; the PS1 test build also
        # skips CTR's later title animation without changing retail behavior.
        $duckProcess = Start-Process -FilePath $DuckStationExe -ArgumentList ('-fastboot -- "{0}"' -f $GameCue) -PassThru
        $closeDuckStation = $true
        $sessionState.duckStationPath = $DuckStationExe
        $sessionState.duckStationProcessName = $duckProcess.ProcessName
        $sessionState.duckStationPid = $duckProcess.Id
        Save-SessionState
    }

    # Match the official Gasmoxian launcher: wait for DuckStation's shared
    # memory mapping, then start GClient. GClient owns the PS1 boot/version
    # gate internally; waiting for IsBootedPS1 here prevents the client from
    # attaching at the point where the game expects it to continue booting.
    if (-not ('Gasmoxian.SharedMemory' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Gasmoxian {
  public static class SharedMemory {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern IntPtr OpenFileMapping(uint access, bool inherit, string name);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern IntPtr MapViewOfFile(IntPtr mapping, uint access, uint offsetHigh, uint offsetLow, UIntPtr bytesToMap);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool UnmapViewOfFile(IntPtr address);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool CloseHandle(IntPtr handle);
  }
}
'@
    }
    $mappingReady = $false
    $mappingName = $null
    $nextWaitLog = (Get-Date).AddSeconds(10)
    $deadline = (Get-Date).AddSeconds(180)
    do {
        if (Test-Path -LiteralPath $stopFile) { throw 'Se solicitó detener la sesión mientras se esperaba DuckStation.' }
        if (-not $duckProcess -or $duckProcess.HasExited) {
            throw 'DuckStation se cerró antes de crear su memoria compartida.'
        }
        $mappingName = "duckstation_$($duckProcess.Id)"
        $mapping = [Gasmoxian.SharedMemory]::OpenFileMapping(0x0004, $false, $mappingName)
        if ($mapping -ne [IntPtr]::Zero) {
            [void][Gasmoxian.SharedMemory]::CloseHandle($mapping)
            $mappingReady = $true
        }
        if (-not $mappingReady -and (Get-Date) -ge $nextWaitLog) {
            Write-Host "Esperando memoria compartida $mappingName..." -ForegroundColor DarkYellow
            $nextWaitLog = (Get-Date).AddSeconds(10)
        }
        if (-not $mappingReady) { Start-Sleep -Milliseconds 250 }
    } while ((Get-Date) -lt $deadline -and -not $mappingReady)
    if (-not $mappingReady) {
        throw "DuckStation no creó la memoria compartida $mappingName en 180 segundos."
    }

    Write-Host "Memoria compartida $mappingName disponible. Abriendo Gasmoxian Client..." -ForegroundColor Green
    if (Test-Path -LiteralPath $stopFile) { throw 'Se solicitó detener la sesión antes de iniciar GClient.' }
    $clientStdout = Join-Path $logDirectory 'gclient.stdout.log'
    $clientStderr = Join-Path $logDirectory 'gclient.stderr.log'
    $clientProcess = Start-Process -FilePath $clientExe -ArgumentList @($Nickname) -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $clientStdout -RedirectStandardError $clientStderr -PassThru
    $sessionState.clientPid = $clientProcess.Id
    Save-SessionState
    while ($true) {
        $clientProcess.Refresh()
        if ($serverProcess) { $serverProcess.Refresh() }
        if ($clientProcess.HasExited) { break }
        if (Test-Path -LiteralPath $stopFile) {
            Write-Host 'Detención solicitada desde el launcher.' -ForegroundColor Yellow
            $closeDuckStation = $true
            Stop-Process -Id $clientProcess.Id -Force -ErrorAction SilentlyContinue
            break
        }
        if ($serverProcess -and $serverProcess.HasExited) {
            Write-Host 'GServer terminó inesperadamente; cerrando cliente y DuckStation.' -ForegroundColor Red
            $closeDuckStation = $true
            Stop-Process -Id $clientProcess.Id -Force -ErrorAction SilentlyContinue
            break
        }
        if ($duckProcess) {
            $duckProcess.Refresh()
            if ($duckProcess.HasExited) {
                Write-Host 'DuckStation se cerró; cerrando Gasmoxian Client.' -ForegroundColor Yellow
                Stop-Process -Id $clientProcess.Id -Force -ErrorAction SilentlyContinue
                break
            }
        }
        Start-Sleep -Milliseconds 250
    }
    $clientProcess.Refresh()
    Write-Host "Gasmoxian Client terminó (código $($clientProcess.ExitCode))." -ForegroundColor Yellow
    # The online session is no longer usable after GClient exits, even when
    # it returns zero. Close DuckStation too so no orphaned black game window
    # remains after the host session has ended.
    $closeDuckStation = $true
    if ($closeDuckStation -and $duckProcess) {
        $duckProcess.Refresh()
        if (-not $duckProcess.HasExited) {
            Write-Host 'Cerrando DuckStation tras el fallo del cliente para no dejar CTR en pantalla negra.' -ForegroundColor Yellow
            Stop-Process -Id $duckProcess.Id -Force -ErrorAction SilentlyContinue
        }
    }
    if (Test-Path -LiteralPath $clientStdout) {
        Write-Host 'Última salida de GClient:' -ForegroundColor DarkCyan
        Get-Content -LiteralPath $clientStdout -Tail 40 | Out-Host
    }
    if (Test-Path -LiteralPath $clientStderr) {
        Write-Host 'Últimos errores de GClient:' -ForegroundColor DarkYellow
        Get-Content -LiteralPath $clientStderr -Tail 40 | Out-Host
    }
}
finally {
    if ($transcriptStarted) { try { Stop-Transcript | Out-Null } catch { } }
    if ($clientProcess -and -not $clientProcess.HasExited) {
        Stop-Process -Id $clientProcess.Id -Force -ErrorAction SilentlyContinue
    }
    if ($serverProcess -and -not $serverProcess.HasExited) {
        Write-Host 'Cerrando el servidor local...' -ForegroundColor Yellow
        Stop-Process -Id $serverProcess.Id -Force -ErrorAction SilentlyContinue
    }
    if ($closeDuckStation -and $duckProcess -and -not $duckProcess.HasExited) {
        Stop-Process -Id $duckProcess.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

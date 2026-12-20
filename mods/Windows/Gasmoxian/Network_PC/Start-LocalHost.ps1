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

    [ValidateSet(1, 2)]
    [int]$ClientCount = 1,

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
$clientProcesses = @()
$duckProcesses = @()
$clientLogStems = @()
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
    clientPids = @()
    duckStationPids = @()
    clientCount = $ClientCount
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

function Stop-VerifiedProcess {
    param(
        [System.Diagnostics.Process]$Process,
        [string]$ExpectedPath,
        [string]$Label
    )
    if (-not $Process) { return $true }
    $Process.Refresh()
    if ($Process.HasExited) { return $true }
    $current = Get-Process -Id $Process.Id -ErrorAction SilentlyContinue
    if (-not $current -or $current.ProcessName -ne [IO.Path]::GetFileNameWithoutExtension($ExpectedPath)) {
        Write-Warning "No se cerró $Label (PID $($Process.Id)): el proceso ya no coincide."
        return $false
    }
    $info = Get-CimInstance Win32_Process -Filter "ProcessId=$($Process.Id)" -ErrorAction SilentlyContinue
    if (-not $info -or -not $info.ExecutablePath -or
        -not [string]::Equals([IO.Path]::GetFullPath([string]$info.ExecutablePath), [IO.Path]::GetFullPath($ExpectedPath), [StringComparison]::OrdinalIgnoreCase)) {
        Write-Warning "No se cerró $Label (PID $($Process.Id)): no se pudo verificar la ruta del ejecutable."
        return $false
    }
    Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue
    return $true
}

if (-not $RemoteServer -and -not (Test-Path -LiteralPath $serverExe -PathType Leaf)) {
    throw "No se encontró GServer.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
}

if ($ServerOnly -and $RemoteServer) {
    throw '-ServerOnly solo es valido para el host local.'
}

if ($ServerOnly -and $ClientCount -ne 1) {
    throw '-ClientCount solo se aplica al modo PLAY.'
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
        $oldClientPids = @($oldSession.clientPids)
        if ($oldClientPids.Count -eq 0 -and [int]$oldSession.clientPid -gt 0) { $oldClientPids = @([int]$oldSession.clientPid) }
        $oldDuckPids = @($oldSession.duckStationPids)
        if ($oldDuckPids.Count -eq 0 -and [int]$oldSession.duckStationPid -gt 0) { $oldDuckPids = @([int]$oldSession.duckStationPid) }
        $oldRecords = @(
            foreach ($oldPid in $oldClientPids) { @{ Pid = [int]$oldPid; Name = 'GClient'; Path = [string]$oldSession.clientPath } }
            foreach ($oldPid in $oldDuckPids) { @{ Pid = [int]$oldPid; Name = [string]$oldSession.duckStationProcessName; Path = [string]$oldSession.duckStationPath } }
            @{ Pid = [int]$oldSession.serverPid; Name = 'GServer'; Path = [string]$oldSession.serverPath }
        )
        foreach ($record in $oldRecords) {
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

    # Match the official Gasmoxian launcher: each GClient is pinned to the
    # mapping belonging to the DuckStation process started for that player.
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
    if (-not (Test-Path -LiteralPath $DuckStationExe -PathType Leaf)) { throw "No se encontró DuckStation: $DuckStationExe" }
    if (-not (Test-Path -LiteralPath $GameCue -PathType Leaf)) { throw "No se encontró la imagen CUE parcheada: $GameCue" }
    $sessionState.duckStationPath = $DuckStationExe
    $sessionState.duckStationProcessName = [IO.Path]::GetFileNameWithoutExtension($DuckStationExe)
    $clientNames = if ($ClientCount -eq 2) { @('Player1', 'Player2') } else { @($Nickname) }

    for ($index = 0; $index -lt $ClientCount; $index++) {
        if (Test-Path -LiteralPath $stopFile) { throw 'Se solicitó detener la sesión durante el arranque de clientes.' }
        if ($serverProcess) {
            $serverProcess.Refresh()
            if ($serverProcess.HasExited) { throw 'GServer terminó durante el arranque de clientes.' }
        }
        for ($existing = 0; $existing -lt $clientProcesses.Count; $existing++) {
            $clientProcesses[$existing].Refresh()
            $duckProcesses[$existing].Refresh()
            if ($clientProcesses[$existing].HasExited) {
                throw "GClient Player$($existing + 1) terminó antes de completar el arranque de la sesión."
            }
            if ($duckProcesses[$existing].HasExited) {
                throw "DuckStation Player$($existing + 1) se cerró antes de completar el arranque de la sesión."
            }
        }
        $playerNumber = $index + 1
        Write-Host "Abriendo DuckStation $playerNumber/$ClientCount con el mismo CUE parcheado..." -ForegroundColor Cyan
        # Keep fastboot and the exact same patched CUE for both independent processes.
        $duck = Start-Process -FilePath $DuckStationExe -ArgumentList ('-fastboot -- "{0}"' -f $GameCue) -PassThru
        $duckProcesses += $duck
        $closeDuckStation = $true
        if (@($duckProcesses | Where-Object { $_.Id -eq $duck.Id }).Count -gt 1) {
            throw "DuckStation devolvió un PID duplicado ($($duck.Id)); no se asociará un cliente a un mapping ambiguo."
        }
        $sessionState.duckStationProcessName = $duck.ProcessName
        $sessionState.duckStationPids = @($duckProcesses | ForEach-Object { $_.Id })
        $sessionState.duckStationPid = $duckProcesses[0].Id
        Save-SessionState

        $mappingReady = $false
        $mappingName = "duckstation_$($duck.Id)"
        $nextWaitLog = (Get-Date).AddSeconds(10)
        $deadline = (Get-Date).AddSeconds(180)
        do {
            if (Test-Path -LiteralPath $stopFile) { throw 'Se solicitó detener la sesión mientras se esperaba DuckStation.' }
            if ($serverProcess) {
                $serverProcess.Refresh()
                if ($serverProcess.HasExited) { throw 'GServer terminó mientras se esperaba la memoria compartida.' }
            }
            for ($existing = 0; $existing -lt $clientProcesses.Count; $existing++) {
                $clientProcesses[$existing].Refresh()
                $duckProcesses[$existing].Refresh()
                if ($clientProcesses[$existing].HasExited) {
                    throw "GClient Player$($existing + 1) terminó mientras se esperaba la memoria compartida."
                }
                if ($duckProcesses[$existing].HasExited) {
                    throw "DuckStation Player$($existing + 1) se cerró mientras se esperaba la memoria compartida."
                }
            }
            $duck.Refresh()
            if ($duck.HasExited) { throw "DuckStation $playerNumber se cerró antes de crear $mappingName." }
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
        if (-not $mappingReady) { throw "DuckStation no creó la memoria compartida $mappingName en 180 segundos." }

        Write-Host "Memoria compartida $mappingName disponible. Abriendo GClient $($clientNames[$index])..." -ForegroundColor Green
        if (Test-Path -LiteralPath $stopFile) { throw 'Se solicitó detener la sesión antes de iniciar GClient.' }
        $clientLogStem = if ($ClientCount -eq 1) { 'gclient' } else { "gclient-$playerNumber" }
        $clientLogStems += $clientLogStem
        $clientStdout = Join-Path $logDirectory "$clientLogStem.stdout.log"
        $clientStderr = Join-Path $logDirectory "$clientLogStem.stderr.log"
        $client = Start-Process -FilePath $clientExe -ArgumentList @($clientNames[$index], '--duckstation-pid', [string]$duck.Id) -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $clientStdout -RedirectStandardError $clientStderr -PassThru
        $clientProcesses += $client
        $sessionState.clientPids = @($clientProcesses | ForEach-Object { $_.Id })
        $sessionState.clientPid = $clientProcesses[0].Id
        Save-SessionState
    }

    while ($true) {
        if ($serverProcess) { $serverProcess.Refresh() }
        if (Test-Path -LiteralPath $stopFile) {
            Write-Host 'Detención solicitada desde el launcher.' -ForegroundColor Yellow
            $closeDuckStation = $true
            break
        }
        if ($serverProcess -and $serverProcess.HasExited) {
            Write-Host 'GServer terminó inesperadamente; cerrando clientes y DuckStations.' -ForegroundColor Red
            $closeDuckStation = $true
            break
        }
        $endedClient = $null
        for ($index = 0; $index -lt $clientProcesses.Count; $index++) {
            $clientProcesses[$index].Refresh()
            $duckProcesses[$index].Refresh()
            if ($clientProcesses[$index].HasExited) { $endedClient = $clientProcesses[$index]; break }
            if ($duckProcesses[$index].HasExited) {
                Write-Host "DuckStation del jugador $($index + 1) se cerró; finalizando la sesión." -ForegroundColor Yellow
                $endedClient = $clientProcesses[$index]
                break
            }
        }
        if ($endedClient) {
            Write-Host "GClient terminó (PID $($endedClient.Id), código $($endedClient.ExitCode)); finalizando la sesión." -ForegroundColor Yellow
            $closeDuckStation = $true
            break
        }
        Start-Sleep -Milliseconds 250
    }

    for ($index = 0; $index -lt $clientProcesses.Count; $index++) {
        $playerNumber = $index + 1
        $clientLogStem = $clientLogStems[$index]
        $clientStdout = Join-Path $logDirectory "$clientLogStem.stdout.log"
        $clientStderr = Join-Path $logDirectory "$clientLogStem.stderr.log"
        if (Test-Path -LiteralPath $clientStdout) {
            Write-Host "Última salida de GClient Player${playerNumber}:" -ForegroundColor DarkCyan
            Get-Content -LiteralPath $clientStdout -Tail 40 | Out-Host
        }
        if (Test-Path -LiteralPath $clientStderr) {
            Write-Host "Últimos errores de GClient Player${playerNumber}:" -ForegroundColor DarkYellow
            Get-Content -LiteralPath $clientStderr -Tail 40 | Out-Host
        }
    }
}
finally {
    if ($transcriptStarted) { try { Stop-Transcript | Out-Null } catch { } }
    $cleanupVerified = $true
    foreach ($client in $clientProcesses) {
        if (-not (Stop-VerifiedProcess -Process $client -ExpectedPath $clientExe -Label 'GClient')) { $cleanupVerified = $false }
    }
    if ($serverProcess) {
        if (-not $serverProcess.HasExited) {
            Write-Host 'Cerrando el servidor local...' -ForegroundColor Yellow
            if (-not (Stop-VerifiedProcess -Process $serverProcess -ExpectedPath $serverExe -Label 'GServer')) { $cleanupVerified = $false }
        }
    }
    if ($closeDuckStation) {
        foreach ($duck in $duckProcesses) {
            if (-not (Stop-VerifiedProcess -Process $duck -ExpectedPath $DuckStationExe -Label 'DuckStation')) { $cleanupVerified = $false }
        }
    }
    if ($cleanupVerified) {
        Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    }
    else {
        Write-Warning "Se conserva $pidFile porque quedó al menos un PID sin verificar."
    }
}

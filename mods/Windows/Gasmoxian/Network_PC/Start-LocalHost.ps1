[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z0-9_-]{1,11}$')]
    [string]$Nickname = 'Player',

    [ValidateRange(1, 65535)]
    [int]$Port = 64001,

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
$logDirectory = Join-Path $env:LOCALAPPDATA 'PavoGasmoxianLauncher\logs'
$logPath = Join-Path $logDirectory 'local-host.log'
$serverProcess = $null
$clientProcess = $null
$transcriptStarted = $false

if (-not (Test-Path -LiteralPath $serverExe -PathType Leaf)) {
    throw "No se encontró GServer.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
}

if (-not $ServerOnly -and -not (Test-Path -LiteralPath $clientExe -PathType Leaf)) {
    throw "No se encontró GClient.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
}

if (-not $ServerOnly -and (($DuckStationExe -and -not $GameCue) -or ($GameCue -and -not $DuckStationExe))) {
    throw 'DuckStationExe y GameCue deben proporcionarse juntos.'
}

if (Test-Path -LiteralPath $pidFile) {
    $oldPid = 0
    [void][int]::TryParse((Get-Content -LiteralPath $pidFile -Raw).Trim(), [ref]$oldPid)
    if ($oldPid -gt 0 -and (Get-Process -Id $oldPid -ErrorAction SilentlyContinue)) {
        throw "Ya hay un servidor local registrado (PID $oldPid). Usá Stop-LocalHost.ps1 antes de iniciar otro."
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

New-Item -ItemType Directory -Path $hostDirectory -Force | Out-Null
Set-Content -LiteralPath $hostFile -Value @('127.0.0.1', [string]$Port) -Encoding Ascii

Write-Host "Iniciando servidor Gasmoxian local en UDP $Port ..." -ForegroundColor Cyan
$serverProcess = Start-Process -FilePath $serverExe -ArgumentList @('-p', [string]$Port) -WorkingDirectory $root -PassThru
Set-Content -LiteralPath $pidFile -Value ([string]$serverProcess.Id) -Encoding Ascii

try {
    New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    Start-Transcript -LiteralPath $logPath -Append -Force | Out-Null
    $transcriptStarted = $true
    $bound = $false
    for ($attempt = 0; $attempt -lt 40; $attempt++) {
        if ($serverProcess.HasExited) {
            throw "GServer terminó al iniciar (código $($serverProcess.ExitCode)). Revisá la ventana del servidor."
        }

        $endpoint = Get-NetUDPEndpoint -LocalPort $Port -ErrorAction SilentlyContinue |
            Where-Object { $_.OwningProcess -eq $serverProcess.Id } |
            Select-Object -First 1
        if ($endpoint) {
            $bound = $true
            break
        }
        Start-Sleep -Milliseconds 250
    }

    if (-not $bound) {
        throw "GServer sigue ejecutándose, pero Windows no confirmó que haya reservado UDP $Port."
    }

    Write-Host "Servidor activo. Cliente local configurado en 127.0.0.1:$Port." -ForegroundColor Green
    $lanAddresses = Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction SilentlyContinue |
        Where-Object { $_.InterfaceAlias -notmatch 'Loopback' -and $_.IPAddress -notlike '169.254.*' } |
        Select-Object InterfaceAlias, IPAddress -Unique
    if ($lanAddresses) {
        Write-Host 'Direcciones IPv4 disponibles para otros jugadores:' -ForegroundColor Yellow
        $lanAddresses | Format-Table -AutoSize | Out-Host
        Write-Host "En sus host.txt deben usar la IP de la interfaz correcta y el puerto UDP $Port."
    }

    if ($ServerOnly) {
        Write-Host 'Modo servidor solamente. Ejecutá GClient.exe desde esta carpeta cuando DuckStation esté listo.'
        Wait-Process -Id $serverProcess.Id
        return
    }

    if ($DuckStationExe) {
        if (-not (Test-Path -LiteralPath $DuckStationExe -PathType Leaf)) { throw "No se encontró DuckStation: $DuckStationExe" }
        if (-not (Test-Path -LiteralPath $GameCue -PathType Leaf)) { throw "No se encontró la imagen CUE parcheada: $GameCue" }
        Write-Host 'Abriendo DuckStation con el CUE parcheado...' -ForegroundColor Cyan
        # Skip the PS1 BIOS splash on every test boot; the PS1 test build also
        # skips CTR's later title animation without changing retail behavior.
        $duckProcess = Start-Process -FilePath $DuckStationExe -ArgumentList ('-fastboot -- "{0}"' -f $GameCue) -PassThru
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
    $clientStdout = Join-Path $logDirectory 'gclient.stdout.log'
    $clientStderr = Join-Path $logDirectory 'gclient.stderr.log'
    $clientProcess = Start-Process -FilePath $clientExe -ArgumentList @($Nickname) -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $clientStdout -RedirectStandardError $clientStderr -PassThru
    Wait-Process -Id $clientProcess.Id
    $clientProcess.Refresh()
    Write-Host "Gasmoxian Client terminó (código $($clientProcess.ExitCode))." -ForegroundColor Yellow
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
    if ($serverProcess -and -not $serverProcess.HasExited) {
        Write-Host 'Cerrando el servidor local...' -ForegroundColor Yellow
        Stop-Process -Id $serverProcess.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

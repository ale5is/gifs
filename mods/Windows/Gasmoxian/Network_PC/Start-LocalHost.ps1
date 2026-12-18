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
        $duckProcess = Start-Process -FilePath $DuckStationExe -ArgumentList ('-- "{0}"' -f $GameCue) -PassThru
    }

    # GClient enumerates DuckStation and reads OnlineCTR at RAM offset 0xC000.
    # Waiting only for the process/shared mapping is too early: DuckStation
    # creates that mapping before the PS1 game has booted. StateZero loads
    # GASMODSC.BIN and octr_entryHook sets OnlineCTR.IsBootedPS1 at 0xC00C.
    # Start GClient only after that marker is visible, matching the official
    # OnlineCTR sequence (boot to "ATTACH WINDOWS CLIENT TO CONTINUE" first).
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
    $gasmoxianReady = $false
    $currState = -1
    $isBootedPS1 = 0
    $verPsx = 0
    $expectedGasmoxianVersion = 3 # GASMOXIAN_VER in global.h
    $nextWaitLog = (Get-Date).AddSeconds(10)
    $deadline = (Get-Date).AddSeconds(180)
    do {
        $duckProcesses = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'duckstation*' })
        if ($duckProcesses.Count -gt 1) { throw 'Hay varias instancias de DuckStation. Cerrá las adicionales y volvé a pulsar PLAY.' }
        if ($duckProcesses.Count -eq 1) {
            $mappingName = "duckstation_$($duckProcesses[0].Id)"
            $mapping = [Gasmoxian.SharedMemory]::OpenFileMapping(0x0004, $false, $mappingName)
            if ($mapping -ne [IntPtr]::Zero) {
                try {
                    $view = [Gasmoxian.SharedMemory]::MapViewOfFile($mapping, 0x0004, 0, 0, [UIntPtr]::Zero)
                    if ($view -ne [IntPtr]::Zero) {
                        try {
                            # Shared-memory base is 0x80000000. OnlineCTR is at
                            # 0x8000C000; IsBootedPS1 is offset 0x0C and
                            # ver_psx is offset 0x108 in OnlineCTR.
                            $currState = [Runtime.InteropServices.Marshal]::ReadInt32($view, 0xC000)
                            $isBootedPS1 = [Runtime.InteropServices.Marshal]::ReadByte($view, 0xC00C)
                            $verPsx = [Runtime.InteropServices.Marshal]::ReadInt32($view, 0xC108)
                            if ($isBootedPS1 -eq 1 -and $verPsx -eq $expectedGasmoxianVersion) {
                                $gasmoxianReady = $true
                            }
                        } finally {
                            [void][Gasmoxian.SharedMemory]::UnmapViewOfFile($view)
                        }
                    }
                } finally {
                    [void][Gasmoxian.SharedMemory]::CloseHandle($mapping)
                }
            }
        }
        if ($duckProcess -and $duckProcess.HasExited) { throw "DuckStation se cerró durante el inicio (código $($duckProcess.ExitCode))." }
        if (-not $gasmoxianReady -and (Get-Date) -ge $nextWaitLog) {
            Write-Host "Esperando Gasmoxian v$expectedGasmoxianVersion... IsBootedPS1=$isBootedPS1, ver_psx=$verPsx, CurrState=$currState" -ForegroundColor DarkYellow
            $nextWaitLog = (Get-Date).AddSeconds(10)
        }
        if (-not $gasmoxianReady) { Start-Sleep -Milliseconds 500 }
    } while ((Get-Date) -lt $deadline -and -not $gasmoxianReady)
    if (-not $gasmoxianReady) {
        throw "DuckStation creó la memoria compartida, pero CTR no terminó de iniciar Gasmoxian v$expectedGasmoxianVersion en 180 segundos (IsBootedPS1=$isBootedPS1, ver_psx=$verPsx). Verificá el perfil SCUS-94426.ini, la RAM de 8 MiB y que la imagen NTSC-U esté parcheada."
    }

    Write-Host "Gasmoxian PS1 v$verPsx inicializado (IsBootedPS1=1, CurrState=$currState). Abriendo Gasmoxian Client..." -ForegroundColor Green
    $clientProcess = Start-Process -FilePath $clientExe -ArgumentList @($Nickname) -WorkingDirectory $root -PassThru
    Wait-Process -Id $clientProcess.Id
    $clientProcess.Refresh()
    Write-Host "Gasmoxian Client terminó (código $($clientProcess.ExitCode))." -ForegroundColor Yellow
}
finally {
    if ($transcriptStarted) { try { Stop-Transcript | Out-Null } catch { } }
    if ($serverProcess -and -not $serverProcess.HasExited) {
        Write-Host 'Cerrando el servidor local...' -ForegroundColor Yellow
        Stop-Process -Id $serverProcess.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

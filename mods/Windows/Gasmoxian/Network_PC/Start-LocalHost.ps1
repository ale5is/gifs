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
$sessionState = [ordered]@{
    hostPid = $PID
    hostScriptPath = $PSCommandPath
    serverPid = 0
    clientPid = 0
    duckStationPid = 0
    port = $Port
    serverPath = $serverExe
    clientPath = $clientExe
    duckStationPath = $DuckStationExe
    duckStationProcessName = $duckStationProcessName
    startedAt = (Get-Date).ToString('o')
}

function Ensure-GasmoxianPrivateFirewallRule {
    $ruleName = 'PavoGasmoxian-GServer-Private-UDP'
    $rule = Get-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName -ErrorAction SilentlyContinue
    if ($rule) {
        $application = Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $rule
        $portFilter = Get-NetFirewallPortFilter -AssociatedNetFirewallRule $rule
        $programMatches = $application.Program -and [string]::Equals([IO.Path]::GetFullPath([string]$application.Program), [IO.Path]::GetFullPath($serverExe), [StringComparison]::OrdinalIgnoreCase)
        $portMatches = $portFilter.Protocol -eq 'UDP' -and [string]$portFilter.LocalPort -eq [string]$Port
        if ($rule.Enabled -eq 'True' -and $rule.Direction -eq 'Inbound' -and $rule.Action -eq 'Allow' -and
            $rule.Profile -eq 'Private' -and $programMatches -and $portMatches) {
            Write-Host 'Regla de firewall privada ya configurada para este GServer y puerto.' -ForegroundColor Green
            return
        }
        throw "Ya existe la regla $ruleName, pero su configuración no coincide; no se modificó por seguridad."
    }

    Add-Type -AssemblyName System.Windows.Forms
    $message = "Windows necesita permitir conexiones LAN al servidor CTR Gasmoxian.`r`n`r`nPrograma: $serverExe`r`nProtocolo: UDP`r`nPuerto local: $Port`r`nPerfil: solo Privado`r`n`r`nSe creará una regla persistente limitada a este ejecutable y puerto. No habilita redes públicas ni cambia el router.`r`n`r`n¿Querés instalarla ahora? Windows solicitará permisos de administrador."
    $answer = [System.Windows.Forms.MessageBox]::Show($message, 'Permitir CTR Gasmoxian en red privada', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) {
        Write-Warning 'No se instaló la regla de firewall. Windows puede volver a mostrar su aviso al iniciar GServer.'
        return
    }

    $helper = Join-Path $root 'Install-GasmoxianFirewallRule.ps1'
    if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) { throw 'Falta Install-GasmoxianFirewallRule.ps1.' }
    $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -ProgramPath "{1}" -Port {2}' -f $helper, $serverExe, $Port
    $installer = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -Verb RunAs -Wait -PassThru
    if ($installer.ExitCode -ne 0) { throw "No se pudo instalar la regla de firewall (código $($installer.ExitCode)). GServer no se inició." }
    Write-Host 'Regla persistente instalada: GServer, UDP, perfil Privado.' -ForegroundColor Green
}

function Save-SessionState {
    if (Test-Path -LiteralPath $stopFile) {
        throw 'Se solicitó detener la sesión durante el arranque.'
    }
    $sessionState | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $pidFile -Encoding UTF8
}

if (-not (Test-Path -LiteralPath $serverExe -PathType Leaf)) {
    throw "No se encontró GServer.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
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
Set-Content -LiteralPath $hostFile -Value @('127.0.0.1', [string]$Port) -Encoding Ascii

try {
    Ensure-GasmoxianPrivateFirewallRule
    Save-SessionState
    Write-Host "Iniciando servidor Gasmoxian local en UDP $Port ..." -ForegroundColor Cyan
    $serverProcess = Start-Process -FilePath $serverExe -ArgumentList @('-p', [string]$Port) -WorkingDirectory $root -PassThru
    $sessionState.serverPid = $serverProcess.Id
    Save-SessionState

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
        $serverProcess.Refresh()
        if ($clientProcess.HasExited) { break }
        if (Test-Path -LiteralPath $stopFile) {
            Write-Host 'Detención solicitada desde el launcher.' -ForegroundColor Yellow
            $closeDuckStation = $true
            Stop-Process -Id $clientProcess.Id -Force -ErrorAction SilentlyContinue
            break
        }
        if ($serverProcess.HasExited) {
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

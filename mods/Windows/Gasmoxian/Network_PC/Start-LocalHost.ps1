[CmdletBinding()]
param(
    [ValidatePattern('^[A-Za-z0-9_-]{1,11}$')]
    [string]$Nickname = 'Player',

    [ValidateRange(1, 65535)]
    [int]$Port = 64001,

    [switch]$ServerOnly
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$serverExe = Join-Path $root 'GServer.exe'
$clientExe = Join-Path $root 'GClient.exe'
$hostDirectory = Join-Path $root 'data\host'
$hostFile = Join-Path $hostDirectory 'host.txt'
$pidFile = Join-Path $root 'local-server.pid'
$serverProcess = $null
$clientProcess = $null

if (-not (Test-Path -LiteralPath $serverExe -PathType Leaf)) {
    throw "No se encontró GServer.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
}

if (-not $ServerOnly -and -not (Test-Path -LiteralPath $clientExe -PathType Leaf)) {
    throw "No se encontró GClient.exe junto a este script. Descargá el artefacto Windows x64 y extraelo completo."
}

if (-not $ServerOnly) {
    $duckProcesses = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'duckstation*' })
    if ($duckProcesses.Count -eq 0) {
        throw 'Primero abrí DuckStation y cargá la ROM con Gasmoxian. Después ejecutá este script.'
    }
    if ($duckProcesses.Count -gt 1) {
        throw 'Hay varias instancias de DuckStation abiertas. Cerrá las adicionales y volvé a iniciar Gasmoxian Client.'
    }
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

    Write-Host 'Abriendo Gasmoxian Client. En el selector de servidor elegí PRIVATE SERVER / SERVIDOR PRIVADO.' -ForegroundColor Cyan
    $clientProcess = Start-Process -FilePath $clientExe -ArgumentList @($Nickname) -WorkingDirectory $root -PassThru
    Wait-Process -Id $clientProcess.Id
}
finally {
    if ($serverProcess -and -not $serverProcess.HasExited) {
        Write-Host 'Cerrando el servidor local...' -ForegroundColor Yellow
        Stop-Process -Id $serverProcess.Id -Force -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
}

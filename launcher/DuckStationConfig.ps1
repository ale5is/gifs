function Set-DuckStationIniValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Section,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Value
    )

    $lines = New-Object 'System.Collections.Generic.List[string]'
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        foreach ($line in [System.IO.File]::ReadAllLines($Path)) { $lines.Add($line) }
    }

    $sectionPattern = '^\s*\[' + [regex]::Escape($Section) + '\]\s*(?:[;#].*)?$'
    $sectionIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $sectionPattern) { $sectionIndex = $i; break }
    }

    if ($sectionIndex -lt 0) {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim().Length -gt 0) { $lines.Add('') }
        $lines.Add("[$Section]")
        $lines.Add("$Key=$Value")
    } else {
        $sectionEnd = $lines.Count
        for ($i = $sectionIndex + 1; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^\s*\[[^\]]+\]') { $sectionEnd = $i; break }
        }

        $keyPattern = '^\s*' + [regex]::Escape($Key) + '\s*='
        $keyIndex = -1
        for ($i = $sectionIndex + 1; $i -lt $sectionEnd; $i++) {
            if ($lines[$i] -match $keyPattern) { $keyIndex = $i; break }
        }
        if ($keyIndex -ge 0) {
            $lines[$keyIndex] = "$Key=$Value"
        } else {
            $lines.Insert($sectionEnd, "$Key=$Value")
        }
    }

    $temporary = "$Path.gasmoxian.tmp"
    [System.IO.File]::WriteAllLines($temporary, $lines.ToArray(), [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temporary -Destination $Path -Force
}

function Remove-DuckStationIniValue {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Section,
        [Parameter(Mandatory = $true)][string]$Key,
        [string]$Value
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) { $lines.Add($line) }
    $sectionPattern = '^\s*\[' + [regex]::Escape($Section) + '\]\s*(?:[;#].*)?$'
    $sectionIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match $sectionPattern) { $sectionIndex = $i; break }
    }
    if ($sectionIndex -lt 0) { return }
    $sectionEnd = $lines.Count
    for ($i = $sectionIndex + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*\[[^\]]+\]') { $sectionEnd = $i; break }
    }
    $keyPattern = '^\s*' + [regex]::Escape($Key) + '\s*='
    if ($PSBoundParameters.ContainsKey('Value')) {
        $keyPattern += '\s*' + [regex]::Escape($Value) + '\s*$'
    }
    $changed = $false
    for ($i = $sectionEnd - 1; $i -gt $sectionIndex; $i--) {
        if ($lines[$i] -match $keyPattern) {
            $lines.RemoveAt($i)
            $changed = $true
        }
    }
    if ($changed) {
        $temporary = "$Path.gasmoxian.tmp"
        [System.IO.File]::WriteAllLines($temporary, $lines.ToArray(), [System.Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $Path -Force
    }
}

function Enable-DuckStationGasmoxianSettings {
    param([Parameter(Mandatory = $true)][string]$DuckStationExePath)

    if (-not (Test-Path -LiteralPath $DuckStationExePath -PathType Leaf)) {
        throw 'No se encontró el ejecutable de DuckStation seleccionado.'
    }

    $appDirectory = Split-Path -Parent (Resolve-Path -LiteralPath $DuckStationExePath).Path
    if ((Test-Path -LiteralPath (Join-Path $appDirectory 'portable.txt')) -or
        (Test-Path -LiteralPath (Join-Path $appDirectory 'settings.ini'))) {
        $dataDirectory = $appDirectory
    } else {
        # Current DuckStation uses LocalAppData\DuckStation. Documents\DuckStation
        # is retained only for older profiles which already have that data folder.
        $localDataDirectory = Join-Path $env:LOCALAPPDATA 'DuckStation'
        $documentsDirectory = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'DuckStation'
        if (Test-Path -LiteralPath $localDataDirectory -PathType Container) {
            $dataDirectory = $localDataDirectory
        } elseif (Test-Path -LiteralPath $documentsDirectory -PathType Container) {
            $dataDirectory = $documentsDirectory
        } else {
            $dataDirectory = $localDataDirectory
        }
    }

    New-Item -ItemType Directory -Path $dataDirectory -Force | Out-Null
    $settingsPath = Join-Path $dataDirectory 'settings.ini'
    if ((Test-Path -LiteralPath $settingsPath -PathType Leaf) -and
        -not (Test-Path -LiteralPath "$settingsPath.gasmoxian-backup")) {
        Copy-Item -LiteralPath $settingsPath -Destination "$settingsPath.gasmoxian-backup"
    }

    # Current DuckStation configures expanded PS1 RAM under [Console] as
    # Enable8MBRAM, not the obsolete CPU.RAMSize key used by older builds.
    # Keep the expansion game-specific in SCUS-94426.ini instead of changing
    # memory size for every other PS1 title in this user profile.
    Remove-DuckStationIniValue -Path $settingsPath -Section 'CPU' -Key 'RAMSize' -Value '8MB'
    Set-DuckStationIniValue -Path $settingsPath -Section 'Hacks' -Key 'ExportSharedMemory' -Value 'true'
    return $settingsPath
}

function Ensure-GasmoxianGameSettings {
    param(
        [Parameter(Mandatory = $true)][string]$DataDirectory,
        [Parameter(Mandatory = $true)][string]$ProfilePath
    )

    # Per-game profile based on the official OnlineCTR SCUS-94426 profile:
    # Console.Enable8MBRAM=true, CPU overclock 4x, shared memory, and 10x CD reads.
    # Only compatibility-critical keys are included so user graphics, audio,
    # display, and controller preferences remain untouched.
    if (-not (Test-Path -LiteralPath $ProfilePath -PathType Leaf)) {
        throw "No se encontró el perfil DuckStation para SCUS-94426: $ProfilePath"
    }
    $profileLines = @(Get-Content -LiteralPath $ProfilePath)
    foreach ($requiredLine in @('Enable8MBRAM = true','OverclockEnable = true','OverclockNumerator = 4','OverclockDenominator = 1','ExportSharedMemory = true','PauseOnFocusLoss = false','ReadaheadSectors = 8','ReadSpeedup = 10','SeekSpeedup = 0')) {
        if ($profileLines -notcontains $requiredLine) {
            throw "El perfil DuckStation SCUS-94426 no contiene la opción requerida: $requiredLine"
        }
    }
    $sourceHash = (Get-FileHash -LiteralPath $ProfilePath -Algorithm SHA256).Hash.ToUpperInvariant()

    $gameSettingsDirectory = Join-Path $DataDirectory 'gamesettings'
    New-Item -ItemType Directory -Path $gameSettingsDirectory -Force | Out-Null
    $target = Join-Path $gameSettingsDirectory 'SCUS-94426.ini'
    if ((Test-Path -LiteralPath $target -PathType Leaf) -and
        (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToUpperInvariant() -eq $sourceHash) {
        return $target
    }
    if ((Test-Path -LiteralPath $target -PathType Leaf) -and
        -not (Test-Path -LiteralPath "$target.gasmoxian-backup")) {
        Copy-Item -LiteralPath $target -Destination "$target.gasmoxian-backup"
    }
    Copy-Item -LiteralPath $ProfilePath -Destination $target -Force
    $targetHash = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($targetHash -ne $sourceHash) { throw 'No se pudo instalar la configuración per-game de DuckStation para SCUS-94426.' }
    return $target
}

function Ensure-GasmoxianDuckStation {
    param([Parameter(Mandatory = $true)][string]$StateRoot)

    # Official stenzek DuckStation Windows x64 stable archive, release 9630c98.
    $version = '9630c98'
    $expectedSha256 = 'C6053AEB3070496333321BF512E25D9C1A75094625005F904182E20053C54D84'
    $runtime = Join-Path $StateRoot "Runtime\DuckStation-$version"
    $exe = Join-Path $runtime 'duckstation-qt-x64-ReleaseLTCG.exe'
    $marker = Join-Path $runtime 'gasmoxian-duckstation-version.txt'
    if ((Test-Path -LiteralPath $exe -PathType Leaf) -and
        (Test-Path -LiteralPath $marker -PathType Leaf) -and
        (Get-Content -LiteralPath $marker -Raw).Trim() -eq $version) {
        return $exe
    }

    $downloads = Join-Path $StateRoot 'downloads'
    New-Item -ItemType Directory -Path $downloads -Force | Out-Null
    $zip = Join-Path $downloads "duckstation-windows-x64-$version.zip"
    if (-not (Test-Path -LiteralPath $zip -PathType Leaf) -or
        (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToUpperInvariant() -ne $expectedSha256) {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri 'https://github.com/stenzek/duckstation/releases/download/latest/duckstation-windows-x64-release.zip' -OutFile $zip -UseBasicParsing -Headers @{ 'User-Agent' = 'CTR-Gasmoxian-Launcher' }
    }
    $actualHash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actualHash -ne $expectedSha256) {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        throw "DuckStation oficial no superó la verificación SHA256. Esperado $expectedSha256; recibido $actualHash."
    }

    $extract = Join-Path $downloads "duckstation-extract-$version"
    if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
    $candidate = Join-Path $extract 'duckstation-qt-x64-ReleaseLTCG.exe'
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        throw 'El ZIP oficial de DuckStation no contiene el ejecutable x64 esperado.'
    }
    if (Test-Path -LiteralPath $runtime) { Remove-Item -LiteralPath $runtime -Recurse -Force }
    Move-Item -LiteralPath $extract -Destination $runtime
    Set-Content -LiteralPath $marker -Value $version -Encoding ASCII
    return $exe
}

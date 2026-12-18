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
        $documentsDirectory = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'DuckStation'
        if (Test-Path -LiteralPath $documentsDirectory -PathType Container) {
            $dataDirectory = $documentsDirectory
        } else {
            $dataDirectory = Join-Path $env:APPDATA 'DuckStation'
        }
    }

    New-Item -ItemType Directory -Path $dataDirectory -Force | Out-Null
    $settingsPath = Join-Path $dataDirectory 'settings.ini'
    if ((Test-Path -LiteralPath $settingsPath -PathType Leaf) -and
        -not (Test-Path -LiteralPath "$settingsPath.gasmoxian-backup")) {
        Copy-Item -LiteralPath $settingsPath -Destination "$settingsPath.gasmoxian-backup"
    }

    Set-DuckStationIniValue -Path $settingsPath -Section 'CPU' -Key 'RAMSize' -Value '8MB'
    Set-DuckStationIniValue -Path $settingsPath -Section 'Hacks' -Key 'ExportSharedMemory' -Value 'true'
    return $settingsPath
}

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$OriginalBinPath,
    [Parameter(Mandatory = $true)][string]$OutputDirectory,
    [Parameter(Mandatory = $true)][string]$CacheDirectory,
    [Parameter(Mandatory = $true)][string]$Xdelta3Path,
    [Parameter(Mandatory = $true)][string]$PythonExe,
    [Parameter(Mandatory = $true)][string]$BigtoolPath
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Extract the actual 1P LEV/VRM assets from Lolo's full LGP patch. Do not use
# the Project Saphi Time Trial variants here: their eight DriverSpawn records
# are zeroed and cannot place the eight Gasmoxian online drivers.
$patchPageUrl = 'https://www.mediafire.com/file/hm4lpcredjqwagn/LoloRacingGP.xdelta/file'
$expectedOriginalSha256 = 'F780BF2331476AABFC00772FA758B12DD95EBFBC907968132CBD3CDD4E2C07C0'
$expectedPatchSize = 85740124
$expectedPatchSha256 = 'A26B20D8A93518A2A32112B5B8120DCBE3AE19B97F4D29E94111402D5617448D'
$expectedImageSize = 573584592
$expectedImageSha256 = 'E16F47C4A1028940995CD50EFEFB1BFAC3AE1941F3B4B0A25B7CD9F6631B3EB0'
$expectedBigfileSize = 278501376
$expectedBigfileSha256 = 'F2F87BEDBF355DD307AE3CF4A01680DD17CEC8DADC50D0EBDBFF5A54465BD9FA'
$expectedEntryCount = 608

$assets = @(
    @{ Name = 'hastyhedges.lev'; RelativePath = 'levels\tracks\island1\1P\data.lev'; Size = 1154660; Sha256 = 'CB3F11A9E457E92CD118D28661923291E65C980B0F757A164FF71AA4425ADD0A' },
    @{ Name = 'hastyhedges.vrm'; RelativePath = 'levels\tracks\island1\1P\data.vrm'; Size = 458808; Sha256 = '6DC4DFBCE2BA1F380EC80FC1EF97AA7F0D0980885888A4E780AC0F7825C11CBB' },
    @{ Name = 'wumpaworld.lev'; RelativePath = 'levels\tracks\temple1\1P\data.lev'; Size = 1194264; Sha256 = 'A0D91706532B52EA177505B5E5D575F3270B78621CAEAF7871E885CC80BDA647' },
    @{ Name = 'wumpaworld.vrm'; RelativePath = 'levels\tracks\temple1\1P\data.vrm'; Size = 458808; Sha256 = '161262F9EBC8B306E3D8FD83EEB66D427E438A9EFE7E1FDA672142A806651EA5' }
)

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

function Assert-File([string]$Path, [long]$Size, [string]$Sha256, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "$Label no existe: $Path"
    }
    $actualSize = (Get-Item -LiteralPath $Path).Length
    $actualHash = Get-Sha256 $Path
    if (($actualSize -ne $Size) -or ($actualHash -ne $Sha256.ToUpperInvariant())) {
        throw "$Label no coincide. Tamaño esperado/real: $Size/$actualSize; SHA256 esperado/real: $Sha256/$actualHash."
    }
}

function Assert-LgpLevStructure([string]$Path, [string]$Label) {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt (4 + 0x6C + (8 * 12) + 4)) {
        throw "$Label es demasiado pequeño para contener el encabezado LEV y los ocho DriverSpawn."
    }

    $levelWord = [BitConverter]::ToUInt32($bytes, 0)
    if (($levelWord -band 0x80000000) -ne 0) {
        throw "$Label usa un mapa de punteros externo; el loader LGP de este port requiere el mapa PSX embebido."
    }

    $levelDataSize = [long]($levelWord -band 0x7FFFFFFF)
    $pointerMapOffset = 4 + $levelDataSize
    if (($pointerMapOffset + 4) -gt $bytes.Length) {
        throw "$Label declara un tamaño LEV que sale del archivo."
    }

    $pointerMapBytes = [long][BitConverter]::ToUInt32($bytes, [int]$pointerMapOffset)
    if (($pointerMapBytes -le 0) -or (($pointerMapBytes % 4) -ne 0) -or
        (($pointerMapOffset + 4 + $pointerMapBytes) -ne $bytes.Length)) {
        throw "$Label tiene una tabla de relocación PSX inválida o truncada."
    }

    $pointerCount = [int]($pointerMapBytes / 4)
    for ($pointerIndex = 0; $pointerIndex -lt $pointerCount; $pointerIndex++) {
        $entryOffset = [int]($pointerMapOffset + 4 + ($pointerIndex * 4))
        $pointerOffset = [long][BitConverter]::ToUInt32($bytes, $entryOffset)
        if ((($pointerOffset % 4) -ne 0) -or ($pointerOffset -gt ($levelDataSize - 4))) {
            throw "$Label contiene un offset de relocación fuera del LEV: $pointerOffset."
        }
    }

    # namespace_Level.h: Level.DriverSpawn begins at 0x6C; each entry is
    # three signed-short coordinates followed by three rotations.
    $spawnOffset = 4 + 0x6C
    $spawnPositions = @{}
    for ($spawnIndex = 0; $spawnIndex -lt 8; $spawnIndex++) {
        $recordOffset = $spawnOffset + ($spawnIndex * 12)
        $x = [BitConverter]::ToInt16($bytes, $recordOffset)
        $y = [BitConverter]::ToInt16($bytes, $recordOffset + 2)
        $z = [BitConverter]::ToInt16($bytes, $recordOffset + 4)
        $key = "$x,$y,$z"
        if ($spawnPositions.ContainsKey($key)) {
            throw "$Label repite la posición DriverSpawn $key; los ocho jugadores necesitan posiciones distintas."
        }
        $spawnPositions[$key] = $true
    }
}

function Get-MediaFireDownloadUrl([string]$PageUrl) {
    $response = Invoke-WebRequest -Uri $PageUrl -UseBasicParsing -Headers @{
        'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36'
    }
    $html = [System.Net.WebUtility]::HtmlDecode([string]$response.Content).Replace('\/', '/')
    $match = [regex]::Match($html, '(?i)https?://download\d+\.mediafire\.com/[^"''\s<>]+')
    if (-not $match.Success) {
        throw "MediaFire no publicó el enlace directo en la página estable: $PageUrl"
    }
    return $match.Value.TrimEnd([char[]]@(')', ',', ';'))
}

$resolvedOriginal = (Resolve-Path -LiteralPath $OriginalBinPath).Path
$resolvedXdelta = (Resolve-Path -LiteralPath $Xdelta3Path).Path
$resolvedPython = (Resolve-Path -LiteralPath $PythonExe).Path
$resolvedBigtool = (Resolve-Path -LiteralPath $BigtoolPath).Path
if (-not (Test-Path -LiteralPath $resolvedOriginal -PathType Leaf)) { throw 'No se encontró el BIN original.' }
if ((Get-Sha256 $resolvedOriginal) -ne $expectedOriginalSha256) {
    throw "El LGP completo está validado para el BIN NTSC-U SHA256 $expectedOriginalSha256. El archivo seleccionado no coincide; no se modificó."
}
foreach ($tool in @($resolvedXdelta, $resolvedPython, $resolvedBigtool)) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) { throw "Falta una herramienta requerida: $tool" }
}

$patchCache = Join-Path $CacheDirectory 'cache\LoloRacingGP.xdelta'
$assetCache = Join-Path $CacheDirectory 'tracks\LGP1P'
$manifestPath = Join-Path $assetCache 'manifest.json'
New-Item -ItemType Directory -Path (Split-Path -Parent $patchCache), $assetCache, $OutputDirectory -Force | Out-Null

if (Test-Path -LiteralPath $patchCache -PathType Leaf) {
    $patchInfo = Get-Item -LiteralPath $patchCache
    if (($patchInfo.Length -ne $expectedPatchSize) -or ((Get-Sha256 $patchCache) -ne $expectedPatchSha256)) {
        Remove-Item -LiteralPath $patchCache -Force
    }
}

if (-not (Test-Path -LiteralPath $patchCache -PathType Leaf)) {
    Write-Host 'Descargando el parche completo Lolo Racing GP desde MediaFire…'
    $directUrl = Get-MediaFireDownloadUrl $patchPageUrl
    $temporaryPatch = "$patchCache.download"
    Remove-Item -LiteralPath $temporaryPatch -Force -ErrorAction SilentlyContinue
    Invoke-WebRequest -Uri $directUrl -OutFile $temporaryPatch -UseBasicParsing -Headers @{
        'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0 Safari/537.36'
    }
    Assert-File $temporaryPatch $expectedPatchSize $expectedPatchSha256 'Parche Lolo Racing GP'
    Move-Item -LiteralPath $temporaryPatch -Destination $patchCache -Force
}
Assert-File $patchCache $expectedPatchSize $expectedPatchSha256 'Parche Lolo Racing GP en caché'

$cacheValid = $true
foreach ($asset in $assets) {
    $cachedAsset = Join-Path $assetCache $asset.Name
    if (-not (Test-Path -LiteralPath $cachedAsset -PathType Leaf)) { $cacheValid = $false; break }
    if (((Get-Item -LiteralPath $cachedAsset).Length -ne $asset.Size) -or ((Get-Sha256 $cachedAsset) -ne $asset.Sha256)) {
        $cacheValid = $false
        break
    }
}

if (-not $cacheValid) {
    $workDirectory = Join-Path $env:TEMP ("CTR-LGP-Extract-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null
    try {
        $patchedImage = Join-Path $workDirectory 'LoloRacingGP.bin'
        $xdeltaLog = Join-Path $workDirectory 'xdelta.log'
        Write-Host 'Aplicando LoloRacingGP.xdelta a una copia temporal del BIN original…'
        & $resolvedXdelta -d -f -s $resolvedOriginal $patchCache $patchedImage *> $xdeltaLog
        if ($LASTEXITCODE -ne 0) { throw "xdelta3 no pudo aplicar el parche LGP (código $LASTEXITCODE)." }
        Assert-File $patchedImage $expectedImageSize $expectedImageSha256 'Imagen LGP reconstruida'

        $discDirectory = Join-Path $workDirectory 'disc'
        $xmlPath = Join-Path $workDirectory 'disc.xml'
        $pythonImage = ConvertTo-Json -InputObject $patchedImage -Compress
        $pythonDisc = ConvertTo-Json -InputObject $discDirectory -Compress
        $pythonXml = ConvertTo-Json -InputObject $xmlPath -Compress
        $pythonCode = "import pydumpsxiso; pydumpsxiso.run($pythonImage, $pythonDisc, $pythonXml)"
        $dumpLog = Join-Path $workDirectory 'pydumpsxiso.log'
        Write-Host 'Extrayendo BIGFILE.BIG del LGP…'
        & $resolvedPython -c $pythonCode *> $dumpLog
        if ($LASTEXITCODE -ne 0) { throw "pydumpsxiso falló (código $LASTEXITCODE). Revisá $dumpLog" }

        $bigfileSource = Join-Path $discDirectory 'BIGFILE.BIG'
        Assert-File $bigfileSource $expectedBigfileSize $expectedBigfileSha256 'BIGFILE.BIG LGP'
        $bigtoolDirectory = Join-Path $workDirectory 'bigtool'
        New-Item -ItemType Directory -Path $bigtoolDirectory -Force | Out-Null
        Copy-Item -LiteralPath $bigfileSource -Destination (Join-Path $bigtoolDirectory 'BIGFILE.BIG') -Force
        $bigtoolLog = Join-Path $bigtoolDirectory 'bigtool.log'
        Push-Location $bigtoolDirectory
        try {
            & $resolvedBigtool 'BIGFILE.BIG' *> $bigtoolLog
            if ($LASTEXITCODE -ne 0) { throw "bigtool no pudo extraer BIGFILE.BIG (código $LASTEXITCODE)." }
        }
        finally {
            Pop-Location
        }

        $entryList = Join-Path $bigtoolDirectory 'bigfile.txt'
        if (-not (Test-Path -LiteralPath $entryList -PathType Leaf)) { throw 'bigtool no generó bigfile.txt.' }
        $entryCount = (Get-Content -LiteralPath $entryList).Count
        if ($entryCount -ne $expectedEntryCount) { throw "BIGFILE.BIG LGP inesperado: $entryCount entradas; se esperaban $expectedEntryCount." }

        $extractedBigfile = Join-Path $bigtoolDirectory 'bigfile'
        foreach ($asset in $assets) {
            $sourceAsset = Join-Path $extractedBigfile $asset.RelativePath
            Assert-File $sourceAsset $asset.Size $asset.Sha256 "LGP $($asset.Name)"
            Copy-Item -LiteralPath $sourceAsset -Destination (Join-Path $assetCache $asset.Name) -Force
        }

        $manifestAssets = @()
        foreach ($asset in $assets) {
            $cachedAsset = Join-Path $assetCache $asset.Name
            $manifestAssets += [ordered]@{
                file = $asset.Name
                size = (Get-Item -LiteralPath $cachedAsset).Length
                sha256 = Get-Sha256 $cachedAsset
                sourcePath = $asset.RelativePath
            }
        }
        $manifest = [ordered]@{
            source = 'Lolo Racing GP full patch, 1P track assets'
            sourcePage = $patchPageUrl
            patchFile = 'cache/LoloRacingGP.xdelta'
            patchSize = (Get-Item -LiteralPath $patchCache).Length
            patchSha256 = Get-Sha256 $patchCache
            originalBinSha256 = $expectedOriginalSha256
            patchedImageSize = $expectedImageSize
            patchedImageSha256 = $expectedImageSha256
            bigfileSize = $expectedBigfileSize
            bigfileEntryCount = $entryCount
            trackAssets = $manifestAssets
            redistributionPermission = 'Not specified by the creator; keep assets local and do not redistribute.'
        }
        $manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding UTF8
    }
    finally {
        if (Test-Path -LiteralPath $workDirectory) {
            Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# Always refresh provenance, including when a previously verified asset cache
# lets us skip the expensive full-image extraction.
$manifestAssets = @()
foreach ($asset in $assets) {
    $cachedAsset = Join-Path $assetCache $asset.Name
    Assert-File $cachedAsset $asset.Size $asset.Sha256 "Asset LGP en caché $($asset.Name)"
    if ($asset.Name.EndsWith('.lev', [StringComparison]::OrdinalIgnoreCase)) {
        Assert-LgpLevStructure $cachedAsset $asset.Name
    }
    $manifestAssets += [ordered]@{
        file = $asset.Name
        size = (Get-Item -LiteralPath $cachedAsset).Length
        sha256 = Get-Sha256 $cachedAsset
        sourcePath = $asset.RelativePath
    }
}
$manifest = [ordered]@{
    source = 'Lolo Racing GP full patch, 1P track assets'
    sourcePage = $patchPageUrl
    patchFile = 'cache/LoloRacingGP.xdelta'
    patchSize = (Get-Item -LiteralPath $patchCache).Length
    patchSha256 = Get-Sha256 $patchCache
    originalBinSha256 = $expectedOriginalSha256
    patchedImageSize = $expectedImageSize
    patchedImageSha256 = $expectedImageSha256
    bigfileSize = $expectedBigfileSize
    bigfileSha256 = $expectedBigfileSha256
    bigfileEntryCount = $expectedEntryCount
    trackAssets = $manifestAssets
    redistributionPermission = 'Not specified by the creator; keep assets local and do not redistribute.'
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

foreach ($asset in $assets) {
    $cachedAsset = Join-Path $assetCache $asset.Name
    Assert-File $cachedAsset $asset.Size $asset.Sha256 "Asset LGP en caché $($asset.Name)"
    Copy-Item -LiteralPath $cachedAsset -Destination (Join-Path $OutputDirectory $asset.Name) -Force
    Assert-File (Join-Path $OutputDirectory $asset.Name) $asset.Size $asset.Sha256 "Asset LGP de compilación $($asset.Name)"
    Write-Host "$($asset.Name): variante LGP 1P verificada (SHA256 $($asset.Sha256))." -ForegroundColor Green
}

Write-Host "Assets LGP 1P extraídos/verificados en: $OutputDirectory" -ForegroundColor Green
Write-Host "Parche y manifiesto locales conservados en: $CacheDirectory"
Write-Host 'No se modifica el BIN original y no se redistribuyen los assets.'

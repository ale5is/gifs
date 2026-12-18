$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'

$trackDirectory = Join-Path $PSScriptRoot 'src\tracks'
New-Item -ItemType Directory -Path $trackDirectory -Force | Out-Null

# The source pages mark both tracks' permissions as unspecified. This script
# downloads them for the user's own local build; it does not add them to Git.
$assets = @(
    @{
        Name = 'hastyhedges.lev'
        Uri = 'https://www.projectsaphi.com/tracks/113/download/809'
        Sha256 = '35604e3c299ad6dbb8e67eba43a659646a3cefc4ff80ba0005cd2074704edc51'
    },
    @{
        Name = 'hastyhedges.vrm'
        Uri = 'https://www.projectsaphi.com/tracks/113/download/810'
        Sha256 = 'd58a44cb6e32d7a924ab55767b65006954d87fe0a0264dce2cbe7299c397afb8'
    },
    @{
        Name = 'wumpaworld.lev'
        Uri = 'https://www.projectsaphi.com/tracks/114/download/814'
        Sha256 = 'bbab52f2c65c9c1ad7b697e168013fd849d7fe6ae8f0911ae361999f7c37a132'
    },
    @{
        Name = 'wumpaworld.vrm'
        Uri = 'https://www.projectsaphi.com/tracks/114/download/815'
        Sha256 = '27fe7959a7798c42ead15015a78c9a38f3212507a154f66bec9bc79b79c11ca9'
    }
)

foreach ($asset in $assets) {
    $destination = Join-Path $trackDirectory $asset.Name
    $temporary = "$destination.download"

    if (Test-Path -LiteralPath $destination) {
        $existingHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($existingHash -eq $asset.Sha256) {
            Write-Host "$($asset.Name): ya está verificado."
            continue
        }
    }

    Write-Host "Descargando $($asset.Name) desde Project Saphi ..."
    Invoke-WebRequest -Uri $asset.Uri -OutFile $temporary -UseBasicParsing
    $downloadHash = (Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($downloadHash -ne $asset.Sha256) {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        throw "SHA256 incorrecto para $($asset.Name). Esperado $($asset.Sha256), recibido $downloadHash."
    }

    Move-Item -LiteralPath $temporary -Destination $destination -Force
    Write-Host "$($asset.Name): SHA256 verificado." -ForegroundColor Green
}

Write-Host "Pistas descargadas y verificadas en: $trackDirectory" -ForegroundColor Green
Write-Host 'Los archivos .lev/.vrm permanecen excluidos de Git porque sus permisos de redistribución no están especificados.'

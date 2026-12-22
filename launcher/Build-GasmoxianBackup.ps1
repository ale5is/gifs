[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InputPath,
    [Parameter(Mandatory = $true)][string]$OutputDirectory,
    [string]$Lrpg2PatchPath = ''
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'
$script:AppRoot = Split-Path -Parent $PSScriptRoot
$script:CacheRoot = Split-Path -Parent $script:AppRoot
$StateRoot = Join-Path $env:LOCALAPPDATA 'PavoGasmoxianLauncher'
$LogPath = Join-Path $StateRoot 'logs\patch.log'
$ResultPath = Join-Path $StateRoot 'last-build.json'
New-Item -ItemType Directory -Path (Split-Path -Parent $LogPath) -Force | Out-Null
Set-Content -LiteralPath $LogPath -Value '' -Encoding UTF8
Remove-Item -LiteralPath $ResultPath -Force -ErrorAction SilentlyContinue

function Write-Log([string]$Message) {
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($line + [Environment]::NewLine)
    for ($attempt = 0; $attempt -lt 12; $attempt++) {
        $stream = $null
        try {
            $stream = [IO.File]::Open($LogPath, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
            $stream.Write($bytes, 0, $bytes.Length)
            return
        } catch {
            if ($attempt -eq 11) { throw }
            Start-Sleep -Milliseconds 100
        } finally {
            if ($null -ne $stream) { $stream.Dispose() }
        }
    }
}

function Assert-NoOutputInputCollision([string]$DestinationDirectory, [string[]]$ProtectedPaths) {
    if ([string]::IsNullOrWhiteSpace($DestinationDirectory)) {
        throw 'La carpeta de destino no puede estar vacía.'
    }
    $destinationRoot = [IO.Path]::GetFullPath($DestinationDirectory)
    $destinationNames = @(
        'CTR-Gasmoxian-LRPG2',
        'CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2.bin',
        'CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2.cue',
        'CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2-import-report.json'
    )
    $protectedFullPaths = @($ProtectedPaths | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object {
        [IO.Path]::GetFullPath($_)
    })
    foreach ($name in $destinationNames) {
        $destinationPath = [IO.Path]::GetFullPath((Join-Path $destinationRoot $name))
        foreach ($protectedPath in $protectedFullPaths) {
            if ([string]::Equals($destinationPath, $protectedPath, [StringComparison]::OrdinalIgnoreCase)) {
                throw "El destino de publicación '$destinationPath' coincide con una entrada protegida '$protectedPath'. Elegí otra carpeta de salida."
            }
        }
    }
    foreach ($protectedPath in $protectedFullPaths) {
        if ([string]::Equals($destinationRoot, $protectedPath, [StringComparison]::OrdinalIgnoreCase)) {
            throw "La carpeta de destino '$destinationRoot' coincide con una entrada protegida '$protectedPath'. Elegí otra carpeta de salida."
        }
    }
}

function Convert-Lrpg2CueForPublication([string]$CueText, [string]$ImporterBinName, [string]$FinalBinName) {
    if ([string]::IsNullOrWhiteSpace($CueText) -or
        [string]::IsNullOrWhiteSpace($ImporterBinName) -or
        [string]::IsNullOrWhiteSpace($FinalBinName) -or
        [IO.Path]::GetFileName($ImporterBinName) -ne $ImporterBinName -or
        [IO.Path]::GetFileName($FinalBinName) -ne $FinalBinName) {
        throw 'El CUE o los nombres BIN de origen/destino están vacíos o no son nombres de archivo simples.'
    }

    $fileLines = [regex]::Matches($CueText, '(?im)^\s*FILE\b[^\r\n]*')
    if ($fileLines.Count -eq 0) { throw 'El CUE no contiene ninguna directiva FILE.' }
    foreach ($line in $fileLines) {
        $target = [regex]::Match($line.Value, '(?i)^\s*FILE\s+(?:"(?<quoted>[^"]*)"|(?<bare>\S+))\s+\S+')
        if (-not $target.Success) { throw 'El CUE contiene una directiva FILE sin destino o sin tipo de archivo.' }
        $targetName = if ($target.Groups['quoted'].Success) { $target.Groups['quoted'].Value } else { $target.Groups['bare'].Value }
        if ([string]::IsNullOrWhiteSpace($targetName)) { throw 'El CUE contiene un destino FILE vacío.' }
    }

    $escapedImporterName = [regex]::Escape($ImporterBinName)
    $pattern = '(?im)^(?<prefix>\s*FILE\s+)(?:"' + $escapedImporterName + '"|' + $escapedImporterName + ')(?<suffix>\s+.*)$'
    $rewritten = [regex]::Replace($CueText, $pattern, {
        param($match)
        $match.Groups['prefix'].Value + '"' + $FinalBinName + '"' + $match.Groups['suffix'].Value
    })
    if ($rewritten -eq $CueText -or
        $rewritten -notmatch ('(?im)^\s*FILE\s+"' + [regex]::Escape($FinalBinName) + '"\s+\S+') -or
        $rewritten -match '(?im)^\s*FILE\s*(?:""|$)') {
        throw 'El CUE final no referencia el BIN publicado o contiene un destino FILE vacío.'
    }
    return $rewritten
}

function Publish-Lrpg2OutputDirectory(
    [string]$StagedDirectory,
    [string]$OutputDirectory,
    [string]$FinalDirectoryName,
    [string]$FinalBinName,
    [string]$FinalCueName,
    [string]$FinalReportName
) {
    $stagedFullPath = [IO.Path]::GetFullPath($StagedDirectory)
    $outputFullPath = [IO.Path]::GetFullPath($OutputDirectory)
    if (-not (Test-Path -LiteralPath $stagedFullPath -PathType Container)) {
        throw "No existe el directorio de publicación preparado: $stagedFullPath"
    }
    if (-not (Test-Path -LiteralPath $outputFullPath -PathType Container)) {
        throw "No existe la carpeta de salida: $outputFullPath"
    }
    foreach ($requiredName in @($FinalBinName, $FinalCueName, $FinalReportName)) {
        if (-not (Test-Path -LiteralPath (Join-Path $stagedFullPath $requiredName) -PathType Leaf)) {
            throw "El directorio temporal no contiene el archivo requerido '$requiredName'."
        }
    }
    $stagedParent = [IO.Path]::GetFullPath((Split-Path -Parent $stagedFullPath))
    if (-not [string]::Equals($stagedParent, $outputFullPath, [StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetPathRoot($stagedFullPath) -ne [IO.Path]::GetPathRoot($outputFullPath)) {
        throw 'El directorio temporal de publicación debe ser hijo directo de la carpeta de salida y estar en el mismo volumen.'
    }
    if ([string]::IsNullOrWhiteSpace($FinalDirectoryName) -or [IO.Path]::GetFileName($FinalDirectoryName) -ne $FinalDirectoryName) {
        throw 'El nombre del directorio final LRPG2 no es válido.'
    }
    $destinationDirectory = Join-Path $outputFullPath $FinalDirectoryName
    if (Test-Path -LiteralPath $destinationDirectory) {
        throw "Ya existe el directorio de salida '$destinationDirectory'. Conservá esa versión y elegí otra carpeta."
    }
    # A same-volume directory rename is the single publication/commit operation:
    # consumers can see either no final directory or the complete BIN/CUE/report set.
    [IO.Directory]::Move($stagedFullPath, $destinationDirectory)
    return $destinationDirectory
}

function Update-Lrpg2PublishedImportReport(
    [string]$ReportPath,
    [string]$StagedBinPath,
    [string]$StagedCuePath,
    [string]$FinalBinName,
    [string]$FinalCueName,
    [string]$VerifiedBinHash
) {
    foreach ($path in @($ReportPath, $StagedBinPath, $StagedCuePath)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "No existe un archivo requerido para actualizar el informe LRPG2: $path"
        }
    }
    if ([IO.Path]::GetFileName($FinalBinName) -ne $FinalBinName -or
        [IO.Path]::GetFileName($FinalCueName) -ne $FinalCueName) {
        throw 'Los nombres finales del BIN/CUE LRPG2 deben ser nombres de archivo simples.'
    }

    $report = Get-Content -LiteralPath $ReportPath -Raw | ConvertFrom-Json
    $actualBinHash = (Get-FileHash -LiteralPath $StagedBinPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actualBinHash -ne $VerifiedBinHash.ToUpperInvariant() -or
        $actualBinHash -ne ([string]$report.output_bin_sha256).ToUpperInvariant()) {
        throw 'El BIN preparado no conserva el hash ya verificado por el informe del importador.'
    }

    # The importer validates its original output names/hash before publication.
    # Once the builder renames both files, make the copied report describe those
    # exact staged artifacts; the CUE hash must be measured after its BIN line
    # has been rewritten, not copied from the importer's pre-rename report.
    $report.output_bin = $FinalBinName
    $report.output_cue = $FinalCueName
    $report.output_cue_sha256 = (Get-FileHash -LiteralPath $StagedCuePath -Algorithm SHA256).Hash.ToUpperInvariant()
    $report | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
    return $report
}

function Invoke-PythonLogged([string]$PythonExe, [string[]]$Arguments) {
    # Some probes intentionally return nonzero (for example, checking whether
    # pydumpsxiso is installed before downloading its wheel). With
    # ErrorActionPreference=Stop, PowerShell 7 promotes native stderr into a
    # terminating NativeCommandError before the caller can inspect LASTEXITCODE.
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $PythonExe @Arguments 2>&1 | ForEach-Object { Write-Log ([string]$_) }
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

function Get-Download([string]$Uri, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
    Write-Log "Descargando $Uri"
    Invoke-WebRequest -Uri $Uri -OutFile $Destination -UseBasicParsing -Headers @{ 'User-Agent' = 'CTR-Gasmoxian-Launcher' }
    if (-not (Test-Path -LiteralPath $Destination -PathType Leaf)) { throw "No se pudo descargar $Uri" }
}

function Ensure-GasmoxianXdelta([string]$AppRoot) {
    $downloadRoot = Join-Path $StateRoot 'downloads'
    New-Item -ItemType Directory -Path $downloadRoot -Force | Out-Null

    $patch = Join-Path $downloadRoot 'octr_gasmoxian.xdelta'
    $patchHash = 'D4E9BA448369B9AC6CB179D16E19052C74763D0ECA619599ECBE9529C9485AE8'
    if (-not (Test-Path -LiteralPath $patch -PathType Leaf) -or
        (Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToUpperInvariant() -ne $patchHash) {
        Get-Download 'https://github.com/kkv0n/Penguin-MODSK/releases/download/Patch/octr_gasmoxian.xdelta' $patch
    }
    if ((Get-Item -LiteralPath $patch).Length -ne 2164811 -or
        (Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToUpperInvariant() -ne $patchHash) {
        Remove-Item -LiteralPath $patch -Force -ErrorAction SilentlyContinue
        throw 'El parche oficial octr_gasmoxian.xdelta no coincide con el SHA256 publicado por Gasmoxian.'
    }

    $xdeltaDirectory = Join-Path $StateRoot 'Runtime\Tools\xdelta3-3.0.11.1'
    $xdelta = Join-Path $xdeltaDirectory 'xdelta3.exe'
    $xdeltaHash = '00DD3399D8D7B16F2D1670733285F4C1BBA2C9B1A143FCA9C538C6BB9F01C279'
    if (-not (Test-Path -LiteralPath $xdelta -PathType Leaf) -or
        (Get-FileHash -LiteralPath $xdelta -Algorithm SHA256).Hash.ToUpperInvariant() -ne $xdeltaHash) {
        New-Item -ItemType Directory -Path $xdeltaDirectory -Force | Out-Null
        $temporary = "$xdelta.download"
        Get-Download 'https://raw.githubusercontent.com/kkv0n/Gasmox-Launcher/b796ab884e4248b7e8242f03e671bedb5cabd82f/third_party/xdelta.native.3.0.11.1/build/Windows/xdelta3.exe' $temporary
        if ((Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash.ToUpperInvariant() -ne $xdeltaHash) {
            Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
            throw 'El ejecutable xdelta3 del launcher oficial no coincide con su SHA256 verificado.'
        }
        Move-Item -LiteralPath $temporary -Destination $xdelta -Force
    }

    Write-Log 'Parche oficial Gasmoxian y xdelta3 3.0.11.1 verificados por SHA256.'
    return @{ Patch = $patch; Xdelta = $xdelta }
}

function Ensure-Toolchain([string]$AppRoot) {
    $packaged = Join-Path $AppRoot 'Toolchain'
    $runtime = Join-Path $StateRoot 'Runtime\Toolchain'
    if (Test-Path -LiteralPath (Join-Path $packaged 'tools\mod-builder\main.py')) {
        $packagedBuilder = Join-Path $packaged 'tools\mod-builder'
        $runtimeBuilder = Join-Path $runtime 'tools\mod-builder'
        $packagedModules = @(Get-ChildItem -LiteralPath $packagedBuilder -File -Filter '*.py')
        $toolchainComplete = (Test-Path -LiteralPath (Join-Path $runtime 'games\common.mk') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $runtime 'requirements.txt') -PathType Leaf) -and
            ($packagedModules.Count -gt 0)
        foreach ($module in $packagedModules) {
            $runtimeModule = Join-Path $runtimeBuilder $module.Name
            if (-not (Test-Path -LiteralPath $runtimeModule -PathType Leaf)) { $toolchainComplete = $false; break }
            if ((Get-Item -LiteralPath $runtimeModule).Length -ne $module.Length) { $toolchainComplete = $false; break }
            if ((Get-FileHash -LiteralPath $runtimeModule -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $module.FullName -Algorithm SHA256).Hash) { $toolchainComplete = $false; break }
        }
        if (-not $toolchainComplete) {
            Write-Log 'La copia local del toolchain está incompleta; se volverán a copiar todos los módulos.'
            if (Test-Path -LiteralPath $runtime) { Remove-Item -LiteralPath $runtime -Recurse -Force }
            New-Item -ItemType Directory -Path $runtime -Force | Out-Null
            Copy-Item -Path (Join-Path $packaged '*') -Destination $runtime -Recurse -Force
        }
        foreach ($module in $packagedModules) {
            if (-not (Test-Path -LiteralPath (Join-Path $runtimeBuilder $module.Name) -PathType Leaf)) {
                throw "El toolchain empaquetado sigue incompleto: falta $($module.Name)."
            }
        }
        Write-Log 'Usando el toolchain incluido en el paquete (copia de trabajo en AppData).'
        return $runtime
    }

    if (Test-Path -LiteralPath (Join-Path $runtime 'tools\mod-builder\main.py')) { return $runtime }

    Write-Log 'Preparando PSX Modding Toolchain…'
    $downloadRoot = Join-Path $StateRoot 'downloads'
    New-Item -ItemType Directory -Path $downloadRoot -Force | Out-Null
    $zip = Join-Path $downloadRoot 'psx-modding-toolchain-main.zip'
    $extract = Join-Path $downloadRoot 'toolchain-extract'
    Get-Download 'https://github.com/mateusfavarin/psx-modding-toolchain/archive/9332a8d43943c513502e92a7b8b03d9950fff5bb.zip' $zip
    if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
    $source = Get-ChildItem -LiteralPath $extract -Directory | Select-Object -First 1
    if (-not $source) { throw 'El ZIP del PSX Modding Toolchain no contiene la carpeta esperada.' }
    New-Item -ItemType Directory -Path (Join-Path $runtime 'tools') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $runtime 'games') -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $source.FullName 'tools\mod-builder') -Destination (Join-Path $runtime 'tools\mod-builder') -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $source.FullName 'games\common.mk') -Destination (Join-Path $runtime 'games\common.mk') -Force
    Copy-Item -LiteralPath (Join-Path $source.FullName 'requirements.txt') -Destination (Join-Path $runtime 'requirements.txt') -Force
    return $runtime
}

function Ensure-Mkpsxiso {
    $runtime = Join-Path $StateRoot 'Runtime\Tools\mkpsxiso-2.30'
    $exe = Join-Path $runtime 'mkpsxiso-2.30-win64\mkpsxiso.exe'
    if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }

    $downloadRoot = Join-Path $StateRoot 'downloads'
    New-Item -ItemType Directory -Path $downloadRoot -Force | Out-Null
    $zip = Join-Path $downloadRoot 'mkpsxiso-2.30-win64.zip'
    if (-not (Test-Path -LiteralPath $zip -PathType Leaf)) {
        Get-Download 'https://github.com/Lameguy64/mkpsxiso/releases/download/v2.30/mkpsxiso-2.30-win64.zip' $zip
    }
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($hash -ne '7D3963CD322DF365766CEE1DBC3E405EA103BBE4E11C0DB86C9688B32F5A1017') {
        Remove-Item -LiteralPath $zip -Force
        throw "mkpsxiso v2.30 SHA256 no válido: $hash"
    }
    if (Test-Path -LiteralPath $runtime) { Remove-Item -LiteralPath $runtime -Recurse -Force }
    New-Item -ItemType Directory -Path $runtime -Force | Out-Null
    Expand-Archive -LiteralPath $zip -DestinationPath $runtime -Force
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'El paquete oficial mkpsxiso v2.30 no contiene mkpsxiso.exe.' }
    Write-Log 'mkpsxiso oficial v2.30 instalado y verificado por SHA256.'
    return $exe
}

function Configure-Mkpsxiso([string]$ToolchainRoot) {
    $module = Join-Path $ToolchainRoot 'tools\mod-builder\mkpsxiso.py'
    if (-not (Test-Path -LiteralPath $module -PathType Leaf)) { throw 'No se encontró tools\mod-builder\mkpsxiso.py.' }
    $source = (Get-Content -LiteralPath $module -Raw).Replace("`r`n", "`n")
    $oldCall = 'ok = pymkpsxiso.run(str(build_bin), str(build_cue), str(new_xml))'
    $newCall = 'ok = subprocess.run([os.environ["PAVO_MKPSXISO_EXE"], "-y", "-o", str(build_bin), "-c", str(build_cue), str(new_xml)], cwd=str(ISO_PATH), check=False).returncode == 0'
    $discBlockPattern = '(?ms)^ {20}elif instance_cl\.no_file == False:\n.*?^ {24}iso_changed = True\n'
    $newDiscBlock = @'
                    elif instance_cl.no_file == False:
                        filename = (instance_cl.section_name + ".bin").upper()
                        filename_len = len(filename)
                        if filename_len > 12:
                            filename = filename[(filename_len - 12):] # truncate
                        mod_file = OUTPUT_FOLDER + instance_cl.section_name + ".bin"
                        dst = dir_in_build / filename
                        shutil.copyfile(mod_file, dst)
                        # The official Gasmoxian XDELTA already contains this
                        # root module. Replace its XML record instead of adding
                        # a duplicate file entry with the same disc name.
                        for existing in list(dir_tree):
                            if existing.tag == "file" and existing.attrib.get("name", "").upper() == filename:
                                dir_tree.remove(existing)
                        contents = {
                            "name": filename,
                            "source": modified_rom_name + "/" + filename,
                            "type": "data"
                        }
                        element = et.Element("file", contents)
                        dir_tree.insert(-1, element)
                        iso_changed = True
'@
    $newDiscBlock = $newDiscBlock.TrimEnd("`r", "`n")
    if ($source.Contains($oldCall)) {
        $source = $source.Replace('import pymkpsxiso', 'import subprocess')
        $source = $source.Replace($oldCall, $newCall)
    } elseif (-not $source.Contains($newCall)) {
        throw 'La versión del toolchain no contiene el punto de integración esperado para mkpsxiso; se cancela sin construir una ISO.'
    }
    $discMatches = [regex]::Matches($source, $discBlockPattern)
    if ($discMatches.Count -eq 1) {
        $source = [regex]::Replace($source, $discBlockPattern, [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $newDiscBlock }, 1)
    } elseif ($discMatches.Count -ne 0 -or -not $source.Contains('for existing in list(dir_tree):')) {
        throw 'No se encontró el bloque del constructor esperado para reemplazar GASMODSC.BIN sin duplicarlo.'
    }
    Set-Content -LiteralPath $module -Value $source -Encoding UTF8 -NoNewline
    Write-Log 'Constructor configurado para mkpsxiso 2.30 y reemplazo del GASMODSC.BIN existente.'
}

function Ensure-Python {
    $pythonRoot = Join-Path $StateRoot 'Runtime\Python312'
    $pythonExe = Join-Path $pythonRoot 'python.exe'
    $sitePackages = Join-Path $pythonRoot 'Lib\site-packages'
    $readyMarker = Join-Path $pythonRoot '.gasmoxian-dependencies-ready'
    if ((Test-Path -LiteralPath $pythonExe) -and (Test-Path -LiteralPath $readyMarker)) {
        $importExit = Invoke-PythonLogged -PythonExe $pythonExe -Arguments @('-c', 'import cv2, PIL, pydumpsxiso, pyxdelta')
        if ($importExit -eq 0) {
            Write-Log 'Python portable y todas sus dependencias superaron la verificación.'
            return $pythonExe
        }
        Write-Log 'El runtime Python existente está incompleto; se repararán sus dependencias.'
        Remove-Item -LiteralPath $readyMarker -Force -ErrorAction SilentlyContinue
    }

    Write-Log 'Preparando Python portable y dependencias (solo se hace la primera vez)…'
    $downloadRoot = Join-Path $StateRoot 'downloads'
    New-Item -ItemType Directory -Path $downloadRoot -Force | Out-Null
    New-Item -ItemType Directory -Path $pythonRoot -Force | Out-Null
    $zip = Join-Path $downloadRoot 'python-3.12.10-embed-amd64.zip'
    if (-not (Test-Path -LiteralPath $pythonExe)) {
        Get-Download 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-embed-amd64.zip' $zip
        Expand-Archive -LiteralPath $zip -DestinationPath $pythonRoot -Force
    }

    New-Item -ItemType Directory -Path $sitePackages -Force | Out-Null
    $pth = Join-Path $pythonRoot 'python312._pth'
    if (-not (Test-Path -LiteralPath $pth)) { throw 'El runtime portable de Python no contiene python312._pth.' }
    $pthLines = @(Get-Content -LiteralPath $pth)
    if ($pthLines -notcontains 'Lib\site-packages') { $pthLines += 'Lib\site-packages' }
    $pthLines = @($pthLines | ForEach-Object { if ($_ -eq '#import site') { 'import site' } else { $_ } })
    if ($pthLines -notcontains 'import site') { $pthLines += 'import site' }
    Set-Content -LiteralPath $pth -Value $pthLines -Encoding ASCII

    $getPip = Join-Path $downloadRoot 'get-pip.py'
    if (-not (Test-Path -LiteralPath (Join-Path $sitePackages 'pip'))) {
        Get-Download 'https://bootstrap.pypa.io/get-pip.py' $getPip
        $pipExit = Invoke-PythonLogged -PythonExe $pythonExe -Arguments @($getPip, '--no-warn-script-location', '--disable-pip-version-check')
        if ($pipExit -ne 0) { throw "No se pudo instalar pip (código $pipExit)." }
    }

    $env:PYTHONPATH = $sitePackages
    $installExit = Invoke-PythonLogged -PythonExe $pythonExe -Arguments @('-m', 'pip', 'install', '--upgrade', '--disable-pip-version-check', '--no-warn-script-location', '--target', $sitePackages, 'setuptools', 'wheel', 'requests', 'opencv-python==4.12.0.88', 'pillow', 'pyxdelta==0.3.0')
    if ($installExit -ne 0) { throw "No se pudieron instalar las dependencias Python (código $installExit)." }
    Ensure-Pydumpsxiso -PythonExe $pythonExe -SitePackages $sitePackages
    $finalImportExit = Invoke-PythonLogged -PythonExe $pythonExe -Arguments @('-c', 'import cv2, PIL, pydumpsxiso, pyxdelta')
    if ($finalImportExit -ne 0) { throw 'Las dependencias Python no pasaron la prueba de importación.' }
    Set-Content -LiteralPath $readyMarker -Value 'Python 3.12 dependencies ready' -Encoding ASCII
    return $pythonExe
}

function Ensure-Pydumpsxiso([string]$PythonExe, [string]$SitePackages) {
    $probeExit = Invoke-PythonLogged -PythonExe $PythonExe -Arguments @('-c', 'import pydumpsxiso')
    if ($probeExit -eq 0) { return }

    # pymkpsxiso 0.3.0 bundles the required pydumpsxiso extension, but its
    # Python build wrapper is unstable. Download the wheel only; extract the
    # pydumpsxiso binary and its MSVC runtime DLL without installing/importing
    # the pymkpsxiso wrapper or its dist-info package.
    $wheelDirectory = Join-Path $StateRoot 'Runtime\Tools\pydumpsxiso-wheel'
    New-Item -ItemType Directory -Path $wheelDirectory -Force | Out-Null
    $wheel = Get-ChildItem -LiteralPath $wheelDirectory -File -Filter 'pymkpsxiso-0.3.0-*.whl' | Select-Object -First 1
    if (-not $wheel) {
        $downloadExit = Invoke-PythonLogged -PythonExe $PythonExe -Arguments @('-m', 'pip', 'download', '--disable-pip-version-check', '--only-binary=:all:', '--no-deps', '--dest', $wheelDirectory, 'pymkpsxiso==0.3.0')
        if ($downloadExit -ne 0) { throw "No se pudo descargar el wheel que contiene pydumpsxiso (código $downloadExit)." }
        $wheel = Get-ChildItem -LiteralPath $wheelDirectory -File -Filter 'pymkpsxiso-0.3.0-*.whl' | Select-Object -First 1
    }
    if (-not $wheel) { throw 'No se encontró el wheel binario de pydumpsxiso después de descargarlo.' }

    $extractCode = @'
import pathlib
import sys
import zipfile

wheel_path = pathlib.Path(sys.argv[1])
destination = pathlib.Path(sys.argv[2])
with zipfile.ZipFile(wheel_path) as archive:
    members = [
        name for name in archive.namelist()
        if name.lower().endswith(".dll")
        or (pathlib.PurePosixPath(name).name.lower().startswith("pydumpsxiso")
            and name.lower().endswith(".pyd"))
    ]
    extensions = [name for name in members if pathlib.PurePosixPath(name).name.lower().startswith("pydumpsxiso")]
    runtimes = [name for name in members if name.lower().endswith(".dll")]
    if len(extensions) != 1 or not runtimes:
        raise RuntimeError("The wheel does not contain one pydumpsxiso extension and its runtime DLL.")
    for name in members:
        (destination / pathlib.PurePosixPath(name).name).write_bytes(archive.read(name))
'@
    $extractScript = Join-Path $env:TEMP ("gasmoxian-extract-pydumpsxiso-" + [guid]::NewGuid().ToString('N') + '.py')
    try {
        Set-Content -LiteralPath $extractScript -Value $extractCode -Encoding UTF8
        $extractExit = Invoke-PythonLogged -PythonExe $PythonExe -Arguments @($extractScript, $wheel.FullName, $SitePackages)
    } finally {
        Remove-Item -LiteralPath $extractScript -Force -ErrorAction SilentlyContinue
    }
    if ($extractExit -ne 0) { throw 'No se pudieron extraer pydumpsxiso y su runtime DLL sin instalar el wrapper.' }
    $importExit = Invoke-PythonLogged -PythonExe $PythonExe -Arguments @('-c', 'import pydumpsxiso')
    if ($importExit -ne 0) { throw 'El módulo pydumpsxiso extraído no se pudo importar.' }
}

function Ensure-CtrTools([string]$GameRoot) {
    $toolsDirectory = Join-Path $GameRoot 'plugins\ctr-tools'
    $marker = Join-Path $toolsDirectory 'launcher-source-sha256.txt'
    $requiredTools = @('bigtool.exe','CTRFramework.dll','NAudio.dll','Newtonsoft.Json.dll')
    $validMarker = $false
    if (Test-Path -LiteralPath $marker) {
        $validMarker = (Get-Content -LiteralPath $marker -Raw).Trim().ToUpperInvariant() -eq 'E4FA5DB31E61883823BEB55250BF2D59BA3EF7F70062977EC6C37CFA0158FAE9'
    }
    if ($validMarker -and ($requiredTools | Where-Object { -not (Test-Path -LiteralPath (Join-Path $toolsDirectory $_) -PathType Leaf) }).Count -eq 0) {
        Write-Log 'CTR-tools x64 r14 está presente y su paquete fue verificado por SHA256.'
        return
    }
    Write-Log 'Descargando CTR-tools x64 r14…'
    $downloadRoot = Join-Path $StateRoot 'downloads'
    New-Item -ItemType Directory -Path $downloadRoot -Force | Out-Null
    $zip = Join-Path $downloadRoot 'ctr-tools-x64-r14.zip'
    Get-Download 'https://github.com/CTR-tools/CTR-tools/releases/download/r14/ctr-tools-x64-r14.zip' $zip
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($hash -ne 'E4FA5DB31E61883823BEB55250BF2D59BA3EF7F70062977EC6C37CFA0158FAE9') {
        Remove-Item -LiteralPath $zip -Force
        throw "CTR-tools r14 SHA256 non valido: $hash"
    }
    $extract = Join-Path $downloadRoot 'ctr-tools-r14-extract'
    if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
    Expand-Archive -LiteralPath $zip -DestinationPath $extract -Force
    $source = Join-Path $extract 'ctr-tools-x64-r14'
    if (-not (Test-Path -LiteralPath (Join-Path $source 'bigtool.exe'))) { throw 'El paquete CTR-tools descargado no contiene bigtool.exe.' }
    if (Test-Path -LiteralPath $toolsDirectory) { Remove-Item -LiteralPath $toolsDirectory -Recurse -Force }
    New-Item -ItemType Directory -Path $toolsDirectory -Force | Out-Null
    Copy-Item -Path (Join-Path $source '*') -Destination $toolsDirectory -Recurse -Force
    Set-Content -LiteralPath $marker -Value $hash -Encoding ASCII
    Write-Log 'CTR-tools r14 instalado y verificado.'
}

function Copy-ProjectSource([string]$Source, [string]$Destination) {
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $excludeDirs = @('.git', '.github', 'externals', 'build', 'debug', 'backup', 'packages', 'x64')
    $excludeFiles = @('*.exe', '*.dll', '*.pdb', '*.lib', '*.o', '*.dep', '*.iso', '*.cue', '*.bin', '*.log')
    $args = @($Source, $Destination, '/E', '/R:2', '/W:1', '/NFL', '/NDL', '/NJH', '/NJS', '/NP')
    if ($excludeDirs.Count -gt 0) { $args += '/XD'; $args += $excludeDirs }
    if ($excludeFiles.Count -gt 0) { $args += '/XF'; $args += $excludeFiles }
    & robocopy.exe @args | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "No se pudo preparar la copia de trabajo (robocopy $LASTEXITCODE)." }
}

$publishStageDirectory = $null
$publishedDirectory = $null

try {
    Write-Log '=== CTR Gasmoxian: inicio del parcheado ==='
    $resolvedInput = (Resolve-Path -LiteralPath $InputPath).Path
    if (-not (Test-Path -LiteralPath $resolvedInput -PathType Leaf)) { throw 'El archivo seleccionado no existe.' }
    $extension = [IO.Path]::GetExtension($resolvedInput).ToLowerInvariant()
    $cuePath = $null
    $binPath = $null
    if ($extension -eq '.cue') {
        $cuePath = $resolvedInput
        $cueText = Get-Content -LiteralPath $cuePath -Raw
        $fileLines = [regex]::Matches($cueText, '(?im)^\s*FILE\s+"?([^"\r\n]+)"?\s+\w+')
        $fileNames = @($fileLines | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
        if ($fileNames.Count -ne 1) { throw 'El CUE debe referenciar un único archivo BIN. Los CUE multipista con varios BIN todavía no están admitidos.' }
        $binPath = Join-Path (Split-Path -Parent $cuePath) $fileNames[0]
        if (-not (Test-Path -LiteralPath $binPath -PathType Leaf)) { throw "El BIN referenciado por el CUE no existe: $binPath" }
    } elseif ($extension -eq '.bin') {
        $binPath = $resolvedInput
        $candidateCue = [IO.Path]::ChangeExtension($resolvedInput, '.cue')
        if (Test-Path -LiteralPath $candidateCue -PathType Leaf) {
            $cuePath = $candidateCue
            $cueText = Get-Content -LiteralPath $cuePath -Raw
            $fileLines = [regex]::Matches($cueText, '(?im)^\s*FILE\s+"?([^"\r\n]+)"?\s+\w+')
            $fileNames = @($fileLines | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
            if ($fileNames.Count -ne 1) { throw 'El CUE debe referenciar un único archivo BIN. Los CUE multipista con varios BIN todavía no están admitidos.' }
            $cueBin = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $cuePath) $fileNames[0]))
            if (-not [string]::Equals($cueBin, [IO.Path]::GetFullPath($binPath), [StringComparison]::OrdinalIgnoreCase)) {
                throw 'El CUE compañero no referencia el BIN que seleccionaste.'
            }
        }
    } else {
        throw 'Formato no admitido. Seleccioná el archivo BIN o su CUE correspondiente; no selecciones ISO.'
    }

    $inputInfo = Get-Item -LiteralPath $binPath
    if ($inputInfo.Length -lt 100MB -or $inputInfo.Length -gt 900MB) { throw "El BIN no parece una imagen completa de CTR (tamaño: $($inputInfo.Length) bytes)." }
    $originalHash = (Get-FileHash -LiteralPath $binPath -Algorithm SHA256).Hash.ToUpperInvariant()
    Write-Log "Respaldo seleccionado: $binPath"
    Write-Log "Tamaño: $($inputInfo.Length) bytes; SHA256: $originalHash"

    if (Test-Path -LiteralPath (Join-Path $script:AppRoot 'Project\config.json')) { $projectSource = Join-Path $script:AppRoot 'Project' }
    elseif (Test-Path -LiteralPath (Join-Path $script:AppRoot 'config.json')) { $projectSource = $script:AppRoot }
    else { throw 'No se encontró el proyecto CTR dentro del paquete del launcher.' }

    if ([string]::IsNullOrWhiteSpace($Lrpg2PatchPath)) {
        throw 'NEWUPDATE.xdelta es obligatorio: el módulo CI expone 19 pistas LRPG2 y no se publicará una imagen sin sus recursos verificados.'
    }
    $lrpg2PatchPath = [IO.Path]::GetFullPath($Lrpg2PatchPath)
    if (-not (Test-Path -LiteralPath $lrpg2PatchPath -PathType Leaf)) {
        throw 'Falta NEWUPDATE.xdelta. El módulo CI expone 19 pistas LRPG2 y no se publicará una imagen sin sus recursos verificados.'
    }
    $OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
    Assert-NoOutputInputCollision -DestinationDirectory $OutputDirectory -ProtectedPaths @($binPath, $cuePath, $lrpg2PatchPath)
    $lrpg2ProfilesPath = Join-Path $projectSource 'tools\lrpg2_tracks\source_profiles.json'
    if (-not (Test-Path -LiteralPath $lrpg2ProfilesPath -PathType Leaf)) {
        throw 'El paquete no contiene tools\lrpg2_tracks\source_profiles.json; descargá el launcher completo más reciente.'
    }
    $lrpg2ProfilesDocument = Get-Content -LiteralPath $lrpg2ProfilesPath -Raw | ConvertFrom-Json
    if ($lrpg2ProfilesDocument.schema_version -ne 1) { throw 'El perfil de importación LRPG2 tiene una versión de esquema no compatible.' }
    $lrpg2Profile = @($lrpg2ProfilesDocument.profiles | Where-Object { $_.profile_id -eq 'ctr-ntsc-u-newupdate' } | Select-Object -First 1)[0]
    if ($null -eq $lrpg2Profile -or $lrpg2Profile.game_id -ne 'SCUS-94426' -or
        $lrpg2Profile.source.bigfile_entry_count -ne 608 -or
        $lrpg2Profile.target.profile_id -ne 'gasmoxian-lgp-612' -or
        $lrpg2Profile.target.bigfile_entry_count -ne 612) {
        throw 'El perfil LRPG2 no corresponde al BIN NTSC-U y al BIGFILE Gasmoxian+LGP de 612 entradas.'
    }
    $expectedLrpg2SourceHash = ([string]$lrpg2Profile.source.base_disc_sha256).ToUpperInvariant()
    $expectedLrpg2PatchHash = ([string]$lrpg2Profile.source.patch_sha256).ToUpperInvariant()
    $expectedLrpg2ModuleHash = ([string]$lrpg2Profile.target.gasmoxian_module_sha256).ToUpperInvariant()
    $expectedLrpg2SourceBigtoolHash = ([string]$lrpg2Profile.source.bigtool_sha256).ToUpperInvariant()
    $expectedLrpg2TargetBigtoolHash = ([string]$lrpg2Profile.target.bigtool_sha256).ToUpperInvariant()
    if ($expectedLrpg2SourceHash -notmatch '^[0-9A-F]{64}$' -or
        $expectedLrpg2PatchHash -notmatch '^[0-9A-F]{64}$' -or
        $expectedLrpg2ModuleHash -notmatch '^[0-9A-F]{64}$' -or
        $expectedLrpg2SourceBigtoolHash -notmatch '^[0-9A-F]{64}$' -or
        $expectedLrpg2TargetBigtoolHash -notmatch '^[0-9A-F]{64}$') {
        throw 'El perfil LRPG2 no contiene hashes SHA256 completos para el BIN, los parches, GASMODSC.BIN y ambos bigtool.'
    }
    $sourceBigtoolPackagePath = Join-Path $projectSource 'tools\lrpg2_tracks\bin\bigtool-source.exe'
    if (-not (Test-Path -LiteralPath $sourceBigtoolPackagePath -PathType Leaf)) {
        $sourceBigtoolPackagePath = Join-Path $projectSource 'plugins\ctr-tools\bigtool.exe'
    }
    if (-not (Test-Path -LiteralPath $sourceBigtoolPackagePath -PathType Leaf)) {
        throw 'El paquete no contiene el bigtool legacy requerido para leer el BIGFILE LRPG2.'
    }
    $sourceBigtoolPackageHash = (Get-FileHash -LiteralPath $sourceBigtoolPackagePath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($sourceBigtoolPackageHash -ne $expectedLrpg2SourceBigtoolHash) {
        throw "El bigtool legacy del paquete no coincide con el SHA256 LRPG2 fijado (actual=$sourceBigtoolPackageHash)."
    }
    $expectedLrpg2SourceFrameworkHash = ([string]$lrpg2Profile.source.bigtool_framework_sha256).ToUpperInvariant()
    if ($expectedLrpg2SourceFrameworkHash -notmatch '^[0-9A-F]{64}$') {
        throw 'El perfil LRPG2 no fija el SHA256 de CTRFramework.dll requerido por el bigtool legacy.'
    }
    $sourceBigtoolFrameworkPackagePath = Join-Path $projectSource 'plugins\ctr-tools\CTRFramework.dll'
    if (-not (Test-Path -LiteralPath $sourceBigtoolFrameworkPackagePath -PathType Leaf)) {
        throw 'El paquete no contiene CTRFramework.dll para el bigtool legacy LRPG2.'
    }
    $sourceBigtoolFrameworkPackageHash = (Get-FileHash -LiteralPath $sourceBigtoolFrameworkPackagePath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($sourceBigtoolFrameworkPackageHash -ne $expectedLrpg2SourceFrameworkHash) {
        throw "CTRFramework.dll legacy no coincide con el SHA256 LRPG2 fijado (actual=$sourceBigtoolFrameworkPackageHash)."
    }
    if ($originalHash -ne $expectedLrpg2SourceHash) {
        throw 'El BIN original no coincide con el perfil fuente requerido por NEWUPDATE.xdelta.'
    }
    $lrpg2PatchHash = (Get-FileHash -LiteralPath $lrpg2PatchPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($lrpg2PatchHash -ne $expectedLrpg2PatchHash) {
        throw "NEWUPDATE.xdelta no coincide con el SHA256 fijado en source_profiles.json (actual=$lrpg2PatchHash). No se publicó ninguna imagen."
    }
    $protectedLrpg2Indices = @($lrpg2Profile.target.protected_entries | ForEach-Object { [int]$_.index })
    if ($protectedLrpg2Indices.Count -ne 4 -or ($protectedLrpg2Indices -join ',') -ne '608,609,610,611') {
        throw 'El perfil LRPG2 no protege exactamente los cuatro recursos LGP anexados en 608-611.'
    }
    Write-Log "NEWUPDATE.xdelta verificado por SHA256: $lrpg2PatchHash. La publicación exige los 19 pares LRPG2."

    $appRoot = $script:AppRoot
    $toolchainRoot = Ensure-Toolchain $appRoot
    $mkpsxisoExe = Ensure-Mkpsxiso
    Configure-Mkpsxiso $toolchainRoot
    $pythonExe = Ensure-Python
    $builder = Join-Path $toolchainRoot 'tools\mod-builder\main.py'
    $builderDirectory = Split-Path -Parent $builder
    $pythonPth = Join-Path (Split-Path -Parent $pythonExe) 'python312._pth'
    $pthLines = @(Get-Content -LiteralPath $pythonPth)
    if (-not ($pthLines | Where-Object { [string]::Equals($_.Trim(), $builderDirectory, [StringComparison]::OrdinalIgnoreCase) })) {
        $pthLines = @($pthLines | Where-Object { $_ -ne 'import site' }) + @($builderDirectory) + @('import site')
        Set-Content -LiteralPath $pythonPth -Value $pthLines -Encoding ASCII
        Write-Log 'Ruta de módulos locales del constructor agregada al runtime Python portable.'
    }
    $workspaceRoot = Join-Path $StateRoot 'Workspace'
    if (Test-Path -LiteralPath $workspaceRoot) { Remove-Item -LiteralPath $workspaceRoot -Recurse -Force }
    $gameRoot = Join-Path $toolchainRoot 'games\CrashTeamRacing'
    if (Test-Path -LiteralPath $gameRoot) { Remove-Item -LiteralPath $gameRoot -Recurse -Force }
    Write-Log 'Preparando una copia aislada del proyecto…'
    Copy-ProjectSource $projectSource $gameRoot

    $packagedCtrTools = Join-Path $projectSource 'plugins\ctr-tools'
    $packagedCtrToolsMarker = Join-Path $packagedCtrTools 'launcher-source-sha256.txt'
    if (Test-Path -LiteralPath $packagedCtrToolsMarker) {
        $packagedHash = (Get-Content -LiteralPath $packagedCtrToolsMarker -Raw).Trim().ToUpperInvariant()
        if ($packagedHash -eq 'E4FA5DB31E61883823BEB55250BF2D59BA3EF7F70062977EC6C37CFA0158FAE9') {
            $ctrToolsDestination = Join-Path $gameRoot 'plugins\ctr-tools'
            New-Item -ItemType Directory -Path $ctrToolsDestination -Force | Out-Null
            Copy-Item -Path (Join-Path $packagedCtrTools '*') -Destination $ctrToolsDestination -Recurse -Force
        }
    }

    $settingsPath = Join-Path $toolchainRoot 'games\settings.json'
    New-Item -ItemType Directory -Path (Split-Path -Parent $settingsPath) -Force | Out-Null
    '{"redux":{"port":8080,"path":""},"nops":{"comport":"COM5","mode":"fast"}}' | Set-Content -LiteralPath $settingsPath -Encoding ASCII

    $sectionsSource = Join-Path $projectSource 'rebuild_PS1\output'
    $sectionsDestination = Join-Path $gameRoot 'rebuild_PS1\output'
    New-Item -ItemType Directory -Path $sectionsDestination -Force | Out-Null
    $requiredSections = @('psyq_startc.bin','mainc.bin','GASMODSC.bin','return1c.bin','return3c.bin','disableQueueLevInstc.bin','battle_hookUpdates.bin','battle_hookInits.bin','battle_runtimec.bin','zGlobal_DATAc.bin','zGlobal_SDATAc.bin','R230c.bin','D230c.bin','R232c.bin','D232c.bin')
    $buildInfoPath = Join-Path $script:AppRoot 'build-info.json'
    if (-not (Test-Path -LiteralPath $buildInfoPath -PathType Leaf)) {
        throw 'El paquete no contiene build-info.json. Descargá el launcher completo más reciente de GitHub Actions.'
    }
    $buildInfo = Get-Content -LiteralPath $buildInfoPath -Raw | ConvertFrom-Json
    if ($buildInfo.schema_version -ne 2 -or [string]::IsNullOrWhiteSpace([string]$buildInfo.project_commit) -or [string]::IsNullOrWhiteSpace([string]$buildInfo.workflow_run)) {
        throw 'El manifiesto del launcher es antiguo o incompleto; se exige schema_version 2 con commit y workflow_run.'
    }
    if ($buildInfo.ctr_tools_version -ne 'r14' -or $buildInfo.ctr_tools_sha256 -ne 'E4FA5DB31E61883823BEB55250BF2D59BA3EF7F70062977EC6C37CFA0158FAE9') {
        throw 'El paquete no contiene el CTR-tools r14 fijado por SHA256.'
    }
    if ($buildInfo.required_sections.Count -ne $requiredSections.Count) { throw 'La lista de segmentos del manifiesto no coincide con buildList.txt.' }
    for ($index = 0; $index -lt $requiredSections.Count; $index++) {
        if (-not [string]::Equals([string]$buildInfo.required_sections[$index], $requiredSections[$index], [StringComparison]::OrdinalIgnoreCase)) {
            throw "El orden/lista de segmentos del manifiesto no coincide en el índice $index."
        }
    }
    $memory = $buildInfo.memory_layout
    if ($memory.mempack_end -ne '0x80700000' -or $memory.module_base -ne '0x80700000' -or
        $memory.module_max_size -ne '0x000A0000' -or $memory.primmem_base -ne '0x807A0000' -or
        $memory.primmem_size -ne '0x0001E000' -or $memory.primmem_buffers -ne 2 -or
        $memory.stack_guard -ne '0x00024000') {
        throw 'El mapa de memoria del paquete no coincide con las reservas del módulo y PrimMem.'
    }
    $sectionManifest = @($buildInfo.section_manifest)
    if ($sectionManifest.Count -ne $requiredSections.Count) { throw 'El manifiesto SHA256 no contiene todos los segmentos PS1.' }

    foreach ($section in $requiredSections) {
        $sourceFile = Join-Path $sectionsSource $section
        if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) { throw "Falta el segmento compilado $section. Usá el paquete launcher completo generado por Actions." }
        $manifestEntry = $sectionManifest | Where-Object { [string]::Equals([string]$_.name, $section, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
        if ($null -eq $manifestEntry) { throw "El manifiesto no contiene el segmento $section." }
        $sourceInfo = Get-Item -LiteralPath $sourceFile
        $sourceHash = (Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($sourceInfo.Length -le 0 -or $sourceInfo.Length -ne [long]$manifestEntry.size -or $sourceHash -ne [string]$manifestEntry.sha256) {
            throw "El segmento $section no coincide con el manifiesto de la compilación CI (size/hash)."
        }
        Copy-Item -LiteralPath $sourceFile -Destination (Join-Path $sectionsDestination $section) -Force
    }
    $modulePath = Join-Path $sectionsDestination 'GASMODSC.bin'
    $moduleFileSize = (Get-Item -LiteralPath $modulePath).Length
    $moduleHash = (Get-FileHash -LiteralPath $modulePath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($moduleHash -ne $expectedLrpg2ModuleHash) {
        throw "GASMODSC.BIN ($moduleHash) no coincide con el módulo de 21 pistas fijado por source_profiles.json."
    }
    $moduleMemory = $buildInfo.module_memory
    $moduleBaseAddress = [Convert]::ToInt64('80700000', 16)
    $moduleReservedEndAddress = [Convert]::ToInt64('807A0000', 16)
    $ramEndAddress = [Convert]::ToInt64('80800000', 16)
    $moduleSize = [long]$moduleMemory.module_memory_size
    $moduleLinkedSize = [long]$moduleMemory.module_linked_memory_size
    $moduleEnd = [Convert]::ToInt64(([string]$moduleMemory.module_end).Substring(2), 16)
    $moduleReservedEnd = [Convert]::ToInt64(([string]$moduleMemory.module_reserved_end).Substring(2), 16)
    $expectedModuleSize = [Math]::Max($moduleLinkedSize, $moduleFileSize)
    $expectedBssSize = [Math]::Max(0, $moduleLinkedSize - $moduleFileSize)
    $expectedFileOverhang = [Math]::Max(0, $moduleFileSize - $moduleLinkedSize)
    if ($moduleMemory.module_base -ne '0x80700000' -or
        [long]$moduleMemory.module_file_size -ne $moduleFileSize -or
        $moduleLinkedSize -le 0 -or
        $moduleSize -ne $expectedModuleSize -or $moduleSize -gt 0xA0000 -or
        [long]$moduleMemory.module_bss_and_padding_size -ne $expectedBssSize -or
        [long]$moduleMemory.module_file_overhang_size -ne $expectedFileOverhang -or
        $moduleEnd -ne ($moduleBaseAddress + $moduleLinkedSize) -or
        $moduleReservedEnd -ne ($moduleBaseAddress + $moduleSize) -or
        $moduleReservedEnd -gt $moduleReservedEndAddress) {
        throw "GASMODSC.BIN file/memory footprint ($moduleFileSize/$moduleSize bytes) no coincide con el linker map o invade PrimMem."
    }
    $primEnd = $moduleReservedEndAddress + (2 * 0x1E000)
    if ($primEnd -gt ($ramEndAddress - 0x24000)) { throw 'Los buffers PrimMem invaden la reserva de pila PS1.' }
    Write-Log "Segmentos MIPS verificados por SHA256: $($requiredSections.Count); GASMODSC=$moduleSize bytes."

    $hostSource = Join-Path $projectSource 'mods\Windows\Gasmoxian\Network_PC'
    $hostDestination = Join-Path $gameRoot 'mods\Windows\Gasmoxian\Network_PC'
    $hostManifest = @($buildInfo.host_binaries)
    if ($hostManifest.Count -ne 2) { throw 'El manifiesto no contiene GClient.exe y GServer.exe.' }
    foreach ($exe in @('GServer.exe','GClient.exe')) {
        $sourceExe = Join-Path $hostSource $exe
        if (-not (Test-Path -LiteralPath $sourceExe -PathType Leaf)) { throw "Falta $exe. Descargá el paquete completo del launcher." }
        $hostEntry = $hostManifest | Where-Object { [string]::Equals([string]$_.name, $exe, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
        if ($null -eq $hostEntry) { throw "El manifiesto no contiene $exe." }
        $hostInfo = Get-Item -LiteralPath $sourceExe
        $hostHash = (Get-FileHash -LiteralPath $sourceExe -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($hostInfo.Length -ne [long]$hostEntry.size -or $hostHash -ne [string]$hostEntry.sha256) {
            throw "$exe no coincide con el binario compilado y registrado por CI."
        }
        Copy-Item -LiteralPath $sourceExe -Destination (Join-Path $hostDestination $exe) -Force
    }
    Write-Log 'Servidor y cliente Gasmoxian Windows x64 verificados.'

    $sourceBigtoolPath = Join-Path $gameRoot 'tools\lrpg2_tracks\bin\bigtool-source.exe'
    if (-not (Test-Path -LiteralPath $sourceBigtoolPath -PathType Leaf)) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $sourceBigtoolPath) -Force | Out-Null
        Copy-Item -LiteralPath $sourceBigtoolPackagePath -Destination $sourceBigtoolPath
    }
    $sourceBigtoolFrameworkPath = Join-Path (Split-Path -Parent $sourceBigtoolPath) 'CTRFramework.dll'
    Copy-Item -LiteralPath $sourceBigtoolFrameworkPackagePath -Destination $sourceBigtoolFrameworkPath -Force
    $sourceBigtoolHash = (Get-FileHash -LiteralPath $sourceBigtoolPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($sourceBigtoolHash -ne $expectedLrpg2SourceBigtoolHash) {
        throw 'El bigtool legacy preservado en el workspace cambió antes de importar LRPG2.'
    }
    $sourceBigtoolFrameworkHash = (Get-FileHash -LiteralPath $sourceBigtoolFrameworkPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($sourceBigtoolFrameworkHash -ne $expectedLrpg2SourceFrameworkHash) {
        throw 'CTRFramework.dll junto al bigtool legacy cambió antes de importar LRPG2.'
    }

    Ensure-CtrTools $gameRoot
    $officialPatch = Ensure-GasmoxianXdelta $appRoot
    $tracksScript = Join-Path $gameRoot 'mods\Levels\PS1_TrackROM\Download-LgpTracks.ps1'
    $tracksOutput = Join-Path $gameRoot 'mods\Levels\PS1_TrackROM\src\tracks'
    $bigtoolPath = Join-Path $gameRoot 'plugins\ctr-tools\bigtool.exe'
    $targetBigtoolHash = (Get-FileHash -LiteralPath $bigtoolPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($targetBigtoolHash -ne $expectedLrpg2TargetBigtoolHash) {
        throw "El bigtool r14 de destino no coincide con source_profiles.json (actual=$targetBigtoolHash)."
    }
    Write-Log 'Extrayendo las variantes 1P del parche Lolo Racing GP completo…'
    try {
        & $tracksScript -OriginalBinPath $binPath -OutputDirectory $tracksOutput -CacheDirectory $script:CacheRoot -Xdelta3Path $officialPatch.Xdelta -PythonExe $pythonExe -BigtoolPath $bigtoolPath 2>&1 | ForEach-Object { Write-Log ([string]$_) }
    }
    catch {
        throw "No se pudieron extraer/verificar las pistas del LGP completo: $($_.Exception.Message)"
    }

    $buildDirectory = Join-Path $gameRoot 'build'
    New-Item -ItemType Directory -Path $buildDirectory -Force | Out-Null
    $stagedBin = Join-Path $buildDirectory 'ctr-u.bin'
    Write-Log 'Aplicando octr_gasmoxian.xdelta oficial sobre el BIN NTSC-U limpio…'
    $xdeltaStdout = Join-Path (Split-Path -Parent $LogPath) 'xdelta.stdout.log'
    $xdeltaStderr = Join-Path (Split-Path -Parent $LogPath) 'xdelta.stderr.log'
    Remove-Item -LiteralPath $xdeltaStdout, $xdeltaStderr -Force -ErrorAction SilentlyContinue
    $xdeltaArguments = '-d -f -s "{0}" "{1}" "{2}"' -f $binPath, $officialPatch.Patch, $stagedBin
    $xdeltaProcess = Start-Process -FilePath $officialPatch.Xdelta -ArgumentList $xdeltaArguments -WorkingDirectory $buildDirectory -PassThru -Wait -NoNewWindow -RedirectStandardOutput $xdeltaStdout -RedirectStandardError $xdeltaStderr
    foreach ($line in @(Get-Content -LiteralPath $xdeltaStdout -ErrorAction SilentlyContinue)) { Write-Log "XDELTA: $line" }
    foreach ($line in @(Get-Content -LiteralPath $xdeltaStderr -ErrorAction SilentlyContinue)) { Write-Log "XDELTA STDERR: $line" }
    if ($xdeltaProcess.ExitCode -ne 0) { throw "No se pudo aplicar el parche oficial Gasmoxian (xdelta3 código $($xdeltaProcess.ExitCode)). El BIN debe ser NTSC-U limpio." }
    $officialOutput = Get-Item -LiteralPath $stagedBin
    $officialOutputHash = (Get-FileHash -LiteralPath $stagedBin -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($officialOutput.Length -ne 606366768 -or $officialOutputHash -ne 'CC03EEB8EB36E848A978564A53C073234E07544E0E0B94A762DD81561B7C4E07') {
        throw "La salida de xdelta no coincide con la imagen oficial Gasmoxian esperada (bytes=$($officialOutput.Length), SHA256=$officialOutputHash)."
    }
    Write-Log "Parche oficial aplicado y verificado: $($officialOutput.Length) bytes, SHA256 $officialOutputHash."
    if ($cuePath) {
        $stagedCue = Join-Path $buildDirectory 'ctr-u.cue'
        $cueContents = Get-Content -LiteralPath $cuePath -Raw
        $originalCueBinName = [IO.Path]::GetFileName($binPath)
        $cueContents = [regex]::Replace($cueContents, [regex]::Escape($originalCueBinName), 'ctr-u.bin', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        Set-Content -LiteralPath $stagedCue -Value $cueContents -Encoding ASCII
        Write-Log 'BIN/CUE copiados al espacio de trabajo; el respaldo original queda intacto.'
    } else {
        Write-Log 'No se encontró CUE compañero; se intentará extraer el BIN raw directamente.'
    }

    $serial = Join-Path $buildDirectory 'ctr-u\SCUS_944.26'
    if (-not (Test-Path -LiteralPath $builder -PathType Leaf)) { throw 'No se encontró el constructor de ISO del PSX Modding Toolchain.' }
    Write-Log 'Reconstruyendo CTR NTSC-U con Gasmoxian + Hasty Hedges + Wumpa World…'
    $builderStdout = Join-Path (Split-Path -Parent $LogPath) 'builder.stdout.log'
    $builderStderr = Join-Path (Split-Path -Parent $LogPath) 'builder.stderr.log'
    Remove-Item -LiteralPath $builderStdout, $builderStderr -Force -ErrorAction SilentlyContinue
    $builderArguments = '"{0}" 4 1' -f $builder
    $previousMkpsxisoExe = $env:PAVO_MKPSXISO_EXE
    $env:PAVO_MKPSXISO_EXE = $mkpsxisoExe
    $builderProcess = Start-Process -FilePath $pythonExe -ArgumentList $builderArguments -WorkingDirectory (Join-Path $gameRoot 'rebuild_PS1') -PassThru -Wait -NoNewWindow -RedirectStandardOutput $builderStdout -RedirectStandardError $builderStderr
    if ($null -eq $previousMkpsxisoExe) { Remove-Item Env:\PAVO_MKPSXISO_EXE -ErrorAction SilentlyContinue } else { $env:PAVO_MKPSXISO_EXE = $previousMkpsxisoExe }
    $buildExit = $builderProcess.ExitCode
    foreach ($line in @(Get-Content -LiteralPath $builderStdout -ErrorAction SilentlyContinue)) { Write-Log "BUILDER: $line" }
    foreach ($line in @(Get-Content -LiteralPath $builderStderr -ErrorAction SilentlyContinue)) { Write-Log "BUILDER STDERR: $line" }
    if ($buildExit -ne 0) { throw "El constructor de ISO falló (código $buildExit). Revisá el registro." }

    $builtBin = Join-Path $buildDirectory 'ctr-u_rebuild_PS1.bin'
    $builtCue = Join-Path $buildDirectory 'ctr-u_rebuild_PS1.cue'
    if (-not (Test-Path -LiteralPath $builtBin -PathType Leaf) -or (Get-Item -LiteralPath $builtBin).Length -lt 100MB) {
        throw 'El constructor terminó sin producir una imagen BIN válida.'
    }
    if (-not (Test-Path -LiteralPath $builtCue -PathType Leaf)) { throw 'El constructor no produjo el CUE de la imagen parcheada.' }
    if (-not (Test-Path -LiteralPath $serial -PathType Leaf)) { throw 'La extracción no encontró SCUS_944.26. El respaldo no parece ser CTR NTSC-U compatible.' }

    # Compare the complete BIGFILE against the official Gasmoxian base before
    # publishing. Entries 230 and 232 are the two intentional rebuilt overlays;
    # the other 606 retail entries must remain byte-identical. Four LGP 1P
    # assets are appended at 608-611.
    $verifyRoot = Join-Path $buildDirectory 'bigfile-verify'
    if (Test-Path -LiteralPath $verifyRoot) { Remove-Item -LiteralPath $verifyRoot -Recurse -Force }
    New-Item -ItemType Directory -Path $verifyRoot -Force | Out-Null
    $verifyImages = @(
        @{ Name = 'base'; Path = $stagedBin },
        @{ Name = 'final'; Path = $builtBin }
    )
    foreach ($verifyImage in $verifyImages) {
        $discDirectory = Join-Path $verifyRoot ($verifyImage.Name + '-disc')
        $xmlPath = Join-Path $verifyRoot ($verifyImage.Name + '.xml')
        # Keep paths out of Python source literals so Windows backslashes are
        # never interpreted as escapes (for example, the \U in C:\Users).
        $pythonCode = 'import sys, pydumpsxiso; pydumpsxiso.run(sys.argv[1], sys.argv[2], sys.argv[3])'
        $dumpLog = Join-Path $verifyRoot ($verifyImage.Name + '-dump.log')
        & $pythonExe -c $pythonCode $verifyImage.Path $discDirectory $xmlPath *> $dumpLog
        if ($LASTEXITCODE -ne 0) { throw "pydumpsxiso falló al verificar la imagen $($verifyImage.Name)." }
        $verifyImage.DiscDirectory = $discDirectory
        $bigfileSource = Join-Path $discDirectory 'BIGFILE.BIG'
        if (-not (Test-Path -LiteralPath $bigfileSource -PathType Leaf)) { throw "La imagen $($verifyImage.Name) no contiene BIGFILE.BIG." }
        $bigtoolDirectory = Join-Path $verifyRoot ($verifyImage.Name + '-bigtool')
        New-Item -ItemType Directory -Path $bigtoolDirectory -Force | Out-Null
        Copy-Item -LiteralPath $bigfileSource -Destination (Join-Path $bigtoolDirectory 'BIGFILE.BIG') -Force
        Push-Location $bigtoolDirectory
        try {
            & $bigtoolPath 'BIGFILE.BIG' *> (Join-Path $bigtoolDirectory 'bigtool.log')
            if ($LASTEXITCODE -ne 0) { throw "bigtool falló al extraer el BIGFILE de $($verifyImage.Name)." }
        }
        finally {
            Pop-Location
        }
        $verifyImage.Directory = $bigtoolDirectory
        $verifyImage.Entries = @(Get-Content -LiteralPath (Join-Path $bigtoolDirectory 'bigfile.txt'))
    }
    $baseEntries = $verifyImages[0].Entries
    $finalEntries = $verifyImages[1].Entries
    $rebuiltDiscDirectory = Join-Path $buildDirectory 'ctr-u_rebuild_PS1'
    foreach ($rootFileName in @('SYSTEM.CNF', 'SCUS_944.26', 'GASMODSC.BIN', 'BIGFILE.BIG')) {
        $stagedRootFile = Join-Path $rebuiltDiscDirectory $rootFileName
        $finalRootFile = Join-Path $verifyImages[1].DiscDirectory $rootFileName
        if (-not (Test-Path -LiteralPath $stagedRootFile -PathType Leaf) -or
            -not (Test-Path -LiteralPath $finalRootFile -PathType Leaf)) {
            throw "La ISO final no contiene el archivo raíz requerido $rootFileName."
        }
        if ((Get-Item -LiteralPath $stagedRootFile).Length -ne (Get-Item -LiteralPath $finalRootFile).Length -or
            (Get-FileHash -LiteralPath $stagedRootFile -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $finalRootFile -Algorithm SHA256).Hash) {
            throw "El archivo raíz $rootFileName de la ISO final no coincide con el archivo preparado."
        }
    }
    $stagedBigfileList = @(Get-Content -LiteralPath (Join-Path $rebuiltDiscDirectory 'bigfile.txt'))
    if ($stagedBigfileList.Count -ne 612) { throw "El árbol preparado contiene $($stagedBigfileList.Count) entradas BIGFILE; esperado 612." }
    $rebuiltOverlayEntries = @(230, 232)
    if ($baseEntries.Count -ne 608 -or $finalEntries.Count -ne 612) {
        throw "Conteo BIGFILE inesperado: base=$($baseEntries.Count), final=$($finalEntries.Count); esperado 608/612."
    }
    for ($index = 0; $index -lt 608; $index++) {
        if ($baseEntries[$index] -ne $stagedBigfileList[$index]) {
            throw "El orden BIGFILE preparado cambió respecto de la base oficial en el índice $index."
        }
    }
    # CTR-tools r14 can no longer identify the expanded BIGFILE signature
    # after the custom overlays are rebuilt. In that case it emits generic
    # file_XXXX.bin names while preserving record order. Accept either the
    # original paths or that complete generic naming scheme, never a mixture.
    $firstGenericName = 'file_{0:D4}.bin' -f 0
    $finalUsesGenericNames = $finalEntries[0] -eq $firstGenericName
    if (-not $finalUsesGenericNames -and $finalEntries[0] -ne $stagedBigfileList[0]) {
        throw 'El BIGFILE reconstruido usa un formato de nombres de extracción inesperado.'
    }
    for ($index = 0; $index -lt 608; $index++) {
        $expectedPath = $stagedBigfileList[$index]
        $expectedFinalName = if ($finalUsesGenericNames) { 'file_{0:D4}.bin' -f $index } else { $expectedPath }
        if ($finalEntries[$index] -ne $expectedFinalName) {
            throw "El BIGFILE reconstruido cambió el orden o mezcló nombres en el índice $index."
        }
        $baseFile = Join-Path (Join-Path $verifyImages[0].Directory 'bigfile') $baseEntries[$index]
        $finalFile = Join-Path (Join-Path $verifyImages[1].Directory 'bigfile') $expectedFinalName
        $baseExists = Test-Path -LiteralPath $baseFile -PathType Leaf
        $finalExists = Test-Path -LiteralPath $finalFile -PathType Leaf
        $baseSize = if ($baseExists) { (Get-Item -LiteralPath $baseFile).Length } else { 0 }
        $finalSize = if ($finalExists) { (Get-Item -LiteralPath $finalFile).Length } else { 0 }
        if ($index -in $rebuiltOverlayEntries) {
            if (-not $baseExists -or -not $finalExists) { throw "Falta el overlay $index durante la comparación." }
            $baseOverlayHash = (Get-FileHash -LiteralPath $baseFile -Algorithm SHA256).Hash
            $finalOverlayHash = (Get-FileHash -LiteralPath $finalFile -Algorithm SHA256).Hash
            if ($baseOverlayHash -eq $finalOverlayHash) {
                throw "El overlay $index no cambió respecto de la base oficial; el parche MIPS no llegó al BIGFILE."
            }
            $stagedOverlayPath = $stagedBigfileList[$index].Replace('/', '\')
            $stagedOverlay = Join-Path (Join-Path $rebuiltDiscDirectory 'bigfile') $stagedOverlayPath
            if (-not (Test-Path -LiteralPath $stagedOverlay -PathType Leaf) -or
                (Get-Item -LiteralPath $finalFile).Length -ne (Get-Item -LiteralPath $stagedOverlay).Length -or
                (Get-FileHash -LiteralPath $finalFile -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $stagedOverlay -Algorithm SHA256).Hash) {
                throw "El overlay reconstruido $index no coincide con el segmento preparado $stagedOverlayPath."
            }
            continue
        }
        if ($baseSize -ne $finalSize) {
            throw "El BIGFILE entry retail $index cambió fuera de los overlays 230/232 permitidos."
        }
        if ($baseSize -gt 0 -and
            (Get-FileHash -LiteralPath $baseFile -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $finalFile -Algorithm SHA256).Hash) {
            throw "El BIGFILE entry retail $index cambió fuera de los overlays 230/232 permitidos."
        }
    }
    $appendedAssets = @(
        @{ Index = 608; Name = 'hastyhedges.lev' },
        @{ Index = 609; Name = 'hastyhedges.vrm' },
        @{ Index = 610; Name = 'wumpaworld.lev' },
        @{ Index = 611; Name = 'wumpaworld.vrm' }
    )
    foreach ($asset in $appendedAssets) {
        $expectedPath = $stagedBigfileList[$asset.Index]
        $expectedFinalName = if ($finalUsesGenericNames) { 'file_{0:D4}.bin' -f $asset.Index } else { $expectedPath }
        if ($finalEntries[$asset.Index] -ne $expectedFinalName) {
            throw "El BIGFILE reconstruido cambió el índice reservado $($asset.Index) para $($asset.Name)."
        }
        $actual = Join-Path (Join-Path $verifyImages[1].Directory 'bigfile') $expectedFinalName
        $expected = Join-Path $tracksOutput $asset.Name
        if ((Get-FileHash -LiteralPath $actual -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $expected -Algorithm SHA256).Hash) {
            throw "El BIGFILE entry $($asset.Index) no coincide con el asset LGP $($asset.Name)."
        }
    }
    Remove-Item -LiteralPath $verifyRoot -Recurse -Force
    Write-Log 'BIGFILE verificado: 606 entradas retail byte-identical, overlays 230/232 reconstruidos y cuatro assets LGP 1P añadidos.'
    $lgpManifestPath = Join-Path $script:CacheRoot 'tracks\LGP1P\manifest.json'
    if (-not (Test-Path -LiteralPath $lgpManifestPath -PathType Leaf)) { throw 'No se encontró el manifiesto local de los assets LGP 1P.' }
    $lgpManifest = Get-Content -LiteralPath $lgpManifestPath -Raw | ConvertFrom-Json
    if ($lgpManifest.patchSha256 -ne 'A26B20D8A93518A2A32112B5B8120DCBE3AE19B97F4D29E94111402D5617448D' -or
        $lgpManifest.bigfileSha256 -ne 'F2F87BEDBF355DD307AE3CF4A01680DD17CEC8DADC50D0EBDBFF5A54465BD9FA' -or
        @($lgpManifest.trackAssets).Count -ne 4) {
        throw 'El manifiesto LGP no corresponde al parche completo verificado.'
    }

    # The final Gasmoxian BIN is the only disc image needed by the LRPG2
    # importer. Release the two extracted disc trees and the official-patch
    # intermediate before the importer creates its own source/target trees.
    foreach ($temporaryBuildPath in @(
        $stagedBin,
        (Join-Path $buildDirectory 'ctr-u'),
        $rebuiltDiscDirectory,
        (Join-Path $buildDirectory 'ctr-u.cue'),
        (Join-Path $buildDirectory 'ctr-u.xml'),
        $builtCue,
        (Join-Path $buildDirectory 'ctr-u_rebuild_PS1.xml')
    )) {
        if (Test-Path -LiteralPath $temporaryBuildPath) {
            Remove-Item -LiteralPath $temporaryBuildPath -Recurse -Force
        }
    }
    Write-Log 'Intermedios de extracción liberados; se conserva únicamente el BIN Gasmoxian+LGP verificado para LRPG2.'

    $lrpg2Importer = Join-Path $gameRoot 'tools\lrpg2_tracks\import_tracks.py'
    if (-not (Test-Path -LiteralPath $lrpg2Importer -PathType Leaf)) {
        throw 'El paquete no contiene tools\lrpg2_tracks\import_tracks.py; no se puede completar el registro de 21 pistas.'
    }
    $lrpg2OutputDirectory = Join-Path $buildDirectory 'lrpg2-output'
    if (Test-Path -LiteralPath $lrpg2OutputDirectory) {
        Remove-Item -LiteralPath $lrpg2OutputDirectory -Recurse -Force
    }
    $intermediateOutputHash = (Get-FileHash -LiteralPath $builtBin -Algorithm SHA256).Hash.ToUpperInvariant()
    Write-Log 'Importando los 19 pares LRPG2 sobre la imagen Gasmoxian+LGP ya verificada…'
    $outputDrive = [IO.Path]::GetPathRoot($lrpg2OutputDirectory)
    $workBase = [string]$env:TEMP
    if ([IO.Path]::GetPathRoot($workBase) -ne $outputDrive) { $workBase = [string]$env:LOCALAPPDATA }
    if ([IO.Path]::GetPathRoot($workBase) -ne $outputDrive) {
        throw 'No existe una carpeta temporal corta en el mismo volumen que el output LRPG2.'
    }
    $lrpg2WorkRoot = Join-Path $workBase ('lrpg2-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $lrpg2WorkRoot | Out-Null
    try {
        $lrpg2ImportExit = Invoke-PythonLogged -PythonExe $pythonExe -Arguments @(
            $lrpg2Importer,
            'build',
            '--source-bin', $binPath,
            '--patch', $lrpg2PatchPath,
            '--target-bin', $builtBin,
            '--output-dir', $lrpg2OutputDirectory,
            '--work-root', $lrpg2WorkRoot,
            '--xdelta', $officialPatch.Xdelta,
            '--python', $pythonExe,
            '--source-bigtool', $sourceBigtoolPath,
            '--bigtool', $bigtoolPath,
            '--mkpsxiso', $mkpsxisoExe
        )
    }
    finally {
        if (Test-Path -LiteralPath $lrpg2WorkRoot) {
            Remove-Item -LiteralPath $lrpg2WorkRoot -Recurse -Force
        }
    }
    if ($lrpg2ImportExit -ne 0) { throw "La segunda etapa LRPG2 falló (código $lrpg2ImportExit); no se publicará la imagen LGP-only." }

    $lrpg2ImportReportPath = Join-Path $lrpg2OutputDirectory 'import-report.json'
    if (-not (Test-Path -LiteralPath $lrpg2ImportReportPath -PathType Leaf)) {
        throw 'El importador LRPG2 terminó sin producir import-report.json.'
    }
    $lrpg2ImportReport = Get-Content -LiteralPath $lrpg2ImportReportPath -Raw | ConvertFrom-Json
    $lrpg2OutputBinName = [string]$lrpg2ImportReport.output_bin
    $lrpg2OutputCueName = [string]$lrpg2ImportReport.output_cue
    if ([IO.Path]::GetFileName($lrpg2OutputBinName) -ne $lrpg2OutputBinName -or
        [IO.Path]::GetFileName($lrpg2OutputCueName) -ne $lrpg2OutputCueName) {
        throw 'El informe LRPG2 contiene nombres de salida no seguros.'
    }
    $lrpg2BuiltBin = Join-Path $lrpg2OutputDirectory $lrpg2OutputBinName
    $lrpg2BuiltCue = Join-Path $lrpg2OutputDirectory $lrpg2OutputCueName
    if (-not (Test-Path -LiteralPath $lrpg2BuiltBin -PathType Leaf) -or
        -not (Test-Path -LiteralPath $lrpg2BuiltCue -PathType Leaf)) {
        throw 'El importador LRPG2 no produjo el BIN/CUE declarado por su informe.'
    }
    $lrpg2BuiltBinInfo = Get-Item -LiteralPath $lrpg2BuiltBin
    $lrpg2BuiltBinHash = (Get-FileHash -LiteralPath $lrpg2BuiltBin -Algorithm SHA256).Hash.ToUpperInvariant()
    $lrpg2BuiltCueHash = (Get-FileHash -LiteralPath $lrpg2BuiltCue -Algorithm SHA256).Hash.ToUpperInvariant()
    $verifiedProtectedEntries = @($lrpg2ImportReport.protected_entries_verified | ForEach-Object { [int]$_ })
    if ($lrpg2ImportReport.schema_version -ne 1 -or
        $lrpg2ImportReport.source_profile_id -ne $lrpg2Profile.profile_id -or
        $lrpg2ImportReport.target_profile_id -ne $lrpg2Profile.target.profile_id -or
        ([string]$lrpg2ImportReport.source_base_sha256).ToUpperInvariant() -ne $originalHash -or
        ([string]$lrpg2ImportReport.source_patch_sha256).ToUpperInvariant() -ne $lrpg2PatchHash -or
        ([string]$lrpg2ImportReport.reconstructed_source_sha256).ToUpperInvariant() -ne ([string]$lrpg2Profile.source.patched_disc_sha256).ToUpperInvariant() -or
        ([string]$lrpg2ImportReport.target_input_sha256).ToUpperInvariant() -ne $intermediateOutputHash -or
        ([string]$lrpg2ImportReport.target_module_sha256).ToUpperInvariant() -ne $moduleHash -or
        ([string]$lrpg2ImportReport.source_bigtool_framework_sha256).ToUpperInvariant() -ne $sourceBigtoolFrameworkHash -or
        ([string]$lrpg2ImportReport.source_bigtool_sha256).ToUpperInvariant() -ne $sourceBigtoolHash -or
        ([string]$lrpg2ImportReport.target_bigtool_sha256).ToUpperInvariant() -ne $targetBigtoolHash -or
        $lrpg2ImportReport.bigfile_entry_count -ne 612 -or
        $lrpg2ImportReport.replaced_entry_count -ne 38 -or
        $lrpg2ImportReport.unchanged_non_target_entries_verified -ne 574 -or
        $verifiedProtectedEntries.Count -ne 4 -or ($verifiedProtectedEntries -join ',') -ne '608,609,610,611' -or
        @($lrpg2ImportReport.tracks).Count -ne 19 -or
        $lrpg2BuiltBinInfo.Length -ne [long]$lrpg2ImportReport.output_bin_size -or
        $lrpg2BuiltBinHash -ne ([string]$lrpg2ImportReport.output_bin_sha256).ToUpperInvariant() -or
        $lrpg2BuiltCueHash -ne ([string]$lrpg2ImportReport.output_cue_sha256).ToUpperInvariant()) {
        throw 'El informe LRPG2 no demuestra los hashes, 38 reemplazos, 574 entradas intactas y cuatro recursos LGP protegidos.'
    }
    Write-Log "LRPG2 verificado: $($lrpg2ImportReport.bigfile_entry_count) entradas; 38 reemplazos; 574 entradas no objetivo intactas; LGP 608-611 protegido."

    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    $finalDirectoryName = 'CTR-Gasmoxian-LRPG2'
    $finalBinName = 'CTR-Gasmoxian-LRPG2.bin'
    $finalCueName = 'CTR-Gasmoxian-LRPG2.cue'
    $finalReportName = 'CTR-Gasmoxian-LRPG2-import-report.json'
    $destinationDirectory = Join-Path $OutputDirectory $finalDirectoryName
    if (Test-Path -LiteralPath $destinationDirectory) {
        throw "Ya existe el directorio de salida '$destinationDirectory'. Conservá esa versión y elegí otra carpeta."
    }
    $publishStageDirectory = Join-Path $OutputDirectory ('.ctr-lrpg2-publish-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $publishStageDirectory | Out-Null
    $stagedDestinationBin = Join-Path $publishStageDirectory $finalBinName
    $stagedDestinationCue = Join-Path $publishStageDirectory $finalCueName
    $stagedDestinationReport = Join-Path $publishStageDirectory $finalReportName
    Copy-Item -LiteralPath $lrpg2BuiltBin -Destination $stagedDestinationBin
    $cueText = Get-Content -LiteralPath $lrpg2BuiltCue -Raw
    $cueText = Convert-Lrpg2CueForPublication -CueText $cueText `
        -ImporterBinName ([IO.Path]::GetFileName($lrpg2BuiltBin)) -FinalBinName $finalBinName
    Set-Content -LiteralPath $stagedDestinationCue -Value $cueText -Encoding ASCII
    Copy-Item -LiteralPath $lrpg2ImportReportPath -Destination $stagedDestinationReport

    $lrpg2ImportReport = Update-Lrpg2PublishedImportReport `
        -ReportPath $stagedDestinationReport `
        -StagedBinPath $stagedDestinationBin `
        -StagedCuePath $stagedDestinationCue `
        -FinalBinName $finalBinName `
        -FinalCueName $finalCueName `
        -VerifiedBinHash $lrpg2BuiltBinHash

    $outputHash = (Get-FileHash -LiteralPath $stagedDestinationBin -Algorithm SHA256).Hash.ToUpperInvariant()
    $outputCueHash = (Get-FileHash -LiteralPath $stagedDestinationCue -Algorithm SHA256).Hash.ToUpperInvariant()
    $reportHash = (Get-FileHash -LiteralPath $stagedDestinationReport -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($outputHash -ne $lrpg2BuiltBinHash) {
        throw 'El BIN preparado para publicar no coincide con el informe LRPG2.'
    }
    $publishedDirectory = Publish-Lrpg2OutputDirectory -StagedDirectory $publishStageDirectory `
        -OutputDirectory $OutputDirectory -FinalDirectoryName $finalDirectoryName `
        -FinalBinName $finalBinName -FinalCueName $finalCueName -FinalReportName $finalReportName
    $publishStageDirectory = $null
    $destinationBin = Join-Path $publishedDirectory $finalBinName
    $destinationCue = Join-Path $publishedDirectory $finalCueName
    $destinationReport = Join-Path $publishedDirectory $finalReportName
    $publishedBinHash = (Get-FileHash -LiteralPath $destinationBin -Algorithm SHA256).Hash.ToUpperInvariant()
    $publishedCueHash = (Get-FileHash -LiteralPath $destinationCue -Algorithm SHA256).Hash.ToUpperInvariant()
    $publishedReportHash = (Get-FileHash -LiteralPath $destinationReport -Algorithm SHA256).Hash.ToUpperInvariant()
    $originalHashAfter = (Get-FileHash -LiteralPath $binPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($publishedBinHash -ne $lrpg2BuiltBinHash -or $publishedCueHash -ne $outputCueHash -or
        $publishedReportHash -ne $reportHash -or $originalHashAfter -ne $originalHash) {
        throw 'La publicación final no coincide con los hashes verificados o el respaldo original cambió inesperadamente.'
    }
    $result = [ordered]@{
        version = 'CTR NTSC-U / Gasmoxian v3 / 19 LRPG2 + LGP Hasty Hedges + Wumpa World'
        builtAt = (Get-Date).ToString('o')
        projectCommit = $buildInfo.project_commit
        workflowRun = $buildInfo.workflow_run
        ctrToolsVersion = $buildInfo.ctr_tools_version
        originalPath = $binPath
        originalSha256 = $originalHash
        outputBin = $destinationBin
        outputCue = $destinationCue
        outputSha256 = $outputHash
        outputCueSha256 = $outputCueHash
        lrpg2Imported = $true
        lrpg2SourceProfileId = [string]$lrpg2Profile.profile_id
        lrpg2PatchPath = $lrpg2PatchPath
        lrpg2PatchSha256 = $lrpg2PatchHash
        lrpg2ModuleSha256 = $moduleHash
        lrpg2SourceBigtoolSha256 = $sourceBigtoolHash
        lrpg2SourceBigtoolFrameworkSha256 = $sourceBigtoolFrameworkHash
        lrpg2TargetBigtoolSha256 = $targetBigtoolHash
        lrpg2IntermediateOutputSha256 = $intermediateOutputHash
        lrpg2ImportReportPath = $destinationReport
        lrpg2ImportReportSha256 = $reportHash
        lrpg2BigfileEntryCount = [int]$lrpg2ImportReport.bigfile_entry_count
        lrpg2ReplacedEntriesVerified = [int]$lrpg2ImportReport.replaced_entry_count
        lrpg2UnchangedEntriesVerified = [int]$lrpg2ImportReport.unchanged_non_target_entries_verified
        lrpg2ProtectedEntriesVerified = $verifiedProtectedEntries
        lrpg2RuntimeStatus = [string]$lrpg2ImportReport.runtime_status
        moduleSize = $moduleSize
        moduleLinkedSize = $moduleLinkedSize
        moduleFileSize = $moduleFileSize
        moduleBssAndPaddingSize = [long]$moduleMemory.module_bss_and_padding_size
        moduleFileOverhangSize = [long]$moduleMemory.module_file_overhang_size
        moduleMemory = $moduleMemory
        memoryLayout = $memory
        sectionManifest = $sectionManifest
        hostManifest = $hostManifest
        lgpSourcePage = $lgpManifest.sourcePage
        lgpPatchSha256 = $lgpManifest.patchSha256
        lgpTrackAssets = $lgpManifest.trackAssets
        baseOriginalBigfileEntriesPreserved = 606
        rebuiltOverlayEntries = $rebuiltOverlayEntries
        appendedBigfileEntries = 4
        lrpg2ReplacedRetailEntries = 38
        lrpg2UnchangedNonTargetEntries = 574
        originalPreserved = $true
    }
    $result | ConvertTo-Json | Set-Content -LiteralPath $ResultPath -Encoding UTF8
    Write-Log '=== PARCHEADO LRPG2 + LGP TERMINADO CORRECTAMENTE ==='
    Write-Log "Imagen: $destinationBin"
    Write-Log "SHA256: $outputHash"
    Write-Log 'El archivo original conserva el mismo SHA256.'
    exit 0
} catch {
    if ($publishedDirectory -and (Test-Path -LiteralPath $publishedDirectory)) {
        Remove-Item -LiteralPath $publishedDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($publishStageDirectory -and (Test-Path -LiteralPath $publishStageDirectory)) {
        Remove-Item -LiteralPath $publishStageDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Log "ERROR: $($_.Exception.Message)"
    Write-Log 'El respaldo original no se modifica; no se publica ninguna imagen incompleta.'
    exit 1
}

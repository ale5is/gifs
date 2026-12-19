[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InputPath,
    [Parameter(Mandatory = $true)][string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ProgressPreference = 'SilentlyContinue'
$script:AppRoot = Split-Path -Parent $PSScriptRoot
$StateRoot = Join-Path $env:LOCALAPPDATA 'PavoGasmoxianLauncher'
$LogPath = Join-Path $StateRoot 'logs\patch.log'
$ResultPath = Join-Path $StateRoot 'last-build.json'
New-Item -ItemType Directory -Path (Split-Path -Parent $LogPath) -Force | Out-Null
Set-Content -LiteralPath $LogPath -Value '' -Encoding UTF8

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

function Get-Download([string]$Uri, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
    Write-Log "Descargando $Uri"
    Invoke-WebRequest -Uri $Uri -OutFile $Destination -UseBasicParsing -Headers @{ 'User-Agent' = 'CTR-Gasmoxian-Launcher' }
    if (-not (Test-Path -LiteralPath $Destination -PathType Leaf)) { throw "No se pudo descargar $Uri" }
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
    $source = Get-Content -LiteralPath $module -Raw
    $oldCall = 'ok = pymkpsxiso.run(str(build_bin), str(build_cue), str(new_xml))'
    $newCall = 'ok = subprocess.run([os.environ["PAVO_MKPSXISO_EXE"], "-y", "-o", str(build_bin), "-c", str(build_cue), str(new_xml)], cwd=str(ISO_PATH), check=False).returncode == 0'
    if ($source.Contains($oldCall)) {
        $source = $source.Replace('import pymkpsxiso', 'import subprocess')
        $source = $source.Replace($oldCall, $newCall)
        Set-Content -LiteralPath $module -Value $source -Encoding UTF8 -NoNewline
        Write-Log 'Constructor Python configurado para usar mkpsxiso oficial v2.30 (sin pymkpsxiso 0.3.0).'
    } elseif (-not $source.Contains($newCall)) {
        throw 'La versión del toolchain no contiene el punto de integración esperado para mkpsxiso; se cancela sin construir una ISO.'
    }
}

function Ensure-Python {
    $pythonRoot = Join-Path $StateRoot 'Runtime\Python312'
    $pythonExe = Join-Path $pythonRoot 'python.exe'
    $sitePackages = Join-Path $pythonRoot 'Lib\site-packages'
    $readyMarker = Join-Path $pythonRoot '.gasmoxian-dependencies-ready'
    if ((Test-Path -LiteralPath $pythonExe) -and (Test-Path -LiteralPath $readyMarker)) {
        & $pythonExe -c 'import cv2, PIL, pydumpsxiso, pyxdelta' 2>&1 | ForEach-Object { Write-Log ([string]$_) }
        if ($LASTEXITCODE -eq 0) {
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
        & $pythonExe $getPip --no-warn-script-location --disable-pip-version-check 2>&1 | ForEach-Object { Write-Log ([string]$_) }
        if ($LASTEXITCODE -ne 0) { throw "No se pudo instalar pip (código $LASTEXITCODE)." }
    }

    $env:PYTHONPATH = $sitePackages
    & $pythonExe -m pip install --upgrade --disable-pip-version-check --no-warn-script-location --target $sitePackages setuptools wheel requests opencv-python==4.12.0.88 pillow pyxdelta==0.3.0 2>&1 | ForEach-Object { Write-Log ([string]$_) }
    if ($LASTEXITCODE -ne 0) { throw "No se pudieron instalar las dependencias Python (código $LASTEXITCODE)." }
    & $pythonExe -c 'import cv2, PIL, pydumpsxiso, pyxdelta' 2>&1 | ForEach-Object { Write-Log ([string]$_) }
    if ($LASTEXITCODE -ne 0) { throw 'Las dependencias Python no pasaron la prueba de importación.' }
    Set-Content -LiteralPath $readyMarker -Value 'Python 3.12 dependencies ready' -Encoding ASCII
    return $pythonExe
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
    foreach ($section in $requiredSections) {
        $sourceFile = Join-Path $sectionsSource $section
        if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) { throw "Falta el segmento compilado $section. Usá el paquete launcher completo generado por Actions." }
        if ((Get-Item -LiteralPath $sourceFile).Length -le 0) { throw "El segmento $section está vacío; se cancela para evitar una imagen incompleta." }
        Copy-Item -LiteralPath $sourceFile -Destination (Join-Path $sectionsDestination $section) -Force
    }
    Write-Log "Segmentos MIPS verificados: $($requiredSections.Count)."

    $hostSource = Join-Path $projectSource 'mods\Windows\Gasmoxian\Network_PC'
    $hostDestination = Join-Path $gameRoot 'mods\Windows\Gasmoxian\Network_PC'
    foreach ($exe in @('GServer.exe','GClient.exe')) {
        $sourceExe = Join-Path $hostSource $exe
        if (-not (Test-Path -LiteralPath $sourceExe -PathType Leaf)) { throw "Falta $exe. Descargá el paquete completo del launcher." }
        Copy-Item -LiteralPath $sourceExe -Destination (Join-Path $hostDestination $exe) -Force
    }
    Write-Log 'Servidor y cliente Gasmoxian Windows x64 verificados.'

    $tracksScript = Join-Path $gameRoot 'mods\Levels\PS1_TrackROM\Download-LgpTracks.ps1'
    Write-Log 'Descargando/verificando Hasty Hedges y Wumpa World…'
    & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $tracksScript 2>&1 | ForEach-Object { Write-Log ([string]$_) }
    if ($LASTEXITCODE -ne 0) { throw "No se pudieron descargar/verificar las pistas LGP (código $LASTEXITCODE)." }

    Ensure-CtrTools $gameRoot

    $buildDirectory = Join-Path $gameRoot 'build'
    New-Item -ItemType Directory -Path $buildDirectory -Force | Out-Null
    $stagedBin = Join-Path $buildDirectory 'ctr-u.bin'
    Copy-Item -LiteralPath $binPath -Destination $stagedBin -Force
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

    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    $destinationBin = Join-Path $OutputDirectory 'CTR-Gasmoxian-LGP.bin'
    $destinationCue = Join-Path $OutputDirectory 'CTR-Gasmoxian-LGP.cue'
    if ((Test-Path -LiteralPath $destinationBin) -or (Test-Path -LiteralPath $destinationCue)) {
        $suffix = Get-Date -Format 'yyyyMMdd-HHmmss'
        $destinationBin = Join-Path $OutputDirectory "CTR-Gasmoxian-LGP-$suffix.bin"
        $destinationCue = Join-Path $OutputDirectory "CTR-Gasmoxian-LGP-$suffix.cue"
    }
    Copy-Item -LiteralPath $builtBin -Destination $destinationBin
    $cueText = Get-Content -LiteralPath $builtCue -Raw
    $cueText = [regex]::Replace($cueText, [regex]::Escape([IO.Path]::GetFileName($builtBin)), [IO.Path]::GetFileName($destinationBin), [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    Set-Content -LiteralPath $destinationCue -Value $cueText -Encoding ASCII

    $outputHash = (Get-FileHash -LiteralPath $destinationBin -Algorithm SHA256).Hash.ToUpperInvariant()
    $originalHashAfter = (Get-FileHash -LiteralPath $binPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($originalHashAfter -ne $originalHash) { throw 'El hash del respaldo original cambió inesperadamente; detené el proceso y conservá ambos archivos.' }
    $result = [ordered]@{
        version = 'CTR NTSC-U / Gasmoxian v3 / LGP Hasty Hedges + Wumpa World'
        builtAt = (Get-Date).ToString('o')
        originalPath = $binPath
        originalSha256 = $originalHash
        outputBin = $destinationBin
        outputCue = $destinationCue
        outputSha256 = $outputHash
        originalPreserved = $true
    }
    $result | ConvertTo-Json | Set-Content -LiteralPath $ResultPath -Encoding UTF8
    Write-Log '=== PARCHEADO TERMINADO CORRECTAMENTE ==='
    Write-Log "Imagen: $destinationBin"
    Write-Log "SHA256: $outputHash"
    Write-Log 'El archivo original conserva el mismo SHA256.'
    exit 0
} catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    Write-Log 'El respaldo original no se modifica; no se publica ninguna imagen incompleta.'
    exit 1
}

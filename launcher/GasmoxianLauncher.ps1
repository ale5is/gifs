[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:LauncherDirectory = $PSScriptRoot
$script:AppRoot = Split-Path -Parent $PSScriptRoot
$script:ProjectRoot = if (Test-Path -LiteralPath (Join-Path $script:AppRoot 'Project\config.json')) {
    Join-Path $script:AppRoot 'Project'
} else {
    $script:AppRoot
}
$script:StateRoot = Join-Path $env:LOCALAPPDATA 'PavoGasmoxianLauncher'
$script:SettingsPath = Join-Path $script:StateRoot 'settings.json'
$script:ResultPath = Join-Path $script:StateRoot 'last-build.json'
$script:LogPath = Join-Path $script:StateRoot 'logs\patch.log'
$script:BuildProcess = $null
$script:HostProcess = $null
$script:PatchedCue = $null
$script:LaunchAfterBuild = $false
. (Join-Path $script:LauncherDirectory 'DuckStationConfig.ps1')

New-Item -ItemType Directory -Path $script:StateRoot -Force | Out-Null
New-Item -ItemType Directory -Path (Split-Path -Parent $script:LogPath) -Force | Out-Null

$defaultLrpg2Patch = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\NEWUPDATE.xdelta'
$settings = [ordered]@{ OriginalPath = ''; Lrpg2PatchPath = $(if (Test-Path -LiteralPath $defaultLrpg2Patch -PathType Leaf) { $defaultLrpg2Patch } else { '' }); OutputDirectory = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'CTR-Gasmoxian'); DuckStationPath = ''; Nickname = 'Player' }
if (Test-Path -LiteralPath $script:SettingsPath) {
    try {
        $saved = Get-Content -LiteralPath $script:SettingsPath -Raw | ConvertFrom-Json
        foreach ($key in $settings.Keys) {
            if ($null -ne $saved.$key -and [string]$saved.$key -ne '') { $settings[$key] = [string]$saved.$key }
        }
    } catch { }
}

function Save-Settings {
    $settings.OriginalPath = $txtOriginal.Text
    $settings.Lrpg2PatchPath = $txtLrpg2Patch.Text
    $settings.OutputDirectory = $txtOutput.Text
    $settings.DuckStationPath = $txtDuckStation.Text
    $settings.Nickname = $txtNickname.Text
    $settings | ConvertTo-Json | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8
}

function Get-VerifiedBuildResult {
    if (-not (Test-Path -LiteralPath $script:ResultPath -PathType Leaf)) {
        throw 'No existe el registro de una imagen construida y verificada.'
    }
    $result = Get-Content -LiteralPath $script:ResultPath -Raw | ConvertFrom-Json
    if ($result.originalPreserved -ne $true -or $result.projectCommit -notmatch '^[0-9a-f]{40}$' -or
        [string]::IsNullOrWhiteSpace([string]$result.workflowRun) -or $result.ctrToolsVersion -ne 'r14') {
        throw 'El registro de parcheado es antiguo o no contiene procedencia CI verificable.'
    }
    $lrpg2ProfilesPath = Join-Path $script:ProjectRoot 'tools\lrpg2_tracks\source_profiles.json'
    if (-not (Test-Path -LiteralPath $lrpg2ProfilesPath -PathType Leaf)) {
        throw 'El paquete no contiene el perfil de importación LRPG2 requerido para validar PLAY.'
    }
    $lrpg2ProfilesDocument = Get-Content -LiteralPath $lrpg2ProfilesPath -Raw | ConvertFrom-Json
    $lrpg2Profile = @($lrpg2ProfilesDocument.profiles | Where-Object { $_.profile_id -eq 'ctr-ntsc-u-newupdate' } | Select-Object -First 1)[0]
    if ($lrpg2ProfilesDocument.schema_version -ne 1 -or $null -eq $lrpg2Profile) {
        throw 'El perfil LRPG2 del paquete no tiene una versión compatible.'
    }
    $expectedLrpg2PatchHash = ([string]$lrpg2Profile.source.patch_sha256).ToUpperInvariant()
    $expectedLrpg2ModuleHash = ([string]$lrpg2Profile.target.gasmoxian_module_sha256).ToUpperInvariant()
    $expectedLrpg2SourceBigtoolHash = ([string]$lrpg2Profile.source.bigtool_sha256).ToUpperInvariant()
    $expectedLrpg2SourceFrameworkHash = ([string]$lrpg2Profile.source.bigtool_framework_sha256).ToUpperInvariant()
    $expectedLrpg2TargetBigtoolHash = ([string]$lrpg2Profile.target.bigtool_sha256).ToUpperInvariant()
    if ($result.lrpg2Imported -ne $true -or
        $result.lrpg2SourceProfileId -ne [string]$lrpg2Profile.profile_id -or
        ([string]$result.lrpg2PatchSha256).ToUpperInvariant() -ne $expectedLrpg2PatchHash -or
        ([string]$result.lrpg2ModuleSha256).ToUpperInvariant() -ne $expectedLrpg2ModuleHash -or
        ([string]$result.lrpg2SourceBigtoolSha256).ToUpperInvariant() -ne $expectedLrpg2SourceBigtoolHash -or
        ([string]$result.lrpg2SourceBigtoolFrameworkSha256).ToUpperInvariant() -ne $expectedLrpg2SourceFrameworkHash -or
        ([string]$result.lrpg2TargetBigtoolSha256).ToUpperInvariant() -ne $expectedLrpg2TargetBigtoolHash -or
        $result.lrpg2BigfileEntryCount -ne 612 -or
        $result.lrpg2ReplacedEntriesVerified -ne 38 -or
        $result.lrpg2UnchangedEntriesVerified -ne 574 -or
        $result.lrpg2ReplacedRetailEntries -ne 38 -or
        $result.lrpg2UnchangedNonTargetEntries -ne 574 -or
        @($result.lrpg2ProtectedEntriesVerified).Count -ne 4 -or
        (@($result.lrpg2ProtectedEntriesVerified) -join ',') -ne '608,609,610,611') {
        throw 'El resultado no contiene una importación LRPG2 completa y verificada; no se habilita PLAY para imágenes LGP-only.'
    }
    if ($result.moduleSize -le 0 -or $result.moduleSize -gt 0xA0000 -or
        $result.moduleFileSize -le 0 -or $result.moduleBssAndPaddingSize -lt 0 -or
        $result.moduleFileOverhangSize -lt 0 -or
        $result.moduleSize -ne ([Math]::Max($result.moduleFileSize, $result.moduleLinkedSize)) -or
        $result.moduleBssAndPaddingSize -ne ([Math]::Max(0, $result.moduleLinkedSize - $result.moduleFileSize)) -or
        $result.moduleFileOverhangSize -ne ([Math]::Max(0, $result.moduleFileSize - $result.moduleLinkedSize)) -or
        $result.baseOriginalBigfileEntriesPreserved -ne 606 -or @($result.rebuiltOverlayEntries).Count -ne 2 -or
        $result.rebuiltOverlayEntries[0] -ne 230 -or $result.rebuiltOverlayEntries[1] -ne 232 -or
        $result.appendedBigfileEntries -ne 4) {
        throw 'El registro no demuestra el mapa de memoria y la paridad BIGFILE requeridos.'
    }
    $moduleMemory = $result.moduleMemory
    $moduleBaseAddress = [Convert]::ToInt64('80700000', 16)
    $moduleReservedEndAddress = [Convert]::ToInt64('807A0000', 16)
    $moduleEnd = [Convert]::ToInt64(([string]$moduleMemory.module_end).Substring(2), 16)
    $moduleReservedEnd = [Convert]::ToInt64(([string]$moduleMemory.module_reserved_end).Substring(2), 16)
    if ($moduleMemory.module_base -ne '0x80700000' -or
        $moduleMemory.module_memory_size -ne $result.moduleSize -or
        $moduleMemory.module_linked_memory_size -ne $result.moduleLinkedSize -or
        $moduleMemory.module_file_size -ne $result.moduleFileSize -or
        $moduleMemory.module_bss_and_padding_size -ne $result.moduleBssAndPaddingSize -or
        $moduleMemory.module_file_overhang_size -ne $result.moduleFileOverhangSize -or
        $moduleEnd -ne ($moduleBaseAddress + $result.moduleLinkedSize) -or
        $moduleReservedEnd -ne ($moduleBaseAddress + $result.moduleSize) -or $moduleReservedEnd -gt $moduleReservedEndAddress) {
        throw 'El linker footprint registrado para GASMODSC no coincide con el resultado.'
    }
    if ($result.lgpPatchSha256 -ne 'A26B20D8A93518A2A32112B5B8120DCBE3AE19B97F4D29E94111402D5617448D' -or
        @($result.lgpTrackAssets).Count -ne 4 -or @($result.sectionManifest).Count -ne 15 -or @($result.hostManifest).Count -ne 2) {
        throw 'El registro no corresponde al LGP completo y a los artefactos CI actuales.'
    }
    if ($result.memoryLayout.mempack_end -ne '0x80700000' -or $result.memoryLayout.primmem_base -ne '0x807A0000' -or
        $result.memoryLayout.primmem_size -ne '0x0001E000') {
        throw 'El mapa de memoria registrado no coincide con la reserva PS1.'
    }
    $expectedReportPath = Join-Path (Split-Path -Parent ([string]$result.outputBin)) 'CTR-Gasmoxian-LRPG2-import-report.json'
    if ([IO.Path]::GetFullPath([string]$result.lrpg2ImportReportPath) -ne [IO.Path]::GetFullPath($expectedReportPath)) {
        throw 'El informe LRPG2 debe estar junto a la imagen final y usar el nombre esperado.'
    }
    foreach ($path in @([string]$result.outputBin, [string]$result.outputCue, [string]$result.originalPath, [string]$result.lrpg2ImportReportPath)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Falta un archivo del resultado verificado: $path" }
    }
    $outputHash = (Get-FileHash -LiteralPath $result.outputBin -Algorithm SHA256).Hash.ToUpperInvariant()
    $outputCueHash = (Get-FileHash -LiteralPath $result.outputCue -Algorithm SHA256).Hash.ToUpperInvariant()
    $originalHash = (Get-FileHash -LiteralPath $result.originalPath -Algorithm SHA256).Hash.ToUpperInvariant()
    $importReportHash = (Get-FileHash -LiteralPath $result.lrpg2ImportReportPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($outputHash -ne [string]$result.outputSha256 -or
        $outputCueHash -ne [string]$result.outputCueSha256 -or
        $originalHash -ne [string]$result.originalSha256 -or
        $importReportHash -ne [string]$result.lrpg2ImportReportSha256) {
        throw 'El BIN parcheado o el respaldo original cambió desde la última verificación.'
    }
    $lrpg2ImportReport = Get-Content -LiteralPath $result.lrpg2ImportReportPath -Raw | ConvertFrom-Json
    $reportProtectedEntries = @($lrpg2ImportReport.protected_entries_verified | ForEach-Object { [int]$_ })
    if ($lrpg2ImportReport.schema_version -ne 1 -or
        $lrpg2ImportReport.source_profile_id -ne [string]$lrpg2Profile.profile_id -or
        $lrpg2ImportReport.target_profile_id -ne [string]$lrpg2Profile.target.profile_id -or
        ([string]$lrpg2ImportReport.source_base_sha256).ToUpperInvariant() -ne $originalHash -or
        ([string]$lrpg2ImportReport.source_patch_sha256).ToUpperInvariant() -ne $expectedLrpg2PatchHash -or
        ([string]$lrpg2ImportReport.reconstructed_source_sha256).ToUpperInvariant() -ne ([string]$lrpg2Profile.source.patched_disc_sha256).ToUpperInvariant() -or
        ([string]$lrpg2ImportReport.target_input_sha256).ToUpperInvariant() -ne ([string]$result.lrpg2IntermediateOutputSha256).ToUpperInvariant() -or
        ([string]$lrpg2ImportReport.target_module_sha256).ToUpperInvariant() -ne $expectedLrpg2ModuleHash -or
        ([string]$lrpg2ImportReport.source_bigtool_sha256).ToUpperInvariant() -ne $expectedLrpg2SourceBigtoolHash -or
        ([string]$lrpg2ImportReport.source_bigtool_framework_sha256).ToUpperInvariant() -ne $expectedLrpg2SourceFrameworkHash -or
        ([string]$lrpg2ImportReport.target_bigtool_sha256).ToUpperInvariant() -ne $expectedLrpg2TargetBigtoolHash -or
        ([string]$lrpg2ImportReport.output_bin_sha256).ToUpperInvariant() -ne $outputHash -or
        $lrpg2ImportReport.output_bin_size -ne (Get-Item -LiteralPath $result.outputBin).Length -or
        $lrpg2ImportReport.bigfile_entry_count -ne 612 -or
        $lrpg2ImportReport.replaced_entry_count -ne 38 -or
        $lrpg2ImportReport.unchanged_non_target_entries_verified -ne 574 -or
        $reportProtectedEntries.Count -ne 4 -or ($reportProtectedEntries -join ',') -ne '608,609,610,611' -or
        @($lrpg2ImportReport.tracks).Count -ne 19 -or
        [string]$result.lrpg2RuntimeStatus -ne [string]$lrpg2ImportReport.runtime_status) {
        throw 'import-report.json no coincide con el BIN final, el perfil LRPG2 o la preservación de los recursos LGP.'
    }
    $cueText = Get-Content -LiteralPath $result.outputCue -Raw
    if ($cueText -notmatch [regex]::Escape([IO.Path]::GetFileName($result.outputBin))) {
        throw 'El CUE no apunta al BIN registrado.'
    }
    return $result
}

function Add-UiLog([string]$Message) {
    $txtLog.AppendText("[$(Get-Date -Format 'HH:mm:ss')] $Message`r`n")
    $txtLog.SelectionStart = $txtLog.TextLength
    $txtLog.ScrollToCaret()
}

function Get-SharedLogTail([string]$Path, [int]$Count = 12) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
    $stream = $null
    $reader = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8, $true)
        $content = $reader.ReadToEnd()
        $lines = @($content -split "`r?`n" | Where-Object { $_ -ne '' })
        if ($lines.Count -gt $Count) { return @($lines | Select-Object -Last $Count) }
        return $lines
    } finally {
        if ($null -ne $reader) { $reader.Dispose() }
        elseif ($null -ne $stream) { $stream.Dispose() }
    }
}

function Get-HostDirectory {
    Join-Path $script:ProjectRoot 'mods\Windows\Gasmoxian\Network_PC'
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'CTR Gasmoxian Launcher'
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object System.Drawing.Size(850, 690)
$form.MinimumSize = New-Object System.Drawing.Size(850, 690)
$form.BackColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Top'
$header.Height = 86
$header.BackColor = [System.Drawing.Color]::FromArgb(24, 43, 67)
$form.Controls.Add($header)

$title = New-Object System.Windows.Forms.Label
$title.Text = 'CTR GASMOXIAN'
$title.ForeColor = [System.Drawing.Color]::White
$title.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 19, [System.Drawing.FontStyle]::Bold)
$title.Location = New-Object System.Drawing.Point(22, 12)
$title.AutoSize = $true
$header.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = 'Parcheá tu respaldo NTSC-U y conectate a tu servidor privado.'
$subtitle.ForeColor = [System.Drawing.Color]::FromArgb(218, 228, 240)
$subtitle.Location = New-Object System.Drawing.Point(25, 52)
$subtitle.AutoSize = $true
$header.Controls.Add($subtitle)

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Location = New-Object System.Drawing.Point(16, 101)
$tabs.Size = New-Object System.Drawing.Size(802, 535)
$form.Controls.Add($tabs)

$tabPatch = New-Object System.Windows.Forms.TabPage
$tabPatch.Text = '1. Parchear el juego'
$tabPatch.BackColor = [System.Drawing.Color]::White
$tabs.TabPages.Add($tabPatch)

$tabPlay = New-Object System.Windows.Forms.TabPage
$tabPlay.Text = '2. Jugar online'
$tabPlay.BackColor = [System.Drawing.Color]::White
$tabs.TabPages.Add($tabPlay)

function Add-Label($Parent, [string]$Text, [int]$X, [int]$Y, [int]$Width = 740) {
    $label = New-Object System.Windows.Forms.Label
    $label.Text = $Text
    $label.Location = New-Object System.Drawing.Point($X, $Y)
    $label.Size = New-Object System.Drawing.Size($Width, 23)
    $label.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 9)
    $Parent.Controls.Add($label)
    return $label
}

function Add-TextBox($Parent, [int]$X, [int]$Y, [int]$Width, [string]$Value = '') {
    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point($X, $Y)
    $box.Size = New-Object System.Drawing.Size($Width, 27)
    $box.Text = $Value
    $Parent.Controls.Add($box)
    return $box
}

function Add-Button($Parent, [string]$Text, [int]$X, [int]$Y, [int]$Width = 130) {
    $button = New-Object System.Windows.Forms.Button
    $button.Text = $Text
    $button.Location = New-Object System.Drawing.Point($X, $Y)
    $button.Size = New-Object System.Drawing.Size($Width, 34)
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(190, 201, 215)
    $button.BackColor = [System.Drawing.Color]::FromArgb(239, 243, 248)
    $Parent.Controls.Add($button)
    return $button
}

Add-Label $tabPatch 'Copia original de Crash Team Racing (NTSC-U)' 22 22
$txtOriginal = Add-TextBox $tabPatch 22 49 625 $settings.OriginalPath
$btnOriginal = Add-Button $tabPatch 'Buscar BIN/CUE…' 660 46 115
$btnOriginal.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = 'Imagen de PS1 (*.bin;*.cue)|*.bin;*.cue|BIN (*.bin)|*.bin|CUE (*.cue)|*.cue'
    $dialog.Title = 'Seleccioná tu respaldo original NTSC-U de Crash Team Racing'
    if ($dialog.ShowDialog() -eq 'OK') { $txtOriginal.Text = $dialog.FileName; Save-Settings }
})

Add-Label $tabPatch 'Carpeta donde guardar la copia parcheada' 22 96
$txtOutput = Add-TextBox $tabPatch 22 123 625 $settings.OutputDirectory
$btnOutput = Add-Button $tabPatch 'Elegir carpeta…' 660 120 115
$btnOutput.Add_Click({
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Elegí dónde guardar CTR-Gasmoxian parcheado'
    if (Test-Path -LiteralPath $txtOutput.Text) { $dialog.SelectedPath = $txtOutput.Text }
    if ($dialog.ShowDialog() -eq 'OK') { $txtOutput.Text = $dialog.SelectedPath; Save-Settings }
})

$lblLrpg2Patch = Add-Label $tabPatch 'Parche NEWUPDATE.xdelta (requerido para las 19 pistas LRPG2)' 22 166
$txtLrpg2Patch = Add-TextBox $tabPatch 22 193 625 $settings.Lrpg2PatchPath
$btnLrpg2Patch = Add-Button $tabPatch 'Buscar XDELTA…' 660 190 115
$btnLrpg2Patch.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = 'Parche LRPG2 (*.xdelta)|*.xdelta|Todos los archivos (*.*)|*.*'
    $dialog.Title = 'Seleccioná tu NEWUPDATE.xdelta verificado'
    $dialog.CheckFileExists = $true
    if (Test-Path -LiteralPath $txtLrpg2Patch.Text -PathType Leaf) {
        $dialog.FileName = $txtLrpg2Patch.Text
    } else {
        $downloads = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads'
        if (Test-Path -LiteralPath $downloads -PathType Container) { $dialog.InitialDirectory = $downloads }
    }
    if ($dialog.ShowDialog() -eq 'OK') { $txtLrpg2Patch.Text = $dialog.FileName; Save-Settings }
})

$warning = New-Object System.Windows.Forms.Label
$warning.Text = 'El original nunca se modifica. Se exige el NEWUPDATE.xdelta con SHA256 oficial para que las 19 entradas LRPG2 del menú tengan sus recursos correctos. El parche no se distribuye. Solo CTR NTSC-U (SCUS-94426) BIN/CUE.'
$warning.Location = New-Object System.Drawing.Point(22, 234)
$warning.Size = New-Object System.Drawing.Size(750, 43)
$warning.ForeColor = [System.Drawing.Color]::FromArgb(115, 74, 12)
$warning.BackColor = [System.Drawing.Color]::FromArgb(255, 247, 224)
$warning.Padding = New-Object System.Windows.Forms.Padding(8)
$tabPatch.Controls.Add($warning)

$btnBuild = Add-Button $tabPatch 'Preparar e integrar 21 pistas' 22 286 245
$btnBuild.BackColor = [System.Drawing.Color]::FromArgb(32, 105, 165)
$btnBuild.ForeColor = [System.Drawing.Color]::White
$btnBuild.FlatAppearance.BorderSize = 0

$lblBuildStatus = New-Object System.Windows.Forms.Label
$lblBuildStatus.Text = 'Estado: esperando tu respaldo.'
$lblBuildStatus.Location = New-Object System.Drawing.Point(285, 293)
$lblBuildStatus.Size = New-Object System.Drawing.Size(485, 24)
$tabPatch.Controls.Add($lblBuildStatus)

Add-Label $tabPatch 'Registro de preparación y parcheado' 22 330
$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Location = New-Object System.Drawing.Point(22, 357)
$txtLog.Size = New-Object System.Drawing.Size(750, 122)
$txtLog.Multiline = $true
$txtLog.ReadOnly = $true
$txtLog.ScrollBars = 'Vertical'
$txtLog.Font = New-Object System.Drawing.Font('Consolas', 8.5)
$tabPatch.Controls.Add($txtLog)
$btnOpenLog = Add-Button $tabPatch 'Abrir archivo de log' 640 485 132
$btnOpenLog.Add_Click({
    if (Test-Path -LiteralPath $script:LogPath -PathType Leaf) {
        Start-Process -FilePath 'notepad.exe' -ArgumentList ('"{0}"' -f $script:LogPath) | Out-Null
    } else {
        [System.Windows.Forms.MessageBox]::Show("Todavía no existe el registro. Se creará al iniciar el parcheado.`r`n$script:LogPath", 'Registro de parcheado', 'OK', 'Information') | Out-Null
    }
})

$lblPlayInfo = New-Object System.Windows.Forms.Label
$lblPlayInfo.Text = 'Configurá DuckStation una sola vez. El botón PLAY prepara lo que falte, parchea tu respaldo, abre CTR y arranca el servidor y cliente privados.'
$lblPlayInfo.Location = New-Object System.Drawing.Point(22, 22)
$lblPlayInfo.Size = New-Object System.Drawing.Size(750, 42)
$tabPlay.Controls.Add($lblPlayInfo)

Add-Label $tabPlay 'DuckStation oficial Windows x64 (descarga y configuración automáticas)' 22 83
$txtDuckStation = Add-TextBox $tabPlay 22 110 750 $settings.DuckStationPath
$txtDuckStation.ReadOnly = $true

Add-Label $tabPlay 'Nombre de jugador (1 a 11 caracteres: letras, números, _ o -)' 22 157
$txtNickname = Add-TextBox $tabPlay 22 184 250 $settings.Nickname

$btnPlay = Add-Button $tabPlay 'PLAY — preparar y jugar' 22 237 300
$btnPlay.BackColor = [System.Drawing.Color]::FromArgb(32, 105, 165)
$btnPlay.ForeColor = [System.Drawing.Color]::White
$btnPlay.FlatAppearance.BorderSize = 0
$btnStop = Add-Button $tabPlay 'Detener sesión' 340 237 150
$btnStop.Enabled = Test-Path -LiteralPath (Join-Path (Get-HostDirectory) 'local-server.pid')
$btnHostLog = Add-Button $tabPlay 'Abrir log de conexión' 505 237 190
$btnHostLog.Add_Click({
    $hostLog = Join-Path $script:StateRoot 'logs\local-host.log'
    if (Test-Path -LiteralPath $hostLog -PathType Leaf) {
        Start-Process -FilePath 'notepad.exe' -ArgumentList ('"{0}"' -f $hostLog) | Out-Null
    } else {
        [System.Windows.Forms.MessageBox]::Show("Todavía no existe el registro de conexión.`r`n$hostLog", 'Registro Gasmoxian', 'OK', 'Information') | Out-Null
    }
})

$playNote = New-Object System.Windows.Forms.Label
$playNote.Text = @"
Flujo PLAY automático:
1. Verifica el BIN original, el manifiesto CI, el LGP completo y el hash de NEWUPDATE.xdelta.
2. Construye Gasmoxian+LGP y valida 606 entradas intactas, overlays 230/232 y cuatro assets anexados.
3. Importa los 19 pares LRPG2; valida 38 reemplazos, 574 entradas no objetivo y LGP 608-611.
4. Publica solo el BIN/CUE final con informe verificable. Sin NEWUPDATE válido, PLAY queda bloqueado.
5. Configura DuckStation, inicia GServer, abre CTR y después GClient.
6. GClient valida su estado de boot/versión. En CTR elegí PRIVATE SERVER.

Detener sesión cierra GClient, GServer y DuckStation. Si GClient termina, el emulador se cierra para no dejar una pantalla negra.
"@
$playNote.Location = New-Object System.Drawing.Point(22, 294)
$playNote.Size = New-Object System.Drawing.Size(750, 180)
$playNote.BackColor = [System.Drawing.Color]::FromArgb(241, 245, 249)
$playNote.Padding = New-Object System.Windows.Forms.Padding(10)
$tabPlay.Controls.Add($playNote)

$btnBuild.Add_Click({
    if ($script:BuildProcess -and -not $script:BuildProcess.HasExited) {
        [System.Windows.Forms.MessageBox]::Show('Ya hay un parcheado en curso.', 'CTR Gasmoxian', 'OK', 'Information') | Out-Null
        return
    }
    if (-not (Test-Path -LiteralPath $txtOriginal.Text -PathType Leaf)) {
        [System.Windows.Forms.MessageBox]::Show('Seleccioná primero tu respaldo BIN o CUE.', 'Falta el juego', 'OK', 'Warning') | Out-Null
        return
    }
    if (-not (Test-Path -LiteralPath $txtLrpg2Patch.Text -PathType Leaf)) {
        [System.Windows.Forms.MessageBox]::Show('Seleccioná NEWUPDATE.xdelta. El módulo del menú contiene 19 pistas LRPG2 y no se permite publicar una imagen sin sus recursos.', 'Falta NEWUPDATE.xdelta', 'OK', 'Warning') | Out-Null
        return
    }
    if ([string]::IsNullOrWhiteSpace($txtOutput.Text)) {
        [System.Windows.Forms.MessageBox]::Show('Elegí una carpeta de destino.', 'Falta destino', 'OK', 'Warning') | Out-Null
        return
    }
    Save-Settings
    Remove-Item -LiteralPath $script:ResultPath -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:LogPath -Force -ErrorAction SilentlyContinue
    $helper = Join-Path $script:LauncherDirectory 'Build-GasmoxianBackup.ps1'
    $argLine = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -InputPath "{1}" -OutputDirectory "{2}" -Lrpg2PatchPath "{3}"' -f $helper, $txtOriginal.Text, $txtOutput.Text, $txtLrpg2Patch.Text
    $script:BuildProcess = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argLine -WorkingDirectory $script:AppRoot -WindowStyle Hidden -PassThru
    $btnBuild.Enabled = $false
    $lblBuildStatus.Text = 'Estado: preparando herramientas y construyendo la imagen…'
    Add-UiLog 'Comenzó el parcheado. Puede tardar varios minutos; no cierres el launcher.'
    $timer.Start()
})

function Start-GasmoxianPlay {
    Save-Settings
    $verifiedBuild = Get-VerifiedBuildResult
    $script:PatchedCue = [string]$verifiedBuild.outputCue
    if ($txtNickname.Text -notmatch '^[A-Za-z0-9_-]{1,11}$') { throw 'El nombre debe tener de 1 a 11 letras, números, guion o guion bajo.' }
    $existingDuck = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'duckstation*' })
    if ($existingDuck.Count -gt 0) {
        throw 'Cerrá todas las instancias de DuckStation antes de pulsar PLAY para aplicar la configuración de memoria compartida.'
    }
    $hostDir = Get-HostDirectory
    $startScript = Join-Path $hostDir 'Start-LocalHost.ps1'
    foreach ($requiredFile in @('GServer.exe','GClient.exe','Start-LocalHost.ps1')) {
        if (-not (Test-Path -LiteralPath (Join-Path $hostDir $requiredFile) -PathType Leaf)) {
            throw "Falta $requiredFile en el paquete del launcher. Descargá nuevamente el launcher completo."
        }
    }
    Add-UiLog 'Verificando DuckStation oficial Windows x64…'
    $txtDuckStation.Text = Ensure-GasmoxianDuckStation -StateRoot $script:StateRoot
    Save-Settings
    Add-UiLog "DuckStation listo: $($txtDuckStation.Text)"
    try {
        $settingsFile = Enable-DuckStationGasmoxianSettings -DuckStationExePath $txtDuckStation.Text
        $gameSettingsFile = Ensure-GasmoxianGameSettings -DataDirectory (Split-Path -Parent $settingsFile) -ProfilePath (Join-Path $script:LauncherDirectory 'SCUS-94426.ini')
        Add-UiLog "DuckStation configurado: perfil oficial SCUS-94426 (8 MiB RAM, CPU 4x y memoria compartida) ($gameSettingsFile)."
        Add-UiLog "Memoria compartida global habilitada ($settingsFile)."
    } catch {
        throw "No se pudo configurar DuckStation: $($_.Exception.Message)"
    }
    $argLine = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -Nickname "{1}" -DuckStationExe "{2}" -GameCue "{3}"' -f $startScript, $txtNickname.Text, $txtDuckStation.Text, $script:PatchedCue
    $script:HostProcess = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argLine -WorkingDirectory $hostDir -WindowStyle Hidden -PassThru
    $sessionFile = Join-Path $hostDir 'local-server.pid'
    $sessionRegistered = $false
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        if ($script:HostProcess.HasExited) { break }
        if (Test-Path -LiteralPath $sessionFile -PathType Leaf) {
            try {
                $session = Get-Content -LiteralPath $sessionFile -Raw | ConvertFrom-Json
                if ([int]$session.hostPid -eq $script:HostProcess.Id) {
                    $sessionRegistered = $true
                    break
                }
            } catch { }
        }
        Start-Sleep -Milliseconds 100
    }
    if (-not $sessionRegistered) {
        if (-not $script:HostProcess.HasExited) { Stop-Process -Id $script:HostProcess.Id -Force -ErrorAction SilentlyContinue }
        throw 'El host no registró su sesión de forma segura; no se dejó DuckStation abierto.'
    }
    $btnStop.Enabled = $true
    Add-UiLog 'Orden de inicio: servidor UDP 64001 → DuckStation con CTR → detección de duckstation_PID → Gasmoxian Client.'
}

$btnPlay.Add_Click({
    try {
        Save-Settings
        if ($txtNickname.Text -notmatch '^[A-Za-z0-9_-]{1,11}$') { throw 'El nombre debe tener de 1 a 11 letras, números, guion o guion bajo.' }
        if (-not $script:PatchedCue -or -not (Test-Path -LiteralPath $script:PatchedCue -PathType Leaf)) {
            $script:LaunchAfterBuild = $true
            $tabs.SelectedTab = $tabPatch
            $btnBuild.PerformClick()
            if (-not $script:BuildProcess) { $script:LaunchAfterBuild = $false }
            return
        }
        Start-GasmoxianPlay
    } catch {
        Add-UiLog ('ERROR PLAY: ' + $_.Exception.Message)
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'No se pudo iniciar CTR Gasmoxian', 'OK', 'Error') | Out-Null
    }
})

$btnStop.Add_Click({
    $stopScript = Join-Path (Get-HostDirectory) 'Stop-LocalHost.ps1'
    if (Test-Path -LiteralPath $stopScript) {
        $btnStop.Enabled = $false
        Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -CloseDuckStation' -f $stopScript) -WorkingDirectory (Get-HostDirectory) | Out-Null
        Add-UiLog 'Se solicitó detener GClient, GServer y DuckStation.'
    } else {
        [System.Windows.Forms.MessageBox]::Show('No se encontró Stop-LocalHost.ps1.', 'Servidor', 'OK', 'Warning') | Out-Null
    }
})

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 700
$timer.Add_Tick({
    try {
        $lines = @(Get-SharedLogTail -Path $script:LogPath -Count 12)
        if ($lines.Count -gt 0) { $txtLog.Text = ($lines -join "`r`n") + "`r`n"; $txtLog.SelectionStart = $txtLog.TextLength; $txtLog.ScrollToCaret() }
    } catch { Add-UiLog ('No se pudo leer el log en vivo: ' + $_.Exception.Message) }
    if ($script:BuildProcess -and $script:BuildProcess.HasExited) {
        $timer.Stop()
        $btnBuild.Enabled = $true
        if ($script:BuildProcess.ExitCode -eq 0 -and (Test-Path -LiteralPath $script:ResultPath)) {
            try {
                $result = Get-VerifiedBuildResult
                $script:PatchedCue = [string]$result.outputCue
                $lblBuildStatus.Text = 'Estado: parcheado y validado correctamente.'
                Add-UiLog ('Imagen lista: ' + $result.outputBin)
                Add-UiLog ('SHA256: ' + $result.outputSha256)
                Add-UiLog ('CI commit/run: ' + $result.projectCommit + ' / ' + $result.workflowRun)
                Add-UiLog ('Base LGP: 606 retail intactos + overlays 230/232 + 4 LGP; final LRPG2: 38 reemplazos y 574 entradas no objetivo intactas.')
                Add-UiLog ('LGP patch SHA256: ' + $result.lgpPatchSha256)
                Add-UiLog ('NEWUPDATE SHA256: ' + $result.lrpg2PatchSha256)
                Add-UiLog ('Informe LRPG2: ' + $result.lrpg2ImportReportPath)
                if ($script:LaunchAfterBuild) {
                    $script:LaunchAfterBuild = $false
                    $tabs.SelectedTab = $tabPlay
                    try { Start-GasmoxianPlay } catch {
                        Add-UiLog ('ERROR PLAY: ' + $_.Exception.Message)
                        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Parcheado listo; falta iniciar PLAY', 'OK', 'Warning') | Out-Null
                    }
                } else {
                    [System.Windows.Forms.MessageBox]::Show("CTR Gasmoxian quedó preparado y verificado. Ahora podés pulsar PLAY.", 'Parcheado terminado', 'OK', 'Information') | Out-Null
                }
            } catch {
                $script:PatchedCue = $null
                $script:LaunchAfterBuild = $false
                $lblBuildStatus.Text = 'Estado: el resultado no superó la verificación.'
                Add-UiLog ('ERROR DE VERIFICACIÓN: ' + $_.Exception.Message)
                [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Resultado no validado', 'OK', 'Error') | Out-Null
            }
        } else {
            $script:LaunchAfterBuild = $false
            $lblBuildStatus.Text = 'Estado: el parcheado falló. Revisá el registro.'
            Add-UiLog 'El proceso terminó con error. El respaldo original no fue modificado.'
            [System.Windows.Forms.MessageBox]::Show("No se pudo crear la imagen. Revisá el registro en:`r`n$script:LogPath", 'Error de parcheado', 'OK', 'Error') | Out-Null
        }
        $script:BuildProcess = $null
    }
})

if (Test-Path -LiteralPath $script:ResultPath) {
    try {
        $previous = Get-VerifiedBuildResult
        $script:PatchedCue = [string]$previous.outputCue
        $lblBuildStatus.Text = 'Estado: ya existe una copia parcheada verificada.'
        Add-UiLog ('Copia parcheada encontrada: ' + $script:PatchedCue)
        Add-UiLog ('CI commit/run: ' + $previous.projectCommit + ' / ' + $previous.workflowRun)
    } catch {
        $script:PatchedCue = $null
        Add-UiLog ('Se ignoró un resultado previo no verificado: ' + $_.Exception.Message)
    }
}

$txtOriginal.Add_Leave({ Save-Settings })
$txtLrpg2Patch.Add_Leave({ Save-Settings })
$txtOutput.Add_Leave({ Save-Settings })
$txtDuckStation.Add_Leave({ Save-Settings })
$txtNickname.Add_Leave({ Save-Settings })
$form.Add_FormClosing({
    param($sender, $eventArgs)
    Save-Settings
    if ($script:BuildProcess -and -not $script:BuildProcess.HasExited) {
        $answer = [System.Windows.Forms.MessageBox]::Show('El parcheado sigue en curso. ¿Querés cerrar el launcher igualmente?', 'Proceso en curso', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { $eventArgs.Cancel = $true }
    }
})

[void]$form.ShowDialog()

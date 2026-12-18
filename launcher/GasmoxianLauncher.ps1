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
$script:PatchedCue = $null
$script:LaunchAfterBuild = $false
. (Join-Path $script:LauncherDirectory 'DuckStationConfig.ps1')

New-Item -ItemType Directory -Path $script:StateRoot -Force | Out-Null
New-Item -ItemType Directory -Path (Split-Path -Parent $script:LogPath) -Force | Out-Null

$settings = [ordered]@{ OriginalPath = ''; OutputDirectory = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'CTR-Gasmoxian'); DuckStationPath = ''; Nickname = 'Player' }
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
    $settings.OutputDirectory = $txtOutput.Text
    $settings.DuckStationPath = $txtDuckStation.Text
    $settings.Nickname = $txtNickname.Text
    $settings | ConvertTo-Json | Set-Content -LiteralPath $script:SettingsPath -Encoding UTF8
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

function Request-DuckStationPath {
    if (Test-Path -LiteralPath $txtDuckStation.Text -PathType Leaf) { return $true }
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = 'DuckStation (*.exe)|*.exe|Todos los archivos (*.*)|*.*'
    $dialog.Title = 'Elegí DuckStation.exe para poder abrir CTR'
    $dialog.CheckFileExists = $true
    if ($dialog.ShowDialog() -ne 'OK') { return $false }
    $txtDuckStation.Text = $dialog.FileName
    Save-Settings
    return $true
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

$warning = New-Object System.Windows.Forms.Label
$warning.Text = 'El original nunca se modifica. Se crea una copia de trabajo y una imagen nueva. Solo se admite CTR NTSC-U (SCUS-94426) en BIN/CUE; no uses una ISO PAL/J.'
$warning.Location = New-Object System.Drawing.Point(22, 166)
$warning.Size = New-Object System.Drawing.Size(750, 48)
$warning.ForeColor = [System.Drawing.Color]::FromArgb(115, 74, 12)
$warning.BackColor = [System.Drawing.Color]::FromArgb(255, 247, 224)
$warning.Padding = New-Object System.Windows.Forms.Padding(8)
$tabPatch.Controls.Add($warning)

$btnBuild = Add-Button $tabPatch 'Preparar dependencias y parchear' 22 229 245
$btnBuild.BackColor = [System.Drawing.Color]::FromArgb(32, 105, 165)
$btnBuild.ForeColor = [System.Drawing.Color]::White
$btnBuild.FlatAppearance.BorderSize = 0

$lblBuildStatus = New-Object System.Windows.Forms.Label
$lblBuildStatus.Text = 'Estado: esperando tu respaldo.'
$lblBuildStatus.Location = New-Object System.Drawing.Point(285, 236)
$lblBuildStatus.Size = New-Object System.Drawing.Size(485, 24)
$tabPatch.Controls.Add($lblBuildStatus)

Add-Label $tabPatch 'Registro de preparación y parcheado' 22 278
$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Location = New-Object System.Drawing.Point(22, 305)
$txtLog.Size = New-Object System.Drawing.Size(750, 174)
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

Add-Label $tabPlay 'DuckStation (ejecutable)' 22 83
$txtDuckStation = Add-TextBox $tabPlay 22 110 625 $settings.DuckStationPath
$btnDuckStation = Add-Button $tabPlay 'Buscar DuckStation…' 660 107 115
$btnDuckStation.Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Filter = 'DuckStation (*.exe)|*.exe|Todos los archivos (*.*)|*.*'
    $dialog.Title = 'Seleccioná DuckStation.exe'
    if ($dialog.ShowDialog() -eq 'OK') { $txtDuckStation.Text = $dialog.FileName; Save-Settings }
})

Add-Label $tabPlay 'Nombre de jugador (1 a 11 caracteres: letras, números, _ o -)' 22 157
$txtNickname = Add-TextBox $tabPlay 22 184 250 $settings.Nickname

$btnPlay = Add-Button $tabPlay 'PLAY — preparar y jugar' 22 237 300
$btnPlay.BackColor = [System.Drawing.Color]::FromArgb(32, 105, 165)
$btnPlay.ForeColor = [System.Drawing.Color]::White
$btnPlay.FlatAppearance.BorderSize = 0
$btnStop = Add-Button $tabPlay 'Detener servidor' 340 237 150

$playNote = New-Object System.Windows.Forms.Label
$playNote.Text = "Flujo PLAY:`r`n1. Si todavía no existe una imagen parcheada, descarga/prepara Python y sus módulos, PSX Modding Toolchain, CTR-tools r14 y las pistas; verifica sus hashes y reconstruye CTR.`r`n2. Configura DuckStation (8 MiB + memoria compartida) y abre la imagen nueva.`r`n3. Cuando veas CTR cargado, confirmá el aviso: se inicia GServer + GClient automáticamente.`r`n4. En el menú Gasmoxian de la PS1 elegí PRIVATE SERVER.`r`n`r`nEl respaldo original no se modifica. El servidor local usa UDP 64001. Se guarda una copia de settings.ini antes de cambiarla.`r`n`r`nPara jugar desde otra PC de tu LAN, esa PC necesita su propio GClient y la IPv4 LAN del host en data\host\host.txt."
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
    if ([string]::IsNullOrWhiteSpace($txtOutput.Text)) {
        [System.Windows.Forms.MessageBox]::Show('Elegí una carpeta de destino.', 'Falta destino', 'OK', 'Warning') | Out-Null
        return
    }
    Save-Settings
    Remove-Item -LiteralPath $script:ResultPath -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $script:LogPath -Force -ErrorAction SilentlyContinue
    $helper = Join-Path $script:LauncherDirectory 'Build-GasmoxianBackup.ps1'
    $argLine = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -InputPath "{1}" -OutputDirectory "{2}"' -f $helper, $txtOriginal.Text, $txtOutput.Text
    $script:BuildProcess = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argLine -WorkingDirectory $script:AppRoot -WindowStyle Hidden -PassThru
    $btnBuild.Enabled = $false
    $lblBuildStatus.Text = 'Estado: preparando herramientas y construyendo la imagen…'
    Add-UiLog 'Comenzó el parcheado. Puede tardar varios minutos; no cierres el launcher.'
    $timer.Start()
})

function Start-GasmoxianPlay {
    Save-Settings
    if (-not $script:PatchedCue -or -not (Test-Path -LiteralPath $script:PatchedCue -PathType Leaf)) {
        throw 'No existe una imagen parcheada válida. Volvé a ejecutar PLAY para prepararla.'
    }
    if (-not (Test-Path -LiteralPath $txtDuckStation.Text -PathType Leaf)) {
        throw 'Seleccioná el ejecutable DuckStation.exe antes de pulsar PLAY.'
    }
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
    try {
        $settingsFile = Enable-DuckStationGasmoxianSettings -DuckStationExePath $txtDuckStation.Text
        Add-UiLog "DuckStation configurado: CPU.RAMSize=8MB y Hacks.ExportSharedMemory=true ($settingsFile)."
    } catch {
        throw "No se pudo configurar DuckStation: $($_.Exception.Message)"
    }
    Start-Process -FilePath $txtDuckStation.Text -ArgumentList ('"{0}"' -f $script:PatchedCue) | Out-Null
    Add-UiLog 'DuckStation abierto. Esperando a que CTR termine de cargar…'
    [System.Windows.Forms.MessageBox]::Show("Cuando veas CTR cargado en DuckStation, pulsá Aceptar para iniciar el servidor y cliente Gasmoxian. No cierres el juego.", 'CTR Gasmoxian — continuar', 'OK', 'Information') | Out-Null
    $duckProcesses = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'duckstation*' })
    if ($duckProcesses.Count -ne 1) { throw 'DuckStation ya no está abierto o hay más de una instancia. No se inició el cliente.' }
    $argLine = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -Nickname "{1}"' -f $startScript, $txtNickname.Text
    Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argLine -WorkingDirectory $hostDir | Out-Null
    Add-UiLog 'Servidor local UDP 64001 y Gasmoxian Client iniciados. En CTR elegí PRIVATE SERVER.'
}

$btnPlay.Add_Click({
    try {
        Save-Settings
        if (-not (Request-DuckStationPath)) {
            Add-UiLog 'PLAY cancelado: todavía no se seleccionó DuckStation.exe.'
            return
        }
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
        Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ('-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $stopScript) -WorkingDirectory (Get-HostDirectory) | Out-Null
        Add-UiLog 'Se solicitó detener el servidor local.'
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
            $result = Get-Content -LiteralPath $script:ResultPath -Raw | ConvertFrom-Json
            $script:PatchedCue = [string]$result.outputCue
            $lblBuildStatus.Text = 'Estado: parcheado correctamente.'
            Add-UiLog ('Imagen lista: ' + $result.outputBin)
            Add-UiLog ('SHA256: ' + $result.outputSha256)
            if ($script:LaunchAfterBuild) {
                $script:LaunchAfterBuild = $false
                $tabs.SelectedTab = $tabPlay
                try { Start-GasmoxianPlay } catch {
                    Add-UiLog ('ERROR PLAY: ' + $_.Exception.Message)
                    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Parcheado listo; falta iniciar PLAY', 'OK', 'Warning') | Out-Null
                }
            } else {
                [System.Windows.Forms.MessageBox]::Show("CTR Gasmoxian quedó preparado. Ahora podés pulsar PLAY.", 'Parcheado terminado', 'OK', 'Information') | Out-Null
            }
        } else {
            $lblBuildStatus.Text = 'Estado: el parcheado falló. Revisá el registro.'
            Add-UiLog 'El proceso terminó con error. El respaldo original no fue modificado.'
            [System.Windows.Forms.MessageBox]::Show("No se pudo crear la imagen. Revisá el registro en:`r`n$script:LogPath", 'Error de parcheado', 'OK', 'Error') | Out-Null
        }
        $script:BuildProcess = $null
    }
})

if (Test-Path -LiteralPath $script:ResultPath) {
    try {
        $previous = Get-Content -LiteralPath $script:ResultPath -Raw | ConvertFrom-Json
        if (Test-Path -LiteralPath $previous.outputCue) {
            $script:PatchedCue = [string]$previous.outputCue
            $lblBuildStatus.Text = 'Estado: ya existe una copia parcheada.'
            Add-UiLog ('Copia parcheada encontrada: ' + $script:PatchedCue)
        }
    } catch { }
}

$txtOriginal.Add_Leave({ Save-Settings })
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

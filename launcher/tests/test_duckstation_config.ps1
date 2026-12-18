$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'DuckStationConfig.ps1')

$testRoot = Join-Path $env:TEMP ('gasmoxian-duckstation-config-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
try {
    $exe = Join-Path $testRoot 'duckstation-qt-x64-ReleaseLTCG.exe'
    Set-Content -LiteralPath $exe -Value 'test executable' -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $testRoot 'portable.txt') -Value '' -Encoding ASCII
    $settings = Join-Path $testRoot 'settings.ini'
    @('[CPU]','RAMSize=2MB','[Hacks]','SomeOtherHack=false','[GPU]','Renderer=Vulkan') | Set-Content -LiteralPath $settings -Encoding ASCII
    $original = Get-Content -LiteralPath $settings -Raw

    $returnedPath = Enable-DuckStationGasmoxianSettings -DuckStationExePath $exe
    if ($returnedPath -ne $settings) { throw 'Portable DuckStation settings path was not selected.' }
    $lines = @(Get-Content -LiteralPath $settings)
    if ($lines -notcontains 'RAMSize=8MB') { throw 'CPU.RAMSize was not set to 8MB.' }
    if ($lines -notcontains 'ExportSharedMemory=true') { throw 'Hacks.ExportSharedMemory was not enabled.' }
    if ($lines -notcontains 'SomeOtherHack=false' -or $lines -notcontains 'Renderer=Vulkan') { throw 'Unrelated settings were not preserved.' }
    $backup = Get-Content -LiteralPath "$settings.gasmoxian-backup" -Raw
    if ($backup -ne $original) { throw 'The original settings.ini backup does not match.' }

    Enable-DuckStationGasmoxianSettings -DuckStationExePath $exe | Out-Null
    $linesAfterSecondRun = @(Get-Content -LiteralPath $settings)
    if (@($linesAfterSecondRun | Where-Object { $_ -eq 'RAMSize=8MB' }).Count -ne 1) { throw 'RAMSize key was duplicated.' }
    if (@($linesAfterSecondRun | Where-Object { $_ -eq 'ExportSharedMemory=true' }).Count -ne 1) { throw 'ExportSharedMemory key was duplicated.' }

    $runtime = Join-Path $testRoot 'Runtime\DuckStation-9630c98'
    New-Item -ItemType Directory -Path $runtime -Force | Out-Null
    $managedExe = Join-Path $runtime 'duckstation-qt-x64-ReleaseLTCG.exe'
    Set-Content -LiteralPath $managedExe -Value 'managed test executable' -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $runtime 'gasmoxian-duckstation-version.txt') -Value '9630c98' -Encoding ASCII
    $resolvedExe = Ensure-GasmoxianDuckStation -StateRoot $testRoot
    if ($resolvedExe -ne $managedExe) { throw 'Managed DuckStation installation was not reused.' }

    $oldLocalAppData = $env:LOCALAPPDATA
    try {
        $env:LOCALAPPDATA = Join-Path $testRoot 'user-profile'
        $userData = Join-Path $env:LOCALAPPDATA 'DuckStation'
        New-Item -ItemType Directory -Path $userData -Force | Out-Null
        $userSettings = Join-Path $userData 'settings.ini'
        @('[Main]','SetupWizardIncomplete = false','[UI]','MainWindowMaximized = true') | Set-Content -LiteralPath $userSettings -Encoding UTF8
        $userExeDirectory = Join-Path $testRoot 'managed-nonportable'
        New-Item -ItemType Directory -Path $userExeDirectory -Force | Out-Null
        $userExe = Join-Path $userExeDirectory 'duckstation-qt-x64-ReleaseLTCG.exe'
        Set-Content -LiteralPath $userExe -Value 'test executable' -Encoding ASCII
        $resolvedSettings = Enable-DuckStationGasmoxianSettings -DuckStationExePath $userExe
        if ($resolvedSettings -ne $userSettings) { throw 'Non-portable DuckStation did not use the current LocalAppData user directory.' }
        $userLines = @(Get-Content -LiteralPath $userSettings)
        if ($userLines -notcontains 'SetupWizardIncomplete = false' -or $userLines -notcontains 'MainWindowMaximized = true') { throw 'Existing DuckStation user settings were not preserved.' }
        if ($userLines -notcontains 'RAMSize=8MB' -or $userLines -notcontains 'ExportSharedMemory=true') { throw 'Gasmoxian settings were not applied to the active DuckStation user directory.' }
    } finally {
        $env:LOCALAPPDATA = $oldLocalAppData
    }
    Write-Host 'DuckStation config tests passed.'
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}

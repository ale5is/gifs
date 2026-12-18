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
    Write-Host 'DuckStation config tests passed.'
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}

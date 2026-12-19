$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sourcePath = Join-Path $projectRoot 'decompile\General\230\230_05_MM_Title_ThTick.c'
$source = Get-Content -LiteralPath $sourcePath -Raw

$skip = [regex]::Match($source, '(?s)#ifdef REBUILD_PS1\s*// The Gasmoxian test build skips.*?if \(D230\.MM_State == 0 && D230\.timerInTitle < FPS_DOUBLE\(1000\)\)\s*\{\s*D230\.timerInTitle = FPS_DOUBLE\(1000\);\s*\}\s*#endif\s*timer = D230\.timerInTitle;')
if (-not $skip.Success) {
    throw 'The PS1 test build must skip the initial title animation before reading its local timer.'
}
if ($source -notmatch 'if \(FPS_DOUBLE\(245\) < D230\.timerInTitle\)') {
    throw 'The retail title-thread completion gate must remain intact.'
}
if ($source -notmatch 'D230\.menuMainMenu\.state \|= EXECUTE_FUNCPTR;') {
    throw 'The title skip must reach the existing main-menu input-enable path.'
}
if ($source -notmatch 'if \(\(sdata->buttonTapPerPlayer\[0\] & 0x40070\) != 0\)') {
    throw 'The retail face-button skip path must remain intact.'
}

Write-Host 'PS1 intro skip tests passed.'
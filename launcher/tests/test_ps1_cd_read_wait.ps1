$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sourcePath = Join-Path $projectRoot 'decompile\General\LOAD\LOAD_A22_ReadFile.c'
$source = Get-Content -LiteralPath $sourcePath -Raw
$code = $source -replace '(?m)^\s*//.*$', ''

if ($code -notmatch 'remaining\s*=\s*CdReadSync\(1,\s*\(u_char \*\)0x0\)') {
    throw 'Gasmoxian PS1 CD reads must poll CdReadSync in non-blocking mode.'
}
if ($code -notmatch 'if\s*\(remaining\s*>\s*0\)\s*VSync\(0\)') {
    throw 'Gasmoxian PS1 CD read polling must yield to VBlank while sectors remain.'
}
$gasReadBranch = [regex]::Match($code, '(?s)#if defined\(REBUILD_PS1\) && defined\(USE_GASMOXIAN\)\s*\{\s*sdata->ReadFileAsyncCallbackFuncPtr\s*=\s*callback;(?<branch>.*?)#else').Groups['branch'].Value
if (-not $gasReadBranch) {
    throw 'Could not locate the Gasmoxian-specific CD read branch.'
}
if ($gasReadBranch -match 'CdReadSync\(0,\s*\(u_char \*\)0x0\)') {
    throw 'The blocking CdReadSync path can freeze DuckStation during large startup reads.'
}
if ($gasReadBranch -notmatch 'chunkSectors\s*>\s*0x40') {
    throw 'Gasmoxian PS1 CD reads must be split into chunks of at most 64 sectors.'
}
if ($code -notmatch 'waitFrames\s*>=\s*900') {
    throw 'Gasmoxian PS1 CD read polling must have a bounded timeout.'
}

Write-Host 'PS1 CD read wait tests passed.'

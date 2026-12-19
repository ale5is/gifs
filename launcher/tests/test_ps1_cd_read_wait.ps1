$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sourcePath = Join-Path $projectRoot 'decompile\General\LOAD\LOAD_A22_ReadFile.c'
$source = Get-Content -LiteralPath $sourcePath -Raw
$code = $source -replace '(?m)^\s*//.*$', ''

if ($code -notmatch 'iVar3\s*=\s*CdReadSync\(1,\s*\(u_char \*\)0x0\)') {
    throw 'Gasmoxian PS1 CD reads must poll CdReadSync in non-blocking mode.'
}
if ($code -notmatch 'if\s*\(iVar3\s*>\s*0\)\s*VSync\(0\)') {
    throw 'Gasmoxian PS1 CD read polling must yield to VBlank while sectors remain.'
}
$gasReadBranch = [regex]::Match($code, '(?s)LOAD_READFILE_DEBUG_MARKER\s*=\s*0xD7;(?<branch>.*?)#else').Groups['branch'].Value
if (-not $gasReadBranch) {
    throw 'Could not locate the Gasmoxian-specific CD read branch.'
}
if ($gasReadBranch -match 'CdReadSync\(0,\s*\(u_char \*\)0x0\)') {
    throw 'The blocking CdReadSync path can freeze DuckStation during large startup reads.'
}

Write-Host 'PS1 CD read wait tests passed.'

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sourcePath = Join-Path $projectRoot 'decompile\General\LOAD\LOAD_A22_ReadFile.c'
$source = Get-Content -LiteralPath $sourcePath -Raw
$code = $source -replace '(?m)^\s*//.*$', ''

if ($code -notmatch 'pcVar4\s*=\s*\(CdlCB\)&DECOMP_LOAD_ReadFileASyncCallback') {
    throw 'PS1 queued file reads must retain the original asynchronous completion callback.'
}
if ($code -notmatch 'CdReadCallback\(pcVar4\)') {
    throw 'PS1 queued file reads must register the completion callback with CdReadCallback.'
}
if ($code -notmatch '(?s)#ifndef REBUILD_PC\s*if\s*\(callback == 0\)\s*#endif\s*\{\s*iVar3\s*=\s*CdReadSync\(0') {
    throw 'CdReadSync(0) must remain limited to reads that do not have an asynchronous callback.'
}
if ($code -match 'CdReadCallback\(\(CdlCB\)0x0\)|CdReadSync\(1|GASMOX_READ_CdFileChunk') {
    throw 'The Gasmoxian path must not disable callbacks or force synchronous CD reads.'
}

Write-Host 'PS1 asynchronous CD callback tests passed.'

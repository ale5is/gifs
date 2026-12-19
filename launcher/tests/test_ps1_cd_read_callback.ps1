$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sourcePath = Join-Path $projectRoot 'decompile\General\LOAD\LOAD_A22_ReadFile.c'
$source = Get-Content -LiteralPath $sourcePath -Raw
$code = $source -replace '(?m)^\s*//.*$', ''
$callbackPath = Join-Path $projectRoot 'decompile\General\LOAD\LOAD_A21_ReadFileASyncCallback.c'
$callbackSource = Get-Content -LiteralPath $callbackPath -Raw
$callbackCode = $callbackSource -replace '(?m)^\s*//.*$', ''
$queuePath = Join-Path $projectRoot 'decompile\General\LOAD\LOAD_A37_NextQueuedFile.c'
$queueSource = Get-Content -LiteralPath $queuePath -Raw
$queueCode = $queueSource -replace '(?m)^\s*//.*$', ''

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
if ($code -notmatch 'sectorsToRead\s*>\s*0x40') {
    throw 'The initial asynchronous PS1 read must be capped at 64 sectors.'
}
if ($code -notmatch 'allocationSize\s*\+=\s*0x20000') {
    throw 'Large asynchronous reads must reserve room for a padded 64-sector final chunk.'
}
if ($callbackCode -notmatch 'lqs->flags\s*>>\s*2') {
    throw 'The asynchronous callback must persist chunk progress in unused LoadQueueSlot flag bits.'
}
if ($callbackCode -notmatch 'CdReadCallback\(\(CdlCB\)&DECOMP_LOAD_ReadFileASyncCallback\)') {
    throw 'The asynchronous callback must re-register itself for the next CD chunk.'
}
if ($callbackCode -notmatch 'CdRead\(\s*nextChunk') {
    throw 'The asynchronous callback must issue the next sector chunk before notifying the file callback.'
}
if ($callbackCode -notmatch 'u_int nextChunk\s*=\s*0x40') {
    throw 'The final asynchronous CD chunk must be padded to 64 sectors.'
}
if ($queueCode -notmatch 'ReadFileAsyncCallbackFuncPtr\s*!=\s*0') {
    throw 'The queue pump must only poll while an asynchronous file callback is pending.'
}
if ($queueCode -notmatch 'CdReadSync\(1') {
    throw 'The queue pump must poll asynchronous CD progress once per game frame.'
}
if ($queueCode -notmatch 'LOAD_READFILE_DEBUG_POLL_ENTER\+\+' -or $queueCode -notmatch 'LOAD_READFILE_DEBUG_POLL_EXIT\+\+') {
    throw 'The CD poll must expose enter/exit counters so a blocked poll can be distinguished from a stalled drive.'
}
if ($queueCode -notmatch 'DECOMP_LOAD_ReadFileASyncCallback\(CdlComplete\)') {
    throw 'The queue pump must dispatch a completed CD callback when DuckStation leaves it pending.'
}
if ($queueCode -notmatch 'queueLength\s*!=\s*0.*queueRetry\s*!=\s*0') {
    throw 'The queue pump must allow retrying the current file even when no queued files remain.'
}
if ($queueCode -notmatch 'if\s*\(!retry\)\s*sdata->queueLength--') {
    throw 'Retrying the current file must not decrement the pending queue length a second time.'
}
if ($callbackCode -notmatch 'lqs->ptrDestination\s*=\s*0') {
    throw 'A failed MEMPACK-backed read must clear its freed destination before retrying.'
}
if ($callbackCode -notmatch '0x8000C015') {
    throw 'Temporary CD diagnostics must be cleared from OnlineCTR lock-in fields after a successful read.'
}

Write-Host 'PS1 asynchronous CD callback tests passed.'

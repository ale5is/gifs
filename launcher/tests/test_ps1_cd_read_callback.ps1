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
$dmaHeaderPath = Join-Path $projectRoot 'include\gasmoxian_cd_dma.h'
if (-not (Test-Path -LiteralPath $dmaHeaderPath -PathType Leaf)) {
    throw 'The PS1 CD DMA boundary helper must exist before asynchronous reads can cross the 2 MiB RAM limit.'
}
$dmaHeader = Get-Content -LiteralPath $dmaHeaderPath -Raw
$mainPath = Join-Path $projectRoot 'decompile\General\MAIN\MainMain.c'
$mainCode = Get-Content -LiteralPath $mainPath -Raw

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
if ($code -notmatch 'GASMOXIAN_CdDmaChunkSectors' -or $code -notmatch 'GASMOXIAN_CdDmaChunkDestination') {
    throw 'The initial asynchronous PS1 read must be capped at 64 sectors and split before the 2 MiB DMA boundary.'
}
if ($code -notmatch 'allocationSize\s*\+=\s*0x20000') {
    throw 'Large asynchronous reads must reserve room for a padded 64-sector final chunk.'
}
if ($callbackCode -notmatch 'lqs->flags\s*>>\s*2') {
    throw 'The asynchronous callback must persist chunk progress in unused LoadQueueSlot flag bits.'
}
if ($callbackCode -notmatch 'sdata->queueReady\s*=\s*2' -or $callbackCode -match 'CdRead\(') {
    throw 'A completed chunk must schedule its successor instead of issuing a re-entrant CdRead from the interrupt callback.'
}
if ($callbackCode -notmatch 'sdata->queueReady\s*=\s*1') {
    throw 'A fully completed file must release the main queue pump after its callback finishes.'
}
if ($callbackCode -notmatch 'if\s*\(sdata->queueReady\s*!=\s*0\)\s*return') {
    throw 'Late duplicate CD callbacks must not process a chunk after the queue pump has claimed it.'
}
if ($callbackCode -notmatch 'if\s*\(sdata->queueReady\s*!=\s*0\)\s*return' -or $callbackCode -notmatch 'sdata->queueReady\s*=\s*3') {
    throw 'The CD callback must guard against duplicate dispatch while a completion is being handled.'
}
if ($queueCode -notmatch 'ReadFileAsyncCallbackFuncPtr\s*!=\s*0') {
    throw 'The queue pump must only poll while an asynchronous file callback is pending.'
}
if ($queueCode -notmatch 'CdReadSync\(1') {
    throw 'The queue pump must poll asynchronous CD progress once per game frame.'
}
if ($queueCode -notmatch 'sdata->queueReady\s*==\s*2' -or $queueCode -notmatch 'CdRead\(chunkSectors') {
    throw 'The main queue pump must start each boundary-safe CD continuation after the previous callback returns.'
}
if ($queueCode -notmatch 'sdata->queueReady\s*==\s*1') {
    throw 'Only a fully completed file may advance the pending queue.'
}
if ($queueCode -notmatch 'DECOMP_LOAD_ReadFileASyncCallback\(CdlComplete\)') {
    throw 'The queue pump must dispatch a completed CD callback when DuckStation leaves it pending.'
}
if ($queueCode -notmatch 'sdata->howlChainState != 1') {
    throw 'The file queue must not start a new CD read while a HOWL sector chain owns the drive.'
}
if ($queueCode -notmatch 'ReadFileAsyncCallbackFuncPtr != 0\)\s*&&\s*\(sdata->queueReady == 0\)') {
    throw 'An already-started file read must keep being polled while a HOWL request waits for the CD drive.'
}

$howlStartCode = Get-Content (Join-Path $projectRoot 'decompile/General/LOAD/LOAD_A27_HowlSectorChainStart.c') -Raw
$ps1HowlStartCode = ($howlStartCode -split '#else', 2)[0]
if ($ps1HowlStartCode -notmatch 'CdReadCallback\(DECOMP_LOAD_HowlCallback\)' -or $ps1HowlStartCode -match 'CdReadSync\(0') {
    throw 'The PS1 HOWL path must start asynchronously instead of blocking the main game loop.'
}
if ($ps1HowlStartCode -notmatch 'sdata->queueReady == 0' -or $ps1HowlStartCode -notmatch 'sdata->ReadFileAsyncCallbackFuncPtr != 0' -or $ps1HowlStartCode -notmatch 'sdata->queueReady == 2' -or $ps1HowlStartCode -notmatch 'sdata->queueReady == 3') {
    throw 'A HOWL sector chain must defer its CD start until the queued file reader releases the drive.'
}

$howlEndCode = Get-Content (Join-Path $projectRoot 'decompile/General/LOAD/LOAD_A28_HowlSectorChainEnd.c') -Raw
if ($howlEndCode -notmatch 'CdReadSync\(1' -or $howlEndCode -notmatch 'DECOMP_LOAD_HowlCallback\(CdlComplete\)' -or $howlEndCode -notmatch 'sdata->queueReady == 0' -or $howlEndCode -notmatch 'sdata->ReadFileAsyncCallbackFuncPtr != 0' -or $howlEndCode -notmatch 'sdata->queueReady == 2' -or $howlEndCode -notmatch 'sdata->queueReady == 3') {
    throw 'HOWL completion must be polled non-blockingly and must not compete with a file read callback.'
}
if ($howlEndCode -notmatch 'sdata->queueReady == 0' -or $howlEndCode -notmatch 'sdata->ReadFileAsyncCallbackFuncPtr != 0' -or $howlEndCode -notmatch 'sdata->queueReady == 2' -or $howlEndCode -notmatch 'sdata->queueReady == 3') {
    throw 'A HOWL retry must wait until the queued file reader has released the CD drive.'
}

$tenStagesCode = Get-Content (Join-Path $projectRoot 'decompile/General/LOAD/LOAD_A45_TenStages.c') -Raw
if ($tenStagesCode -notmatch 'queueSlots\[sdata->queueLength - 1\]\.flags \|= 2') {
    throw 'When a PTR map is queued, the LEV callback must keep load_inProgress set until pointer relocation finishes.'
}
$ptrCallbackCode = Get-Content (Join-Path $projectRoot 'decompile/General/LOAD/LOAD_A09_Callback_LEV_Adv.c') -Raw
if ($ptrCallbackCode -notmatch 'DECOMP_LOAD_RunPtrMap') {
    throw 'The PTR callback must apply the LEV pointer map before loading advances.'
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
if ($dmaHeader -notmatch 'GASMOXIAN_CdDmaChunkSectors' -or $dmaHeader -notmatch 'GASMOXIAN_CdDmaChunkDestination' -or $dmaHeader -notmatch '0x80200000') {
    throw 'The shared CD DMA helper must cap direct reads at the 2 MiB physical RAM boundary and route later chunks through staging RAM.'
}
if ($code -notmatch 'GASMOXIAN_CdDmaChunkSectors' -or $code -notmatch 'GASMOXIAN_CdDmaChunkDestination') {
    throw 'The initial asynchronous CD read must use the boundary-safe chunk planner.'
}
if ($queueCode -notmatch 'GASMOXIAN_CdDmaChunkSectors' -or $queueCode -notmatch 'GASMOXIAN_CdDmaChunkDestination') {
    throw 'Every asynchronous continuation must use the same boundary-safe chunk planner.'
}
if ($callbackCode -notmatch 'GASMOXIAN_CdDmaChunkSectors' -or $callbackCode -notmatch 'memcpy') {
    throw 'Completed staged chunks must be copied to their final 8 MiB RAM destination before callbacks run.'
}
$moduleRead = $mainCode.IndexOf('moduleLoad = DECOMP_LOAD_ReadFile_NoCallback')
$stagingSetup = $mainCode.IndexOf('GASMOXIAN_CD_DMA_STAGING_POINTER =')
$entryHook = $mainCode.IndexOf('octr_entryHook();', $stagingSetup)
if ($moduleRead -lt 0 -or $stagingSetup -le $moduleRead -or $entryHook -le $stagingSetup) {
    throw 'The low-RAM DMA staging buffer must be reserved after GASMODSC.BIN and before the external hook or level queue starts.'
}
$sharedStateReferences = Get-ChildItem (Join-Path $projectRoot 'decompile') -Recurse -File -Include *.c,*.h |
    Select-String -Pattern '0x8000C012|0x8000C013|0x8000C014|0x8000C015|0x8000C02[9A-F]|0x8000C401|LOAD_READFILE_DEBUG_|LOAD_TEST_DIAG_|HOWL_CHAIN_END_DEBUG_MARKER|HOWL_PARSE_DEBUG_MARKER|HOWL_PARSE_CALL_COUNTER|HOWL_PARSE_STATE_MARKER|BANK_ASSIGN_DEBUG_MARKER|BANK_ASSIGN_CALL_COUNTER'
if ($sharedStateReferences) {
    throw 'CD diagnostics must never borrow OnlineCTR server-lock-in or client-state bytes.'
}

Write-Host 'PS1 asynchronous CD callback tests passed.'

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$builderPath = Join-Path $projectRoot 'launcher\Build-GasmoxianBackup.ps1'
$launcherPath = Join-Path $projectRoot 'launcher\GasmoxianLauncher.ps1'
$readmePath = Join-Path $projectRoot 'launcher\README.txt'
$workflowPath = Join-Path $projectRoot '.github\workflows\build-gasmoxian-local-host.yml'
$profilePath = Join-Path $projectRoot 'tools\lrpg2_tracks\source_profiles.json'

foreach ($path in @($builderPath, $launcherPath, $readmePath, $workflowPath, $profilePath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "LRPG2 launcher integration file is missing: $path" }
}

foreach ($path in @($builderPath, $launcherPath)) {
    $tokens = $null
    $parseErrors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors.Count -gt 0) {
        throw "PowerShell parser errors in $path`: $($parseErrors[0].Message)"
    }
}

$builder = Get-Content -LiteralPath $builderPath -Raw
$launcher = Get-Content -LiteralPath $launcherPath -Raw
$readme = Get-Content -LiteralPath $readmePath -Raw
$workflow = Get-Content -LiteralPath $workflowPath -Raw
$profile = Get-Content -LiteralPath $profilePath -Raw | ConvertFrom-Json
$lrpg2Profile = @($profile.profiles | Where-Object { $_.profile_id -eq 'ctr-ntsc-u-newupdate' } | Select-Object -First 1)[0]
if ($profile.schema_version -ne 1 -or $null -eq $lrpg2Profile) {
    throw 'The launcher integration requires the pinned CTR NTSC-U LRPG2 source profile.'
}
if ($lrpg2Profile.target.bigfile_entry_count -ne 612 -or $lrpg2Profile.target.protected_entries.Count -ne 4) {
    throw 'The LRPG2 profile must describe the 612-entry Gasmoxian+LGP target and four protected entries.'
}
foreach ($toolHash in @($lrpg2Profile.source.bigtool_sha256, $lrpg2Profile.target.bigtool_sha256)) {
    if ([string]$toolHash -notmatch '^[0-9A-Fa-f]{64}$') { throw 'The LRPG2 profile must pin both source and target bigtool binaries.' }
}
if ([string]$lrpg2Profile.source.bigtool_framework_sha256 -notmatch '^[0-9A-Fa-f]{64}$') {
    throw 'The LRPG2 profile must pin the legacy bigtool CTRFramework.dll dependency.'
}

if ($builder -notmatch '(?m)\[string\]\$Lrpg2PatchPath\s*=\s*''') {
    throw 'The builder must accept an optional patch argument so it can clear stale metadata and fail closed when missing.'
}
if ($builder -notmatch 'NEWUPDATE\.xdelta es obligatorio' -or
    $builder -notmatch 'Get-FileHash -LiteralPath \$lrpg2PatchPath -Algorithm SHA256' -or
    $builder -notmatch '\$lrpg2PatchHash -ne \$expectedLrpg2PatchHash') {
    throw 'The builder must require NEWUPDATE.xdelta and validate its SHA256 against source_profiles.json.'
}
$patchHashIndex = $builder.IndexOf('$lrpg2PatchHash = (Get-FileHash')
$toolchainIndex = $builder.IndexOf('$toolchainRoot = Ensure-Toolchain')
if ($patchHashIndex -lt 0 -or $toolchainIndex -lt 0 -or $patchHashIndex -gt $toolchainIndex) {
    throw 'The LRPG2 patch must be validated before downloading or preparing the toolchain.'
}

$importIndex = $builder.IndexOf('$lrpg2Importer = Join-Path $gameRoot')
$publishIndex = $builder.IndexOf('$destinationBin = Join-Path $OutputDirectory ''CTR-Gasmoxian-LRPG2.bin''')
if ($importIndex -lt 0 -or $publishIndex -le $importIndex) {
    throw 'The LRPG2 importer must run and verify before the final BIN/CUE is published.'
}
foreach ($required in @(
    "'tools\lrpg2_tracks\import_tracks.py'",
    "'--source-bin'",
    "'--patch'",
    "'--target-bin'",
    "'--output-dir'",
    "'--xdelta'",
    "'--python'",
    "'--source-bigtool'",
    "'--bigtool'",
    '$sourceBigtoolPath',
    '$sourceBigtoolFrameworkPath',
    '$sourceBigtoolFrameworkHash',
    '$lrpg2ImportReport.source_bigtool_framework_sha256',
    '--work-root',
    '$lrpg2WorkRoot',
    '$lrpg2WorkRoot = Join-Path $workBase',
    "[guid]::NewGuid().ToString('N')",
    '$targetBigtoolHash = (Get-FileHash -LiteralPath $bigtoolPath',
    '$lrpg2ImportReport.source_bigtool_sha256',
    '$lrpg2ImportReport.target_bigtool_sha256',
    "'--mkpsxiso'",
    '$lrpg2ImportReport.replaced_entry_count -ne 38',
    '$lrpg2ImportReport.unchanged_non_target_entries_verified -ne 574',
    '($verifiedProtectedEntries -join '','') -ne ''608,609,610,611''',
    'lrpg2Imported = $true',
    'lrpg2ImportReportPath = $destinationReport',
    'lrpg2SourceBigtoolSha256 = $sourceBigtoolHash',
    'lrpg2SourceBigtoolFrameworkSha256 = $sourceBigtoolFrameworkHash',
    'lrpg2TargetBigtoolSha256 = $targetBigtoolHash',
    'baseOriginalBigfileEntriesPreserved = 606',
    'lrpg2ReplacedRetailEntries = 38',
    'lrpg2UnchangedNonTargetEntries = 574',
    'outputCueSha256 = $outputCueHash'
)) {
    if (-not $builder.Contains($required)) { throw "The builder is missing LRPG2 integration contract: $required" }
}
if ($builder -notmatch 'Remove-Item -LiteralPath \$ResultPath -Force -ErrorAction SilentlyContinue') {
    throw 'A failed direct build must invalidate stale last-build.json metadata.'
}
foreach ($required in @(
    'if (Test-Path -LiteralPath $destinationPath)',
    "'.ctr-lrpg2-publish-' + [guid]::NewGuid().ToString('N')",
    '$publishedPaths += $destinationBin',
    '$publishedPaths += $destinationCue',
    '$publishedPaths += $destinationReport',
    'Remove-Item -LiteralPath $publishStageDirectory -Recurse -Force'
)) {
    if (-not $builder.Contains($required)) { throw "The builder is missing safe non-overwriting publication behavior: $required" }
}
if ($builder -match 'Move-Item -LiteralPath \$stagedDestination(?:Bin|Cue|Report) -Destination \$destination(?:Bin|Cue|Report) -Force') {
    throw 'The builder must never overwrite an existing published BIN/CUE/report.'
}
$cleanupIndex = $builder.IndexOf('foreach ($temporaryBuildPath in @(')
if ($cleanupIndex -lt 0 -or $cleanupIndex -gt $importIndex -or
    -not $builder.Contains("(Join-Path `$buildDirectory 'ctr-u')") -or
    -not $builder.Contains('$rebuiltDiscDirectory')) {
    throw 'The builder must release verified extraction trees and the official-patch intermediate before LRPG2 creates its own work trees.'
}
if (-not $builder.Contains('Remove-Item -LiteralPath $lrpg2WorkRoot -Recurse -Force') -or
    -not $builder.Contains('[IO.Path]::GetPathRoot($lrpg2OutputDirectory)')) {
    throw 'The builder must stage LRPG2 under a short, same-volume temporary root to avoid MAX_PATH failures.'
}

foreach ($required in @(
    '$settings.Lrpg2PatchPath = $txtLrpg2Patch.Text',
    '$txtLrpg2Patch = Add-TextBox',
    'NEWUPDATE.xdelta',
    '-Lrpg2PatchPath',
    'lrpg2Imported -ne $true',
    'lrpg2ImportReportSha256',
    'lrpg2SourceBigtoolSha256',
    'lrpg2SourceBigtoolFrameworkSha256',
    'lrpg2TargetBigtoolSha256',
    'lrpg2ImportReport.source_bigtool_sha256',
    'lrpg2ImportReport.source_bigtool_framework_sha256',
    'lrpg2ImportReport.target_bigtool_sha256',
    'baseOriginalBigfileEntriesPreserved -ne 606',
    'lrpg2ReplacedRetailEntries -ne 38',
    'lrpg2UnchangedNonTargetEntries -ne 574',
    '$verifiedBuild = Get-VerifiedBuildResult'
)) {
    if (-not $launcher.Contains($required)) { throw "The launcher UI/PLAY gate is missing: $required" }
}
$buildClickStart = $launcher.IndexOf('$btnBuild.Add_Click({')
$playFunctionStart = $launcher.IndexOf('function Start-GasmoxianPlay')
$buildClickBody = $launcher.Substring($buildClickStart, $playFunctionStart - $buildClickStart)
if ($buildClickBody.IndexOf('Test-Path -LiteralPath $txtLrpg2Patch.Text') -lt 0 -or
    $buildClickBody.IndexOf('Test-Path -LiteralPath $txtLrpg2Patch.Text') -gt $buildClickBody.IndexOf('Remove-Item -LiteralPath $script:ResultPath')) {
    throw 'The UI must reject a missing NEWUPDATE.xdelta before starting a build.'
}

if ($readme -notmatch 'NEWUPDATE\.xdelta' -or
    $readme -notmatch 'CTR-Gasmoxian-LRPG2\.bin' -or
    $readme -notmatch 'CTRFramework\.dll' -or
    $readme -notmatch '574 non-target entries unchanged' -or
    $readme -notmatch 'does not distribute it|does not include.*NEWUPDATE') {
    throw 'The launcher README must document the required user-supplied patch and final LRPG2 output.'
}
if ($workflow -notmatch 'test_launcher_lrpg2_integration\.ps1') {
    throw 'CI must execute the launcher LRPG2 integration contract test.'
}
$preserveSourceBigtoolIndex = $workflow.IndexOf('bigtool-source.exe')
$replaceCtrToolsIndex = $workflow.IndexOf('$ctrToolsTarget = Join-Path $project')
if ($preserveSourceBigtoolIndex -lt 0 -or $replaceCtrToolsIndex -le $preserveSourceBigtoolIndex -or
    $workflow -notmatch 'source\.bigtool_sha256' -or $workflow -notmatch 'target\.bigtool_sha256') {
    throw 'CI must preserve the pinned legacy source bigtool before installing r14 and verify the target bigtool hash.'
}

Write-Host 'Launcher LRPG2 integration tests passed.'

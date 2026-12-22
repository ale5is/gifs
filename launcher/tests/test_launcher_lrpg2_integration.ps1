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

$builderTokens = $null
$builderParseErrors = $null
$builderAst = [System.Management.Automation.Language.Parser]::ParseFile($builderPath, [ref]$builderTokens, [ref]$builderParseErrors)
if ($builderParseErrors.Count -gt 0) { throw 'The builder must parse before publication regression tests can run.' }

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
$publishIndex = $builder.IndexOf('$destinationDirectory = Join-Path $OutputDirectory $finalDirectoryName')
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
    'outputCueSha256 = $outputCueHash',
    '$lrpg2BuiltCueHash -ne ([string]$lrpg2ImportReport.output_cue_sha256).ToUpperInvariant()'
)) {
    if (-not $builder.Contains($required)) { throw "The builder is missing LRPG2 integration contract: $required" }
}
foreach ($required in @(
    'function Update-Lrpg2PublishedImportReport',
    'function Convert-Lrpg2CueForPublication',
    '$finalBinName = ''CTR-Gasmoxian-LRPG2.bin''',
    '$finalCueName = ''CTR-Gasmoxian-LRPG2.cue''',
    '-FinalBinName $finalBinName',
    'El CUE contiene un destino FILE vacío.',
    '$report.output_bin = $FinalBinName',
    '$report.output_cue = $FinalCueName',
    '$report.output_cue_sha256 = (Get-FileHash -LiteralPath $StagedCuePath',
    '$lrpg2ImportReport = Update-Lrpg2PublishedImportReport',
    '$reportHash = (Get-FileHash -LiteralPath $stagedDestinationReport'
)) {
    if (-not $builder.Contains($required)) { throw "The builder is missing final-name import-report transformation: $required" }
}
$importerCueHashCheckIndex = $builder.IndexOf('$lrpg2BuiltCueHash -ne ([string]$lrpg2ImportReport.output_cue_sha256).ToUpperInvariant()')
$reportTransformIndex = $builder.IndexOf('$lrpg2ImportReport = Update-Lrpg2PublishedImportReport')
$reportHashIndex = $builder.IndexOf('$reportHash = (Get-FileHash -LiteralPath $stagedDestinationReport')
$resultMetadataIndex = $builder.IndexOf('lrpg2RuntimeStatus = [string]$lrpg2ImportReport.runtime_status')
if ($importerCueHashCheckIndex -lt 0 -or $reportTransformIndex -le $importerCueHashCheckIndex -or
    $reportHashIndex -le $reportTransformIndex -or $resultMetadataIndex -le $reportHashIndex) {
    throw 'The importer pre-publication hash check must remain first; the staged report must then be transformed, hashed, and used for result metadata.'
}
$cueRewriteIndex = $builder.IndexOf('$cueText = Convert-Lrpg2CueForPublication')
$finalBinConstantIndex = $builder.IndexOf('$finalBinName = ''CTR-Gasmoxian-LRPG2.bin''')
$destinationBinAssignmentIndex = $builder.IndexOf('$destinationBin = Join-Path $publishedDirectory $finalBinName')
if ($cueRewriteIndex -lt 0 -or $finalBinConstantIndex -lt 0 -or
    $finalBinConstantIndex -gt $cueRewriteIndex -or $destinationBinAssignmentIndex -le $cueRewriteIndex) {
    throw 'The CUE rewrite must use the final BIN constant before publication, never the later destinationBin variable.'
}
$cueRewriteEnd = $builder.IndexOf('Set-Content -LiteralPath $stagedDestinationCue', $cueRewriteIndex)
$cueRewriteSource = $builder.Substring($cueRewriteIndex, $cueRewriteEnd - $cueRewriteIndex)
if ($cueRewriteSource.Contains('$destinationBin')) {
    throw 'The pre-publication CUE rewrite must not reference destinationBin before it is assigned.'
}
if ($builder -notmatch 'Remove-Item -LiteralPath \$ResultPath -Force -ErrorAction SilentlyContinue') {
    throw 'A failed direct build must invalidate stale last-build.json metadata.'
}
foreach ($required in @(
    "'.ctr-lrpg2-publish-' + [guid]::NewGuid().ToString('N')",
    'function Publish-Lrpg2OutputDirectory',
    '[IO.Directory]::Move($stagedFullPath, $destinationDirectory)',
    '$publishedDirectory = Publish-Lrpg2OutputDirectory',
    'Remove-Item -LiteralPath $publishedDirectory -Recurse -Force'
)) {
    if (-not $builder.Contains($required)) { throw "The builder is missing atomic non-overwriting publication behavior: $required" }
}
if ($builder -match 'Move-Item -LiteralPath \$stagedDestination(?:Bin|Cue|Report) -Destination') {
    throw 'The builder must publish the complete output directory with one same-volume rename, not move its files separately.'
}
$collisionCallIndex = $builder.IndexOf('Assert-NoOutputInputCollision -DestinationDirectory $OutputDirectory')
$toolchainPreparationIndex = $builder.IndexOf('$toolchainRoot = Ensure-Toolchain')
if ($collisionCallIndex -lt 0 -or $toolchainPreparationIndex -lt 0 -or $collisionCallIndex -gt $toolchainPreparationIndex) {
    throw 'Source/output collision checks must run before toolchain preparation or publication.'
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

# Execute the actual helper functions against synthetic files. This catches
# regressions that source-text assertions alone cannot detect.
$publicationFunctions = @($builderAst.FindAll({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -in @('Assert-NoOutputInputCollision', 'Publish-Lrpg2OutputDirectory', 'Update-Lrpg2PublishedImportReport', 'Convert-Lrpg2CueForPublication')
}, $true))
if ($publicationFunctions.Count -ne 4) { throw 'The publication safety, CUE rewrite, and report transformation helpers must be defined exactly once.' }
foreach ($functionAst in $publicationFunctions) { . ([scriptblock]::Create($functionAst.Extent.Text)) }

$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ('ctr-lrpg2-publication-test-' + [guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $temporaryRoot | Out-Null
    foreach ($collisionName in @(
        'CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2.bin',
        'CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2.cue',
        'CTR-Gasmoxian-LRPG2\CTR-Gasmoxian-LRPG2-import-report.json'
    )) {
        $collisionSource = Join-Path $temporaryRoot $collisionName
        $collisionRejected = $false
        try {
            Assert-NoOutputInputCollision -DestinationDirectory $temporaryRoot -ProtectedPaths @($collisionSource)
        } catch { $collisionRejected = $true }
        if (-not $collisionRejected) { throw "An input that collides with final publication path '$collisionName' must be rejected." }
    }

    $safeSource = Join-Path $temporaryRoot 'retail-original.bin'
    $safePatch = Join-Path $temporaryRoot 'NEWUPDATE.xdelta'
    Assert-NoOutputInputCollision -DestinationDirectory $temporaryRoot -ProtectedPaths @($safeSource, $safePatch)

    # Exercise the real report transformer using a pre-publication importer
    # report and a CUE whose BIN reference has already been renamed.
    $reportFixtureDirectory = Join-Path $temporaryRoot 'report-transform'
    New-Item -ItemType Directory -Path $reportFixtureDirectory | Out-Null
    $fixtureBin = Join-Path $reportFixtureDirectory 'CTR-Gasmoxian-LRPG2.bin'
    $fixtureCue = Join-Path $reportFixtureDirectory 'CTR-Gasmoxian-LRPG2.cue'
    $fixtureReportPath = Join-Path $reportFixtureDirectory 'import-report.json'
    [IO.File]::WriteAllBytes($fixtureBin, [byte[]](1, 2, 3, 4, 5))
    $importerCueText = 'FILE "CTR-LRGP2-Gasmoxian.bin" BINARY' + "`r`n  TRACK 01 MODE2/2352`r`n"
    [IO.File]::WriteAllText($fixtureCue, $importerCueText, [Text.Encoding]::ASCII)
    $fixtureBinHash = (Get-FileHash -LiteralPath $fixtureBin -Algorithm SHA256).Hash.ToUpperInvariant()
    $fixtureCueHash = (Get-FileHash -LiteralPath $fixtureCue -Algorithm SHA256).Hash.ToUpperInvariant()
    $importerReport = [ordered]@{
        schema_version = 1
        output_bin = 'CTR-LRGP2-Gasmoxian.bin'
        output_cue = 'CTR-LRGP2-Gasmoxian.cue'
        output_bin_size = 5
        output_bin_sha256 = $fixtureBinHash
        output_cue_sha256 = ('A' * 64)
        runtime_status = 'inferred'
    }
    $importerReport | ConvertTo-Json | Set-Content -LiteralPath $fixtureReportPath -Encoding UTF8
    $renamedCueText = Convert-Lrpg2CueForPublication -CueText $importerCueText `
        -ImporterBinName 'CTR-LRGP2-Gasmoxian.bin' -FinalBinName 'CTR-Gasmoxian-LRPG2.bin'
    [IO.File]::WriteAllText($fixtureCue, $renamedCueText, [Text.Encoding]::ASCII)
    if (-not $renamedCueText.Contains('FILE "CTR-Gasmoxian-LRPG2.bin" BINARY') -or
        $renamedCueText.Contains('FILE ""')) {
        throw 'The actual builder CUE rewrite must emit the exact quoted final BIN target and no blank FILE target.'
    }
    $blankCueRejected = $false
    try {
        [void](Convert-Lrpg2CueForPublication -CueText ('FILE "" BINARY' + "`r`n") `
            -ImporterBinName 'CTR-LRGP2-Gasmoxian.bin' -FinalBinName 'CTR-Gasmoxian-LRPG2.bin')
    } catch { $blankCueRejected = $true }
    if (-not $blankCueRejected) { throw 'The actual CUE rewrite helper must reject empty FILE targets.' }
    $updatedReport = Update-Lrpg2PublishedImportReport -ReportPath $fixtureReportPath `
        -StagedBinPath $fixtureBin -StagedCuePath $fixtureCue `
        -FinalBinName 'CTR-Gasmoxian-LRPG2.bin' -FinalCueName 'CTR-Gasmoxian-LRPG2.cue' `
        -VerifiedBinHash $fixtureBinHash
    $reloadedReport = Get-Content -LiteralPath $fixtureReportPath -Raw | ConvertFrom-Json
    $actualFinalCueHash = (Get-FileHash -LiteralPath $fixtureCue -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($updatedReport.output_bin -ne 'CTR-Gasmoxian-LRPG2.bin' -or
        $updatedReport.output_cue -ne 'CTR-Gasmoxian-LRPG2.cue' -or
        $reloadedReport.output_bin -ne 'CTR-Gasmoxian-LRPG2.bin' -or
        $reloadedReport.output_cue -ne 'CTR-Gasmoxian-LRPG2.cue' -or
        $reloadedReport.output_bin_sha256 -ne $fixtureBinHash -or
        $reloadedReport.output_cue_sha256 -ne $actualFinalCueHash -or
        $reloadedReport.output_cue_sha256 -eq $fixtureCueHash -or
        $reloadedReport.runtime_status -ne 'inferred') {
        throw 'The transformed report must contain final BIN/CUE names, preserve the verified BIN hash and compute the post-rename CUE hash.'
    }
    $reportFileHashAfterUpdate = (Get-FileHash -LiteralPath $fixtureReportPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($reportFileHashAfterUpdate -notmatch '^[0-9A-F]{64}$' -or
        (Get-Content -LiteralPath $fixtureReportPath -Raw | ConvertFrom-Json).output_cue_sha256 -ne $actualFinalCueHash) {
        throw 'The report hash must be taken from the serialized report after its final CUE hash has been written.'
    }

    $stage = Join-Path $temporaryRoot ('.ctr-lrpg2-publish-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    foreach ($name in @('CTR-Gasmoxian-LRPG2.bin', 'CTR-Gasmoxian-LRPG2.cue', 'CTR-Gasmoxian-LRPG2-import-report.json')) {
        Set-Content -LiteralPath (Join-Path $stage $name) -Value $name -Encoding ASCII
    }
    $published = Publish-Lrpg2OutputDirectory -StagedDirectory $stage -OutputDirectory $temporaryRoot `
        -FinalDirectoryName 'CTR-Gasmoxian-LRPG2' -FinalBinName 'CTR-Gasmoxian-LRPG2.bin' `
        -FinalCueName 'CTR-Gasmoxian-LRPG2.cue' -FinalReportName 'CTR-Gasmoxian-LRPG2-import-report.json'
    if ((Test-Path -LiteralPath $stage) -or -not (Test-Path -LiteralPath $published -PathType Container)) {
        throw 'Atomic publication must rename the staging directory into the final output directory.'
    }
    foreach ($name in @('CTR-Gasmoxian-LRPG2.bin', 'CTR-Gasmoxian-LRPG2.cue', 'CTR-Gasmoxian-LRPG2-import-report.json')) {
        if (-not (Test-Path -LiteralPath (Join-Path $published $name) -PathType Leaf)) {
            throw "Atomic publication omitted $name."
        }
    }

    $existingStage = Join-Path $temporaryRoot ('.ctr-lrpg2-publish-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $existingStage | Out-Null
    foreach ($name in @('CTR-Gasmoxian-LRPG2.bin', 'CTR-Gasmoxian-LRPG2.cue', 'CTR-Gasmoxian-LRPG2-import-report.json')) {
        Set-Content -LiteralPath (Join-Path $existingStage $name) -Value "new-$name" -Encoding ASCII
    }
    $incompleteOutputRoot = Join-Path $temporaryRoot 'incomplete-case'
    New-Item -ItemType Directory -Path $incompleteOutputRoot | Out-Null
    $incompleteStage = Join-Path $incompleteOutputRoot ('.ctr-lrpg2-publish-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $incompleteStage | Out-Null
    $incompleteRejected = $false
    try {
        Publish-Lrpg2OutputDirectory -StagedDirectory $incompleteStage -OutputDirectory $incompleteOutputRoot `
            -FinalDirectoryName 'CTR-Gasmoxian-LRPG2' -FinalBinName 'CTR-Gasmoxian-LRPG2.bin' `
            -FinalCueName 'CTR-Gasmoxian-LRPG2.cue' -FinalReportName 'CTR-Gasmoxian-LRPG2-import-report.json' | Out-Null
    } catch { $incompleteRejected = $true }
    if (-not $incompleteRejected -or (Test-Path -LiteralPath (Join-Path $incompleteOutputRoot 'CTR-Gasmoxian-LRPG2'))) {
        throw 'Publication must reject an incomplete staged set before creating a final directory.'
    }
    $sentinel = Join-Path $published 'preserve.txt'
    Set-Content -LiteralPath $sentinel -Value 'preserve' -Encoding ASCII
    $existingRejected = $false
    try {
        Publish-Lrpg2OutputDirectory -StagedDirectory $existingStage -OutputDirectory $temporaryRoot `
            -FinalDirectoryName 'CTR-Gasmoxian-LRPG2' -FinalBinName 'CTR-Gasmoxian-LRPG2.bin' `
            -FinalCueName 'CTR-Gasmoxian-LRPG2.cue' -FinalReportName 'CTR-Gasmoxian-LRPG2-import-report.json' | Out-Null
    } catch { $existingRejected = $true }
    if (-not $existingRejected -or (Get-Content -LiteralPath $sentinel -Raw) -ne "preserve`r`n") {
        throw 'Publication must refuse an existing version directory without overwriting its contents.'
    }
} finally {
    if (Test-Path -LiteralPath $temporaryRoot) { Remove-Item -LiteralPath $temporaryRoot -Recurse -Force }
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

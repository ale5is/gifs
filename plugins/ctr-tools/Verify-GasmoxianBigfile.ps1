[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$BigfilePath,
    [Parameter(Mandatory = $true)][string]$ManifestPath,
    [Parameter(Mandatory = $true)][string]$ReplacementManifestPath,
    [Parameter(Mandatory = $true)][string]$CtrFrameworkPath,
    [string]$StagedBigfileListPath,
    [string]$StagedBigfileDirectory,
    [switch]$VerifyOverlays
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $BigfilePath -PathType Leaf)) { throw "BIGFILE not found: $BigfilePath" }
if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) { throw "Retail manifest not found: $ManifestPath" }
if (-not (Test-Path -LiteralPath $ReplacementManifestPath -PathType Leaf)) { throw "LGP replacement manifest not found: $ReplacementManifestPath" }
if (-not (Test-Path -LiteralPath $CtrFrameworkPath -PathType Leaf)) { throw "CTRFramework.dll not found: $CtrFrameworkPath" }

$manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
$replacementManifest = Get-Content -LiteralPath $ReplacementManifestPath -Raw | ConvertFrom-Json
$entries = @($manifest.entries)
$replacements = @($replacementManifest.entries)
if ($manifest.entry_count -ne 608 -or $entries.Count -ne 608) { throw 'Retail manifest must contain exactly 608 entries.' }
if ($replacementManifest.entry_count -ne 608 -or $replacements.Count -ne 4) { throw 'LGP replacement manifest must contain four replacements in a 608-entry BIGFILE.' }

$replacementByIndex = @{}
foreach ($replacement in $replacements) {
    $index = [int]$replacement.index
    if ($index -notin @(24, 25, 32, 33)) { throw "Unexpected LGP replacement index: $index" }
    if ($replacementByIndex.ContainsKey($index)) { throw "Duplicate LGP replacement index: $index" }
    $replacementByIndex[$index] = $replacement
}
if (@($replacementByIndex.Keys).Count -ne 4) { throw 'LGP replacement manifest does not cover indices 24/25/32/33.' }

$stagedEntries = @()
if ($VerifyOverlays) {
    if (-not $StagedBigfileListPath -or -not (Test-Path -LiteralPath $StagedBigfileListPath -PathType Leaf)) { throw 'Staged BIGFILE list is required to verify rebuilt overlays.' }
    if (-not $StagedBigfileDirectory -or -not (Test-Path -LiteralPath $StagedBigfileDirectory -PathType Container)) { throw 'Staged BIGFILE directory is required to verify rebuilt overlays.' }
    $stagedEntries = @(Get-Content -LiteralPath $StagedBigfileListPath | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($stagedEntries.Count -ne 608) { throw "Staged BIGFILE list has $($stagedEntries.Count) entries; expected 608." }
}

Add-Type -Path $CtrFrameworkPath
$reader = [CTRFramework.Big.BigFileReader]::FromFile([string]$BigfilePath)
if ($reader.TotalFiles -ne 608) { throw "Rebuilt BIGFILE has $($reader.TotalFiles) entries; expected 608." }
$sha = [Security.Cryptography.SHA256]::Create()
$verifiedRetail = 0
$verifiedReplacements = 0
$verifiedOverlays = 0

for ($index = 0; $index -lt 608; $index++) {
    $entry = $reader.ReadEntry([int]$index)
    $entryName = ([string]$entry.Name).Replace('/', '\').TrimStart('\')
    $expectedName = ([string]$entries[$index].path).Replace('/', '\').TrimStart('\')

    if ($replacementByIndex.ContainsKey($index)) {
        $replacement = $replacementByIndex[$index]
        $replacementName = ([string]$replacement.path).Replace('/', '\').TrimStart('\')
        $genericName = 'file_{0:D4}.bin' -f $index
        if (-not [string]::Equals($entryName, $replacementName, [StringComparison]::OrdinalIgnoreCase) -and
            -not [string]::Equals($entryName, $genericName, [StringComparison]::OrdinalIgnoreCase)) {
            throw "LGP replacement index ${index} changed its retail path: $entryName (expected $replacementName)."
        }
        $actualHash = [BitConverter]::ToString($sha.ComputeHash([byte[]]$entry.Data)).Replace('-', '')
        if ($entry.Size -ne [long]$replacement.size -or $actualHash -ne ([string]$replacement.sha256).ToUpperInvariant()) {
            throw "LGP replacement content mismatch at BIGFILE index ${index} ($($replacement.filename))."
        }
        $verifiedReplacements++
        continue
    }

    if ($index -in @(230, 232)) {
        if ($VerifyOverlays) {
            $stagedName = ([string]$stagedEntries[$index]).Replace('/', '\').TrimStart('\')
            $genericName = 'file_{0:D4}.bin' -f $index
            if (-not [string]::Equals($entryName, $stagedName, [StringComparison]::OrdinalIgnoreCase) -and
                -not [string]::Equals($entryName, $genericName, [StringComparison]::OrdinalIgnoreCase)) {
                throw "Rebuilt overlay $index changed its BIGFILE path/order."
            }
            $stagedPath = $stagedName
            $stagedFile = Join-Path $StagedBigfileDirectory $stagedPath
            if (-not (Test-Path -LiteralPath $stagedFile -PathType Leaf)) { throw "Staged overlay file is missing: $stagedFile" }
            $actualHash = [BitConverter]::ToString($sha.ComputeHash([byte[]]$entry.Data)).Replace('-', '')
            $stagedHash = (Get-FileHash -LiteralPath $stagedFile -Algorithm SHA256).Hash
            if ($entry.Size -ne (Get-Item -LiteralPath $stagedFile).Length -or $actualHash -ne $stagedHash) {
                throw "Rebuilt overlay $index does not match the staged PS1 section output."
            }
            $baseHash = if ($entries[$index].sha256) { ([string]$entries[$index].sha256).ToUpperInvariant() } else { $null }
            $baseSize = [long]$entries[$index].size
            if ($entry.Size -eq $baseSize -and $actualHash -eq $baseHash) {
                throw "Rebuilt overlay $index did not change from the retail base; the PS1 patch was not applied."
            }
            $verifiedOverlays++
        }
        continue
    }

    if (-not [string]::Equals($entryName, $expectedName, [StringComparison]::OrdinalIgnoreCase)) {
        $genericName = 'file_{0:D4}.bin' -f $index
        if (-not [string]::Equals($entryName, $genericName, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Retail BIGFILE path/order changed at index ${index}: $entryName (expected $expectedName)."
        }
    }
    $expectedSize = [long]$entries[$index].size
    if ($entry.Size -ne $expectedSize) { throw "Retail BIGFILE entry ${index} size changed: $($entry.Size) (expected $expectedSize)." }
    $actualHash = if ($entry.Size -gt 0) { [BitConverter]::ToString($sha.ComputeHash([byte[]]$entry.Data)).Replace('-', '') } else { $null }
    $expectedHash = if ($entries[$index].sha256) { ([string]$entries[$index].sha256).ToUpperInvariant() } else { $null }
    if ($actualHash -ne $expectedHash) { throw "Retail BIGFILE entry ${index} changed: $expectedName." }
    $verifiedRetail++
}

$reader = $null
$sha.Dispose()
[GC]::Collect()
[GC]::WaitForPendingFinalizers()
if ($verifiedReplacements -ne 4) { throw "Only $verifiedReplacements LGP replacements were verified." }
if ($VerifyOverlays -and $verifiedOverlays -ne 2) { throw "Only $verifiedOverlays overlays were verified." }
Write-Output "Verified 608 BIGFILE entries: $verifiedRetail retail unchanged, $verifiedReplacements LGP replacements, $verifiedOverlays rebuilt overlays."

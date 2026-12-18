$ErrorActionPreference = 'Stop'

$scriptPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'mods\Windows\Gasmoxian\Network_PC\Start-LocalHost.ps1'
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) { throw "Local host script not found: $scriptPath" }
$source = Get-Content -LiteralPath $scriptPath -Raw

$serverStart = $source.IndexOf('$serverProcess = Start-Process')
$duckStationStart = $source.IndexOf('$duckProcess = Start-Process')
$bootMarkerRead = $source.IndexOf('ReadByte($view, 0xC00C)')
$versionRead = $source.IndexOf('ReadInt32($view, 0xC108)')
$clientStart = $source.IndexOf('$clientProcess = Start-Process')
if ($serverStart -lt 0 -or $duckStationStart -lt 0 -or $bootMarkerRead -lt 0 -or $versionRead -lt 0 -or $clientStart -lt 0) {
    throw 'The local host script is missing one of the required startup stages.'
}
if (-not ($serverStart -lt $duckStationStart -and $duckStationStart -lt $bootMarkerRead -and $bootMarkerRead -lt $versionRead -and $versionRead -lt $clientStart)) {
    throw 'Startup order must be GServer -> DuckStation -> IsBootedPS1 + Gasmoxian version -> GClient.'
}
if ($source -notmatch 'IsBootedPS1=1' -or $source -notmatch '0xC00C' -or $source -notmatch '\$expectedGasmoxianVersion = 3') {
    throw 'The host must verify OnlineCTR.IsBootedPS1 and GASMOXIAN_VER=3 in shared memory.'
}
if ($source -match '\$mappingReady') {
    throw 'The old mapping-only readiness check must not return.'
}

Write-Host 'Local host startup-order tests passed.'

$ErrorActionPreference = 'Stop'

$scriptPath = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'mods\Windows\Gasmoxian\Network_PC\Start-LocalHost.ps1'
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) { throw "Local host script not found: $scriptPath" }
$source = Get-Content -LiteralPath $scriptPath -Raw

$serverStart = $source.IndexOf('$serverProcess = Start-Process')
$duckStationStart = $source.IndexOf('$duck = Start-Process')
$mappingOpen = $source.IndexOf('OpenFileMapping(0x0004, $false, $mappingName)')
$mappingReady = $source.IndexOf('$mappingReady = $true')
$clientStart = $source.IndexOf('$client = Start-Process')
if ($serverStart -lt 0 -or $duckStationStart -lt 0 -or $mappingOpen -lt 0 -or $mappingReady -lt 0 -or $clientStart -lt 0) {
    throw 'The local host script is missing one of the required startup stages.'
}
if (-not ($serverStart -lt $duckStationStart -and $duckStationStart -lt $mappingOpen -and $mappingOpen -lt $mappingReady -and $mappingReady -lt $clientStart)) {
    throw 'Startup order must be GServer -> DuckStation -> shared mapping -> GClient.'
}
 $executableSource = $source -replace '(?m)^\s*#.*$', ''
if ($executableSource -match 'IsBootedPS1|0xC00C|0xC108|expectedGasmoxianVersion') {
    throw 'The host must not duplicate GClient PS1 boot/version readiness checks.'
}
if ($source -notmatch 'duckstation_\$\(\$duck\.Id\)') {
    throw 'The host must wait for the shared mapping belonging to the DuckStation process it launched.'
}
if (-not $source.Contains("-fastboot -- `"{0}`"")) {
    throw 'DuckStation must receive -fastboot so the PS1 BIOS splash does not delay each test boot.'
}
if ($source -notmatch '-WindowStyle Hidden.*-RedirectStandardOutput.*-RedirectStandardError') {
    throw 'GClient must run hidden and write stdout/stderr to logs so it cannot steal DuckStation focus.'
}
if (-not $source.Contains('[ValidateSet(1, 2)]') -or
    $source -notmatch "'Player1', 'Player2'" -or
    $source -notmatch "'--duckstation-pid'") {
    throw 'The local host must support two independently mapped GClient/DuckStation pairs.'
}

Write-Host 'Local host startup-order tests passed.'

$ErrorActionPreference = 'Stop'
$networkRoot = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'mods\Windows\Gasmoxian\Network_PC'
$startPath = Join-Path $networkRoot 'Start-LocalHost.ps1'
$installPath = Join-Path $networkRoot 'Install-GasmoxianFirewallRule.ps1'
foreach ($path in @($startPath, $installPath)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Firewall source file missing: $path" }
}
$start = Get-Content -LiteralPath $startPath -Raw
$install = Get-Content -LiteralPath $installPath -Raw
$ensureCall = [regex]::Match($start, '(?m)^    Ensure-GasmoxianPrivateFirewallRule\s*$')
if (-not $ensureCall.Success -or
    $start -notmatch 'MessageBoxButtons\]::YesNo' -or
    $start -notmatch '-Verb RunAs' -or
    $ensureCall.Index -gt $start.IndexOf('$serverProcess = Start-Process')) {
    throw 'The host must ask before elevation and configure the firewall before GServer starts.'
}
if ($install -notmatch '\-Profile Private' -or $install -notmatch '\-Direction Inbound' -or
    $install -notmatch '\-Protocol UDP' -or $install -notmatch '\-LocalPort \$Port' -or
    $install -notmatch '\-Program \$resolvedProgram' -or $install -match '\-Profile\s+Any|\-RemoteAddress\s+Any') {
    throw 'Firewall rule must be scoped to GServer.exe, UDP configured port, inbound, Private profile only.'
}
if ($install -notmatch 'PersistentStore' -or $install -notmatch 'Administrator' -or
    $install -notmatch 'Remove-NetFirewallRule') {
    throw 'Firewall installer must persist the verified rule and require elevation.'
}
Write-Host 'Gasmoxian private firewall rule source tests passed.'

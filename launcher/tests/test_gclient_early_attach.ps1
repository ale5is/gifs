$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$sourcePath = Join-Path $projectRoot 'mods\Windows\Gasmoxian\Network_PC\GClient\GASMOX_CLIENT.cpp'
$source = Get-Content -LiteralPath $sourcePath -Raw
$frameStall = [regex]::Match($source, '(?s)void\s+FrameStall\s*\(\s*\)\s*\{(?<body>.*?)\n\}')
if (-not $frameStall.Success) {
    throw 'GClient FrameStall function was not found.'
}
$body = $frameStall.Groups['body'].Value
foreach ($required in @('octr->CurrState <= LAUNCH_PICK_SERVER', 'octr->IsBootedPS1 != 0', 'octr->ver_psx == GASMOXIAN_VER')) {
    if ($body -notmatch [regex]::Escape($required)) {
        throw "GClient early-attach wake condition is missing: $required"
    }
}
Write-Host 'GClient early-attach wake tests passed.'

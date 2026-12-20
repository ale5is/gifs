$ErrorActionPreference = 'Stop'

$builderPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Build-GasmoxianBackup.ps1'
$builder = Get-Content -LiteralPath $builderPath -Raw
$ensurePython = [regex]::Match($builder, '(?s)function Ensure-Python\s*\{(?<body>.*?)\n\}')
$ensureDumps = [regex]::Match($builder, '(?s)function Ensure-Pydumpsxiso\s*\([^)]*\)\s*\{(?<body>.*?)\n\}')
$configure = [regex]::Match($builder, '(?s)function Configure-Mkpsxiso\([^)]*\)\s*\{(?<body>.*?)\n\}')
if (-not $ensurePython.Success -or -not $ensureDumps.Success -or -not $configure.Success) {
    throw 'The ISO builder is missing its Python dependency or mkpsxiso configuration functions.'
}
if ($ensurePython.Groups['body'].Value -match 'pymkpsxiso') {
    throw 'The Python runtime must not import or install the crashing pymkpsxiso 0.3.0 wrapper.'
}
if ($ensureDumps.Groups['body'].Value -match 'pip install|import pymkpsxiso') {
    throw 'The ISO builder must extract only the pydumpsxiso extension and DLL, not install or import the crashing wrapper.'
}
foreach ($required in @('Invoke-PythonLogged', 'pymkpsxiso==0.3.0', '--only-binary=:all:', '--no-deps', 'pydumpsxiso', 'endswith(".dll")', 'endswith(".pyd")')) {
    if ($ensureDumps.Groups['body'].Value -notmatch [regex]::Escape($required)) {
        throw "The standalone pydumpsxiso bootstrap is missing: $required"
    }
}
foreach ($required in @(
    'mkpsxiso-2.30-win64.zip',
    '7D3963CD322DF365766CEE1DBC3E405EA103BBE4E11C0DB86C9688B32F5A1017',
    'PAVO_MKPSXISO_EXE',
    'subprocess.run',
    'cwd=str(ISO_PATH)',
    '"-o", str(build_bin)',
    '"-c", str(build_cue)'
)) {
    if ($builder -notmatch [regex]::Escape($required)) {
        throw "The ISO builder is missing the mkpsxiso v2.30 integration: $required"
    }
}
if ($configure.Groups['body'].Value -notmatch 'pymkpsxiso\.run' -or $configure.Groups['body'].Value -notmatch 'source\.Replace\(\$oldCall, \$newCall\)') {
    throw 'The runtime toolchain patch must replace the pymkpsxiso call with the verified official executable.'
}
Write-Host 'mkpsxiso v2.30 toolchain tests passed.'

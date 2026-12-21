[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ProgramPath,

    [ValidateRange(1, 65535)]
    [int]$Port = 64001
)

$ErrorActionPreference = 'Stop'
$ruleName = 'PavoGasmoxian-GServer-Private-UDP'
$resolvedProgram = (Resolve-Path -LiteralPath $ProgramPath -ErrorAction Stop).Path
if ([IO.Path]::GetFileName($resolvedProgram) -ne 'GServer.exe') {
    throw 'La regla solo puede instalarse para GServer.exe.'
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Este instalador debe ejecutarse elevado por la confirmación UAC de Windows.'
}

$existing = Get-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName -ErrorAction SilentlyContinue
if ($existing) {
    $application = Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $existing
    $portFilter = Get-NetFirewallPortFilter -AssociatedNetFirewallRule $existing
    $sameProgram = $application.Program -and [string]::Equals([IO.Path]::GetFullPath([string]$application.Program), [IO.Path]::GetFullPath($resolvedProgram), [StringComparison]::OrdinalIgnoreCase)
    $samePort = $portFilter.Protocol -eq 'UDP' -and [string]$portFilter.LocalPort -eq [string]$Port
    if ($existing.Enabled -eq 'True' -and $existing.Direction -eq 'Inbound' -and $existing.Action -eq 'Allow' -and
        $existing.Profile -eq 'Private' -and $sameProgram -and $samePort) {
        exit 0
    }
    throw "La regla $ruleName ya existe con parámetros distintos; no se sobrescribió."
}

New-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName -DisplayName 'CTR Gasmoxian - GServer (red privada)' `
    -Description 'Permite conexiones LAN entrantes solo a GServer.exe por el puerto UDP configurado y solo en redes privadas.' `
    -Direction Inbound -Program $resolvedProgram -Protocol UDP -LocalPort $Port -Profile Private `
    -Action Allow -Enabled True -EdgeTraversalPolicy Block | Out-Null

$created = Get-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName -ErrorAction Stop
$createdApplication = Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $created
$createdPort = Get-NetFirewallPortFilter -AssociatedNetFirewallRule $created
if ($created.Profile -ne 'Private' -or $created.Direction -ne 'Inbound' -or $created.Action -ne 'Allow' -or
    $createdApplication.Program -ne $resolvedProgram -or $createdPort.Protocol -ne 'UDP' -or
    [string]$createdPort.LocalPort -ne [string]$Port) {
    Remove-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName -ErrorAction SilentlyContinue
    throw 'La regla creada no superó la verificación; se eliminó.'
}

#Requires -Version 5.1
param(
    [string]$PackageRoot,
    [string]$TargetRoot,
    [ValidateSet('Install', 'Uninstall')][string]$Action = 'Install',
    [ValidateSet('Full', 'PluginOnly')][string]$Mode = 'PluginOnly',
    [switch]$FailModuleCopy
)
$ErrorActionPreference = 'Stop'
# The fixture is not a running TC installation. Model an empty process list
# without closing or interacting with any real application on this machine.
function Get-Process { param($Name, $ErrorAction) }
if ($FailModuleCopy) {
    function Copy-Item {
        param($LiteralPath, $Path, $Destination, [switch]$Force, [switch]$Recurse, $ErrorAction)
        Microsoft.PowerShell.Management\Copy-Item @PSBoundParameters
        if ($LiteralPath -eq (Join-Path $PackageRoot 'payload\TCUNCGuard\TCUNCGuard.dll64')) {
            throw 'Injected copy failure after replacing the destination module.'
        }
    }
}
if ($Action -eq 'Install') {
    & (Join-Path $PackageRoot 'Install_TCUNCGuard.ps1') -TotalCommanderPath $TargetRoot `
        -IniPath (Join-Path $TargetRoot 'wincmd.ini') -Mode $Mode -NoElevation -Quiet -TargetAccount 'TestAccount'
} else {
    & (Join-Path $PackageRoot 'Uninstall_TCUNCGuard.ps1') -TotalCommanderPath $TargetRoot -NoElevation -Quiet
}
exit $LASTEXITCODE

#Requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$PackageRoot)
$ErrorActionPreference = 'Stop'
$PackageRoot = (Resolve-Path -LiteralPath $PackageRoot).ProviderPath
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('TCUNCGuard-install-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null
$failures = 0
function Require([bool]$Value, [string]$Message) { if (-not $Value) { throw $Message } }
function Run-Fixture([string]$Directory, [string]$Action, [string]$Mode, [bool]$FailCopy) {
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
        (Join-Path $PSScriptRoot 'installer_fixture_runner.ps1'),
        '-PackageRoot', $PackageRoot, '-TargetRoot', $Directory, '-Action', $Action, '-Mode', $Mode)
    if ($FailCopy) { $arguments += '-FailModuleCopy' }
    $output = & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" @arguments 2>&1
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = ($output -join [Environment]::NewLine) }
}
foreach ($mode in @('PluginOnly', 'Full')) {
    try {
        $directory = Join-Path $testRoot $mode
        $autorun = Join-Path $directory 'Plugins\wdx\Autorun'
        New-Item -ItemType Directory -Path (Join-Path $autorun 'Plugins') -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $directory 'TOTALCMD64.EXE'), 'Synthetic executable marker')
        [IO.File]::WriteAllText((Join-Path $autorun 'Autorun.wdx64'), 'Synthetic existing Autorun marker')
        $ini = Join-Path $directory 'wincmd.ini'
        $cfg = Join-Path $autorun 'autorun.cfg'
        $module = Join-Path $autorun 'Plugins\TCUNCGuard.dll64'
        [IO.File]::WriteAllText($ini, "[Searches]`r`nAutorun_SearchFor=*.txt`r`n", [Text.Encoding]::Unicode)
        $originalCfg = "# Keep TCUNCGuard.dll note`r`nPragma AutorunFinalizeSection"
        [IO.File]::WriteAllText($cfg, $originalCfg, [Text.Encoding]::Unicode)
        [IO.File]::WriteAllText($module, 'Previous module fixture')
        $iniHash = (Get-FileHash $ini).Hash
        $cfgHash = (Get-FileHash $cfg).Hash
        $moduleHash = (Get-FileHash $module).Hash
        $result = Run-Fixture $directory 'Install' $mode $true
        Require ($result.Code -ne 0) 'Injected failure returned success'
        Require ($result.Text.Contains('Injected copy failure')) 'Specific failure reason was not reported'
        Require ((Get-FileHash $ini).Hash -eq $iniHash) 'INI was not rolled back'
        Require ((Get-FileHash $cfg).Hash -eq $cfgHash) 'Autorun configuration was not rolled back'
        Require ((Get-FileHash $module).Hash -eq $moduleHash) 'Previous module was not rolled back'
        $result = Run-Fixture $directory 'Install' $mode $false
        Require ($result.Code -eq 0) "Installation failed: $($result.Text)"
        Require ((Get-FileHash $module).Hash -eq (Get-FileHash (Join-Path $PackageRoot 'payload\TCUNCGuard\TCUNCGuard.dll64')).Hash) 'Installed DLL differs from package'
        $cfgHash = (Get-FileHash $cfg).Hash
        $result = Run-Fixture $directory 'Install' $mode $false
        Require ($result.Code -eq 0) 'Repeated install failed'
        Require ((Get-FileHash $cfg).Hash -eq $cfgHash) 'Repeated installation changed autorun.cfg'
        $result = Run-Fixture $directory 'Uninstall' $mode $false
        Require ($result.Code -eq 0) "Uninstall failed: $($result.Text)"
        Require (-not (Test-Path -LiteralPath $module)) 'Module remains after uninstall'
        Require (Test-Path -LiteralPath (Join-Path $autorun 'Autorun.wdx64')) 'External Autorun was removed'
        Require ([IO.File]::ReadAllText($cfg).Contains('# Keep TCUNCGuard.dll note')) 'Uninstall removed unrelated comment'
        Write-Host "PASS ${mode}: rollback, install, repeat install, uninstall"
    } catch { $failures++; Write-Host "FAIL ${mode}: $($_.Exception.Message)" }
}
Write-Host "Package integration tests: ${failures} failure(s)."
if ((Split-Path -Parent $testRoot) -eq ([IO.Path]::GetTempPath()).TrimEnd('\')) {
    Remove-Item -LiteralPath $testRoot -Recurse -Force
}
if ($failures) { exit 1 }

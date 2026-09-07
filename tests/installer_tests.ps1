#Requires -Version 5.1
param([string]$SourceRoot = (Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference = 'Stop'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('TCUNCGuard-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null
$failures = 0
function Assert-Test([string]$Name, [scriptblock]$Test) {
    try { & $Test; Write-Host "PASS ${Name}" }
    catch { $script:failures++; Write-Host "FAIL ${Name}: $($_.Exception.Message)" }
}
function Assert-True([bool]$Value, [string]$Message) {
    if (-not $Value) { throw $Message }
}
# Import only function definitions, never run an installation on the host.
$tokens = $null; $parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $SourceRoot 'installer\Install_TCUNCGuard.ps1'), [ref]$tokens, [ref]$parseErrors)
if (@($parseErrors).Count) { throw 'Installer parse failed' }
foreach ($definition in @($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] })) {
    . ([scriptblock]::Create($definition.Extent.Text))
}
Assert-Test 'Finalize directive at EOF remains a separate command' {
    $path = Join-Path $testRoot 'eof.cfg'
    [IO.File]::WriteAllText($path, 'Pragma AutorunFinalizeSection', [Text.Encoding]::Unicode)
    Ensure-AutorunConfig $path
    $text = [IO.File]::ReadAllText($path)
    Assert-True ($text -match 'AutorunFinalizeSection\r?\nTCUNCGuardStop') 'Stop command was joined to the pragma'
}
Assert-Test 'Unrelated commands and comments survive config update' {
    $path = Join-Path $testRoot 'unrelated.cfg'
    $text = "# TCUNCGuardStop documentation`r`nSet note TCUNCGuard.dll`r`n# Pragma AutorunFinalizeSection`r`n"
    [IO.File]::WriteAllText($path, $text, [Text.Encoding]::Unicode)
    Ensure-AutorunConfig $path
    $updated = [IO.File]::ReadAllText($path)
    Assert-True ($updated.StartsWith($text)) 'Unrelated lines were removed or used as an active pragma'
}
Assert-Test 'Existing user search is preserved' {
    $path = Join-Path $testRoot 'search.ini'
    [IO.File]::WriteAllText($path, "[Searches]`r`nAutorun_SearchFor=*.txt`r`nAutorun_plugin=tc.size > 5`r`n", [Text.Encoding]::Unicode)
    Ensure-AutorunRegistration $path
    Assert-True ([IO.File]::ReadAllText($path).Contains('Autorun_SearchFor=*.txt')) 'User search was overwritten'
}
Assert-Test 'Plugin and color metadata are preserved above index 200' {
    $path = Join-Path $testRoot 'metadata.ini'
    $text = "[ContentPlugins]`r`n0=example.wdx`r`n0_custom=value`r`n201=tail.wdx`r`n[Colors]`r`nColorFilter1=*.txt`r`nColorFilter1Color=123`r`nColorFilter1ColorDark=456`r`nColorFilter201=*.log`r`n"
    [IO.File]::WriteAllText($path, $text, [Text.Encoding]::Unicode)
    Ensure-AutorunRegistration $path
    $updated = [IO.File]::ReadAllText($path)
    Assert-True ($updated.Contains('1_custom=value')) 'Plugin metadata did not follow its plugin'
    Assert-True ($updated -notmatch '(?im)^0_custom=') 'Old metadata key was not deleted'
    Assert-True ($updated.Contains('202=tail.wdx')) 'High-index plugin was not shifted'
    Assert-True ($updated.Contains('ColorFilter2ColorDark=456')) 'Dark color did not follow its filter'
    Assert-True ($updated -notmatch '(?im)^ColorFilter1ColorDark=') 'Old dark-color key was not deleted'
    Assert-True ($updated.Contains('ColorFilter3=*.log')) 'High-index filter was lost or reordered'
}
Assert-Test 'Second installation does not rewrite identical files' {
    $path = Join-Path $testRoot 'repeat.cfg'
    Ensure-AutorunConfig $path
    $before = [IO.File]::ReadAllText($path)
    Ensure-AutorunConfig $path
    Assert-True ([IO.File]::ReadAllText($path) -ceq $before) 'Repeated install changed configuration'
}
Assert-Test 'Owned autoload filter stays first without duplicates' {
    $path = Join-Path $testRoot 'reorder.ini'
    [IO.File]::WriteAllText($path, "[Colors]`r`nColorFilter1=*.*`r`nColorFilter1Color=42`r`nColorFilter2=>TCUNCGuard_Autorun`r`n", [Text.Encoding]::Unicode)
    Ensure-AutorunRegistration $path
    Ensure-AutorunRegistration $path
    $text = [IO.File]::ReadAllText($path)
    Assert-True ($text.Contains('ColorFilter1=>TCUNCGuard_Autorun')) 'Autoload was shadowed by another filter'
    Assert-True ($text.Contains('ColorFilter2=*.*')) 'User filter was not preserved'
    Assert-True (([regex]::Matches($text, '>TCUNCGuard_Autorun')).Count -eq 1) 'Duplicate autoload filter'
    Assert-True (([regex]::Matches($text, '(?im)^\d+=.*Autorun.wdx')).Count -eq 1) 'Duplicate Autorun plugin'
}
Assert-Test 'Redirected sections fail before any configuration changes' {
    $path = Join-Path $testRoot 'redirect.ini'
    $text = "[Searches]`r`nRedirectSection=searches.ini`r`n"
    [IO.File]::WriteAllText($path, $text, [Text.Encoding]::Unicode)
    $rejected = $false
    try { Ensure-AutorunRegistration $path } catch { $rejected = $_.Exception.Message -match 'RedirectSection' }
    Assert-True $rejected 'Unsupported redirection silently succeeded'
    Assert-True ([IO.File]::ReadAllText($path) -ceq $text) 'Configuration changed before redirection was checked'
}
Assert-Test 'Provider-qualified directories produce native paths' {
    $directory = Join-Path $testRoot 'application'
    New-Item -ItemType Directory -Path $directory | Out-Null
    [IO.File]::WriteAllText((Join-Path $directory 'TOTALCMD64.EXE'), '')
    $resolved = Resolve-TotalCommanderDirectory ('Microsoft.PowerShell.Core\FileSystem::' + $directory)
    Assert-True ($resolved -eq $directory) 'Directory still contains a PowerShell provider prefix'
}
Write-Host "Installer tests: ${failures} failure(s)."
# Delete only the generated test directory, never the supplied source root.
if ((Split-Path -Parent $testRoot) -eq ([IO.Path]::GetTempPath()).TrimEnd('\')) {
    Remove-Item -LiteralPath $testRoot -Recurse -Force
}
if ($failures) { exit 1 }

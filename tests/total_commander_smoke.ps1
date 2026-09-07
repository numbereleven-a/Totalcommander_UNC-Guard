#Requires -Version 5.1
param(
    [Parameter(Mandatory=$true)][string]$TotalCommanderExe,
    [Parameter(Mandatory=$true)][string]$AutorunDirectory,
    [Parameter(Mandatory=$true)][string]$ModulePath
)
$ErrorActionPreference = 'Stop'
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('TCUNCGuard-smoke-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null
$testProcess = $null
try {
    Copy-Item -LiteralPath (Join-Path $AutorunDirectory 'Autorun.wdx64') -Destination $testRoot
    Copy-Item -LiteralPath (Join-Path $AutorunDirectory 'Autorun.wdx') -Destination $testRoot
    Copy-Item -LiteralPath $ModulePath -Destination (Join-Path $testRoot 'TCUNCGuard.dll64')
    $ini = Join-Path $testRoot 'wincmd.ini'
    $cfg = Join-Path $testRoot 'autorun.cfg'
    $content = @"
[Configuration]
UseIniInProgramDir=0
[ContentPlugins]
0=$testRoot\Autorun.wdx
[Searches]
TCUNCGuard_Autorun_SearchFor=
TCUNCGuard_Autorun_SearchIn=
TCUNCGuard_Autorun_SearchText=
TCUNCGuard_Autorun_SearchFlags=0|000002000020|||||||||0000|||
TCUNCGuard_Autorun_plugin="autorun.Autorun" = 1
[Colors]
ColorFilter1=>TCUNCGuard_Autorun
ColorFilter1Color=0
"@
    [IO.File]::WriteAllText($ini, $content, [Text.Encoding]::Unicode)
    [IO.File]::WriteAllText($cfg, "LoadLibrary `"${testRoot}\TCUNCGuard.dll`"`r`nPragma AutorunFinalizeSection`r`nTCUNCGuardStop`r`n", [Text.Encoding]::Unicode)
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class TCUNCGuardSmoke {
    private delegate bool WindowCallback(IntPtr window, IntPtr param);
    [DllImport("user32.dll")] private static extern bool EnumWindows(WindowCallback callback, IntPtr param);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr window, StringBuilder name, int count);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr GetProp(IntPtr window, string name);
    public static bool IsActive(uint processId) {
        bool active = false;
        EnumWindows(delegate(IntPtr window, IntPtr unused) {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner == processId) {
                StringBuilder name = new StringBuilder(64);
                GetClassName(window, name, 64);
                if (name.ToString() == "TTOTAL_CMD" && GetProp(window, "TCUNCGuard.Active") != IntPtr.Zero)
                    active = true;
            }
            return true;
        }, IntPtr.Zero);
        return active;
    }
}
'@
    $arguments = @('/N', ('/I="{0}"' -f $ini), ('/F="{0}"' -f (Join-Path $testRoot 'ftp.ini')),
        ('"{0}"' -f $testRoot), ('"{0}"' -f $testRoot))
    $testProcess = Start-Process -FilePath $TotalCommanderExe -ArgumentList $arguments -WindowStyle Hidden -PassThru
    $active = $false
    for ($attempt = 0; $attempt -lt 40; $attempt++) {
        Start-Sleep -Milliseconds 250
        $testProcess.Refresh()
        if ($testProcess.HasExited) { throw 'Test Total Commander process exited before plugin activation' }
        if ([TCUNCGuardSmoke]::IsActive([uint32]$testProcess.Id)) { $active = $true; break }
    }
    if (-not $active) { throw 'TCUNCGuard did not become active in the isolated Total Commander process' }
    $modules = @((Get-Process -Id $testProcess.Id).Modules | Where-Object { $_.ModuleName -in @('Autorun.wdx64', 'TCUNCGuard.dll64') })
    if ($modules.Count -ne 2) { throw 'Both expected modules were not found' }
    $loadedGuard = $modules | Where-Object ModuleName -eq 'TCUNCGuard.dll64'
    if ((Get-FileHash -LiteralPath $loadedGuard.FileName).Hash -ne (Get-FileHash -LiteralPath $ModulePath).Hash) {
        throw 'Total Commander loaded a different module than the tested build'
    }
    Write-Host 'PASS: real Total Commander loaded Autorun and the exact release DLL; TCUNCGuard.Active=1.'
} finally {
    # Close only the process created by this test. Existing TC processes are untouched.
    if ($testProcess -and -not $testProcess.HasExited) {
        [void]$testProcess.CloseMainWindow()
        if (-not $testProcess.WaitForExit(5000)) {
            Stop-Process -Id $testProcess.Id -Force
            if (-not $testProcess.WaitForExit(5000)) { throw 'Test process did not exit; fixture files were retained.' }
        }
    }
    if ((Split-Path -Parent $testRoot) -eq ([IO.Path]::GetTempPath()).TrimEnd('\')) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}

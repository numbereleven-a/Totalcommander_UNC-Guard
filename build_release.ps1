#Requires -Version 5.1
param([string]$CMake = 'cmake', [string]$CTest = 'ctest')
$ErrorActionPreference = 'Stop'
$source = $PSScriptRoot
$build = Join-Path $source 'build'
$match = [regex]::Match([IO.File]::ReadAllText((Join-Path $source 'CMakeLists.txt')), 'project\(TCUNCGuard VERSION (\d+\.\d+\.\d+) ')
if (-not $match.Success) { throw 'A three-component project version was not found.' }
$version = $match.Groups[1].Value
$artifacts = Join-Path $source 'artifacts'
$destination = Join-Path $artifacts "TCUNCGuard-${version}-x64"
$archive = "${destination}.zip"
$stage = Join-Path $build ('package-' + $version + '-' + [guid]::NewGuid().ToString('N'))
$temporaryArchive = "${stage}.zip"
if ((Test-Path -LiteralPath $destination) -or (Test-Path -LiteralPath $archive)) {
    throw "Artifact version ${version} already exists. Choose a new version or preserve the existing artifacts elsewhere."
}
& $CMake -S $source -B $build -A x64
if ($LASTEXITCODE) { throw 'CMake configuration failed.' }
& $CMake --build $build --config Release --clean-first
if ($LASTEXITCODE) { throw 'Release build failed.' }
& $CTest --test-dir $build -C Release --output-on-failure
if ($LASTEXITCODE) { throw 'Release tests failed.' }
$dll = Join-Path $build 'src\Release\TCUNCGuard.dll64'
if ((Get-Item -LiteralPath $dll).VersionInfo.FileVersion -ne $version) {
    throw 'The DLL file version did not match the project version.'
}
New-Item -ItemType Directory -Path (Join-Path $stage 'payload\TCUNCGuard') -Force | Out-Null
foreach ($name in @('README.md', 'README.ru.md', 'CHANGELOG.md', 'LICENSE')) {
    Copy-Item -LiteralPath (Join-Path $source $name) -Destination (Join-Path $stage $name)
}
foreach ($name in @('Install_TCUNCGuard.cmd', 'Install_TCUNCGuard.ps1', 'Uninstall_TCUNCGuard.cmd', 'Uninstall_TCUNCGuard.ps1')) {
    Copy-Item -LiteralPath (Join-Path $source "installer\${name}") -Destination (Join-Path $stage $name)
}
Copy-Item -LiteralPath $dll -Destination (Join-Path $stage 'payload\TCUNCGuard\TCUNCGuard.dll64')
& "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass `
    -File (Join-Path $source 'tests\installer_integration_tests.ps1') -PackageRoot $stage
if ($LASTEXITCODE) { throw 'Package integration tests failed. No release archive was created.' }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$createdZip = [IO.Compression.ZipFile]::Open($temporaryArchive, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in @(Get-ChildItem -LiteralPath $stage -Recurse -File)) {
        $entry = $file.FullName.Substring($stage.Length + 1).Replace('\', '/')
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($createdZip, $file.FullName, $entry,
            [IO.Compression.CompressionLevel]::Optimal)
    }
} finally { $createdZip.Dispose() }
$zip = [IO.Compression.ZipFile]::OpenRead($temporaryArchive)
try {
    $expected = @('README.md', 'README.ru.md', 'CHANGELOG.md', 'LICENSE', 'Install_TCUNCGuard.cmd',
        'Install_TCUNCGuard.ps1', 'Uninstall_TCUNCGuard.cmd', 'Uninstall_TCUNCGuard.ps1', 'payload/TCUNCGuard/TCUNCGuard.dll64')
    if (@(Compare-Object $expected @($zip.Entries.FullName)).Count) { throw 'Unexpected files in the release ZIP.' }
} finally { $zip.Dispose() }
New-Item -ItemType Directory -Path $artifacts -Force | Out-Null
Move-Item -LiteralPath $stage -Destination $destination
Move-Item -LiteralPath $temporaryArchive -Destination $archive
Write-Host "Release ${version} built and tested."
Write-Host "Archive: $archive"
Write-Host "SHA256: $((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash)"

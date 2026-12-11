# TCUNCGuard

[Русская версия](README.ru.md)

TCUNCGuard 0.2.1 is an experimental Windows x64 module for the external
Autorun WDX plugin for Total Commander. Before the path bar processes Enter,
it replaces a Cyrillic `с` when it is used as a drive letter or as the drive
letter of an administrative UNC share.

```text
с:\Windows          -> c:\Windows
С:                  -> C:
\\server\с$          -> \\server\c$
\\server\С$\Windows -> \\server\C$\Windows
```

Only the path prefix and the exact two-character administrative share name are
eligible for replacement. Other path components are left unchanged. The
module does not perform network requests or save entered paths.

## Requirements

- Total Commander x64 on Windows
- Windows PowerShell 5.1 or later for the installer

The installer can download the external [Autorun WDX plugin](https://totalcmd.net/plugring/autorun.html)
automatically. Autorun is not bundled in this repository or the release
archive.

## Build

Visual Studio 2022 and CMake:

```powershell
cmake -S . -B build -A x64
cmake --build build --config Release
ctest --test-dir build -C Release --output-on-failure
```

The resulting module has the name `TCUNCGuard.dll64`.

`build_release.ps1` performs a clean Release build, runs the automated tests,
checks the DLL version, tests package installation and rollback, and creates
`artifacts/TCUNCGuard-<version>-x64.zip`. Existing artifacts are never overwritten.
Pass `-CMake` and `-CTest` if these programs are not available on PATH.
The optional `tests/total_commander_smoke.ps1` checks loading in an isolated
Total Commander process using explicit executable, Autorun, and module paths.

## Installation

1. Close all Total Commander processes.
2. Extract the release archive.
3. Run `Install_TCUNCGuard.cmd`.
4. Choose one of the two modes:
   - **Full** — download/install Autorun and install TCUNCGuard.
   - **Plugin only** — use an already installed Autorun and install TCUNCGuard.

The installer checks the registry, Windows application paths, and `totalcmd`
folders in the root of every file-system drive. If Total Commander still cannot
be detected, enter either its folder or the full path to `TOTALCMD64.EXE`.
When `Wincmd.ini` exists beside `TOTALCMD64.EXE`, that portable/shared
configuration takes precedence over a profile copy in `%APPDATA%`.

On a multi-user computer, run the installer once under each Windows account.
The Autorun files and `Wincmd.ini` may be shared or separate for each account.
The installer selects the configuration before requesting
administrator privileges. On failure it reports the exact stage, reason,
account, Total Commander path, and `Wincmd.ini` path that were detected.
Redirected Windows profiles and `Wincmd.ini` files on UNC network shares are
supported; PowerShell provider-qualified paths are converted to native paths
before the Total Commander configuration is updated.

In Full mode the installer tries the official download endpoint first, then the
direct source and a mirror if the previous attempt fails. It verifies that the
download contains `Autorun.wdx64` before installing it.

The installer copies the module to Autorun's `Plugins` directory, registers
Autorun in the active `Wincmd.ini`, creates the required saved plugin search
and autoload color rule, backs up the modified files, and adds the following
commands to `autorun.cfg`:

```text
LoadLibrary "%COMMANDER_PATH%\Plugins\wdx\Autorun\Plugins\TCUNCGuard.dll"

Pragma AutorunFinalizeSection
TCUNCGuardStop
```

The `TCUNCGuardStop` command is registered after Autorun finalization and is
used to stop the worker thread cleanly when Autorun unloads.

To uninstall, close Total Commander and run
`Uninstall_TCUNCGuard.cmd`. The uninstaller removes only the
TCUNCGuard commands and module; the external Autorun installation is preserved.

## Limitations

- Windows x64 and the standard editable Total Commander path bar are supported.
- Correction is performed when Enter is pressed; it does not rewrite text
  continuously while it is being typed.
- Custom Total Commander builds or future UI changes may require compatibility
  updates.
- Shortcuts with an explicit `/i=` setting may use a different INI from automatic
  detection. In that case pass `-IniPath` to `Install_TCUNCGuard.ps1` using the
  configuration path shown in Total Commander's About dialog.
- INI sections using `RedirectSection` are detected before registration and
  reported as unsupported; the installer does not silently update an inactive section.

## License

TCUNCGuard is distributed under the [MIT License](LICENSE). The separately
distributed Autorun plugin is governed by its own terms.

## ☕ Support development

If you find this project useful, you can support its continued development.

- **Boosty** — [boosty.to/numbereleven](https://boosty.to/numbereleven)
- **Telegram Wallet** — USDT on the TON network

![TON wallet QR code](.github/assets/TON.png)

~~~
UQCPR4mSZ_FgQ54Ng-0pHg8ZuBA3OtPQFccw9CKCyFGWBPFU
~~~

Thank you for your support!

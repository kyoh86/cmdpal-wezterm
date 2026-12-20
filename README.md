# WezTerm for Command Palette

[![Windows](https://github.com/kyoh86/cmdpal-wezterm/actions/workflows/windows.yml/badge.svg)](https://github.com/kyoh86/cmdpal-wezterm/actions/workflows/windows.yml)

Open a [WezTerm](https://wezterm.org/) profile from [PowerToys Command Palette](https://learn.microsoft.com/windows/powertoys/command-palette/overview) on Windows x64 and ARM64.

## Install

1. Install [WezTerm](https://wezterm.org/install/windows.html) and [PowerToys](https://learn.microsoft.com/windows/powertoys/install). Enable Command Palette in PowerToys.
2. Install [WezTerm for Command Palette from the Microsoft Store](https://apps.microsoft.com/detail/9NL11V3Z70FZ).
3. Open Command Palette, search for **WezTerm profiles** and press **Enter**.

Filter the list by name and press **Enter** to open a profile in a new window. Choose **Open in a new tab** from the item's actions to reuse the active WezTerm window when available.

![WezTerm profiles in PowerToys Command Palette](docs/profiles.png)

## Where profiles come from

The extension runs the installed `wezterm.exe` to evaluate your local Lua configuration when Command Palette requests the list. It preserves the order of `launch_menu` and passes named domains, `args` and `cwd` to `wezterm-gui.exe start` as separate arguments.

```lua
local wezterm = require("wezterm")
local config = wezterm.config_builder()
config.wsl_domains = { { name = "WSL:Ubuntu", distribution = "Ubuntu" } }
config.launch_menu = {
  { label = "Ubuntu", domain = { DomainName = "WSL:Ubuntu" } },
  { label = "PowerShell", domain = { DomainName = "local" }, args = { "pwsh.exe" } },
}
return config
```

* With an empty menu, the extension lists explicitly configured WSL, exec, SSH, Unix and TLS domains. If none are defined, it offers the default shell.
* Install WezTerm under `%ProgramFiles%\WezTerm` or put both executables in the same directory on `PATH`.
* Config lookup checks `WEZTERM_CONFIG_FILE`, `wezterm.lua` next to the executable, `%XDG_CONFIG_HOME%\wezterm\wezterm.lua`, `%USERPROFILE%\.config\wezterm\wezterm.lua`, then `%USERPROFILE%\.wezterm.lua`. Use absolute paths for environment overrides.
* Use trusted configuration files. Listing profiles runs Lua in a separate WezTerm process. Code that depends on the current GUI or pane may behave differently. An unspecified or current-pane domain uses the CLI default. Use the built-in WezTerm launcher for numeric domain IDs or per-entry environment overrides.

## Build and test

Use Windows x64 with the .NET 10 SDK and Windows PowerShell 5.1. NuGet supplies the Windows packaging tools. The MSIX includes the .NET runtime.

```powershell
dotnet run --project tests/Tests.csproj -c Release
.\build.ps1 -TestSign
.\tests\activation.ps1 -Package (Get-Item .\artifacts\*-test.msix).FullName
```

Run the activation check on a machine without an installed copy of this extension. It unpacks the MSIX, starts its COM server and activates the manifest class without installing the package. The build checks the test signature and signer, saves the public certificate beside the MSIX, and discards the private key. It leaves Windows trust settings unchanged. A new test certificate is generated each time. These packages are for local verification only.

Optional tests with WezTerm installed on the same machine

```powershell
# Exercise a temporary configuration and read your actual list through the provider.
dotnet run --project tests/Tests.csproj -c Release -- --wezterm --profiles
# Open a short-lived window and check the selected domain and working directory.
dotnet run --project tests/Tests.csproj -c Release -- --launch
```

## Distribution

For maintainers, see Microsoft's [Command Palette publishing guide](https://learn.microsoft.com/windows/powertoys/command-palette/publish-extension) and [MSIX signing overview](https://learn.microsoft.com/windows/msix/package/signing-package-overview).

For Microsoft Store distribution, reserve the app name in Partner Center and use the assigned package identity. Confirm the display names and increment the manifest version for updates. The Store build creates one unsigned `.msixbundle` containing x64 and ARM64 packages. The Store signs the package during publication. Local test builds target x64.

```powershell
.\build.ps1 -StoreIdentityName $name -StorePublisher $publisher -StorePublisherDisplayName $displayName
```

For direct distribution, use a trusted code-signing certificate with a private key in the current user's Personal certificate store. The script sets the package publisher from the certificate, timestamps the signature and verifies it with SignTool.

```powershell
.\build.ps1 -CertificateThumbprint $thumbprint
```

All packages are written to `artifacts\`. Running `.\build.ps1` without flags builds an unsigned MSIX. No build command installs packages or registers certificates.

## Privacy

See the [privacy policy](PRIVACY.md) for details on local configuration access.

## License

[MIT](LICENSE).

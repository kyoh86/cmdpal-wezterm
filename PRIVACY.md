# Privacy policy for WezTerm for Command Palette

Effective December 19, 2026

This policy covers the WezTerm for Command Palette extension published by kyoh86.

## Information used on your device

The extension checks your Windows user profile, program locations and environment variables to find WezTerm and its configuration. When you request the list of profiles, the extension runs WezTerm to evaluate your Lua configuration. It reads launch menu entries and domain settings, which may include names, usernames, paths, hostnames and command arguments.

The extension passes profile labels and domain names to PowerToys Command Palette for display and search. When you select an entry, it passes the launch options to WezTerm. Command-line arguments may be visible to other software on your computer. Keep secrets out of profile names and command lines.

## Storage and sharing

The extension processes this information in memory. It does not keep a separate database, send data to the publisher, use analytics or advertising services, or sell personal information. No account is required by the extension.

PowerToys, Windows, WezTerm, your Lua configuration and the programs you launch can separately store information or connect to other services. For example, a configured SSH domain may connect to a remote server. Only run configuration files you trust.

## Your controls and contact

You can change the displayed entries by editing your WezTerm configuration. You can disable the extension in Command Palette or uninstall it in Windows. Uninstalling the extension leaves your WezTerm configuration intact.

For privacy questions, contact the maintainer through the [project's issue tracker](https://github.com/kyoh86/cmdpal-wezterm/issues). Issues are public. Do not include personal information, secrets or your full configuration.

using System.Diagnostics;
using System.Text;
using System.Text.Json;

namespace WezTermCmdPal;

internal sealed record Profile(string Label, string? Domain = null, string[]? Args = null,
    string? Cwd = null, bool Unsupported = false);

internal sealed record WezTerm(string Directory, string? Config)
{
    private const string Marker = "CMDPAL_WEZTERM=";

    public static WezTerm Locate()
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        string programs = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        var roots = new[] { Path.Combine(programs, "WezTerm") }
            .Concat((Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator))
            .Select(p => p.Trim('"'))
            .Where(Path.IsPathFullyQualified);
        var root = roots.FirstOrDefault(p => File.Exists(Path.Combine(p, "wezterm.exe"))
            && File.Exists(Path.Combine(p, "wezterm-gui.exe")))
            ?? throw new FileNotFoundException("Install WezTerm or add its folder to PATH.");

        var config = Environment.GetEnvironmentVariable("WEZTERM_CONFIG_FILE");
        if (string.IsNullOrWhiteSpace(config))
        {
            string? xdg = Environment.GetEnvironmentVariable("XDG_CONFIG_HOME");
            config = new[] {
                Path.Combine(root, "wezterm.lua"),
                xdg != null && Path.IsPathFullyQualified(xdg) ? Path.Combine(xdg, "wezterm", "wezterm.lua") : null,
                Path.Combine(home, ".config", "wezterm", "wezterm.lua"),
                Path.Combine(home, ".wezterm.lua"),
            }.FirstOrDefault(File.Exists);
        }
        else if (!Path.IsPathFullyQualified(config) || !File.Exists(config))
        {
            throw new FileNotFoundException("Check WEZTERM_CONFIG_FILE. Specify an existing absolute path.");
        }
        return new(root, config);
    }

    public Profile[] ReadProfiles()
    {
        if (Config == null)
            return [new("Default")];

        var start = new ProcessStartInfo(Path.Combine(Directory, "wezterm.exe"))
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            ArgumentList = { "--config-file", Path.Combine(AppContext.BaseDirectory, "ReadMenu.lua"), "show-keys" },
            Environment = { ["CMDPAL_WEZTERM_CONFIG"] = Config },
        };
        using var reader = Process.Start(start)!;
        var output = reader.StandardOutput.ReadToEndAsync();
        var errors = reader.StandardError.BaseStream.CopyToAsync(Stream.Null);
        if (!reader.WaitForExit(5000))
        {
            reader.Kill(entireProcessTree: true);
            throw new TimeoutException("Reading wezterm.lua took longer than five seconds.");
        }
        Task.WaitAll([output, errors], 1000);
        var data = output.IsCompletedSuccessfully
            ? output.Result.Split('\n').LastOrDefault(line => line.StartsWith(Marker, StringComparison.Ordinal))
            : null;
        if (reader.ExitCode != 0 || data == null)
            throw new InvalidDataException("Could not read wezterm.lua. Check 'wezterm show-keys' for errors.");
        var profiles = JsonSerializer.Deserialize<Profile[]>(data[Marker.Length..], JsonSerializerOptions.Web);
        return profiles is { Length: > 0 } ? profiles : [new("Default")];
    }

    public ProcessStartInfo StartInfo(Profile profile, bool newTab)
    {
        if (profile.Unsupported)
            throw new NotSupportedException("Use the WezTerm launcher for environment overrides or numeric domains.");

        var start = new ProcessStartInfo(Path.Combine(Directory, "wezterm-gui.exe"))
        {
            UseShellExecute = false,
            WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
        };
        var args = start.ArgumentList;
        if (Config != null)
        {
            args.Add("--config-file");
            args.Add(Config);
        }
        args.Add("start");
        if (newTab)
            args.Add("--new-tab");
        if (profile.Domain != null)
        {
            args.Add("--domain");
            args.Add(profile.Domain);
        }
        if (profile.Cwd != null)
        {
            args.Add("--cwd");
            args.Add(profile.Cwd);
        }
        if (profile.Args is { Length: > 0 })
        {
            args.Add("--");
            foreach (var arg in profile.Args)
                args.Add(arg);
        }
        return start;
    }
}

using System.Diagnostics;
using System.Xml.Linq;
using Microsoft.CommandPalette.Extensions;
using WezTermCmdPal;

static void Check(bool condition, string message)
{
    if (!condition) throw new Exception(message);
}

var manifest = XDocument.Load(Path.Combine(AppContext.BaseDirectory, "AppxManifest.xml"));
var extensionId = typeof(WezTermExtension).GUID;
foreach (var (element, attr) in new[] { ("Class", "Id"), ("CreateInstance", "ClassId") })
{
    var node = manifest.Descendants().Single(e => e.Name.LocalName == element);
    Check(Guid.Parse(node.Attribute(attr)!.Value) == extensionId, $"Invalid {element} class ID");
}

var terminal = new WezTerm(@"C:\Program Files\WezTerm", null);
var profile = new Profile("Shell", "Dev shell", ["tool.exe", "-c", "a \"b\" & c", ""], @"C:\My projects");
var info = terminal.StartInfo(profile, true);
Check(!info.UseShellExecute && info.ArgumentList.SequenceEqual(new[] {
    "start", "--new-tab", "--domain", "Dev shell", "--cwd", @"C:\My projects",
    "--", "tool.exe", "-c", "a \"b\" & c", "",
}), "Argument boundaries changed");
Check(terminal.StartInfo(terminal.ReadProfiles().Single(), false).ArgumentList.SequenceEqual(["start"]),
    "Default launch should respect WezTerm defaults");

using var closed = new ManualResetEvent(false);
using var extension = new WezTermExtension(closed);
var provider = (ICommandProvider)extension.GetProvider(ProviderType.Commands)!;
var top = provider.TopLevelCommands().Single();
Check(top.Title == "WezTerm profiles" && top.Command is IListPage, "Missing WezTerm page");
var page = (IListPage)top.Command;
Console.WriteLine("Manifest, profile arguments and Command Palette provider passed.");

if (args.Contains("--profiles"))
{
    var profiles = WezTerm.Locate().ReadProfiles();
    var items = page.GetItems();
    Check(items.Select(i => i.Title).SequenceEqual(profiles.Select(p => p.Label)), "Menu labels or order changed");
    Check(items.All(i => i.Command is IInvokableCommand && i.MoreCommands.Length == 1), "Missing actions");
    Console.WriteLine($"Loaded {items.Length} profiles through Command Palette.");
}

if (args.Contains("--wezterm") || args.Contains("--launch"))
{
    var dir = Directory.CreateTempSubdirectory("wezterm-test-");
    try
    {
        var test = WezTerm.Locate() with { Config = Path.Combine(dir.FullName, "test config.lua") };
        File.WriteAllText(test.Config, """
            local w = require('wezterm')
            local c = w.config_builder()
            c.launch_menu = {
              {label='開発環境',domain={DomainName='WSL:Dev'}},
              {label='Tools',args={'app.exe','two words'},cwd='D:/Project One'},
              {args={'a.exe'},set_environment_variables={TEST='ok'}},
            }
            return c
            """);
        var menu = test.ReadProfiles();
        Check(menu.Length == 3 && menu[0].Label == "開発環境" && menu[0].Domain == "WSL:Dev",
            "Unicode or domain mismatch");
        Check(menu[1].Args is ["app.exe", "two words"] && menu[1].Cwd == "D:/Project One", "Args or cwd mismatch");
        Check(menu[2].Unsupported, "Unsupported overrides lost");
        File.WriteAllText(test.Config, """
            local w = require('wezterm')
            local c = w.config_builder()
            c.exit_behavior = 'Close'
            c.exec_domains = {w.exec_domain('Demo Shell', function(cmd)
              cmd.args = {'cmd.exe', '/d', '/c', 'echo passed>result.txt'}
              return cmd
            end)}
            return c
            """);
        var demo = test.ReadProfiles().Single();
        Check(demo.Domain == "Demo Shell", "Domain fallback failed");
        Console.WriteLine("WezTerm Lua integration passed.");

        if (args.Contains("--launch"))
        {
            var start = test.StartInfo(demo with { Cwd = dir.FullName }, false);
            start.ArgumentList.Insert(start.ArgumentList.IndexOf("start") + 1, "--always-new-process");
            using var process = Process.Start(start)!;
            Check(process.WaitForExit(15000) && process.ExitCode == 0, "Test window did not exit cleanly");
            Check(File.ReadAllText(Path.Combine(dir.FullName, "result.txt")).Trim() == "passed", "Wrong domain or cwd");
            Console.WriteLine("Isolated WezTerm window launched the selected exec domain.");
        }
    }
    finally
    {
        dir.Delete(recursive: true);
    }
}

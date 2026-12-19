using System.Runtime.InteropServices;
using Microsoft.CommandPalette.Extensions;
using Microsoft.CommandPalette.Extensions.Toolkit;

namespace WezTermCmdPal;

internal static class Program
{
    [MTAThread]
    static void Main(string[] args)
    {
        // Packaged COM can append switches such as -Embedding.
        if (!args.Contains("-RegisterProcessAsComServer", StringComparer.OrdinalIgnoreCase))
            return;

        using var closed = new ManualResetEvent(false);
        using var server = new ExtensionServer();
        var extension = new WezTermExtension(closed);
        server.RegisterExtension(() => extension);
        closed.WaitOne();
    }
}

[Guid("23c967c6-df11-4042-80b2-84e0fac51e98")]
public sealed partial class WezTermExtension(ManualResetEvent closed) : IExtension, IDisposable
{
    private readonly WezTermProvider provider = new();

    public object? GetProvider(ProviderType providerType) =>
        providerType == ProviderType.Commands ? provider : null;

    public void Dispose() => closed.Set();
}

internal sealed partial class WezTermProvider : CommandProvider
{
    private readonly CommandItem profiles = new(new ProfilesPage())
    {
        Title = "WezTerm profiles",
        Subtitle = "Open a WezTerm launch menu entry or domain",
    };

    public WezTermProvider()
    {
        Id = "kyoh86.cmdpal-wezterm";
        DisplayName = "WezTerm";
        Icon = ProfilesPage.TerminalIcon;
    }

    public override ICommandItem[] TopLevelCommands() => [profiles];
    public override ICommandItem? GetCommandItem(string id) => id == profiles.Command?.Id ? profiles : null;
}

internal sealed partial class ProfilesPage : ListPage
{
    internal static readonly IconInfo TerminalIcon = new("\uE756");

    public ProfilesPage()
    {
        Id = "kyoh86.cmdpal-wezterm.profiles";
        Name = "Open";
        Title = "WezTerm profiles";
        Icon = TerminalIcon;
        PlaceholderText = "Search WezTerm profiles";
    }

    public override IListItem[] GetItems()
    {
        try
        {
            var terminal = WezTerm.Locate();
            return terminal.ReadProfiles().Select(p => new ListItem(new OpenProfile(terminal, p, false))
            {
                Title = p.Label,
                Subtitle = p.Domain ?? "Default domain",
                Icon = TerminalIcon,
                MoreCommands = [new CommandContextItem(new OpenProfile(terminal, p, true))],
            }).ToArray();
        }
        catch (Exception e)
        {
            return [new ListItem(new NoOpCommand()) { Title = "WezTerm profiles unavailable", Subtitle = e.Message }];
        }
    }
}

internal sealed partial class OpenProfile : InvokableCommand
{
    private readonly WezTerm terminal;
    private readonly Profile profile;
    private readonly bool newTab;

    public OpenProfile(WezTerm terminal, Profile profile, bool newTab)
    {
        this.terminal = terminal;
        this.profile = profile;
        this.newTab = newTab;
        Icon = ProfilesPage.TerminalIcon;
        Name = newTab ? "Open in a new tab" : "Open in a new window";
    }

    public override ICommandResult Invoke()
    {
        try
        {
            using var process = System.Diagnostics.Process.Start(terminal.StartInfo(profile, newTab));
            return CommandResult.Dismiss();
        }
        catch (Exception e)
        {
            return CommandResult.ShowToast(e.Message);
        }
    }
}

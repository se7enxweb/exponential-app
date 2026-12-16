// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Content;
using Exponential.Core.Localization;
using Exponential.Core.Net;
using Exponential.Windows.Services;
using Exponential.Windows.Shell;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;

namespace Exponential.Windows.Pages;

/// <summary>
/// The frame of every screen: a heading, a command bar with the screen's actions, and a scrolling body in a column
/// (reading column max 720 px, lists wider; spec 11). Loading, empty, error and offline states look the same
/// everywhere.
/// </summary>
public abstract class ExpPage : UserControl
{
    protected static AppServices Services => App.Services;
    protected static Strings S => App.Services.S;
    protected static SiteContext? Site => App.Services.Current;
    protected static MainWindow Shell => App.Current!.Window!;

    public object? Parameter { get; private set; }

    readonly Grid _root = new();
    readonly Grid _header = new() { Padding = new Thickness(24, 8, 24, 8), ColumnSpacing = 12 };
    readonly ScrollViewer _scroll = new() { HorizontalScrollMode = ScrollMode.Disabled, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    protected readonly StackPanel Body = new() { Spacing = 12, Padding = new Thickness(24, 8, 24, 32) };
    /// <summary>For screens that lay themselves out (<see cref="ScrollsBody"/> false): fills the space below the header.</summary>
    protected readonly Grid PaneHost = new();
    protected readonly CommandBar Commands = new() { DefaultLabelPosition = CommandBarDefaultLabelPosition.Right, IsDynamicOverflowEnabled = true };
    TextBlock _title = new();
    CancellationTokenSource _cts = new();

    /// <summary>The widest the body gets; the reading column is 720.</summary>
    protected virtual double BodyMaxWidth => 1100;

    /// <summary>False for screens that lay themselves out (two panes, the editor).</summary>
    protected virtual bool ScrollsBody => true;

    protected ExpPage()
    {
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        _header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        _header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        _header.Children.Add(_title);
        Grid.SetColumn(Commands, 1);
        Commands.Background = null;
        Commands.VerticalAlignment = VerticalAlignment.Center;
        _header.Children.Add(Commands);
        _root.Children.Add(_header);
        Content = _root;
    }

    protected CancellationToken Cancellation => _cts.Token;

    /// <summary>The screen is shown (the navigator calls it; screens are built in code, so no XAML Frame).</summary>
    public void Enter(object? parameter)
    {
        Parameter = parameter;
        _cts = new CancellationTokenSource();
        var bodyHost = BuildBodyHost();
        Grid.SetRow(bodyHost, 1);
        if (_root.Children.Count > 1) _root.Children.RemoveAt(1);
        _root.Children.Add(bodyHost);
        _ = RunLoadAsync();
    }

    /// <summary>The screen is left.</summary>
    public void Leave()
    {
        _cts.Cancel();
        OnLeave();
    }

    protected virtual void OnLeave() { }

    FrameworkElement BuildBodyHost()
    {
        Body.MaxWidth = BodyMaxWidth;
        Body.HorizontalAlignment = HorizontalAlignment.Stretch;
        if (!ScrollsBody)
        {
            var host = new Grid();
            host.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            host.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            Body.Padding = new Thickness(24, 0, 24, 0);
            host.Children.Add(Body);
            Grid.SetRow(PaneHost, 1);
            host.Children.Add(PaneHost);
            return host;
        }
        var column = new Grid();
        Body.HorizontalAlignment = HorizontalAlignment.Center;
        Body.Width = double.NaN;
        column.Children.Add(Body);
        _scroll.Content = column;
        // the body fills the width up to its maximum
        _scroll.SizeChanged += (_, args) => Body.Width = Math.Min(BodyMaxWidth, Math.Max(0, args.NewSize.Width));
        return _scroll;
    }

    async Task RunLoadAsync()
    {
        try
        {
            Program.Trace("load " + GetType().Name);
            await LoadAsync();
            Program.Trace("loaded " + GetType().Name);
        }
        catch (OperationCanceledException)
        {
        }
        catch (Exception e)
        {
            ShowError(e, () => _ = RunLoadAsync());
        }
    }

    /// <summary>Builds the screen; called on every navigation to it.</summary>
    protected abstract Task LoadAsync();

    /// <summary>Loads again (pull to refresh is F5 / the Refresh command on desktop).</summary>
    protected void Refresh() => _ = RunLoadAsync();

    protected void SetTitle(string title)
    {
        _title = Ui.Heading(title, 1);
        _title.VerticalAlignment = VerticalAlignment.Center;
        _title.TextTrimming = TextTrimming.CharacterEllipsis;
        _title.TextWrapping = TextWrapping.NoWrap;
        _header.Children.RemoveAt(0);
        _header.Children.Insert(0, _title);
        ToolTipService.SetToolTip(_title, title);
    }

    protected void AddCommand(string icon, string label, Action action, string? automationId = null, bool overflow = false)
    {
        var b = Ui.BarButton(icon, label, action, automationId);
        if (overflow) Commands.SecondaryCommands.Add(b);
        else Commands.PrimaryCommands.Add(b);
    }

    protected void AddRefreshCommand()
    {
        var b = Ui.BarButton("refresh", S["actionRefresh"], Refresh, "Refresh");
        b.KeyboardAccelerators.Add(new Microsoft.UI.Xaml.Input.KeyboardAccelerator { Key = global::Windows.System.VirtualKey.F5 });
        Commands.PrimaryCommands.Add(b);
    }

    protected void ClearCommands()
    {
        Commands.PrimaryCommands.Clear();
        Commands.SecondaryCommands.Clear();
    }

    protected void ShowLoading()
    {
        Body.Children.Clear();
        Body.Children.Add(Ui.Loading());
    }

    protected void ShowError(Exception e, Action retry)
    {
        if (AppException.From(e).Kind == AppErrorKind.Offline) Shell.SetOffline(true);
        Body.Children.Clear();
        Body.Children.Add(Ui.Error(e, retry));
    }

    /// <summary>The offline banner and the "Updated …" stamp of a cached answer (spec section 8).</summary>
    protected void NoteFreshness<T>(Read<T> read)
    {
        Shell.SetOffline(read.Stale);
        if (read.FromCache && DateTimeOffset.UtcNow - read.FetchedAt > TimeSpan.FromMinutes(5))
        {
            var stamp = Ui.Text(Ui.Ago(read.FetchedAt), "footnote");
            AutomationProperties.SetAutomationId(stamp, "UpdatedStamp");
            Body.Children.Insert(0, stamp);
        }
    }

    protected void Toast(string message, InfoBarSeverity severity = InfoBarSeverity.Success) => Shell.Toast(message, severity);

    protected void ToastError(Exception e) => Shell.Toast(Ui.Message(e), InfoBarSeverity.Error);

    /// <summary>A screen without a site to show: offers to add one.</summary>
    protected bool RequireSite()
    {
        if (Site is not null) return true;
        Body.Children.Clear();
        Body.Children.Add(Ui.Empty(S["noSites"], "site"));
        Body.Children.Add(Ui.Button(S["actionAddSite"], "create", async () =>
        {
            if (await SiteDialogs.AddSiteAsync(XamlRoot) is { } id) Shell.SwitchSite(id);
        }, accent: true));
        return false;
    }

    /// <summary>A screen that needs a signed-in user.</summary>
    protected bool RequireSignIn()
    {
        if (Site is { } site && Services.Sessions.IsSignedIn(site.Site)) return true;
        Body.Children.Clear();
        Body.Children.Add(Ui.Empty(S["notSignedIn"], "signin"));
        Body.Children.Add(Ui.Button(S["actionSignIn"], "signin", async () =>
        {
            if (Site is { } s && await SiteDialogs.SignInAsync(XamlRoot, s)) Shell.AfterSignInChange();
        }, accent: true));
        return false;
    }
}

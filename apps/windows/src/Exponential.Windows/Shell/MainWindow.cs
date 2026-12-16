// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Operations;
using Exponential.Core.Routing;
using Exponential.Windows.Pages;
using Exponential.Windows.Services;
using Exponential.Windows.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.System;

namespace Exponential.Windows.Shell;

/// <summary>
/// The app shell (spec 3.1, 3.2): Mica window with its own title bar, the site switcher and the mode switcher in the
/// app bar, a NavigationView with the destinations of the current mode, and the frame. Escape goes back, "/" opens
/// search (spec 12).
/// </summary>
public sealed class MainWindow : Window
{
    readonly AppServices _app;
    readonly Grid _root = new();
    readonly Grid _titleBar = new() { Height = 48 };
    readonly NavigationView _nav = new();
    readonly ContentControl _frame = new() { HorizontalContentAlignment = HorizontalAlignment.Stretch, VerticalContentAlignment = VerticalAlignment.Stretch };
    readonly InfoBar _toast = new() { IsOpen = false, IsClosable = true, Margin = new Thickness(16), MaxWidth = 640, VerticalAlignment = VerticalAlignment.Bottom };
    readonly InfoBar _offline = new() { IsOpen = false, IsClosable = false, Severity = InfoBarSeverity.Warning };
    readonly SelectorBar _modes = new();
    readonly DropDownButton _siteButton = new();
    readonly Button _accountButton = new() { MinHeight = Ui.Target };
    readonly DispatcherTimer _poll = new() { Interval = TimeSpan.FromMinutes(5) };
    readonly DispatcherTimer _discover = new() { Interval = TimeSpan.FromMinutes(30) };
    bool _syncingModes;

    public Navigator Navigator { get; }
    public bool Started { get; private set; }
    public AppMode Mode { get; private set; } = AppMode.Reader;
    /// <summary>The host of the current screen (its width decides one or two panes).</summary>
    public FrameworkElement Frame => _frame;

    public MainWindow(AppServices app)
    {
        _app = app;
        Title = app.Config.Windows.DisplayName;
        SystemBackdrop = new MicaBackdrop();
        ExtendsContentIntoTitleBar = true;
        Navigator = new Navigator(this, _frame, app);
        try { AppWindow.SetIcon(Path.Combine(Platform.AppDirectory, "Assets", "app.ico")); } catch (Exception) { }
        // 1280 x 860, never larger than the screen's work area
        var work = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
        AppWindow.Resize(new global::Windows.Graphics.SizeInt32(Math.Min(1280, work.Width), Math.Min(860, work.Height)));
        ApplyRequestedTheme();
        BuildShell();
        Content = _root;
        SetTitleBar(_titleBar);
        _poll.Tick += async (_, _) => await RefreshBadgesAsync();
        _discover.Tick += async (_, _) => { if (_app.Current is { } c) { await _app.DiscoverAsync(c, force: true); RefreshModes(); } };
    }

    /// <summary>Light, dark or system (S1).</summary>
    public void ApplyRequestedTheme()
    {
        var theme = _app.Settings.Value.Theme switch { "light" => ElementTheme.Light, "dark" => ElementTheme.Dark, _ => ElementTheme.Default };
        _root.RequestedTheme = theme;
        if (AppWindow.TitleBar is { } tb && AppWindowTitleBar.IsCustomizationSupported())
        {
            tb.ButtonBackgroundColor = global::Windows.UI.Color.FromArgb(0, 0, 0, 0);
            tb.ButtonInactiveBackgroundColor = global::Windows.UI.Color.FromArgb(0, 0, 0, 0);
        }
    }

    void BuildShell()
    {
        var s = _app.S;
        _root.Children.Clear();
        _root.RowDefinitions.Clear();
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

        // title bar: icon and name, the drag region
        _titleBar.Children.Clear();
        var titleIcon = new Image { Width = 16, Height = 16, Margin = new Thickness(16, 0, 12, 0) };
        titleIcon.Source = new Microsoft.UI.Xaml.Media.Imaging.BitmapImage(new Uri("ms-appx:///Assets/StoreLogo.png"));
        AutomationProperties.SetAccessibilityView(titleIcon, AccessibilityView.Raw);
        var titleText = Ui.Text(_app.Config.Windows.DisplayName, "caption", wrap: false);
        titleText.VerticalAlignment = VerticalAlignment.Center;
        _titleBar.Children.Add(Ui.Row(0, titleIcon, titleText));
        _root.Children.Add(_titleBar);

        // navigation
        _nav.IsSettingsVisible = false;
        _nav.IsBackButtonVisible = NavigationViewBackButtonVisible.Auto;
        _nav.PaneDisplayMode = NavigationViewPaneDisplayMode.Auto;
        _nav.IsTitleBarAutoPaddingEnabled = false;
        _nav.ItemInvoked -= OnItemInvoked;
        _nav.ItemInvoked += OnItemInvoked;
        // selection through UI Automation (Narrator, tests) arrives as a selection change, not an invoke
        _nav.SelectionChanged -= OnSelectionChanged;
        _nav.SelectionChanged += OnSelectionChanged;
        _nav.BackRequested -= OnBackRequested;
        _nav.BackRequested += OnBackRequested;
        AutomationProperties.SetName(_nav, s["winNavigation"]);

        // app bar: site switcher, mode switcher, account
        AutomationProperties.SetName(_siteButton, s["siteSwitch"]);
        AutomationProperties.SetAutomationId(_siteButton, "SiteSwitcher");
        _siteButton.MinHeight = Ui.Target;
        ToolTipService.SetToolTip(_siteButton, s["siteSwitch"]);
        AutomationProperties.SetName(_modes, s["winModes"]);
        AutomationProperties.SetAutomationId(_modes, "ModeSwitcher");
        _modes.SelectionChanged -= OnModeChanged;
        _modes.SelectionChanged += OnModeChanged;
        AutomationProperties.SetAutomationId(_accountButton, "AccountButton");
        _accountButton.Click -= OnAccountClick;
        _accountButton.Click += OnAccountClick;

        var appBar = new Grid { Padding = new Thickness(16, 4, 16, 4), ColumnSpacing = 12 };
        appBar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        appBar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        appBar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        appBar.Children.Add(_siteButton);
        Grid.SetColumn(_modes, 1);
        _modes.HorizontalAlignment = HorizontalAlignment.Center;
        appBar.Children.Add(_modes);
        Grid.SetColumn(_accountButton, 2);
        appBar.Children.Add(_accountButton);

        var content = new Grid();
        content.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        content.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        content.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        content.Children.Add(appBar);
        Grid.SetRow(_offline, 1);
        _offline.Message = s["offlineBanner"];
        AutomationProperties.SetLiveSetting(_offline, AutomationLiveSetting.Polite);
        content.Children.Add(_offline);
        Grid.SetRow(_frame, 2);
        content.Children.Add(_frame);
        Grid.SetRow(_toast, 2);
        AutomationProperties.SetLiveSetting(_toast, AutomationLiveSetting.Assertive);
        AutomationProperties.SetAutomationId(_toast, "Toast");
        content.Children.Add(_toast);
        _nav.Content = content;
        Grid.SetRow(_nav, 1);
        _root.Children.Add(_nav);

        // keyboard: Escape back, "/" search (spec 12)
        _root.KeyboardAccelerators.Clear();
        var escape = new KeyboardAccelerator { Key = VirtualKey.Escape };
        escape.Invoked += (_, e) => { e.Handled = Navigator.GoBack(); };
        _root.KeyboardAccelerators.Add(escape);
        var f1 = new KeyboardAccelerator { Key = VirtualKey.F1 };
        f1.Invoked += (_, e) => { OpenDocs(); e.Handled = true; };
        _root.KeyboardAccelerators.Add(f1);
        _root.CharacterReceived -= OnCharacterReceived;
        _root.CharacterReceived += OnCharacterReceived;
        _root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;
    }

    void OnCharacterReceived(UIElement sender, CharacterReceivedRoutedEventArgs e)
    {
        if (e.Character != '/') return;
        if (FocusManager.GetFocusedElement(_root.XamlRoot) is TextBox or AutoSuggestBox or RichEditBox or PasswordBox) return;
        e.Handled = true;
        SetMode(AppMode.Reader, navigate: false);
        Navigator.Navigate(new Route.Search("", Array.Empty<string>()));
    }

    /// <summary>First screen after start: a deep link, else Home of the current site (or adding a site).</summary>
    public void Start(Route? route = null)
    {
        Started = true;
        RefreshSites();
        if (_app.Current is null)
        {
            Navigator.Navigate(new Route.Settings());
            return;
        }
        var site = _app.Current;
        var lastMode = _app.Settings.Value.LastMode.TryGetValue(site.Site.Id, out var m) && Enum.TryParse<AppMode>(m, out var mode) ? mode : AppMode.Reader;
        RefreshModes(lastMode);
        Navigator.Navigate(route ?? DefaultRoute(Mode));
        _ = DiscoverAndRefreshAsync(site);
        _poll.Start();
        _discover.Start();
    }

    async Task DiscoverAndRefreshAsync(SiteContext site)
    {
        Program.Trace("discover");
        await _app.DiscoverAsync(site, force: true);
        Program.Trace("discovered");
        if (site != _app.Current) return;
        var lastMode = _app.Settings.Value.LastMode.TryGetValue(site.Site.Id, out var m) && Enum.TryParse<AppMode>(m, out var mode) ? mode : Mode;
        var before = Mode;
        RefreshModes(lastMode);
        Program.Trace("modes");
        RefreshAccount();
        Program.Trace("account");
        if (Mode != before) Navigator.Navigate(DefaultRoute(Mode));
        await RefreshBadgesAsync();
        Program.Trace("badges");
    }

    public static Route DefaultRoute(AppMode mode) => mode switch
    {
        AppMode.Editor => new Route.Drafts(),
        AppMode.Admin => new Route.Admin(null),
        _ => new Route.Home(),
    };

    /// <summary>The sites menu: switch, add, manage (spec 3.1 site switcher).</summary>
    public void RefreshSites()
    {
        var s = _app.S;
        var current = _app.Current;
        _siteButton.Content = Ui.Row(8, Ui.Icon("site"), Ui.Text(current?.Site.Name ?? s["noSites"], "bodyStrong", wrap: false));
        var flyout = new MenuFlyout { Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedLeft };
        foreach (var site in _app.Sites)
        {
            var item = new ToggleMenuFlyoutItem { Text = site.Name, IsChecked = site.Id == current?.Site.Id };
            var id = site.Id;
            item.Click += (_, _) => SwitchSite(id);
            flyout.Items.Add(item);
        }
        if (_app.Config.Sites.AllowUserSites)
        {
            flyout.Items.Add(new MenuFlyoutSeparator());
            var add = new MenuFlyoutItem { Text = s["actionAddSite"], Icon = Ui.Icon("create") };
            add.Click += async (_, _) => { if (await SiteDialogs.AddSiteAsync(_root.XamlRoot) is { } id) SwitchSite(id); };
            flyout.Items.Add(add);
        }
        var manage = new MenuFlyoutItem { Text = s["sitesTitle"], Icon = Ui.Icon("settings") };
        manage.Click += (_, _) => Navigator.Navigate(new Route.Settings());
        flyout.Items.Add(manage);
        _siteButton.Flyout = flyout;
        RefreshAccount();
    }

    public void SwitchSite(string siteId)
    {
        if (_app.Sites.All(x => x.Id != siteId)) return;
        _app.Settings.Update(x => x.CurrentSiteId = siteId);
        Navigator.ClearHistory();
        RefreshSites();
        var site = _app.Current!;
        var lastMode = _app.Settings.Value.LastMode.TryGetValue(siteId, out var m) && Enum.TryParse<AppMode>(m, out var mode) ? mode : AppMode.Reader;
        RefreshModes(lastMode);
        Navigator.Navigate(DefaultRoute(Mode));
        _ = DiscoverAndRefreshAsync(site);
    }

    void RefreshAccount()
    {
        var s = _app.S;
        var site = _app.Current;
        if (site is null) { _accountButton.Visibility = Visibility.Collapsed; return; }
        _accountButton.Visibility = Visibility.Visible;
        var signedIn = _app.Sessions.IsSignedIn(site.Site);
        var name = site.Capabilities.User is { Anonymous: false } u ? u.Name : _app.Sessions.CredentialFor(site.Site)?.UserName;
        var label = signedIn ? (name is { Length: > 0 } ? s.Get("signedInAs", ("name", name)) : s["settingsAccount"]) : s["actionSignIn"];
        _accountButton.Content = Ui.Row(8, Ui.Icon(signedIn ? "user" : "signin"), Ui.Text(label, "body", wrap: false));
        AutomationProperties.SetName(_accountButton, label);
    }

    async void OnAccountClick(object sender, RoutedEventArgs e)
    {
        var site = _app.Current;
        if (site is null) return;
        if (_app.Sessions.IsSignedIn(site.Site))
        {
            Navigator.Navigate(new Route.Settings());
            return;
        }
        if (await SiteDialogs.SignInAsync(_root.XamlRoot, site)) AfterSignInChange();
    }

    /// <summary>Route /signin: the sign-in sheet for the current site (spec 3.3).</summary>
    public async void ShowSignIn()
    {
        if (_app.Current is not { } site || _app.Sessions.IsSignedIn(site.Site)) return;
        if (await SiteDialogs.SignInAsync(_root.XamlRoot, site)) AfterSignInChange();
    }

    /// <summary>Route /add-site?url=: checks the site and offers to add it (Setup > App Connect links here).</summary>
    public async void ShowAddSite(string? url)
    {
        if (await SiteDialogs.AddSiteAsync(_root.XamlRoot, url) is { } id) SwitchSite(id);
    }

    /// <summary>After sign-in or sign-out: discover again, modes and screens follow.</summary>
    public void AfterSignInChange()
    {
        RefreshAccount();
        if (_app.Current is { } site)
        {
            site.DiscoveredAt = null;
            _ = DiscoverAndRefreshAsync(site);
        }
        RefreshModes();
        Navigator.Reload();
    }

    /// <summary>Only the modes the user has (spec section 2); the last used one per site is kept.</summary>
    public void RefreshModes(AppMode? preferred = null)
    {
        var s = _app.S;
        var site = _app.Current;
        var available = site?.Capabilities.AvailableModes(_app.Config.Modes) ?? new[] { AppMode.Reader };
        var want = preferred ?? Mode;
        if (!available.Contains(want)) want = available[0];
        // rebuild only when the modes or the language changed: clearing a live selector bar or menu is avoided
        var signature = _app.S.Locale + ":" + string.Join(",", available);
        if (signature == _modesSignature)
        {
            if (want != Mode) SetMode(want, navigate: false);
            else BuildMenu();
            return;
        }
        _modesSignature = signature;
        _syncingModes = true;
        _modes.SelectedItem = null;
        _modes.Items.Clear();
        foreach (var mode in available)
        {
            var item = new SelectorBarItem
            {
                Text = s[mode switch { AppMode.Editor => "modeEditor", AppMode.Admin => "modeAdmin", _ => "modeReader" }],
                Icon = Ui.Icon(mode switch { AppMode.Editor => "edit", AppMode.Admin => "dashboard", _ => "home" }),
                Tag = mode,
                IsSelected = mode == want,
            };
            AutomationProperties.SetAutomationId(item, "Mode" + mode);
            _modes.Items.Add(item);
        }
        _modes.Visibility = available.Count > 1 ? Visibility.Visible : Visibility.Collapsed;
        _syncingModes = false;
        Mode = want;
        BuildMenu();
    }

    void OnModeChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        if (_syncingModes || sender.SelectedItem?.Tag is not AppMode mode || mode == Mode) return;
        SetMode(mode, navigate: true);
    }

    /// <summary>Switches the mode (a deep link may switch it, spec section 2).</summary>
    public void SetMode(AppMode mode, bool navigate)
    {
        if (_app.Current is { } site) _app.Settings.Update(x => x.LastMode[site.Site.Id] = mode.ToString());
        if (mode == Mode && !navigate) return;
        var available = _app.Current?.Capabilities.AvailableModes(_app.Config.Modes) ?? new[] { AppMode.Reader };
        if (!available.Contains(mode)) return;
        Mode = mode;
        _syncingModes = true;
        foreach (var item in _modes.Items) item.IsSelected = item.Tag is AppMode m && m == mode;
        _syncingModes = false;
        BuildMenu();
        if (navigate) Navigator.Navigate(DefaultRoute(mode));
    }

    string? _modesSignature;
    string? _menuSignature;

    void BuildMenu()
    {
        var s = _app.S;
        var site = _app.Current;
        var signature = string.Join("|", s.Locale, Mode, site?.Site.Id,
            string.Join(",", (site?.Capabilities.FeatureSets ?? new HashSet<string>()).OrderBy(x => x)));
        if (signature == _menuSignature) return;
        _menuSignature = signature;
        _syncingSelection = true;
        _nav.SelectedItem = null;
        _nav.MenuItems.Clear();
        _nav.FooterMenuItems.Clear();
        _syncingSelection = false;
        void Add(string label, string icon, string tag, string automationId)
        {
            var item = new NavigationViewItem { Content = label, Icon = Ui.Icon(icon), Tag = tag };
            AutomationProperties.SetAutomationId(item, automationId);
            _nav.MenuItems.Add(item);
        }
        switch (Mode)
        {
            case AppMode.Reader:
                Add(s["navHome"], "home", "/", "NavHome");
                Add(s["navBrowse"], "browse", "/browse", "NavBrowse");
                Add(s["navSearch"], "search", "/search", "NavSearch");
                if (_app.Config.Features.Bookmarks || _app.Config.Features.Offline) Add(s["navSaved"], "saved", "/saved", "NavSaved");
                break;
            case AppMode.Editor:
                Add(s["navDrafts"], "drafts", "/edit/drafts", "NavDrafts");
                Add(s["navCreate"], "create", "/edit/new", "NavCreate");
                Add(s["navMedia"], "media", "/edit/media", "NavMedia");
                break;
            case AppMode.Admin:
                Add(s["navDashboard"], "dashboard", "/admin", "NavDashboard");
                // A2–A6 are hidden when their feature set is off (the dashboard says how to switch them on)
                if (site?.SetIsOn("editorial") == true) Add(s["navApprovals"], "approvals", "/admin/approvals", "NavApprovals");
                if (site?.SetIsOn("notifications") == true) Add(s["navNotifications"], "notifications", "/admin/notifications", "NavNotifications");
                if (site?.SetIsOn("users") == true) Add(s["navUsers"], "users", "/admin/users", "NavUsers");
                if (site?.SetIsOn("cache") == true) Add(s["navCache"], "cache", "/admin/cache", "NavCache");
                if (site?.SetIsOn("health") == true) Add(s["navSystem"], "system", "/admin/system", "NavSystem");
                break;
        }
        var settings = new NavigationViewItem { Content = s["navSettings"], Icon = Ui.Icon("settings"), Tag = "/settings" };
        AutomationProperties.SetAutomationId(settings, "NavSettings");
        _nav.FooterMenuItems.Add(settings);
        // the documentation site in the app's menu (F1 opens it too); it opens in the browser
        var docs = new NavigationViewItem { Content = s["winDocumentation"], Icon = Ui.Icon("openExternal"), Tag = "docs", SelectsOnInvoked = false };
        AutomationProperties.SetAutomationId(docs, "NavDocs");
        AutomationProperties.SetHelpText(docs, _app.Config.Support.DocsUrl);
        ToolTipService.SetToolTip(docs, _app.Config.Support.DocsUrl + " (F1)");
        _nav.FooterMenuItems.Add(docs);
        var about = new NavigationViewItem { Content = s["aboutTitle"], Icon = Ui.Icon("about"), Tag = "/about" };
        AutomationProperties.SetAutomationId(about, "NavAbout");
        _nav.FooterMenuItems.Add(about);
    }

    void OnItemInvoked(NavigationView sender, NavigationViewItemInvokedEventArgs args)
    {
        if (args.InvokedItemContainer?.Tag is not string tag) return;
        if (tag == "docs") { OpenDocs(); return; }
        _currentTag = tag;
        if (Route.ParsePath(tag) is { } route) Navigator.Navigate(route);
    }

    /// <summary>doc.exponential.earth (support.docsUrl) in the browser: the menu item and F1.</summary>
    public void OpenDocs() => _ = Platform.OpenAsync(new Uri(_app.Config.Support.DocsUrl));

    bool _syncingSelection;
    string? _currentTag;

    void OnSelectionChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        if (_syncingSelection || args.SelectedItemContainer?.Tag is not string tag || tag == _currentTag) return;
        if (tag == "docs") { OpenDocs(); SyncSelection(_currentTag); return; }
        if (Route.ParsePath(tag) is { } route) Navigator.Navigate(route);
    }

    void OnBackRequested(NavigationView sender, NavigationViewBackRequestedEventArgs args) => Navigator.GoBack();

    /// <summary>Marks the menu item of the current screen and the back button.</summary>
    public void SyncSelection(string? tag)
    {
        _nav.IsBackEnabled = Navigator.CanGoBack;
        _currentTag = tag;
        var all = _nav.MenuItems.Concat(_nav.FooterMenuItems).OfType<NavigationViewItem>();
        _syncingSelection = true;
        _nav.SelectedItem = all.FirstOrDefault(i => i.Tag as string == tag);
        _syncingSelection = false;
    }

    public void SetOffline(bool offline) => _offline.IsOpen = offline;

    /// <summary>A short message, announced to screen readers (spec 12: live regions for toasts).</summary>
    public void Toast(string message, InfoBarSeverity severity = InfoBarSeverity.Success)
    {
        _toast.Severity = severity;
        _toast.Message = message;
        _toast.IsOpen = true;
        Ui.Announce(_toast, message);
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(severity == InfoBarSeverity.Error ? 8 : 4) };
        timer.Tick += (_, _) => { timer.Stop(); if (_toast.Message == message) _toast.IsOpen = false; };
        timer.Start();
    }

    /// <summary>A3: unread notifications as a badge on the menu item, polled every 5 minutes in the foreground (gap G7).</summary>
    public async Task RefreshBadgesAsync()
    {
        var site = _app.Current;
        if (site is null || !site.SetIsOn("notifications") || !site.IsSignedIn) return;
        try
        {
            var unread = await site.Admin.UnreadCountAsync() ?? 0;
            foreach (var item in _nav.MenuItems.OfType<NavigationViewItem>())
                if (item.Tag as string == "/admin/notifications")
                    item.InfoBadge = unread > 0 ? new InfoBadge { Value = unread } : null;
        }
        catch (Exception) { }
    }

    /// <summary>Language, text size or high contrast changed: the shell is built again (spec 13, S1).</summary>
    public void Rebuild()
    {
        _modesSignature = null;
        _menuSignature = null;
        _app.ReloadStrings();
        Ui.TextScale = Math.Clamp(_app.Settings.Value.TextScale, 0.85, 2.0);
        App.Current?.ApplyTheme();
        ApplyRequestedTheme();
        BuildShell();
        RefreshSites();
        RefreshModes();
        Navigator.Reload();
    }

    public void BringToFront()
    {
        if (AppWindow.Presenter is OverlappedPresenter p && p.State == OverlappedPresenterState.Minimized) p.Restore();
        Activate();
    }

    public XamlRoot XamlRoot => _root.XamlRoot;
}

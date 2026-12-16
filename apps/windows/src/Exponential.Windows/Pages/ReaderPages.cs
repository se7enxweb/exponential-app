// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Content;
using Exponential.Core.Json;
using Exponential.Core.Net;
using Exponential.Core.Operations;
using Exponential.Core.Routing;
using Exponential.Core.Storage;
using Exponential.Windows.Services;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace Exponential.Windows.Pages;

/// <summary>Rows and cards of content lists (R1, R2, R4, R5).</summary>
static class Rows
{
    /// <summary>A row: thumbnail (alias small), name, class, modified date, hidden badge for editors (spec R2).</summary>
    public static FrameworkElement Content(ContentItem item, SiteContext site, Action open, bool container = false)
    {
        var s = App.Services.S;
        var grid = new Grid { ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var thumb = new Border { Width = 56, Height = 56, CornerRadius = Ui.Radius("sm"), Background = Ui.Brush("surfaceSunken") };
        if (item.FirstImage() is { } img && ImageLoader.ImagesAllowed)
        {
            var image = new Image { Stretch = Stretch.UniformToFill };
            AutomationProperties.SetAccessibilityView(image, AccessibilityView.Raw);
            ImageLoader.Load(image, site, img.UrlFor(App.Services.Config.Media.ThumbnailAlias));
            thumb.Child = image;
        }
        else
        {
            thumb.Child = Ui.Icon(container ? "folder" : "file", 20, brush: "textSecondary");
        }
        grid.Children.Add(thumb);
        var meta = item.ClassName + (item.Modified is { } m ? " · " + Ui.Date(m) : "");
        var text = Ui.Column(2, Ui.Text(item.Name, "bodyStrong"), Ui.Text(meta, "footnote"));
        if (item.Location is { Hidden: true } or { Invisible: true } && site.IsSignedIn)
            text.Children.Add(Ui.Row(4, Ui.Icon("hide", 12, brush: "warning"), Ui.Text(s["contentHidden"], "footnote", "warning")));
        Grid.SetColumn(text, 1);
        grid.Children.Add(text);
        var chevron = Ui.Icon("chevron", 16, brush: "textSecondary");
        chevron.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(chevron, 2);
        grid.Children.Add(chevron);
        var card = Ui.Card(grid, open, $"{item.Name}, {meta}");
        AutomationProperties.SetAutomationId(card, $"Content{item.Id}");
        return card;
    }

    public static bool IsContainer(ContentItem item, IReadOnlyList<ContentClassInfo>? classes)
        => classes?.FirstOrDefault(c => c.Identifier == item.ClassIdentifier)?.Container
           ?? item.ClassIdentifier is "folder" or "frontpage" or "landing_page" or "ng_landing_page" or "ng_frontpage" or "ng_category" or "blog" or "gallery" or "forum" or "user_group";

    /// <summary>Open a link from rich text: the same site inside the app (resolved by path), other sites in the browser.</summary>
    public static void OpenLink(SiteContext site, Uri url)
    {
        if (site.Site.IsSameSite(url) && !url.AbsolutePath.StartsWith("/api/", StringComparison.Ordinal) && !Path.HasExtension(url.AbsolutePath))
        {
            var basePath = site.Site.BaseUrl.AbsolutePath.TrimEnd('/');
            var path = url.AbsolutePath;
            if (basePath.Length > 0 && path.StartsWith(basePath, StringComparison.Ordinal)) path = path[basePath.Length..];
            App.Current!.Window!.Navigator.Navigate(new Route.AliasPath(path.Length == 0 ? "/" : path));
            return;
        }
        _ = Platform.OpenAsync(url);
    }
}

/// <summary>R1 Home: the site root, a large title, the hero image, its children as cards (spec R1).</summary>
public sealed class HomePage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite()) return;
        var site = Site!;
        SetTitle(site.Site.Name);
        ClearCommands();
        AddRefreshCommand();
        var rootId = site.Capabilities.RootNodeId ?? site.Site.RootLocationId;
        var cachedRoot = site.Api.CachedLocation(rootId);
        var cachedChildren = site.Api.CachedChildren(rootId);
        if (cachedRoot is not null && cachedChildren is not null) Render(site, cachedRoot, cachedChildren);
        else ShowLoading();
        Read<ContentItem> root;
        try { root = await site.Api.ResolvePathAsync("/", Cancellation); }
        catch (AppException e) when (e.Kind == AppErrorKind.NotFound) { root = await site.Api.GetLocationAsync(rootId, Cancellation); }
        var children = await site.Api.ListChildrenAsync(root.Value.LocationId ?? rootId, 25, 0, null, null, Cancellation);
        Render(site, root, children);
    }

    void Render(SiteContext site, Read<ContentItem> root, Read<ContentPage> children)
    {
        Body.Children.Clear();
        var item = root.Value;
        SetTitle(string.IsNullOrWhiteSpace(item.Name) ? site.Site.Name : item.Name);
        if (item.FirstImage() is { } hero && ImageLoader.ImagesAllowed)
        {
            var image = new Image { Stretch = Stretch.UniformToFill, MaxHeight = 320 };
            if (!string.IsNullOrWhiteSpace(hero.Alt)) AutomationProperties.SetName(image, hero.Alt);
            else AutomationProperties.SetAccessibilityView(image, AccessibilityView.Raw);
            ImageLoader.Load(image, site, hero.UrlFor(Services.Config.Media.ImageAlias));
            Body.Children.Add(new Border { CornerRadius = Ui.Radius("lg"), Child = image });
        }
        if (item.Summary(400) is { } summary) Body.Children.Add(Ui.Text(summary, "reading"));
        if (children.Value.Items.Count == 0)
        {
            Body.Children.Add(Ui.Empty(S["emptyHome"], "home"));
        }
        else
        {
            var grid = new WrapPanel { Spacing = 12 };
            foreach (var child in children.Value.Items) grid.Children.Add(Card(child, site));
            Body.Children.Add(grid);
        }
        NoteFreshness(children);
    }

    FrameworkElement Card(ContentItem child, SiteContext site)
    {
        var panel = new StackPanel { Spacing = 8, Width = 300 };
        if (child.FirstImage() is { } img && ImageLoader.ImagesAllowed)
        {
            var image = new Image { Stretch = Stretch.UniformToFill, Height = 160 };
            AutomationProperties.SetAccessibilityView(image, AccessibilityView.Raw);
            ImageLoader.Load(image, site, img.UrlFor(Services.Config.Media.ImageAlias));
            panel.Children.Add(new Border { CornerRadius = Ui.Radius("sm"), Child = image, Height = 160 });
        }
        panel.Children.Add(Ui.Text(child.Name, "headline"));
        panel.Children.Add(Ui.Text(child.ClassName + (child.Published is { } p ? " · " + Ui.Date(p) : ""), "footnote"));
        if (child.Summary(140) is { } sum) panel.Children.Add(Ui.Text(sum, "subhead"));
        var target = child.LocationId is { } loc ? new Route.Location(loc) : (Route)new Route.Content(child.Id);
        var card = Ui.Card(panel, () => Shell.Navigator.Navigate(target), child.Name);
        AutomationProperties.SetAutomationId(card, $"Card{child.Id}");
        return card;
    }
}

/// <summary>
/// R2 Browse: children of a location, 25 per page with more on demand, sort, breadcrumb; containers open R2, leaves
/// R3. On wide windows (≥ 1024) a leaf opens next to the list (spec 3.2 list/detail).
/// </summary>
public sealed class BrowsePage : ExpPage
{
    int _locationId;
    int _offset;
    string? _sort;
    string? _order;
    IReadOnlyList<ContentClassInfo>? _classes;
    readonly StackPanel _list = new() { Spacing = 8 };
    readonly Grid _detail = new();
    Button? _more;

    protected override bool ScrollsBody => false;

    protected override async Task LoadAsync()
    {
        if (!RequireSite()) return;
        var site = Site!;
        _locationId = Parameter is Route.Browse { LocationId: { } b } ? b : site.Capabilities.RootNodeId ?? site.Site.RootLocationId;
        ClearCommands();
        AddRefreshCommand();
        AddSortCommands();
        SetTitle(S["navBrowse"]);
        LayoutPanes();
        _list.Children.Clear();
        _list.Children.Add(Ui.Loading());
        try { _classes = (await site.Api.ListClassesAsync(Cancellation)).Value; }
        catch (AppException) { _classes = null; } // anonymous readers may not read classes (gap G14)
        var location = await site.Api.GetLocationAsync(_locationId, Cancellation);
        SetTitle(location.Value.Name);
        _list.Children.Clear();
        _list.Children.Add(await BreadcrumbAsync(site, location.Value));
        if (Shell.Mode == AppMode.Reader && site.IsSignedIn && site.Capabilities.EditorAvailable)
            AddCommand("create", S["navCreate"], () => Shell.Navigator.Navigate(new Route.NewContent(_locationId, null)), "CreateHere", overflow: true);
        _offset = 0;
        await LoadPageAsync(site);
    }

    void LayoutPanes()
    {
        PaneHost.Children.Clear();
        PaneHost.ColumnDefinitions.Clear();
        var wide = (App.Current?.Window?.Frame.ActualWidth ?? 0) >= 1024;
        var listScroll = new ScrollViewer { Content = new Border { Padding = new Thickness(24, 8, 24, 32), Child = _list } };
        PaneHost.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(wide ? 420 : 1, wide ? GridUnitType.Pixel : GridUnitType.Star) });
        PaneHost.Children.Add(listScroll);
        if (!wide) return;
        PaneHost.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        _detail.Children.Clear();
        _detail.Children.Add(Ui.Empty(S["winSelectItem"], "file"));
        Grid.SetColumn(_detail, 1);
        PaneHost.Children.Add(_detail);
        AutomationProperties.SetName(_detail, S["winDetailPane"]);
    }

    void AddSortCommands()
    {
        var sort = new AppBarButton { Icon = Ui.Icon("sort"), Label = S["winSort"] };
        AutomationProperties.SetName(sort, S["winSort"]);
        var menu = new MenuFlyout();
        void Option(string label, string? sortKey, string? order)
        {
            var item = new RadioMenuFlyoutItem { Text = label, GroupName = "sort", IsChecked = _sort == sortKey && _order == order };
            item.Click += (_, _) => { _sort = sortKey; _order = order; Refresh(); };
            menu.Items.Add(item);
        }
        Option(S["winSortDefault"], null, null);
        Option(S["winSortName"], "NAME", "ASC");
        Option(S["winSortPublished"], "PUBLISHED", "DESC");
        sort.Flyout = menu;
        Commands.PrimaryCommands.Add(sort);
    }

    async Task<FrameworkElement> BreadcrumbAsync(SiteContext site, ContentItem location)
    {
        var bar = new BreadcrumbBar();
        AutomationProperties.SetName(bar, S["breadcrumbLabel"]);
        var items = new List<(int Id, string Name)>();
        var rootId = site.Capabilities.RootNodeId ?? site.Site.RootLocationId;
        foreach (var id in location.Location?.AncestorIds ?? Array.Empty<int>())
        {
            if (id == 1) continue;
            if (items.Count == 0 && id != rootId) continue; // above the siteaccess root
            var cached = site.Api.CachedLocation(id);
            string name;
            if (cached is not null) name = cached.Value.Name;
            else
            {
                try { name = (await site.Api.GetLocationAsync(id, Cancellation)).Value.Name; }
                catch (AppException) { name = "…"; }
            }
            items.Add((id, name));
        }
        items.Add((location.LocationId ?? _locationId, location.Name));
        bar.ItemsSource = items.Select(i => i.Name).ToList();
        bar.ItemClicked += (sender_, args) =>
        {
            if (args.Index < items.Count - 1) Shell.Navigator.Navigate(new Route.Browse(items[args.Index].Id));
        };
        return bar;
    }

    async Task LoadPageAsync(SiteContext site)
    {
        if (_more is not null) _list.Children.Remove(_more);
        var cached = _offset == 0 ? site.Api.CachedChildren(_locationId, 25, 0, _sort, _order) : null;
        Read<ContentPage> page;
        try
        {
            page = await site.Api.ListChildrenAsync(_locationId, 25, _offset, _sort, _order, Cancellation);
        }
        catch (AppException) when (cached is not null)
        {
            page = cached;
        }
        if (_offset == 0) NoteFreshness(page);
        if (_offset == 0 && page.Value.Items.Count == 0) _list.Children.Add(Ui.Empty(S["emptyChildren"], "browse"));
        foreach (var child in page.Value.Items)
        {
            var container = Rows.IsContainer(child, _classes);
            _list.Children.Add(Rows.Content(child, site, () => Open(site, child, container), container));
        }
        _offset += page.Value.Items.Count;
        if (page.Value.HasMore && page.Value.Items.Count > 0)
        {
            _more = Ui.Button(S["winLoadMore"], "down", async () => await LoadPageAsync(site), automationId: "LoadMore");
            _list.Children.Add(_more);
        }
    }

    async void Open(SiteContext site, ContentItem child, bool container)
    {
        if (container) { Shell.Navigator.Navigate(new Route.Browse(child.LocationId ?? child.MainLocationId ?? 0)); return; }
        var target = child.LocationId is { } loc ? new Route.Location(loc) : (Route)new Route.Content(child.Id);
        if (PaneHost.ColumnDefinitions.Count < 2) { Shell.Navigator.Navigate(target); return; }
        _detail.Children.Clear();
        _detail.Children.Add(Ui.Loading());
        try
        {
            var read = child.LocationId is { } l ? await site.Api.GetLocationAsync(l, Cancellation) : await site.Api.GetContentAsync(child.Id, Cancellation);
            var panel = new StackPanel { Spacing = 12, Padding = new Thickness(24, 8, 24, 32), MaxWidth = 720, HorizontalAlignment = HorizontalAlignment.Left };
            var heading = Ui.Heading(read.Value.Name, 2);
            panel.Children.Add(Ui.Row(8, heading, Ui.IconButton("openExternal", S["winOpenFull"], () => Shell.Navigator.Navigate(target), "OpenFull")));
            panel.Children.Add(ContentView.Build(read.Value, site, _classes, r => Shell.Navigator.Navigate(r), u => Rows.OpenLink(site, u), XamlRoot));
            _detail.Children.Clear();
            _detail.Children.Add(new ScrollViewer { Content = panel });
        }
        catch (Exception e)
        {
            _detail.Children.Clear();
            _detail.Children.Add(Ui.Error(e, () => Open(site, child, container)));
        }
    }
}

/// <summary>
/// R3 Content: fields through their renderers, children of a container below, and the actions Share, Bookmark,
/// Open in browser, Save offline, Language, and for editors Edit, Versions, Locations, Translations (spec R3).
/// </summary>
public sealed class ContentReaderPage : ExpPage
{
    protected override double BodyMaxWidth => 760;

    protected override async Task LoadAsync()
    {
        if (!RequireSite()) return;
        var site = Site!;
        ShowLoading();
        ClearCommands();
        Read<ContentItem> read = Parameter switch
        {
            Route.Location l => await site.Api.GetLocationAsync(l.LocationId, Cancellation),
            Route.Content c => await site.Api.GetContentAsync(c.ContentId, Cancellation),
            Route.AliasPath p => await site.Api.ResolvePathAsync(p.Path, Cancellation),
            _ => throw new AppException(AppErrorKind.NotFound),
        };
        var item = read.Value;
        SetTitle(item.Name);
        IReadOnlyList<ContentClassInfo>? classes = null;
        try { classes = (await site.Api.ListClassesAsync(Cancellation)).Value; }
        catch (AppException) { }
        Body.Children.Clear();
        Body.Children.Add(ContentView.Build(item, site, classes, r => Shell.Navigator.Navigate(r), u => Rows.OpenLink(site, u), XamlRoot));
        NoteFreshness(read);
        BuildCommands(site, item);
        if (Rows.IsContainer(item, classes) && item.LocationId is { } loc)
        {
            try
            {
                var children = await site.Api.ListChildrenAsync(loc, 25, 0, null, null, Cancellation);
                if (children.Value.Items.Count > 0)
                {
                    Body.Children.Add(Ui.Heading(S["contentChildren"], 2));
                    foreach (var child in children.Value.Items)
                    {
                        var container = Rows.IsContainer(child, classes);
                        Body.Children.Add(Rows.Content(child, site, () =>
                            Shell.Navigator.Navigate(container ? new Route.Browse(child.LocationId ?? 0) : child.LocationId is { } cl ? new Route.Location(cl) : new Route.Content(child.Id)), container));
                    }
                }
            }
            catch (AppException) { }
        }
    }

    void BuildCommands(SiteContext site, ContentItem item)
    {
        var url = item.Url is { } u && Uri.TryCreate(u, UriKind.Absolute, out var abs) ? abs : null;
        var cacheKeyLocation = item.LocationId;
        if (Services.Config.Features.Share && url is not null)
        {
            AddCommand("share", S["actionShare"], () =>
            {
                if (!Platform.ShareLink(Shell, item.Name, url)) { Platform.CopyText(url.AbsoluteUri); Toast(S["linkCopied"]); }
            }, "Share");
            AddCommand("copy", S["actionCopyLink"], () => { Platform.CopyText(url.AbsoluteUri); Toast(S["linkCopied"]); }, "CopyLink", overflow: true);
        }
        if (Services.Config.Features.Bookmarks)
        {
            var marked = Services.Bookmarks.Contains(site.Site.Id, item.Id);
            AddCommand(marked ? "bookmarked" : "bookmark", marked ? S["actionRemoveBookmark"] : S["actionBookmark"], async () =>
            {
                if (Services.Bookmarks.Contains(site.Site.Id, item.Id))
                {
                    var existing = Services.Bookmarks.All(site.Site.Id).FirstOrDefault(b => b.ContentId == item.Id);
                    Services.Bookmarks.Remove(site.Site.Id, item.Id);
                    if (existing?.ServerId is { } sid && site.SetIsOn("bookmarks") && site.IsSignedIn)
                        try { await site.Reader.RemoveBookmarkAsync(sid); } catch (Exception) { }
                    Toast(S["winBookmarkRemoved"]);
                }
                else
                {
                    var b = new Bookmark { SiteId = site.Site.Id, ContentId = item.Id, LocationId = item.LocationId, Name = item.Name, ClassIdentifier = item.ClassIdentifier };
                    if (site.SetIsOn("bookmarks") && site.IsSignedIn && item.LocationId is { } nodeId)
                        try { b.ServerId = (await site.Reader.AddBookmarkAsync(nodeId)).Int("id"); } catch (Exception) { }
                    Services.Bookmarks.Add(b);
                    Toast(S["winBookmarkAdded"]);
                }
                Refresh();
            }, "Bookmark");
        }
        if (url is not null) AddCommand("openExternal", S["actionOpenInBrowser"], () => _ = Platform.OpenAsync(url), "OpenInBrowser", overflow: true);
        if (Services.Config.Features.Offline && cacheKeyLocation is { } locId)
        {
            var key = OfflineKey(site, locId);
            var pinned = key is not null && site.Cache.IsPinned(key);
            AddCommand(pinned ? "offline" : "download", pinned ? S["actionRemoveOffline"] : S["actionSaveOffline"], async () =>
            {
                if (pinned) { if (key is not null) site.Cache.SetPinned(key, false); Toast(S["winOfflineRemoved"]); Refresh(); return; }
                await Offline.PinAsync(site, item);
                Toast(S["winOfflineSaved"]);
                Refresh();
            }, "SaveOffline", overflow: true);
        }
        if (item.Languages.Count > 1)
        {
            var lang = new AppBarButton { Icon = Ui.Icon("language"), Label = S["contentLanguage"] };
            var menu = new MenuFlyout();
            foreach (var l in item.Languages)
            {
                var mi = new RadioMenuFlyoutItem { Text = l, IsChecked = l == item.Language, GroupName = "lang" };
                mi.Click += async (sender_, args_) =>
                {
                    try
                    {
                        var http = site.Http;
                        var query = new List<KeyValuePair<string, string?>> { new("lang", l), new("imageAliases", "small,large") };
                        var r = await http.GetAsync($"locations/{item.LocationId}", query);
                        if (Core.Content.ContentItem.From(r.Json) is { } translated)
                        {
                            Body.Children.Clear();
                            Body.Children.Add(ContentView.Build(translated, site, null, x => Shell.Navigator.Navigate(x), u => Rows.OpenLink(site, u), XamlRoot));
                        }
                    }
                    catch (Exception e) { ToastError(e); }
                };
                menu.Items.Add(mi);
            }
            lang.Flyout = menu;
            Commands.SecondaryCommands.Add(lang);
        }
        if (site.IsSignedIn && site.Capabilities.EditorAvailable)
        {
            AddCommand("edit", S["actionEdit"], () => Shell.Navigator.Navigate(new Route.Edit(item.Id, null, item.Language)), "Edit");
            if (site.SetIsOn("editorial")) AddCommand("versions", S["actionVersions"], () => Shell.Navigator.Navigate(new Route.Versions(item.Id)), "Versions", overflow: true);
            AddCommand("location", S["actionLocations"], () => Shell.Navigator.Navigate(new Route.Locations(item.Id)), "Locations", overflow: true);
            AddCommand("translate", S["actionTranslations"], () => Shell.Navigator.Navigate(new Route.Translations(item.Id)), "Translations", overflow: true);
        }
        AddRefreshCommand();
    }

    static string? OfflineKey(SiteContext site, int locationId)
        => site.Cache.AllEntries().FirstOrDefault(e => e.Ref == $"location:{locationId}")?.Key;
}

/// <summary>Save offline (spec section 8): the content, its images, its direct relations' summaries; a container's
/// first 50 children.</summary>
static class Offline
{
    public static async Task PinAsync(SiteContext site, ContentItem item)
    {
        if (item.LocationId is not { } loc) return;
        var read = await site.Api.GetLocationAsync(loc);
        foreach (var entry in site.Cache.AllEntries().Where(x => x.Ref == $"location:{loc}")) site.Cache.SetPinned(entry.Key, true, item.Name);
        foreach (var (_, v) in read.Value.Fields)
        {
            switch (FieldInterpreter.Interpret(v))
            {
                case FieldValue.Image img:
                    await ImageLoader.BytesAsync(site, img.UrlFor(App.Services.Config.Media.ImageAlias), pin: true);
                    break;
                case FieldValue.Relations rel:
                    foreach (var r in rel.Items.Take(20))
                    {
                        try
                        {
                            await site.Api.GetContentAsync(r.Id);
                            foreach (var entry in site.Cache.AllEntries().Where(x => x.Ref == $"content:{r.Id}")) site.Cache.SetPinned(entry.Key, true, r.Name);
                        }
                        catch (Exception) { }
                    }
                    break;
            }
        }
        try
        {
            await site.Api.ListChildrenAsync(loc, 50, 0);
            var key = site.Cache.AllEntries().FirstOrDefault(x => x.Key.Contains($"/locations/{loc}/children", StringComparison.Ordinal) && x.Key.Contains("limit=50"))?.Key;
            if (key is not null) site.Cache.SetPinned(key, true, item.Name + " …");
        }
        catch (Exception) { }
    }

    /// <summary>"Refresh all" and the refresh at start (Wi-Fi only by default).</summary>
    public static async Task RefreshAllAsync(SiteContext site)
    {
        foreach (var e in site.Cache.PinnedEntries())
        {
            if (e.Ref is { } r && r.StartsWith("location:", StringComparison.Ordinal) && int.TryParse(r[9..], out var loc))
                try { await site.Api.GetLocationAsync(loc); } catch (Exception) { }
            else if (e.Ref is { } c && c.StartsWith("content:", StringComparison.Ordinal) && int.TryParse(c[8..], out var id))
                try { await site.Api.GetContentAsync(id); } catch (Exception) { }
        }
    }
}

/// <summary>
/// R4 Search: results as you type (300 ms, at least 2 characters), class filter chips, recent searches; offline it
/// searches the saved content and says so (spec R4).
/// </summary>
public sealed class SearchPage : ExpPage
{
    readonly AutoSuggestBox _box = new() { QueryIcon = new SymbolIcon(Symbol.Find), MinHeight = Ui.Target };
    readonly StackPanel _results = new() { Spacing = 8 };
    readonly WrapPanel _filters = new() { Spacing = 8 };
    readonly HashSet<string> _classes = new();
    readonly DispatcherTimer _debounce = new() { Interval = TimeSpan.FromMilliseconds(300) };
    CancellationTokenSource _search = new();

    protected override async Task LoadAsync()
    {
        if (!RequireSite()) return;
        var site = Site!;
        SetTitle(S["navSearch"]);
        Body.Children.Clear();
        _box.PlaceholderText = S["searchHint"];
        AutomationProperties.SetName(_box, S["searchHint"]);
        AutomationProperties.SetAutomationId(_box, "SearchBox");
        _box.TextChanged += (sender_, args) =>
        {
            if (args.Reason != AutoSuggestionBoxTextChangeReason.UserInput) return;
            _debounce.Stop();
            _debounce.Start();
            if (site.SetIsOn("search") && _box.Text.Trim().Length >= 2) _ = SuggestAsync(site);
        };
        _box.QuerySubmitted += (sender_, args) => { _debounce.Stop(); _ = RunAsync(site, args.ChosenSuggestion as string ?? args.QueryText, remember: true); };
        _debounce.Tick += (sender_, args_) => { _debounce.Stop(); _ = RunAsync(site, _box.Text, remember: false); };
        Body.Children.Add(_box);
        Body.Children.Add(_filters);
        Body.Children.Add(_results);
        AutomationProperties.SetLiveSetting(_results, AutomationLiveSetting.Polite);
        var initial = Parameter is Route.Search s ? s : new Route.Search("", Array.Empty<string>());
        foreach (var c in initial.Classes) _classes.Add(c);
        _box.Text = initial.Query;
        _box.Focus(FocusState.Programmatic);
        try
        {
            var classes = (await site.Api.ListClassesAsync(Cancellation)).Value;
            var all = new ToggleButton2(S["searchAllClasses"], _classes.Count == 0);
            all.Button.Click += (sender_, args_) => { _classes.Clear(); RebuildFilterStates(); _ = RunAsync(site, _box.Text, false); };
            _filters.Children.Add(all.Button);
            foreach (var cls in classes.OrderBy(c => c.Name, StringComparer.CurrentCulture).Take(30))
            {
                var chip = new ToggleButton2(cls.Name, _classes.Contains(cls.Identifier)) { Tag = cls.Identifier };
                chip.Button.Click += (sender_, args_) =>
                {
                    if (!_classes.Remove(cls.Identifier)) _classes.Add(cls.Identifier);
                    RebuildFilterStates();
                    _ = RunAsync(site, _box.Text, false);
                };
                _filters.Children.Add(chip.Button);
            }
        }
        catch (AppException) { } // classes closed to anonymous readers (gap G14): no filters
        if (initial.Query.Length >= 2) await RunAsync(site, initial.Query, remember: false);
        else ShowRecent(site);
    }

    void RebuildFilterStates()
    {
        foreach (var b in _filters.Children.OfType<Microsoft.UI.Xaml.Controls.Primitives.ToggleButton>())
            b.IsChecked = b.Tag is string id ? _classes.Contains(id) : _classes.Count == 0;
    }

    async Task SuggestAsync(SiteContext site)
    {
        try { _box.ItemsSource = await site.Reader.SuggestAsync(_box.Text.Trim()); }
        catch (Exception) { }
    }

    void ShowRecent(SiteContext site)
    {
        _results.Children.Clear();
        var recent = Services.Settings.Value.RecentSearches;
        if (recent.Count == 0) return;
        var header = Ui.Row(12, Ui.Heading(S["searchRecent"], 2), Ui.Button(S["searchClearRecent"], null, () =>
        {
            Services.Settings.Update(x => x.RecentSearches.Clear());
            _results.Children.Clear();
        }));
        _results.Children.Add(header);
        foreach (var q in recent)
        {
            var b = Ui.Card(Ui.Row(12, Ui.Icon("clock"), Ui.Text(q, "body")), () => { _box.Text = q; _ = RunAsync(site, q, true); }, q);
            _results.Children.Add(b);
        }
    }

    async Task RunAsync(SiteContext site, string query, bool remember)
    {
        query = query.Trim();
        if (query.Length < 2) { ShowRecent(site); return; }
        _search.Cancel();
        _search = new CancellationTokenSource();
        var ct = _search.Token;
        if (remember) Services.Settings.Update(x => RecentSearches.Add(x.RecentSearches, query));
        _results.Children.Clear();
        _results.Children.Add(Ui.Loading());
        try
        {
            var page = await site.Api.SearchAsync(query, _classes.ToList(), 25, 0, ct);
            if (ct.IsCancellationRequested) return;
            Shell.SetOffline(false);
            _results.Children.Clear();
            if (page.Value.Items.Count == 0)
            {
                _results.Children.Add(Ui.Empty(S.Get("emptySearch", ("query", query)), "search"));
            }
            else
            {
                _results.Children.Add(Ui.Text(S.Get("winResults", ("count", page.Value.Total)), "subhead"));
                foreach (var item in page.Value.Items)
                    _results.Children.Add(Rows.Content(item, site, () => Shell.Navigator.Navigate(item.LocationId is { } l ? new Route.Location(l) : new Route.Content(item.Id))));
            }
            Ui.Announce(_results, page.Value.Items.Count == 0 ? S.Get("emptySearch", ("query", query)) : S.Get("winResults", ("count", page.Value.Total)));
        }
        catch (AppException e) when (e.Kind == AppErrorKind.Offline)
        {
            Shell.SetOffline(true);
            _results.Children.Clear();
            _results.Children.Add(Ui.Banner(S["searchOfflineNote"], InfoBarSeverity.Informational));
            var local = site.Cache.SearchLocal(query);
            if (local.Count == 0) _results.Children.Add(Ui.Empty(S.Get("emptySearch", ("query", query)), "search"));
            foreach (var entry in local.Take(50))
            {
                var r = entry.Ref!;
                Route target = r.StartsWith("location:", StringComparison.Ordinal) ? new Route.Location(int.Parse(r[9..])) : new Route.Content(int.Parse(r[8..]));
                _results.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("offline"), Ui.Text(entry.Title ?? "", "bodyStrong")), () => Shell.Navigator.Navigate(target), entry.Title));
            }
        }
        catch (OperationCanceledException) { }
        catch (Exception e)
        {
            _results.Children.Clear();
            _results.Children.Add(Ui.Error(e, () => _ = RunAsync(site, query, false)));
        }
    }

    /// <summary>A chip that is a toggle button with its label as name.</summary>
    sealed class ToggleButton2
    {
        public Microsoft.UI.Xaml.Controls.Primitives.ToggleButton Button { get; }
        public object? Tag { get => Button.Tag; init => Button.Tag = value; }

        public ToggleButton2(string label, bool isChecked)
        {
            Button = new Microsoft.UI.Xaml.Controls.Primitives.ToggleButton { Content = label, IsChecked = isChecked, MinHeight = 36, CornerRadius = new CornerRadius(18) };
            AutomationProperties.SetName(Button, label);
        }
    }
}

/// <summary>R5 Saved: Bookmarks (local, merged with the server's when the set is on) and Offline (pinned items).</summary>
public sealed class SavedPage : ExpPage
{
    readonly SelectorBar _tabs = new();
    readonly StackPanel _list = new() { Spacing = 8 };

    protected override async Task LoadAsync()
    {
        if (!RequireSite()) return;
        var site = Site!;
        SetTitle(S["navSaved"]);
        Body.Children.Clear();
        _tabs.Items.Clear();
        if (Services.Config.Features.Bookmarks) _tabs.Items.Add(new SelectorBarItem { Text = S["savedBookmarks"], Tag = "b", IsSelected = true });
        if (Services.Config.Features.Offline) _tabs.Items.Add(new SelectorBarItem { Text = S["savedOffline"], Tag = "o", IsSelected = !Services.Config.Features.Bookmarks });
        AutomationProperties.SetAutomationId(_tabs, "SavedTabs");
        _tabs.SelectionChanged += (_, _) => Show(site);
        Body.Children.Add(_tabs);
        Body.Children.Add(_list);
        Show(site);
        if (Services.Config.Features.Bookmarks && site.SetIsOn("bookmarks") && site.IsSignedIn)
        {
            try
            {
                var server = await site.Reader.BookmarksAsync();
                Services.Bookmarks.Merge(site.Site.Id, server.Where(b => b.Str("kind") is null or "node").Select(b => new Bookmark
                {
                    SiteId = site.Site.Id, ServerId = b.Int("id"), LocationId = b.Int("nodeId"), ContentId = b.Int("contentId") ?? 0,
                    Name = b.Str("name") ?? "", ClassIdentifier = b.Str("classIdentifier") ?? "",
                }));
                Show(site);
            }
            catch (Exception) { }
        }
    }

    void Show(SiteContext site)
    {
        _list.Children.Clear();
        var tab = (_tabs.SelectedItem?.Tag as string) ?? "b";
        if (tab == "b")
        {
            var all = Services.Bookmarks.All(site.Site.Id);
            if (all.Count == 0) { _list.Children.Add(Ui.Empty(S["emptyBookmarks"], "bookmark")); return; }
            foreach (var b in all)
            {
                Route target = b.LocationId is { } l ? new Route.Location(l) : new Route.Content(b.ContentId);
                var row = new Grid { ColumnSpacing = 8 };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                row.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("bookmarked"), Ui.Column(2, Ui.Text(b.Name, "bodyStrong"), Ui.Text(Ui.Date(b.AddedAt), "footnote"))),
                    () => Shell.Navigator.Navigate(target), b.Name));
                var remove = Ui.IconButton("discard", S["actionRemoveBookmark"] + ": " + b.Name, () =>
                {
                    Services.Bookmarks.Remove(site.Site.Id, b.ContentId);
                    if (b.ServerId is { } sid && site.SetIsOn("bookmarks")) _ = site.Reader.RemoveBookmarkAsync(sid);
                    Show(site);
                });
                Grid.SetColumn(remove, 1);
                row.Children.Add(remove);
                _list.Children.Add(row);
            }
        }
        else
        {
            var pinned = site.Cache.PinnedEntries().Where(e => e.Ref is not null && e.Title is not null && !e.Title.EndsWith(" …")).ToList();
            _list.Children.Add(Ui.Row(12,
                Ui.Text(S.Get("settingsOfflineUsed", ("used", Ui.Bytes(site.Cache.TotalBytes + site.ImageCache.TotalBytes)), ("limit", Ui.Bytes(Services.Settings.Value.OfflineLimitBytes))), "subhead"),
                Ui.Button(S["winRefreshAll"], "refresh", async () => { await Offline.RefreshAllAsync(site); Toast(S["winRefreshed"]); Show(site); })));
            if (pinned.Count == 0) { _list.Children.Add(Ui.Empty(S["emptyOffline"], "offline")); return; }
            foreach (var e in pinned)
            {
                var r = e.Ref!;
                Route target = r.StartsWith("location:", StringComparison.Ordinal) ? new Route.Location(int.Parse(r[9..])) : new Route.Content(int.Parse(r[8..]));
                var row = new Grid { ColumnSpacing = 8 };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                row.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("offline"), Ui.Column(2, Ui.Text(e.Title!, "bodyStrong"), Ui.Text(Ui.Bytes(e.Bytes) + " · " + Ui.When(e.FetchedAt), "footnote"))),
                    () => Shell.Navigator.Navigate(target), e.Title));
                var remove = Ui.IconButton("discard", S["actionRemove"] + ": " + e.Title, () => { site.Cache.SetPinned(e.Key, false); Show(site); });
                Grid.SetColumn(remove, 1);
                row.Children.Add(remove);
                _list.Children.Add(row);
            }
        }
    }
}

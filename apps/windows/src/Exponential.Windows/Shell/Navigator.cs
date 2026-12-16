// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Operations;
using Exponential.Core.Routing;
using Exponential.Windows.Pages;
using Exponential.Windows.Services;
using Microsoft.UI.Xaml.Controls;

namespace Exponential.Windows.Shell;

/// <summary>Maps the routes of spec 3.3 to screens and keeps the back stack (Escape and the back button).</summary>
public sealed class Navigator(MainWindow window, ContentControl host, AppServices app)
{
    /// <summary>A page and what it was opened with, so Reload can open it again.</summary>
    public sealed record Target(Type Page, object? Parameter);

    Target? _current;
    readonly List<Target> _back = new();

    public bool CanGoBack => _back.Count > 0;

    public void ClearHistory() => _back.Clear();

    /// <summary>Screens are code-built controls shown in a content host; the XAML Frame cannot activate types
    /// without XAML metadata.</summary>
    void Show(Target target)
    {
        Program.Trace("show " + target.Page.Name);
        (host.Content as ExpPage)?.Leave();
        var page = (ExpPage)Activator.CreateInstance(target.Page)!;
        Program.Trace("created " + target.Page.Name);
        host.Content = page;
        Program.Trace("hosted " + target.Page.Name);
        page.Enter(target.Parameter);
        Program.Trace("entered " + target.Page.Name);
    }

    public void Navigate(Route route)
    {
        if (route is Route.Site site)
        {
            window.SwitchSite(site.SiteId);
            return;
        }
        if (route is Route.OAuthCallback) return;
        if (route is Route.SignIn)
        {
            if (host.Content is null) Navigate(new Route.Home());
            window.ShowSignIn();
            return;
        }
        if (route is Route.AddSite add)
        {
            if (host.Content is null) Navigate(new Route.Home());
            window.ShowAddSite(add.Url);
            return;
        }
        if (route.Mode is { } mode && mode != window.Mode) window.SetMode(mode, navigate: false);
        var (page, tag) = route switch
        {
            Route.Home => (typeof(HomePage), "/"),
            Route.Browse => (typeof(BrowsePage), "/browse"),
            Route.Content or Route.Location or Route.AliasPath => (typeof(ContentReaderPage), (string?)null),
            Route.Search => (typeof(SearchPage), "/search"),
            Route.Saved => (typeof(SavedPage), "/saved"),
            Route.Drafts => (typeof(DraftsPage), "/edit/drafts"),
            Route.NewContent => (typeof(CreatePage), "/edit/new"),
            Route.Edit => (typeof(EditPage), (string?)null),
            Route.Versions => (typeof(VersionsPage), (string?)null),
            Route.Media => (typeof(MediaPage), "/edit/media"),
            Route.Locations => (typeof(LocationsPage), (string?)null),
            Route.Translations => (typeof(TranslationsPage), (string?)null),
            Route.Admin { Screen: null } => (typeof(DashboardPage), "/admin"),
            Route.Admin { Screen: "approvals" } => (typeof(ApprovalsPage), "/admin/approvals"),
            Route.Admin { Screen: "notifications" } => (typeof(NotificationsPage), "/admin/notifications"),
            Route.Admin { Screen: "users" } => (typeof(UsersPage), "/admin/users"),
            Route.Admin { Screen: "cache" } => (typeof(CachePage), "/admin/cache"),
            Route.Admin { Screen: "system" } => (typeof(SystemPage), "/admin/system"),
            Route.Settings => (typeof(SettingsPage), "/settings"),
            Route.About => (typeof(AboutPage), "/about"),
            _ => (typeof(HomePage), "/"),
        };
        Open(page, route, tag);
    }

    /// <summary>Opens a screen with a parameter that is not a route (a draft on this device).</summary>
    public void Open(Type page, object? parameter, string? tag = null)
    {
        if (_current is not null) _back.Add(_current);
        if (_back.Count > 50) _back.RemoveAt(0);
        _current = new Target(page, parameter);
        Show(_current);
        window.SyncSelection(tag ?? CurrentTag(parameter));
    }

    static string? CurrentTag(object? parameter) => parameter switch
    {
        Route.Browse => "/browse",
        Route r => r.ToPath(),
        _ => null,
    };

    public bool GoBack()
    {
        if (_back.Count == 0) return false;
        _current = _back[^1];
        _back.RemoveAt(_back.Count - 1);
        if (_current.Parameter is Route r && r.Mode is { } mode && mode != window.Mode) window.SetMode(mode, navigate: false);
        Show(_current);
        window.SyncSelection(CurrentTag(_current.Parameter));
        return true;
    }

    /// <summary>Opens the current screen again (after sign-in, language or appearance changes).</summary>
    public void Reload()
    {
        if (_current is null) return;
        if (_current.Parameter is Route { Mode: { } mode } && window.Mode != mode && !(app.Current?.Capabilities.AvailableModes(app.Config.Modes).Contains(mode) ?? false))
        {
            Navigate(MainWindow.DefaultRoute(AppMode.Reader));
            return;
        }
        Show(_current);
    }
}

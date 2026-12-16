// SPDX-License-Identifier: GPL-2.0-or-later
using System.Text.Json.Nodes;
using Exponential.Core.Json;
using Exponential.Core.Operations;
using Exponential.Core.Routing;
using Exponential.Windows.Services;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;

namespace Exponential.Windows.Pages;

/// <summary>A1 Dashboard: tiles for health, waiting approvals, unread notifications, published this week, most read,
/// cache; each hidden when its set is off, each opens its screen; refreshes every 60 s while visible.</summary>
public sealed class DashboardPage : ExpPage
{
    readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromSeconds(60) };

    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["navDashboard"]);
        ClearCommands();
        AddRefreshCommand();
        if (!_timer.IsEnabled)
        {
            _timer.Tick += (_, _) => Refresh();
            _timer.Start();
        }
        ShowLoading();
        var tiles = new WrapPanel { Spacing = 12 };
        var any = false;
        async Task Tile(string set, string titleKey, string icon, Route? target, Func<Task<string>> value)
        {
            if (!site.SetIsOn(set)) return;
            any = true;
            string text;
            try { text = await value(); }
            catch (Exception e) { text = Ui.Message(e); }
            var content = Ui.Column(6, Ui.Row(8, Ui.Icon(icon, 20), Ui.Text(S[titleKey], "headline")), Ui.Text(text, "title2"));
            var card = Ui.Card(content, target is null ? null : () => Shell.Navigator.Navigate(target), $"{S[titleKey]}: {text}");
            ((FrameworkElement)card).Width = 260;
            ((FrameworkElement)card).MinHeight = 120;
            AutomationProperties.SetAutomationId(card, "Tile_" + titleKey);
            tiles.Children.Add(card);
        }
        await Tile("health", "dashboardHealth", "system", new Route.Admin("system"), async () =>
            AdminService.HealthIsOk(await site.Admin.HealthStatusAsync()) switch { true => S["healthOk"], false => S["healthProblem"], null => "–" });
        await Tile("editorial", "dashboardWaiting", "approvals", new Route.Admin("approvals"), async () =>
        {
            var inbox = await site.Admin.InboxAsync();
            return (inbox.Int("waitingForMe") ?? inbox.Int("total") ?? inbox.Items().Count).ToString(S.Culture);
        });
        await Tile("notifications", "dashboardUnread", "notifications", new Route.Admin("notifications"), async () =>
            ((await site.Admin.UnreadCountAsync()) ?? 0).ToString(S.Culture));
        await Tile("analytics", "dashboardPublished", "publish", null, async () =>
            AdminService.PublishedTotal(await site.Admin.PublishingAsync(7)).ToString(S.Culture));
        await Tile("analytics", "dashboardPopular", "search", null, async () =>
            string.Join(", ", (await site.Admin.PopularAsync(3)).Items().Select(i => i.Str("name") ?? i.Str("title")).OfType<string>()) is { Length: > 0 } t ? t : "–");
        await Tile("cache", "dashboardCache", "cache", new Route.Admin("cache"), async () =>
        {
            var status = await site.Admin.CacheStatusAsync();
            return status.Get("size").Long() is { } bytes ? Ui.Bytes(bytes) : status.Str("status") ?? S["healthOk"];
        });
        Body.Children.Clear();
        if (!any)
        {
            foreach (var set in new[] { "health", "editorial", "notifications", "cache" }) Body.Children.Add(Ui.FeatureOff(set));
            return;
        }
        Body.Children.Add(tiles);
        // the sets that are off, so the administrator knows what to switch on (spec section 15)
        foreach (var set in new[] { "health", "editorial", "notifications", "users", "cache", "analytics" }.Where(x => !site.SetIsOn(x)))
            Body.Children.Add(Ui.FeatureOff(set));
        await Shell.RefreshBadgesAsync();
    }

    protected override void OnLeave() => _timer.Stop();
}

/// <summary>A2 Approvals: items waiting for me first; preview, diff to the published version; approve, reject,
/// comment (set <c>editorial</c>).</summary>
public sealed class ApprovalsPage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["navApprovals"]);
        ClearCommands();
        if (!site.SetIsOn("editorial")) { Body.Children.Clear(); Body.Children.Add(Ui.FeatureOff("editorial")); return; }
        AddRefreshCommand();
        ShowLoading();
        var inbox = await site.Admin.InboxAsync();
        var items = inbox.Items().OrderByDescending(i => i.Bool("waitingForMe") ?? false).ToList();
        Body.Children.Clear();
        if (items.Count == 0) { Body.Children.Add(Ui.Empty(S["emptyApprovals"], "approvals")); return; }
        foreach (var item in items)
        {
            var id = item.Int("id") ?? item.Int("itemId") ?? 0;
            var contentId = item.Int("contentId") ?? item.Path("content", "id").Int();
            var version = item.Int("version") ?? item.Path("content", "version").Int();
            var name = item.Str("name") ?? item.Path("content", "name").Str() ?? $"#{id}";
            var meta = string.Join(" · ", new[] { item.Str("status"), item.Str("creatorName") ?? item.Path("creator", "name").Str(), Ui.When(Core.Content.ContentItem.ParseDate(item.Str("created"))) }
                .Where(x => !string.IsNullOrEmpty(x)));
            var actions = Ui.Row(6,
                Ui.Button(S["approvalsApprove"], "success", async () => await DecideAsync(site, id, true), accent: true),
                Ui.Button(S["approvalsReject"], "error", async () => await DecideAsync(site, id, false)),
                Ui.Button(S["approvalsComment"], "comment", async () =>
                {
                    if (await Ui.PromptAsync(XamlRoot, S["approvalsComment"], S["approvalsCommentHint"], S["actionOk"], multiline: true) is { Length: > 0 } text)
                        try { await site.Admin.CommentAsync(id, text); Toast(S["approvalsDone"]); } catch (Exception e) { ToastError(e); }
                }));
            if (contentId is { } cid && version is { } v)
            {
                actions.Children.Add(Ui.Button(S["editorPreview"], "preview", async () => await PreviewAsync(site, cid, v, name)));
                if (site.SetIsOn("editorial") && v > 1)
                    actions.Children.Add(Ui.Button(S["versionsCompare"], "diff", () => Shell.Navigator.Navigate(new Route.Versions(cid))));
            }
            if (item.Bool("waitingForMe") ?? false) meta = S["dashboardWaiting"] + " · " + meta;
            Body.Children.Add(Ui.Card(Ui.Column(8, Ui.Text(name, "headline"), Ui.Text(meta, "footnote"), actions)));
        }
    }

    async Task DecideAsync(SiteContext site, int id, bool approve)
    {
        var comment = await Ui.PromptAsync(XamlRoot, approve ? S["approvalsApprove"] : S["approvalsReject"], S["approvalsCommentHint"],
            approve ? S["approvalsApprove"] : S["approvalsReject"], multiline: true);
        if (comment is null) return;
        try
        {
            if (approve) await site.Admin.ApproveAsync(id, comment.Length == 0 ? null : comment);
            else await site.Admin.RejectAsync(id, comment.Length == 0 ? null : comment);
            Toast(S["approvalsDone"]);
            Refresh();
            await Shell.RefreshBadgesAsync();
        }
        catch (Exception e) { ToastError(e); }
    }

    async Task PreviewAsync(SiteContext site, int contentId, int version, string name)
    {
        try
        {
            var node = await site.Writer.ReadVersionAsync(contentId, version, null);
            var panel = new StackPanel { Spacing = 8 };
            foreach (var f in node.Get("formFields").Array())
            {
                var value = f.Get("value");
                var text = value.Str("html") is { } h ? Core.RichText.RichTextParser.PlainText(Core.RichText.RichTextParser.Parse(h)) : value.Describe();
                if (string.IsNullOrWhiteSpace(text)) continue;
                panel.Children.Add(Ui.Pair(f.Str("name") ?? f.Str("identifier") ?? "", text));
            }
            await new ContentDialog { XamlRoot = XamlRoot, Title = name, Content = new ScrollViewer { Content = panel, MaxHeight = 600 }, CloseButtonText = S["actionClose"] }.ShowAsync();
        }
        catch (Exception e) { ToastError(e); }
    }
}

/// <summary>A3 Notifications: list with unread filter, mark read, mark all read, dismiss, preferences (set
/// <c>notifications</c>; push is gap G7, so the shell polls the unread count).</summary>
public sealed class NotificationsPage : ExpPage
{
    bool _unreadOnly;

    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["navNotifications"]);
        ClearCommands();
        if (!site.SetIsOn("notifications")) { Body.Children.Clear(); Body.Children.Add(Ui.FeatureOff("notifications")); return; }
        AddCommand("check", S["notificationsMarkAllRead"], async () =>
        {
            try { await site.Admin.MarkAllReadAsync(); Refresh(); await Shell.RefreshBadgesAsync(); } catch (Exception e) { ToastError(e); }
        }, "MarkAllRead");
        AddCommand("settings", S["winPreferences"], () => _ = PreferencesAsync(site), "Preferences", overflow: true);
        AddRefreshCommand();
        ShowLoading();
        var answer = await site.Admin.NotificationsAsync(_unreadOnly);
        Body.Children.Clear();
        var filter = new ToggleSwitch { Header = S["notificationsUnreadOnly"], IsOn = _unreadOnly };
        filter.Toggled += (_, _) => { _unreadOnly = filter.IsOn; Refresh(); };
        Body.Children.Add(filter);
        var items = answer.Items();
        if (items.Count == 0) { Body.Children.Add(Ui.Empty(S["emptyNotifications"], "notifications")); return; }
        foreach (var n in items)
        {
            var id = n.Int("id") ?? 0;
            var read = n.Bool("read") ?? (n.Str("state") is "read");
            var title = n.Str("title") ?? n.Str("subject") ?? n.Str("type") ?? "";
            var body = n.Str("message") ?? n.Str("body") ?? n.Str("text") ?? "";
            var when = Ui.When(Core.Content.ContentItem.ParseDate(n.Str("created") ?? n.Str("createdAt")));
            var head = Ui.Row(8, Ui.Icon(read ? "notifications" : "info", brush: read ? "textSecondary" : "primaryText"), Ui.Text(title, read ? "body" : "bodyStrong"));
            var actions = Ui.Row(4);
            if (!read) actions.Children.Add(Ui.Button(S["notificationsMarkRead"], "check", async () =>
            {
                try { await site.Admin.MarkReadAsync(id); Refresh(); await Shell.RefreshBadgesAsync(); } catch (Exception e) { ToastError(e); }
            }));
            actions.Children.Add(Ui.Button(S["notificationsDismiss"], "close", async () =>
            {
                try { await site.Admin.DismissAsync(id); Refresh(); await Shell.RefreshBadgesAsync(); } catch (Exception e) { ToastError(e); }
            }));
            if (n.Int("contentId") is { } cid) actions.Children.Add(Ui.Button(S["winOpen"], "openExternal", () => Shell.Navigator.Navigate(new Route.Content(cid))));
            var card = Ui.Card(Ui.Column(6, head, Ui.Text(body, "body"), Ui.Text(when, "footnote"), actions));
            AutomationProperties.SetName(card, (read ? "" : S["dashboardUnread"] + ": ") + title);
            Body.Children.Add(card);
        }
    }

    async Task PreferencesAsync(SiteContext site)
    {
        try
        {
            var types = (await site.Admin.NotificationTypesAsync()).Items();
            var prefs = await site.Admin.NotificationPreferencesAsync();
            var panel = new StackPanel { Spacing = 6 };
            var boxes = new List<(string Type, CheckBox Box)>();
            foreach (var t in types)
            {
                var key = t.Str("type") ?? t.Str("identifier") ?? t.Str() ?? "";
                var on = prefs.Get(key).Bool() ?? prefs.Path("types", key).Bool() ?? true;
                var box = new CheckBox { Content = t.Str("name") ?? key, IsChecked = on };
                boxes.Add((key, box));
                panel.Children.Add(box);
            }
            var dialog = new ContentDialog { XamlRoot = XamlRoot, Title = S["winPreferences"], Content = new ScrollViewer { Content = panel, MaxHeight = 500 },
                PrimaryButtonText = S["actionSave"], CloseButtonText = S["actionCancel"], DefaultButton = ContentDialogButton.Primary };
            if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
            var body = new JsonObject();
            var typesObject = new JsonObject();
            foreach (var (type, box) in boxes) typesObject[type] = box.IsChecked == true;
            body["types"] = typesObject;
            await site.Admin.SetNotificationPreferencesAsync(body);
            Toast(S["winDone"]);
        }
        catch (Exception e) { ToastError(e); }
    }
}

/// <summary>A4 Users: search, groups, a read-only profile card; email only when the server sends it (set <c>users</c>;
/// editing users and roles is gap G8). Nothing of it is cached offline (spec 16).</summary>
public sealed class UsersPage : ExpPage
{
    readonly AutoSuggestBox _box = new() { QueryIcon = new SymbolIcon(Symbol.Find), MinHeight = Ui.Target };
    readonly StackPanel _results = new() { Spacing = 8 };

    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["navUsers"]);
        ClearCommands();
        Body.Children.Clear();
        if (!site.SetIsOn("users")) { Body.Children.Add(Ui.FeatureOff("users")); return; }
        _box.PlaceholderText = S["usersSearchHint"];
        AutomationProperties.SetName(_box, S["usersSearchHint"]);
        AutomationProperties.SetAutomationId(_box, "UserSearch");
        _box.QuerySubmitted += async (_, args) => await SearchAsync(site, args.QueryText);
        Body.Children.Add(_box);
        Body.Children.Add(_results);
        AutomationProperties.SetLiveSetting(_results, AutomationLiveSetting.Polite);
        await SearchAsync(site, "");
        try
        {
            var groups = (await site.Admin.GroupsAsync()).Items();
            if (groups.Count == 0) return;
            Body.Children.Add(Ui.Heading(S["usersGroups"], 2));
            foreach (var g in groups.Take(50))
                Body.Children.Add(Ui.Text((g.Str("name") ?? "") + (g.Int("count") is { } c ? $" ({c})" : ""), "body"));
        }
        catch (Exception) { }
    }

    async Task SearchAsync(SiteContext site, string query)
    {
        _results.Children.Clear();
        _results.Children.Add(Ui.Loading());
        try
        {
            var users = (await site.Admin.UsersAsync(query)).Items();
            _results.Children.Clear();
            if (users.Count == 0) _results.Children.Add(Ui.Empty(S.Get("emptySearch", ("query", query)), "users"));
            foreach (var u in users)
            {
                var id = u.Int("id") ?? 0;
                var name = u.Str("name") ?? u.Str("login") ?? $"#{id}";
                var sub = string.Join(" · ", new[] { u.Str("login"), (u.Bool("enabled") ?? true) ? S["usersEnabled"] : S["usersDisabled"] }.Where(x => !string.IsNullOrEmpty(x)));
                _results.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("user"), Ui.Column(2, Ui.Text(name, "bodyStrong"), Ui.Text(sub, "footnote"))),
                    () => _ = ProfileAsync(site, id, name), name));
            }
        }
        catch (Exception e)
        {
            _results.Children.Clear();
            _results.Children.Add(Ui.Error(e, () => _ = SearchAsync(site, query)));
        }
    }

    async Task ProfileAsync(SiteContext site, int id, string name)
    {
        try
        {
            var u = await site.Admin.UserAsync(id);
            var panel = new StackPanel { Spacing = 8 };
            panel.Children.Add(Ui.Pair(S["winName"], u.Str("name") ?? name));
            if (u.Str("login") is { } login) panel.Children.Add(Ui.Pair("Login", login));
            if (u.Str("email") is { } email) panel.Children.Add(Ui.Pair(S["winEmail"], email));
            panel.Children.Add(Ui.Pair(S["usersEnabled"], (u.Bool("enabled") ?? true) ? S["winYes"] : S["winNo"]));
            var groups = string.Join(", ", u.Get("groups").Array().Select(g => g.Str("name") ?? g.Str()).OfType<string>());
            if (groups.Length > 0) panel.Children.Add(Ui.Pair(S["usersGroups"], groups));
            if (Core.Content.ContentItem.ParseDate(u.Str("lastLogin") ?? u.Str("lastVisit")) is { } last) panel.Children.Add(Ui.Pair(S["winLastLogin"], Ui.When(last)));
            await new ContentDialog { XamlRoot = XamlRoot, Title = name, Content = panel, CloseButtonText = S["actionClose"] }.ShowAsync();
        }
        catch (Exception e) { ToastError(e); }
    }
}

/// <summary>A5 Cache: status and purge (whole site, a subtree, cache tags) after a confirmation that says exactly
/// what is purged (set <c>cache</c>).</summary>
public sealed class CachePage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite() || !RequireSignIn()) return;
        var site = Site!;
        SetTitle(S["navCache"]);
        ClearCommands();
        if (!site.SetIsOn("cache")) { Body.Children.Clear(); Body.Children.Add(Ui.FeatureOff("cache")); return; }
        AddRefreshCommand();
        ShowLoading();
        var status = await site.Admin.CacheStatusAsync();
        Body.Children.Clear();
        var list = new StackPanel { Spacing = 6 };
        foreach (var (key, value) in status as JsonObject ?? new JsonObject())
        {
            var text = value is JsonValue ? value.Str() ?? "" : value.Describe();
            if (text.Length > 0) list.Children.Add(Ui.Pair(key, text.Length > 300 ? text[..300] + "…" : text));
        }
        Body.Children.Add(Ui.Card(list));
        Body.Children.Add(Ui.Button(S["cachePurgeAll"], "cache", async () => await PurgeAsync(site, S["cachePurgeAll"], Array.Empty<string>(), true, null), automationId: "PurgeAll"));
        Body.Children.Add(Ui.Button(S["cachePurgeSubtree"], "browse", async () =>
        {
            if (await Pickers.PickLocationAsync(XamlRoot, site) is { } p)
                await PurgeAsync(site, $"{S["cachePurgeSubtree"]}: {p.Name} (#{p.LocationId})", new[] { $"p{p.LocationId}" }, false, p.LocationId);
        }, automationId: "PurgeSubtree"));
        var tags = new TextBox { Header = S["cachePurgeTags"], PlaceholderText = S["cachePurgeTagsHint"], MinWidth = 320 };
        AutomationProperties.SetAutomationId(tags, "PurgeTags");
        Body.Children.Add(Ui.Row(8, tags, Ui.Button(S["cachePurgeTags"], "tag", async () =>
        {
            var tagList = tags.Text.Split(',', StringSplitOptions.RemoveEmptyEntries).Select(t => t.Trim()).Where(t => t.Length > 0).ToList();
            if (tagList.Count > 0) await PurgeAsync(site, string.Join(", ", tagList), tagList, false, null);
        })));
    }

    async Task PurgeAsync(SiteContext site, string what, IReadOnlyList<string> tags, bool all, int? subtree)
    {
        if (!await Ui.ConfirmAsync(XamlRoot, S["navCache"], S.Get("cachePurgeConfirm", ("what", what)), S["winPurge"], destructive: true)) return;
        try
        {
            await site.Admin.PurgeAsync(tags, all, subtree);
            Toast(S["cachePurged"]);
            Refresh();
        }
        catch (Exception e) { ToastError(e); }
    }
}

/// <summary>A6 System: health checks, versions and schema hash, feature sets on, siteaccess and languages, and the
/// diagnostic summary to copy (no secrets, no personal data).</summary>
public sealed class SystemPage : ExpPage
{
    protected override async Task LoadAsync()
    {
        if (!RequireSite()) return;
        var site = Site!;
        SetTitle(S["navSystem"]);
        ClearCommands();
        AddRefreshCommand();
        ShowLoading();
        await Services.DiscoverAsync(site, force: true);
        JsonNode? health = null;
        if (site.SetIsOn("health"))
        {
            try { health = await site.Admin.HealthStatusAsync(); } catch (Exception) { }
        }
        Body.Children.Clear();
        if (!site.SetIsOn("health")) Body.Children.Add(Ui.FeatureOff("health"));
        var v = site.Version;
        var info = Ui.Column(6,
            Ui.Pair(S["systemVersion"], v?.Kernel ?? "–"),
            Ui.Pair(S["systemApi"], v is null ? "–" : v.Api.ToString(S.Culture)),
            Ui.Pair(S["systemSchema"], v?.SchemaHash ?? "–"),
            Ui.Pair(S["systemSiteaccess"], site.Capabilities.SiteaccessName ?? v?.Siteaccess ?? "–"),
            Ui.Pair(S["systemLanguages"], site.Capabilities.Languages.Count == 0 ? "–" : string.Join(", ", site.Capabilities.Languages)),
            Ui.Pair(S["systemFeatureSets"], site.Capabilities.FeatureSets.Count == 0 ? S["systemNone"] : string.Join(", ", site.Capabilities.FeatureSets.OrderBy(x => x))));
        Body.Children.Add(Ui.Card(info));
        if (health is not null)
        {
            Body.Children.Add(Ui.Heading(S["systemChecks"], 2));
            var ok = AdminService.HealthIsOk(health);
            Body.Children.Add(Ui.Row(8, Ui.Icon(ok == false ? "warning" : "success", brush: ok == false ? "warning" : "success"),
                Ui.Text(ok == false ? S["healthProblem"] : S["healthOk"], "bodyStrong")));
            foreach (var c in health.Get("checks").Array())
            {
                var good = c.Bool("ok") ?? string.Equals(c.Str("status"), "ok", StringComparison.OrdinalIgnoreCase);
                var line = Ui.Row(8, Ui.Icon(good ? "success" : "error", brush: good ? "success" : "danger"),
                    Ui.Text((c.Str("name") ?? "") + (c.Str("message") is { } m ? ": " + m : ""), "body"));
                AutomationProperties.SetName(line, $"{c.Str("name")}: {(good ? S["healthOk"] : S["healthProblem"])}");
                Body.Children.Add(line);
            }
        }
        Body.Children.Add(Ui.Button(S["systemCopy"], "copy", () =>
        {
            Platform.CopyText(AdminService.DiagnosticSummary(site.Site, site.Version, health, site.Capabilities.FeatureSets, Services.Build.Version));
            Toast(S["systemCopied"]);
        }, automationId: "CopyDiagnostics"));
    }
}

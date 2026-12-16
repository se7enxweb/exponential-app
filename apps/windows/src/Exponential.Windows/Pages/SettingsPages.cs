// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Routing;
using Exponential.Windows.Icons;
using Exponential.Windows.Services;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;

namespace Exponential.Windows.Pages;

/// <summary>
/// S1 Settings: sites (add, remove, reorder, default, sign-in, loopback opt-in), account, appearance (system/light/
/// dark, high contrast), language, text size 85–200 %, offline storage (used, limit, clear), data saver, about.
/// </summary>
public sealed class SettingsPage : ExpPage
{
    protected override double BodyMaxWidth => 860;

    protected override Task LoadAsync()
    {
        SetTitle(S["navSettings"]);
        ClearCommands();
        Body.Children.Clear();
        Sites();
        Account();
        Appearance();
        Offline();
        Body.Children.Add(Ui.Heading(S["winHelpDocs"], 2));
        var help = Ui.Button(S["winDocsSite"], "openExternal", () => _ = Platform.OpenAsync(new Uri(Services.Config.Support.DocsUrl)), automationId: "SettingsDocs");
        ToolTipService.SetToolTip(help, Services.Config.Support.DocsUrl + " (F1)");
        Body.Children.Add(help);
        Body.Children.Add(Ui.Heading(S["settingsAbout"], 2));
        Body.Children.Add(Ui.Text(S["settingsPrivacy"], "body"));
        Body.Children.Add(Ui.Row(8,
            Ui.Button(S["aboutTitle"], "about", () => Shell.Navigator.Navigate(new Route.About()), automationId: "OpenAbout"),
            Ui.Link(S["settingsSource"], new Uri(Services.Config.App.SourceUrl)),
            Ui.Link(S["winPrivacyPolicy"], new Uri(Services.Config.App.PrivacyUrl))));
        return Task.CompletedTask;
    }

    void Sites()
    {
        Body.Children.Add(Ui.Heading(S["sitesTitle"], 2));
        var settings = Services.Settings.Value;
        var sites = settings.Sites.ToList();
        for (var i = 0; i < sites.Count; i++)
        {
            var stored = sites[i];
            var index = i;
            var isCurrent = stored.Id == settings.CurrentSiteId;
            var header = Ui.Row(8, Ui.Icon("site"), Ui.Text(stored.Name, "headline"));
            if (isCurrent) header.Children.Add(Ui.Text("· " + S["winCurrentSite"], "footnote"));
            var actions = Ui.Row(4);
            if (!isCurrent) actions.Children.Add(Ui.Button(S["winUseSite"], "check", () => Shell.SwitchSite(stored.Id)));
            if (index > 0) actions.Children.Add(Ui.IconButton("up", S["winMoveUp"] + ": " + stored.Name, () => Move(index, -1)));
            if (index < sites.Count - 1) actions.Children.Add(Ui.IconButton("down", S["winMoveDown"] + ": " + stored.Name, () => Move(index, 1)));
            if (!stored.IsPreset || Services.Config.Sites.AllowUserSites)
                if (sites.Count > 1 && !(stored.IsPreset && !Services.Config.Sites.AllowUserSites))
                    actions.Children.Add(Ui.IconButton("discard", S["actionRemove"] + ": " + stored.Name, async () =>
                    {
                        if (!await Ui.ConfirmAsync(XamlRoot, S["actionRemove"], stored.Name, S["actionRemove"], destructive: true)) return;
                        if (AppServices.ToDescriptor(stored) is { } d) { Services.Sessions.SignOut(d); Services.Context(d).Cache.RemoveAll(); Services.Context(d).ImageCache.RemoveAll(); }
                        Services.ForgetContext(stored.Id);
                        Services.Settings.Update(x =>
                        {
                            x.Sites.RemoveAll(s => s.Id == stored.Id);
                            if (x.CurrentSiteId == stored.Id) x.CurrentSiteId = x.Sites.FirstOrDefault()?.Id;
                        });
                        Shell.RefreshSites();
                        Refresh();
                    }));
            var loopback = new ToggleSwitch { Header = S["winLoopback"], IsOn = stored.UseLoopbackRedirect };
            AutomationProperties.SetHelpText(loopback, S.Get("winLoopbackHelp", ("uri", Services.Config.LoopbackRedirectUri)));
            loopback.Toggled += (sender_, args_) =>
            {
                Services.Settings.Update(x => { if (x.Sites.FirstOrDefault(s => s.Id == stored.Id) is { } e) e.UseLoopbackRedirect = loopback.IsOn; });
                Services.ForgetContext(stored.Id);
            };
            var clientId = new TextBox { Header = S["winClientId"], Text = stored.ClientId ?? "exponential-app", Width = 260 };
            clientId.LostFocus += (sender_, args_) =>
            {
                var value = clientId.Text.Trim();
                Services.Settings.Update(x => { if (x.Sites.FirstOrDefault(s => s.Id == stored.Id) is { } e) e.ClientId = value.Length == 0 ? null : value; });
                Services.ForgetContext(stored.Id);
            };
            var card = Ui.Card(Ui.Column(8, header, Ui.Text(stored.BaseUrl, "footnote"), actions,
                new Expander
                {
                    Header = S["winAdvanced"],
                    HorizontalAlignment = HorizontalAlignment.Stretch,
                    HorizontalContentAlignment = HorizontalAlignment.Left,
                    Content = Ui.Column(8, clientId, loopback, Ui.Text(S.Get("winLoopbackHelp", ("uri", Services.Config.LoopbackRedirectUri)), "footnote")),
                }));
            AutomationProperties.SetName(card, stored.Name);
            Body.Children.Add(card);
        }
        if (Services.Config.Sites.AllowUserSites)
            Body.Children.Add(Ui.Button(S["actionAddSite"], "create", async () =>
            {
                if (await SiteDialogs.AddSiteAsync(XamlRoot) is { } id) { Shell.SwitchSite(id); }
            }, automationId: "AddSite"));
    }

    void Move(int index, int delta)
    {
        Services.Settings.Update(x =>
        {
            var j = index + delta;
            if (j < 0 || j >= x.Sites.Count) return;
            (x.Sites[index], x.Sites[j]) = (x.Sites[j], x.Sites[index]);
        });
        Shell.RefreshSites();
        Refresh();
    }

    void Account()
    {
        Body.Children.Add(Ui.Heading(S["settingsAccount"], 2));
        if (Site is not { } site) return;
        var signedIn = Services.Sessions.IsSignedIn(site.Site);
        if (signedIn)
        {
            var name = site.Capabilities.User?.Name ?? Services.Sessions.CredentialFor(site.Site)?.UserName ?? "";
            Body.Children.Add(Ui.Text(name.Length > 0 ? S.Get("signedInAs", ("name", name)) : S["settingsAccount"], "body"));
            Body.Children.Add(Ui.Button(S["actionSignOut"], "signout", async () =>
            {
                await SignInService.SignOutAsync(Services, site);
                Shell.AfterSignInChange();
                Toast(S["winSignedOut"]);
            }, automationId: "SignOut"));
        }
        else
        {
            Body.Children.Add(Ui.Text(S["notSignedIn"], "body"));
            Body.Children.Add(Ui.Button(S["actionSignIn"], "signin", async () =>
            {
                if (await SiteDialogs.SignInAsync(XamlRoot, site)) Shell.AfterSignInChange();
            }, accent: true, automationId: "SignIn"));
        }
    }

    void Appearance()
    {
        var settings = Services.Settings.Value;
        Body.Children.Add(Ui.Heading(S["settingsAppearance"], 2));
        var theme = new RadioButtons { Header = S["settingsAppearance"], MaxColumns = 3 };
        foreach (var (key, label) in new[] { ("system", S["settingsThemeSystem"]), ("light", S["settingsThemeLight"]), ("dark", S["settingsThemeDark"]) })
            theme.Items.Add(new RadioButton { Content = label, Tag = key, IsChecked = settings.Theme == key });
        theme.SelectionChanged += (sender_, args_) =>
        {
            if (theme.SelectedItem is RadioButton { Tag: string key })
            {
                Services.Settings.Update(x => x.Theme = key);
                Shell.ApplyRequestedTheme();
            }
        };
        AutomationProperties.SetAutomationId(theme, "Theme");
        Body.Children.Add(theme);

        var contrast = new ToggleSwitch { Header = S["settingsHighContrast"], IsOn = settings.HighContrast };
        AutomationProperties.SetAutomationId(contrast, "HighContrast");
        contrast.Toggled += (_, _) => { Services.Settings.Update(x => x.HighContrast = contrast.IsOn); Shell.Rebuild(); };
        Body.Children.Add(contrast);
        Body.Children.Add(Ui.Text(S["winSystemContrastNote"], "footnote"));

        var language = new ComboBox { Header = S["settingsLanguage"], MinWidth = 240 };
        foreach (var (key, label) in new[] { ("system", S["settingsLanguageSystem"]), ("en", "English"), ("de", "Deutsch") })
            language.Items.Add(new ComboBoxItem { Content = label, Tag = key, IsSelected = settings.Language == key });
        language.SelectionChanged += (sender_, args_) =>
        {
            if (language.SelectedItem is ComboBoxItem { Tag: string key } && key != Services.Settings.Value.Language)
            {
                Services.Settings.Update(x => x.Language = key);
                Shell.Rebuild();
            }
        };
        AutomationProperties.SetAutomationId(language, "Language");
        Body.Children.Add(language);

        // follows the system text size; the in-app override goes from 85 % to 200 % (spec S1, 12)
        var size = new Slider { Header = S["settingsTextSize"], Minimum = 85, Maximum = 200, StepFrequency = 5, Value = settings.TextScale * 100, MaxWidth = 420, HorizontalAlignment = HorizontalAlignment.Left };
        size.ThumbToolTipValueConverter = new PercentConverter();
        AutomationProperties.SetAutomationId(size, "TextSize");
        var apply = Ui.Button(S["winApply"], "check", () =>
        {
            Services.Settings.Update(x => x.TextScale = Math.Round(size.Value) / 100.0);
            Shell.Rebuild();
        });
        Body.Children.Add(Ui.Row(12, size, apply));
    }

    void Offline()
    {
        var settings = Services.Settings.Value;
        Body.Children.Add(Ui.Heading(S["settingsOffline"], 2));
        var used = Services.OfflineBytesUsed();
        Body.Children.Add(Ui.Text(S.Get("settingsOfflineUsed", ("used", Ui.Bytes(used)), ("limit", Ui.Bytes(settings.OfflineLimitBytes))), "body"));
        // 50 MB to 2 GB (spec 8)
        var steps = new long[] { 50, 100, 200, 500, 1024, 2048 };
        var limit = new ComboBox { Header = S["winOfflineLimit"], MinWidth = 200 };
        foreach (var mb in steps)
            limit.Items.Add(new ComboBoxItem { Content = Ui.Bytes(mb * 1024 * 1024), Tag = mb, IsSelected = settings.OfflineLimitBytes == mb * 1024 * 1024 });
        limit.SelectionChanged += (sender_, args_) =>
        {
            if (limit.SelectedItem is ComboBoxItem { Tag: long mb }) Services.SetLimit(mb * 1024 * 1024);
        };
        Body.Children.Add(limit);
        Body.Children.Add(Ui.Button(S["settingsOfflineClear"], "discard", async () =>
        {
            if (!await Ui.ConfirmAsync(XamlRoot, S["settingsOfflineClear"], S["settingsOfflineClear"] + "?", S["actionDelete"], destructive: true)) return;
            foreach (var site in Services.Sites) { var c = Services.Context(site); c.Cache.RemoveAll(); c.ImageCache.RemoveAll(); }
            Toast(S["winDone"]);
            Refresh();
        }, automationId: "ClearOffline"));
        var saver = new ToggleSwitch { Header = S["settingsDataSaver"], IsOn = settings.DataSaver };
        saver.Toggled += (_, _) => Services.Settings.Update(x => x.DataSaver = saver.IsOn);
        Body.Children.Add(saver);
        var wifi = new ToggleSwitch { Header = S["winRefreshWifiOnly"], IsOn = settings.RefreshPinnedOnWifiOnly };
        wifi.Toggled += (_, _) => Services.Settings.Update(x => x.RefreshPinnedOnWifiOnly = wifi.IsOn);
        Body.Children.Add(wifi);
    }

    sealed class PercentConverter : Microsoft.UI.Xaml.Data.IValueConverter
    {
        public object Convert(object value, Type targetType, object parameter, string language) => $"{value:0} %";
        public object ConvertBack(object value, Type targetType, object parameter, string language) => throw new NotSupportedException();
    }
}

/// <summary>
/// S2 About (spec S2, required): program, version block from the generated build-info file, copyright, the full
/// license text, credits with the generated contributors and the open-source components, support, extending, build
/// your own, links. Each section has a heading; the version block reads as one sentence.
/// </summary>
public sealed class AboutPage : ExpPage
{
    protected override double BodyMaxWidth => 760;

    protected override async Task LoadAsync()
    {
        var b = Services.Build;
        var c = Services.Config;
        SetTitle(S["aboutTitle"]);
        ClearCommands();
        Body.Children.Clear();

        // 1 Program
        var icon = new Image { Width = 64, Height = 64, Source = new Microsoft.UI.Xaml.Media.Imaging.BitmapImage(new Uri("ms-appx:///Assets/AppIcon.png")) };
        AutomationProperties.SetAccessibilityView(icon, AccessibilityView.Raw);
        Body.Children.Add(Ui.Row(16, icon, Ui.Column(2, Ui.Heading(c.Windows.DisplayName, 2), Ui.Text(S["aboutBuiltOn"], "subhead"))));

        // 2 Version
        Body.Children.Add(Ui.Heading(S["aboutVersionHeading"], 2));
        var release = b.Tag ?? S["aboutDevelopmentBuild"];
        var lines = new[]
        {
            (S["aboutVersionNumber"], b.Version),
            (S["aboutBranchVersion"], b.BranchVersion),
            (S["aboutReleaseVersion"], release),
            (b.IsRelease ? S["aboutReleaseDate"] : S["aboutBuildDate"], b.Released),
        };
        // one text element, so a screen reader reads the version block as one sentence (spec S2)
        var block = Ui.Text(string.Join("\n", lines.Select(l => $"{l.Item1}: {l.Item2}")), "body", selectable: true);
        var sentence = string.Join(". ", lines.Select(l => $"{l.Item1}: {l.Item2}")) + ".";
        AutomationProperties.SetName(block, sentence);
        AutomationProperties.SetAutomationId(block, "VersionBlock");
        Body.Children.Add(block);
        Body.Children.Add(Ui.Button(S["aboutCopyVersion"], "copy", () =>
        {
            Platform.CopyText(string.Join("\n", lines.Select(l => $"{l.Item1}: {l.Item2}")));
            Toast(S["aboutCopied"]);
        }, automationId: "CopyVersion"));

        // Documentation (spec S2 section 3): directly under the version block, the documentation site first and prominent
        Body.Children.Add(Ui.Heading(S["winDocumentation"], 2));
        var docs = Ui.Button(S["winDocsSite"], "openExternal", () => _ = Platform.OpenAsync(new Uri(c.Support.DocsUrl)), accent: true, automationId: "AboutDocs");
        AutomationProperties.SetHelpText(docs, c.Support.DocsUrl);
        ToolTipService.SetToolTip(docs, c.Support.DocsUrl);
        Body.Children.Add(Ui.Column(2, docs, Ui.Text(c.Support.DocsUrl, "footnote", selectable: true)));
        Body.Children.Add(Link(S["winHeadlessGuide"], c.Support.HeadlessGuideUrl, "AboutHeadlessGuide"));
        Body.Children.Add(Link(S["winOAuthGuide"], c.Support.OAuthGuideUrl, "AboutOAuthGuide"));
        Body.Children.Add(Link("eZpedia", c.Support.WikiUrl, "AboutEzpedia"));
        Body.Children.Add(Link("exponential.earth", c.Support.WebsiteUrl, "AboutWebsiteTop"));

        // Try it online (spec S2 section 4)
        Body.Children.Add(Ui.Heading(S["winTryOnline"], 2));
        Body.Children.Add(Link(S["winTryOnlineDemo"], c.Support.TryOnlineUrl, "AboutTryOnline"));
        Body.Children.Add(Link(S["winTryOnlineWeb"], c.Support.TryWebUrl, "AboutTryWeb"));
        Body.Children.Add(Link(S["winTryOnlineWebAbout"], c.Support.WebAppAboutUrl, "AboutTryWebAbout"));

        // 3 Copyright
        Body.Children.Add(Ui.Heading(S["aboutCopyright"], 2));
        Body.Children.Add(Ui.Text(c.CopyrightLine(b.BuildYear), "body", selectable: true));

        // 4 License: the full text, bundled
        Body.Children.Add(Ui.Heading(S["aboutLicense"], 2));
        Body.Children.Add(Ui.Text(S["aboutLicenseName"], "bodyStrong"));
        Body.Children.Add(Ui.Text(S["aboutLicenseSummary"], "body"));
        var licenseText = await ReadBundledAsync(Path.Combine("Assets", "Legal", "LICENSE.txt"));
        Body.Children.Add(new Expander
        {
            Header = S["aboutLicenseRead"],
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Content = new ScrollViewer { MaxHeight = 480, Content = Ui.Text(licenseText ?? "GPL-2.0-or-later", "mono", selectable: true) },
        });

        // 5 Credits
        Body.Children.Add(Ui.Heading(S["aboutCredits"], 2));
        Body.Children.Add(Ui.Text(S["aboutCreditsBody"], "body"));
        Body.Children.Add(Ui.Heading(S["aboutContributors"], 3));
        Body.Children.Add(Ui.Text(string.Join(", ", b.Contributors), "body", selectable: true));
        Body.Children.Add(Ui.Heading(S["aboutComponents"], 3));
        var notices = await ReadBundledAsync("THIRD-PARTY-NOTICES.txt");
        Body.Children.Add(new Expander
        {
            Header = S["aboutComponents"],
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Content = Ui.Text((notices ?? "") + $"\n\nLucide {LucideGlyphs.LucideVersion}", "footnote", selectable: true),
        });

        // 6 Support
        Body.Children.Add(Ui.Heading(S["aboutSupport"], 2));
        Body.Children.Add(Ui.Link(S["aboutForum"], new Uri(c.Support.ForumUrl)));
        Body.Children.Add(Ui.Link(S["aboutWiki"], new Uri(c.Support.WikiUrl)));
        Body.Children.Add(Ui.Link(S["aboutIssues"], new Uri(c.Support.IssuesUrl)));
        Body.Children.Add(Ui.Link(S["aboutCommercial"], new Uri(c.Support.CommercialUrl)));

        // 7 Extending
        Body.Children.Add(Ui.Heading(S["aboutExtending"], 2));
        Body.Children.Add(Ui.Text(S["aboutExtendingBody"], "body"));

        // 8 Build your own
        Body.Children.Add(Ui.Heading(S["aboutBuildOwn"], 2));
        Body.Children.Add(Ui.Text(S["aboutBuildOwnBody"], "body", selectable: true));
        Body.Children.Add(Ui.Link(S["aboutStoreChecklist"], new Uri(c.App.SourceUrl.TrimEnd('/') + "/blob/main/store/OWNER-CHECKLIST.md")));
        Body.Children.Add(Ui.Link(S["aboutSourceCode"], new Uri(c.App.SourceUrl)));

        // 9 Links
        Body.Children.Add(Ui.Heading(S["aboutLinks"], 2));
        Body.Children.Add(Ui.Link(S["aboutWebsite"], new Uri(c.Support.WebsiteUrl)));
        Body.Children.Add(Ui.Link(S["aboutDocs"], new Uri(c.Support.DocsUrl)));
    }

    /// <summary>A visible link with its label and its address (spec S2); the address is also its help text.</summary>
    static FrameworkElement Link(string label, string url, string automationId)
    {
        var l = Ui.Link(label, new Uri(url));
        AutomationProperties.SetAutomationId(l, automationId);
        AutomationProperties.SetHelpText(l, url);
        return Ui.Column(0, l, Ui.Text(url, "footnote", selectable: true));
    }

    static async Task<string?> ReadBundledAsync(string relative)
    {
        var path = Path.Combine(Platform.AppDirectory, relative);
        try { return File.Exists(path) ? await File.ReadAllTextAsync(path) : null; }
        catch (Exception) { return null; }
    }
}

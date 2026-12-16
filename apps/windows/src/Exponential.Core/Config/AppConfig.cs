// SPDX-License-Identifier: GPL-2.0-or-later
using System.Reflection;
using System.Text.Json.Nodes;
using Exponential.Core.Json;

namespace Exponential.Core.Config;

/// <summary>
/// The white-label configuration (spec section 14), read from <c>config/app.config.json</c>. Missing keys take the
/// defaults of the spec; unknown keys are ignored with a warning. Nothing else in the app names a brand.
/// </summary>
public sealed record AppConfig
{
    public required AppInfo App { get; init; }
    public required SupportLinks Support { get; init; }
    public required BrandInfo Brand { get; init; }
    public required SitesConfig Sites { get; init; }
    public required ModesConfig Modes { get; init; }
    public required FeaturesConfig Features { get; init; }
    public required MediaConfig Media { get; init; }
    public required WindowsConfig Windows { get; init; }
    public IReadOnlyList<string> Locales { get; init; } = new[] { "en", "de" };
    public string DefaultLocale { get; init; } = "en";
    public IReadOnlyList<string> Warnings { get; init; } = Array.Empty<string>();

    public sealed record AppInfo(string Name, string ShortName, string BundleId, string UrlScheme, string WebOrigin,
        string SupportUrl, string PrivacyUrl, string SourceUrl, string CopyrightHolder, int CopyrightStartYear);

    public sealed record SupportLinks(string ForumUrl, string WikiUrl, string IssuesUrl, string CommercialUrl,
        string WebsiteUrl, string DocsUrl)
    {
        /// <summary>The headless contract guide on the documentation site (S2 "Documentation").</summary>
        public string HeadlessGuideUrl { get; init; } = "https://doc.exponential.earth/exphelp/viewer/headless/headless-contract.md";
        /// <summary>The OAuth guide for apps; on GitHub until it is published on the documentation site.</summary>
        public string OAuthGuideUrl { get; init; } = "https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/oauth-for-apps.md";
        /// <summary>S2 "Try it online": the hosted demos.</summary>
        public string TryOnlineUrl { get; init; } = "https://se7enxweb.github.io/exponential-app/";
        public string TryWebUrl { get; init; } = "https://se7enxweb.github.io/exponential-app/web/";
        public string WebAppAboutUrl { get; init; } = "https://se7enxweb.github.io/exponential-app/web/about";
    }

    public sealed record BrandInfo(string Primary, string Secondary, string? FontFamily);

    public sealed record SiteEntry(string Id, string Name, string BaseUrl, string? Siteaccess, string? ClientId);

    public sealed record SitesConfig(string? Default, bool AllowUserSites, IReadOnlyList<SiteEntry> List);

    public sealed record ModesConfig(bool Reader, bool Editor, bool Admin);

    public sealed record FeaturesConfig(bool Offline, bool Bookmarks, bool Share, bool RequireAltText);

    public sealed record MediaConfig(int? DefaultParentLocationId, string ImageAlias, string ThumbnailAlias);

    /// <summary>
    /// The separate Windows store identity of the WinUI app (optional object <c>windows</c>; the Flutter Windows build
    /// keeps <c>app.bundleId</c>). Defaults: <c>{bundleId}.windows</c>, "{name} for Windows", deep-link scheme
    /// <c>{urlScheme}.windows</c>, OAuth redirect through the shared scheme, loopback port 47913.
    /// </summary>
    public sealed record WindowsConfig(string Identity, string DisplayName, string DeepLinkScheme, string OAuthRedirect,
        string LoopbackHost, int LoopbackPort);

    static readonly string[] KnownTopKeys =
        { "$schema", "app", "support", "brand", "sites", "modes", "features", "media", "locales", "defaultLocale", "apple", "windows" };

    /// <summary>The configuration built into the app (the repository's <c>config/app.config.json</c>).</summary>
    public static AppConfig LoadEmbedded()
    {
        using var stream = typeof(AppConfig).Assembly.GetManifestResourceStream("config/app.config.json")
            ?? throw new InvalidOperationException("config/app.config.json is not embedded");
        using var reader = new StreamReader(stream);
        return Parse(reader.ReadToEnd());
    }

    public static AppConfig Parse(string json)
    {
        var root = JsonNode.Parse(json) as JsonObject ?? new JsonObject();
        var warnings = new List<string>();
        foreach (var key in root.Select(p => p.Key))
            if (!KnownTopKeys.Contains(key)) warnings.Add($"Unknown configuration key '{key}' is ignored.");

        var app = root.Get("app");
        string S(JsonNode? n, string key, string fallback) => n.Str(key) is { Length: > 0 } s ? s : fallback;

        var name = S(app, "name", "Exponential");
        var bundleId = S(app, "bundleId", "earth.exponential.app");
        var urlScheme = S(app, "urlScheme", bundleId);
        var info = new AppInfo(
            name,
            S(app, "shortName", name),
            bundleId,
            urlScheme,
            S(app, "webOrigin", "https://app.exponential.earth"),
            S(app, "supportUrl", "https://exponential.earth/support"),
            S(app, "privacyUrl", "https://github.com/se7enxweb/exponential-app/blob/main/docs/privacy.md"),
            S(app, "sourceUrl", "https://github.com/se7enxweb/exponential-app"),
            S(app, "copyrightHolder", "Exponential Foundation and 7x"),
            app.Int("copyrightStartYear") ?? 1998);

        var sup = root.Get("support");
        var support = new SupportLinks(
            S(sup, "forumUrl", "https://share.exponential.earth"),
            S(sup, "wikiUrl", "https://ezpedia.exponential.earth"),
            S(sup, "issuesUrl", "https://github.com/se7enxweb/exponential-app/issues"),
            S(sup, "commercialUrl", "https://se7enx.com"),
            S(sup, "websiteUrl", "https://exponential.earth"),
            S(sup, "docsUrl", "https://doc.exponential.earth"))
        {
            HeadlessGuideUrl = S(sup, "headlessGuideUrl", S(sup, "docsUrl", "https://doc.exponential.earth").TrimEnd('/') + "/exphelp/viewer/headless/headless-contract.md"),
            OAuthGuideUrl = S(sup, "oauthGuideUrl", "https://github.com/se7enxweb/exponential/blob/main/doc/eng-us/headless/oauth-for-apps.md"),
            TryOnlineUrl = S(sup, "flutterWebUrl", S(sup, "tryOnlineUrl", "https://se7enxweb.github.io/exponential-app/")),
            TryWebUrl = S(sup, "webAppUrl", S(sup, "tryWebUrl", "https://se7enxweb.github.io/exponential-app/web/")),
            WebAppAboutUrl = S(sup, "webAppAboutUrl", "https://se7enxweb.github.io/exponential-app/web/about"),
        };

        var brandNode = root.Get("brand");
        var brand = new BrandInfo(S(brandNode, "primary", "#F15A28"), S(brandNode, "secondary", "#1F5FD6"), brandNode.Str("fontFamily"));

        var sitesNode = root.Get("sites");
        var list = new List<SiteEntry>();
        foreach (var s in sitesNode.Get("list").Array())
        {
            var id = s.Str("id");
            var baseUrl = s.Str("baseUrl");
            if (string.IsNullOrEmpty(id) || string.IsNullOrEmpty(baseUrl)) { warnings.Add("A preset site without id or baseUrl is ignored."); continue; }
            list.Add(new SiteEntry(id, S(s, "name", id), baseUrl, s.Str("siteaccess"), s.Path("oauth", "clientId").Str() ?? "exponential-app"));
        }
        var sites = new SitesConfig(sitesNode.Str("default"), sitesNode.Bool("allowUserSites") ?? true, list);

        var m = root.Get("modes");
        var modes = new ModesConfig(m.Bool("reader") ?? true, m.Bool("editor") ?? true, m.Bool("admin") ?? true);

        var f = root.Get("features");
        var features = new FeaturesConfig(f.Bool("offline") ?? true, f.Bool("bookmarks") ?? true, f.Bool("share") ?? true,
            f.Bool("requireAltText") ?? true);

        var mediaNode = root.Get("media");
        var media = new MediaConfig(mediaNode.Int("defaultParentLocationId"), S(mediaNode, "imageAlias", "large"),
            S(mediaNode, "thumbnailAlias", "small"));

        var w = root.Get("windows");
        var redirect = w.Str("oauthRedirect") is "loopback" ? "loopback" : "scheme";
        var windows = new WindowsConfig(
            w.Str("identity") is { Length: > 0 } ident ? ident : bundleId + ".windows",
            w.Str("displayName") is { Length: > 0 } dn ? dn : name + " for Windows",
            w.Str("deepLinkScheme") is { Length: > 0 } dl ? dl : urlScheme + ".windows",
            redirect,
            w.Str("loopbackHost") is { Length: > 0 } lh ? lh : "127.0.0.1",
            w.Int("loopbackPort") ?? 47913);

        var locales = root.Get("locales").Array().Select(n => n.Str()).OfType<string>().ToList();
        return new AppConfig
        {
            App = info,
            Support = support,
            Brand = brand,
            Sites = sites,
            Modes = modes,
            Features = features,
            Media = media,
            Windows = windows,
            Locales = locales.Count > 0 ? locales : new[] { "en", "de" },
            DefaultLocale = S(root, "defaultLocale", "en"),
            Warnings = warnings,
        };
    }

    /// <summary>The shared OAuth redirect through the custom scheme (spec section 6): <c>{urlScheme}:/oauth/callback</c>.</summary>
    public string SchemeRedirectUri => $"{App.UrlScheme}:/oauth/callback";

    /// <summary>The fixed loopback redirect (spec G2 e: the kernel matches one exact redirect per client).</summary>
    public string LoopbackRedirectUri => $"http://{Windows.LoopbackHost}:{Windows.LoopbackPort}/oauth/callback";

    /// <summary>"Copyright (C) 1998 - 2026 Exponential Foundation and 7x and contributors" (spec S2).</summary>
    public string CopyrightLine(int buildYear)
        => $"Copyright (C) {App.CopyrightStartYear} - {Math.Max(buildYear, App.CopyrightStartYear)} {App.CopyrightHolder} and contributors";

    internal static Stream? Resource(string name) => typeof(AppConfig).Assembly.GetManifestResourceStream(name);

    internal static IEnumerable<string> ResourceNames(string prefix)
        => typeof(AppConfig).Assembly.GetManifestResourceNames().Where(n => n.StartsWith(prefix, StringComparison.Ordinal));
}

// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net.Http.Headers;
using Exponential.Core.Auth;
using Exponential.Core.Config;
using Exponential.Core.Content;
using Exponential.Core.Design;
using Exponential.Core.GraphQL;
using Exponential.Core.Localization;
using Exponential.Core.Net;
using Exponential.Core.Operations;
using Exponential.Core.Sites;
using Exponential.Core.Storage;

namespace Exponential.Windows.Services;

/// <summary>Everything one site needs: its HTTP, cache, clients and what it offers. Sites never share data.</summary>
public sealed class SiteContext
{
    public SiteDescriptor Site { get; }
    public SiteHttp Http { get; }
    public ResponseCache Cache { get; }
    public ResponseCache ImageCache { get; }
    public IContentApi Api { get; }
    public GraphQLClient GraphQL { get; }
    public ContentWriter Writer { get; }
    public AdminService Admin { get; }
    public EditorialService Editorial { get; }
    public ReaderService Reader { get; }
    public SiteCapabilities Capabilities { get; set; } = new();
    public ApiVersionInfo? Version { get; set; }
    public DateTimeOffset? DiscoveredAt { get; set; }

    public SiteContext(SiteDescriptor site, AppServices app)
    {
        Site = site;
        var dir = Path.Combine(Platform.DataDirectory, "sites", site.Id);
        Cache = new ResponseCache(Path.Combine(dir, "cache"), app.Settings.Value.OfflineLimitBytes);
        ImageCache = new ResponseCache(Path.Combine(dir, "images"), Math.Min(150L * 1024 * 1024, app.Settings.Value.OfflineLimitBytes));
        Http = new SiteHttp(site, app.Sessions, app.HttpClient, Cache, () => Capabilities.User?.Id.ToString(System.Globalization.CultureInfo.InvariantCulture));
        var aliases = string.Join(",", new[] { app.Config.Media.ThumbnailAlias, app.Config.Media.ImageAlias }.Distinct());
        var siteClient = string.IsNullOrEmpty(site.Siteaccess)
            ? app.HttpClient
            : new HttpClient(new SiteaccessHandler(site.Siteaccess!, app.Handler), disposeHandler: false) { Timeout = TimeSpan.FromSeconds(60) };
        Api = new ClientContentApi(Http, siteClient, aliases, () => app.ContentLanguage(this));
        GraphQL = new GraphQLClient(Http, app.HttpClient);
        Writer = new ContentWriter(GraphQL);
        Admin = new AdminService(Http);
        Editorial = new EditorialService(Http);
        Reader = new ReaderService(Http);
    }

    public bool IsSignedIn => Capabilities.IsSignedIn;

    public bool SetIsOn(string set) => Capabilities.SetIsOn(set);
}

/// <summary>The app's services (one per process).</summary>
public sealed class AppServices
{
    public AppConfig Config { get; }
    public BuildInfo Build { get; }
    public DesignTokens Tokens { get; }
    public JsonFileStore<AppSettings> Settings { get; }
    public HttpClient HttpClient { get; }
    /// <summary>The one connection handler every site's client shares.</summary>
    public HttpMessageHandler Handler { get; }
    public SessionManager Sessions { get; }
    public DraftStore Drafts { get; }
    public BookmarkStore Bookmarks { get; }
    public Strings S { get; private set; }

    readonly Dictionary<string, SiteContext> _contexts = new();

    public AppServices()
    {
        Config = AppConfig.LoadEmbedded();
        Build = LoadBuildInfo();
        Tokens = DesignTokens.LoadEmbedded(Config.Brand);
        Directory.CreateDirectory(Platform.DataDirectory);
        Settings = new JsonFileStore<AppSettings>(Path.Combine(Platform.DataDirectory, "settings.json"), () => new AppSettings());
        // UI tests: the recorded answers instead of the network (spec 19); never set in a normal start
        var fixtures = Environment.GetEnvironmentVariable("EXPONENTIAL_FIXTURES_DIR");
        HttpMessageHandler handler = !string.IsNullOrEmpty(fixtures) && Directory.Exists(fixtures)
            ? new FixtureHandler(fixtures)
            : new SocketsHttpHandler { AutomaticDecompression = System.Net.DecompressionMethods.All, PooledConnectionLifetime = TimeSpan.FromMinutes(5) };
        Handler = handler;
        HttpClient = new HttpClient(handler, disposeHandler: false) { Timeout = TimeSpan.FromSeconds(60) };
        HttpClient.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("ExponentialWindows", Build.Version));
        ISecretStore secrets = Environment.GetEnvironmentVariable("EXPONENTIAL_MEMORY_SECRETS") == "1"
            ? new MemorySecretStore()
            : new CredentialLockerStore(Config.Windows.Identity);
        Sessions = new SessionManager(secrets, Config, HttpClient);
        Drafts = new DraftStore(Path.Combine(Platform.DataDirectory, "sites"));
        Bookmarks = new BookmarkStore(Path.Combine(Platform.DataDirectory, "sites"));
        S = Strings.Load(UiLanguage);
        EnsurePresetSites();
    }

    BuildInfo LoadBuildInfo()
    {
        var version = typeof(AppServices).Assembly.GetName().Version is { } v ? $"{v.Major}.{v.Minor}.{v.Build}" : "0.0.0";
        var file = Path.Combine(Platform.AppDirectory, "build_info.json");
        try { return File.Exists(file) ? BuildInfo.Parse(File.ReadAllText(file), version) : BuildInfo.Development(version); }
        catch (Exception) { return BuildInfo.Development(version); }
    }

    /// <summary>The UI language: the setting, else the system's, if the app has it (spec 13).</summary>
    public string UiLanguage
    {
        get
        {
            var setting = Settings.Value.Language;
            if (setting is "en" or "de") return setting;
            var system = global::Windows.System.UserProfile.GlobalizationPreferences.Languages.FirstOrDefault() ?? Config.DefaultLocale;
            var lang = system.Split('-')[0].ToLowerInvariant();
            return Config.Locales.Contains(lang) ? lang : Config.DefaultLocale;
        }
    }

    public void ReloadStrings() => S = Strings.Load(UiLanguage);

    /// <summary>The content language: the first siteaccess language that matches the UI language, else the site's order.</summary>
    public string? ContentLanguage(SiteContext site)
    {
        var langs = site.Capabilities.Languages;
        if (langs.Count == 0) return null;
        var ui = UiLanguage;
        var match = langs.FirstOrDefault(l => l.StartsWith(ui == "de" ? "ger" : "eng", StringComparison.OrdinalIgnoreCase));
        return match;
    }

    void EnsurePresetSites()
    {
        Settings.Update(s =>
        {
            foreach (var preset in Config.Sites.List)
            {
                if (s.Sites.Any(x => x.Id == preset.Id)) continue;
                s.Sites.Add(new StoredSite
                {
                    Id = preset.Id, Name = preset.Name, BaseUrl = preset.BaseUrl, Siteaccess = preset.Siteaccess,
                    ClientId = preset.ClientId, IsPreset = true,
                });
            }
            if (!Config.Sites.AllowUserSites) s.Sites.RemoveAll(x => !x.IsPreset);
            if (s.CurrentSiteId is null || s.Sites.All(x => x.Id != s.CurrentSiteId))
                s.CurrentSiteId = Config.Sites.Default is { } d && s.Sites.Any(x => x.Id == d) ? d : s.Sites.FirstOrDefault()?.Id;
        });
    }

    public IReadOnlyList<SiteDescriptor> Sites => Settings.Value.Sites.Select(ToDescriptor).OfType<SiteDescriptor>().ToList();

    public static SiteDescriptor? ToDescriptor(StoredSite s)
    {
        var url = SiteDescriptor.NormalizeBaseUrl(s.BaseUrl, allowHttp: true);
        if (url is null) return null;
        return new SiteDescriptor
        {
            Id = s.Id, Name = s.Name, BaseUrl = url, Siteaccess = s.Siteaccess, ClientId = s.ClientId ?? SiteDescriptor.DefaultClientId,
            IsPreset = s.IsPreset, RootLocationId = s.RootLocationId, UseLoopbackRedirect = s.UseLoopbackRedirect,
        };
    }

    public SiteContext? Current
    {
        get
        {
            var id = Settings.Value.CurrentSiteId;
            var site = Sites.FirstOrDefault(s => s.Id == id) ?? Sites.FirstOrDefault();
            return site is null ? null : Context(site);
        }
    }

    public SiteContext Context(SiteDescriptor site)
    {
        lock (_contexts)
        {
            if (_contexts.TryGetValue(site.Id, out var c) && c.Site == site) return c;
            var fresh = new SiteContext(site, this);
            if (c is not null) fresh.Capabilities = c.Capabilities;
            _contexts[site.Id] = fresh;
            return fresh;
        }
    }

    public void ForgetContext(string siteId)
    {
        lock (_contexts) _contexts.Remove(siteId);
    }

    /// <summary>Discovery on site switch and every 30 minutes (spec section 15).</summary>
    public async Task DiscoverAsync(SiteContext site, bool force = false)
    {
        if (!force && site.DiscoveredAt is { } at && DateTimeOffset.UtcNow - at < TimeSpan.FromMinutes(30)) return;
        try
        {
            site.Capabilities = await SiteCapabilities.DiscoverAsync(site.Http, site.GraphQL);
            site.DiscoveredAt = DateTimeOffset.UtcNow;
            if (site.Capabilities.IsSignedIn) Sessions.RememberUserName(site.Site, site.Capabilities.User?.Name);
        }
        catch (AppException)
        {
            // offline: keep what was known
        }
        try { site.Version = (await site.Api.GetVersionAsync()).Value; }
        catch (AppException) { }
    }

    public void SetLimit(long bytes)
    {
        Settings.Update(s => s.OfflineLimitBytes = bytes);
        lock (_contexts)
            foreach (var c in _contexts.Values)
            {
                c.Cache.SetLimit(bytes);
                c.ImageCache.SetLimit(Math.Min(150L * 1024 * 1024, bytes));
            }
    }

    public long OfflineBytesUsed()
    {
        long total = 0;
        foreach (var s in Sites)
        {
            var c = Context(s);
            total += c.Cache.TotalBytes + c.ImageCache.TotalBytes;
        }
        return total;
    }
}

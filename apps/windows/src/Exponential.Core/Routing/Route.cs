// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using Exponential.Core.Auth;
using Exponential.Core.Operations;

namespace Exponential.Core.Routing;

/// <summary>
/// The routes of spec 3.3, the same on every platform. Deep links use them as
/// <c>earth.exponential.app.windows:/browse/97</c> (the Windows app's own scheme); the shared scheme carries only the
/// sign-in redirect <c>/oauth/callback</c>.
/// </summary>
public abstract record Route
{
    public sealed record Home : Route;
    public sealed record Site(string SiteId) : Route;
    /// <summary>R2; no location: the site's root (<c>/browse</c>).</summary>
    public sealed record Browse(int? LocationId) : Route;
    public sealed record Content(int ContentId) : Route;
    public sealed record Location(int LocationId) : Route;
    public sealed record AliasPath(string Path) : Route;
    public sealed record Search(string Query, IReadOnlyList<string> Classes) : Route
    {
        public bool Equals(Search? other) => other is not null && Query == other.Query && Classes.SequenceEqual(other.Classes);
        public override int GetHashCode() => HashCode.Combine(Query, Classes.Count);
    }
    public sealed record Saved : Route;
    public sealed record Drafts : Route;
    public sealed record NewContent(int? ParentLocationId, string? ClassIdentifier) : Route;
    /// <summary>E3 on a version (a draft); no version: from the published version (<c>/edit/{id}/current</c>).</summary>
    public sealed record Edit(int ContentId, int? Version, string? Language) : Route;
    public sealed record Media : Route;
    public sealed record Versions(int ContentId) : Route;
    public sealed record Locations(int ContentId) : Route;
    public sealed record Translations(int ContentId) : Route;
    public sealed record SignIn : Route;
    public sealed record AddSite(string? Url) : Route;
    public sealed record Admin(string? Screen) : Route;
    public sealed record Settings : Route;
    public sealed record About : Route;
    public sealed record OAuthCallback : Route;

    public static readonly string[] AdminScreens = { "approvals", "notifications", "users", "cache", "system" };

    public AppMode? Mode => this switch
    {
        Drafts or NewContent or Edit or Versions or Media or Locations or Translations => AppMode.Editor,
        Admin => AppMode.Admin,
        Home or Browse or Content or Location or AliasPath or Search or Saved => AppMode.Reader,
        _ => null,
    };

    /// <summary>Parses a deep link of one of the given schemes (<c>scheme:/path</c> or <c>scheme://path</c>).</summary>
    public static Route? Parse(Uri uri, IEnumerable<string> schemes)
    {
        if (!schemes.Any(s => string.Equals(s, uri.Scheme, StringComparison.OrdinalIgnoreCase))) return null;
        var segments = new List<string>();
        if (!string.IsNullOrEmpty(uri.Host)) segments.Add(uri.Host);
        segments.AddRange(uri.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries).Select(Uri.UnescapeDataString));
        return Parse(segments, OAuthClient.ParseQuery(uri.Query));
    }

    /// <summary>Parses a route path such as <c>/edit/57/3?language=ger-DE</c>.</summary>
    public static Route? ParsePath(string path)
    {
        var q = path.IndexOf('?');
        var query = q < 0 ? new Dictionary<string, string>() : OAuthClient.ParseQuery(path[(q + 1)..]);
        var segments = (q < 0 ? path : path[..q]).Split('/', StringSplitOptions.RemoveEmptyEntries).Select(Uri.UnescapeDataString).ToList();
        return Parse(segments, query);
    }

    static Route? Parse(IReadOnlyList<string> segments, IReadOnlyDictionary<string, string> query)
    {
        if (segments.Count == 0) return new Home();
        var rest = segments.Skip(1).ToList();
        int? Int(int i) => rest.Count > i && int.TryParse(rest[i], NumberStyles.Integer, CultureInfo.InvariantCulture, out var v) ? v : null;
        string? Qs(string k) => query.TryGetValue(k, out var v) && v.Length > 0 ? v : null;
        switch (segments[0])
        {
            case "s": return rest.Count > 0 ? new Site(rest[0]) : null;
            case "browse": return rest.Count == 0 ? new Browse(null) : Int(0) is { } b ? new Browse(b) : null;
            case "content": return Int(0) is { } c ? new Content(c) : null;
            case "location": return Int(0) is { } l ? new Location(l) : null;
            case "path": return new AliasPath("/" + string.Join("/", rest));
            case "search":
                return new Search(Qs("q") ?? "", (Qs("classes") ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries));
            case "saved": return new Saved();
            case "settings": return new Settings();
            case "about": return new About();
            case "signin": return new SignIn();
            case "add-site": return new AddSite(Qs("url"));
            case "oauth": return rest.Count > 0 && rest[0] == "callback" ? new OAuthCallback() : null;
            case "admin":
                if (rest.Count == 0) return new Admin(null);
                return AdminScreens.Contains(rest[0]) ? new Admin(rest[0]) : null;
            case "edit":
                if (rest.Count == 0) return null;
                if (rest[0] == "drafts") return new Drafts();
                if (rest[0] == "media") return new Media();
                if (rest[0] == "new")
                    return new NewContent(int.TryParse(Qs("parent"), NumberStyles.Integer, CultureInfo.InvariantCulture, out var p) ? p : null, Qs("class"));
                if (Int(0) is not { } id) return null;
                if (rest.Count > 1)
                {
                    switch (rest[1])
                    {
                        case "versions": return new Versions(id);
                        case "locations": return new Locations(id);
                        case "translations": return new Translations(id);
                        case "current": return new Edit(id, null, Qs("language"));
                    }
                    return Int(1) is { } version ? new Edit(id, version, Qs("language")) : null;
                }
                return new Edit(id, null, Qs("language"));
            default:
                return null;
        }
    }

    /// <summary>The route as a path (spec 3.3), for history and deep links.</summary>
    public string ToPath()
    {
        static string E(string s) => Uri.EscapeDataString(s);
        return this switch
        {
            Home => "/",
            Site s => $"/s/{E(s.SiteId)}",
            Browse b => b.LocationId is { } bl ? $"/browse/{bl}" : "/browse",
            Content c => $"/content/{c.ContentId}",
            Location l => $"/location/{l.LocationId}",
            AliasPath p => "/path" + (p.Path.StartsWith('/') ? p.Path : "/" + p.Path),
            Search s => "/search?q=" + E(s.Query) + (s.Classes.Count > 0 ? "&classes=" + string.Join(",", s.Classes.Select(E)) : ""),
            Saved => "/saved",
            Drafts => "/edit/drafts",
            NewContent n => "/edit/new" + string.Concat(
                n.ParentLocationId is { } pid ? $"?parent={pid}" : "",
                n.ClassIdentifier is { } cls ? (n.ParentLocationId is null ? "?" : "&") + "class=" + E(cls) : ""),
            Edit e => $"/edit/{e.ContentId}/" + (e.Version is { } v ? v.ToString(CultureInfo.InvariantCulture) : "current") + (e.Language is { } lang ? "?language=" + E(lang) : ""),
            Media => "/edit/media",
            Versions v => $"/edit/{v.ContentId}/versions",
            Locations l => $"/edit/{l.ContentId}/locations",
            Translations t => $"/edit/{t.ContentId}/translations",
            SignIn => "/signin",
            AddSite a => "/add-site" + (a.Url is { } u ? "?url=" + E(u) : ""),
            Admin a => "/admin" + (a.Screen is { } sc ? "/" + sc : ""),
            Settings => "/settings",
            About => "/about",
            OAuthCallback => "/oauth/callback",
            _ => "/",
        };
    }
}

// SPDX-License-Identifier: GPL-2.0-or-later
using System.Text;

namespace Exponential.Core.Sites;

/// <summary>
/// One site the app talks to (spec section 7, model <c>Site</c> of 5.3). Each site has its own session, cache,
/// bookmarks and offline storage.
/// </summary>
public sealed record SiteDescriptor
{
    public const string DefaultClientId = "exponential-app";
    public const string ApiPath = "/api/content/v1";
    public const string GraphQLPath = "/api/graphql";
    public const string TokenPath = "/api/auth/v1/oauth/token";
    public const string AuthorizePath = "/oauth/authorize";

    public required string Id { get; init; }
    public required string Name { get; init; }
    public required Uri BaseUrl { get; init; }
    public string? Siteaccess { get; init; }
    public string? ClientId { get; init; } = DefaultClientId;
    public bool IsPreset { get; init; }
    public int RootLocationId { get; init; } = 2;

    /// <summary>
    /// Sign-in through the fixed loopback redirect instead of the shared custom scheme (spec G2 e): a per-site opt-in
    /// until the kernel matches loopback redirects on any port. The site must register that redirect for its client.
    /// </summary>
    public bool UseLoopbackRedirect { get; init; }

    string Origin => BaseUrl.GetLeftPart(UriPartial.Authority).TrimEnd('/');
    string Base => BaseUrl.AbsoluteUri.TrimEnd('/');

    public string ApiBase => Origin + ApiPath;
    public Uri GraphQLUrl => new(Origin + GraphQLPath);
    public Uri TokenUrl => new(Origin + TokenPath);
    public Uri AuthorizeUrl => new(Base + AuthorizePath);

    /// <summary>A core or feature-set operation below <c>/api/content/v1</c>.</summary>
    public Uri OperationUrl(string path) => new(ApiBase + "/" + path.Trim('/'));

    /// <summary>An absolute URL of the site for a path or a full URL.</summary>
    public Uri? WebUrl(string pathOrUrl)
    {
        if (Uri.TryCreate(pathOrUrl, UriKind.Absolute, out var abs) && (abs.Scheme == "http" || abs.Scheme == "https")) return abs;
        return Uri.TryCreate(Base + "/" + pathOrUrl.Trim('/'), UriKind.Absolute, out var u) ? u : null;
    }

    public bool IsSameSite(Uri url) => !url.IsAbsoluteUri || string.Equals(url.Host, BaseUrl.Host, StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// The base URL of what the user typed: https added when missing; http only when allowed (debug builds); no query,
    /// fragment or user info; no trailing slash. Null when it is not a usable address.
    /// </summary>
    public static Uri? NormalizeBaseUrl(string input, bool allowHttp = false)
    {
        var text = input.Trim();
        if (text.Length == 0 || text.Contains(' ')) return null;
        if (!text.StartsWith("http://", StringComparison.OrdinalIgnoreCase) && !text.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            text = "https://" + text;
        if (!Uri.TryCreate(text, UriKind.Absolute, out var uri)) return null;
        var scheme = uri.Scheme.ToLowerInvariant();
        if (scheme != "https" && !(allowHttp && scheme == "http")) return null;
        var host = uri.Host.ToLowerInvariant();
        if (host.Length == 0 || (!host.Contains('.') && host != "localhost")) return null;
        var b = new UriBuilder(scheme, host, uri.IsDefaultPort ? -1 : uri.Port, uri.AbsolutePath.TrimEnd('/'));
        return b.Uri;
    }

    /// <summary>A stable id from a URL: demo.exponential.earth/de -> demo-exponential-earth-de.</summary>
    public static string Slug(Uri url)
    {
        var raw = (url.Host + url.AbsolutePath).ToLowerInvariant();
        var sb = new StringBuilder();
        foreach (var c in raw)
        {
            if (c is >= 'a' and <= 'z' or >= '0' and <= '9' or '_') sb.Append(c);
            else if (sb.Length > 0 && sb[^1] != '-') sb.Append('-');
        }
        var slug = sb.ToString().Trim('-', '_');
        return slug.Length == 0 ? "site" : slug;
    }

    public static SiteDescriptor FromConfig(Config.AppConfig.SiteEntry entry) => new()
    {
        Id = entry.Id,
        Name = entry.Name,
        BaseUrl = NormalizeBaseUrl(entry.BaseUrl, allowHttp: true) ?? new Uri(entry.BaseUrl),
        Siteaccess = entry.Siteaccess,
        ClientId = entry.ClientId ?? DefaultClientId,
        IsPreset = true,
    };
}

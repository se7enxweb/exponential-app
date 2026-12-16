// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Net;

namespace Exponential.Core.Content;

/// <summary>A read of the core contract, and whether it came from the offline cache.</summary>
public sealed record Read<T>(T Value, bool FromCache, bool Stale, DateTimeOffset FetchedAt);

/// <summary>
/// The read-only core contract (<c>/api/content/v1</c>, spec 5.1). The method names are the OpenAPI operation ids
/// (<c>getVersion</c>, <c>resolvePath</c>, <c>getLocation</c>, <c>listChildren</c>, <c>getContent</c>, <c>search</c>,
/// <c>listClasses</c>, <c>getClass</c>), the same the generated .NET client ExponentialCMS.Client uses, so an adapter
/// over that client can replace <see cref="RestContentApi"/> without touching a screen.
/// </summary>
public interface IContentApi
{
    Task<Read<ApiVersionInfo>> GetVersionAsync(CancellationToken ct = default);
    Task<Read<ContentItem>> ResolvePathAsync(string path, CancellationToken ct = default);
    Task<Read<ContentItem>> GetLocationAsync(int locationId, CancellationToken ct = default);
    Task<Read<ContentItem>> GetContentAsync(int contentId, CancellationToken ct = default);
    Task<Read<ContentPage>> ListChildrenAsync(int locationId, int limit = 25, int offset = 0, string? sort = null, string? order = null,
        CancellationToken ct = default);
    Task<Read<ContentPage>> SearchAsync(string query, IReadOnlyList<string>? classes = null, int limit = 25, int offset = 0,
        CancellationToken ct = default);
    Task<Read<IReadOnlyList<ContentClassInfo>>> ListClassesAsync(CancellationToken ct = default);
    Task<Read<ContentClassInfo>> GetClassAsync(string identifier, CancellationToken ct = default);

    /// <summary>The cached answer of a location without the network (stale-while-revalidate, spec section 8).</summary>
    Read<ContentItem>? CachedLocation(int locationId);
    Read<ContentPage>? CachedChildren(int locationId, int limit = 25, int offset = 0, string? sort = null, string? order = null);
}

/// <summary>
/// The core contract over <see cref="SiteHttp"/> with the ETag cache. Used until ExponentialCMS.Client is published
/// (it exposes the same operations); kept small and generated-client shaped on purpose.
/// </summary>
public sealed class RestContentApi(SiteHttp http, string imageAliases = "small,large", Func<string?>? language = null) : IContentApi
{
    IEnumerable<KeyValuePair<string, string?>> Q(params (string Key, string? Value)[] items)
    {
        foreach (var (k, v) in items) yield return new(k, v);
        yield return new("imageAliases", imageAliases);
        if (language?.Invoke() is { } lang) yield return new("lang", lang);
    }

    static Read<T> R<T>(ApiResponse r, T value) => new(value, r.FromCache, r.Stale, r.FetchedAt);

    static ContentItem Item(ApiResponse r) => ContentItem.From(r.Json) ?? throw new AppException(AppErrorKind.InvalidResponse);

    public async Task<Read<ApiVersionInfo>> GetVersionAsync(CancellationToken ct = default)
    {
        var r = await http.GetAsync("version", null, useCache: true, ct: ct).ConfigureAwait(false);
        return R(r, ApiVersionInfo.From(r.Json) ?? throw new AppException(AppErrorKind.InvalidResponse));
    }

    public async Task<Read<ContentItem>> ResolvePathAsync(string path, CancellationToken ct = default)
    {
        var r = await http.GetAsync("resolve", Q(("path", path)), ct: ct).ConfigureAwait(false);
        var item = Item(r);
        return R(r, item);
    }

    public async Task<Read<ContentItem>> GetLocationAsync(int locationId, CancellationToken ct = default)
    {
        var r = await http.GetAsync($"locations/{locationId}", Q(), reference: $"location:{locationId}", ct: ct).ConfigureAwait(false);
        var item = Item(r);
        return R(r, item);
    }

    public Read<ContentItem>? CachedLocation(int locationId)
        => http.Cached($"locations/{locationId}", Q()) is { } r && ContentItem.From(r.Json) is { } item ? R(r, item) : null;

    public async Task<Read<ContentItem>> GetContentAsync(int contentId, CancellationToken ct = default)
    {
        var r = await http.GetAsync($"content/{contentId}", Q(), reference: $"content:{contentId}", ct: ct).ConfigureAwait(false);
        return R(r, Item(r));
    }

    (string, string?)[] ChildrenQuery(int limit, int offset, string? sort, string? order)
        => new (string, string?)[] { ("limit", limit.ToString()), ("offset", offset.ToString()), ("sort", sort), ("order", order) };

    public async Task<Read<ContentPage>> ListChildrenAsync(int locationId, int limit = 25, int offset = 0, string? sort = null, string? order = null,
        CancellationToken ct = default)
    {
        var r = await http.GetAsync($"locations/{locationId}/children", Q(ChildrenQuery(limit, offset, sort, order)), ct: ct).ConfigureAwait(false);
        return R(r, ContentPage.From(r.Json));
    }

    public Read<ContentPage>? CachedChildren(int locationId, int limit = 25, int offset = 0, string? sort = null, string? order = null)
        => http.Cached($"locations/{locationId}/children", Q(ChildrenQuery(limit, offset, sort, order))) is { } r ? R(r, ContentPage.From(r.Json)) : null;

    public async Task<Read<ContentPage>> SearchAsync(string query, IReadOnlyList<string>? classes = null, int limit = 25, int offset = 0,
        CancellationToken ct = default)
    {
        var cls = classes is { Count: > 0 } ? string.Join(",", classes) : null;
        var r = await http.GetAsync("search", Q(("q", query), ("class", cls), ("limit", limit.ToString()), ("offset", offset.ToString())),
            useCache: false, ct: ct).ConfigureAwait(false);
        return R(r, ContentPage.From(r.Json));
    }

    public async Task<Read<IReadOnlyList<ContentClassInfo>>> ListClassesAsync(CancellationToken ct = default)
    {
        var r = await http.GetAsync("classes", null, ct: ct).ConfigureAwait(false);
        IReadOnlyList<ContentClassInfo> list = Json.JsonExtensions.Items(r.Json).Select(ContentClassInfo.From).OfType<ContentClassInfo>().ToList();
        return R(r, list);
    }

    public async Task<Read<ContentClassInfo>> GetClassAsync(string identifier, CancellationToken ct = default)
    {
        var r = await http.GetAsync($"classes/{Uri.EscapeDataString(identifier)}", null, ct: ct).ConfigureAwait(false);
        return R(r, ContentClassInfo.From(r.Json) ?? throw new AppException(AppErrorKind.InvalidResponse));
    }
}

// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net.Http.Headers;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization.Metadata;
using ExponentialCMS.Client;
using Exponential.Core.Net;

namespace Exponential.Core.Content;

/// <summary>A read of the core contract, and whether it came from the offline cache.</summary>
public sealed record Read<T>(T Value, bool FromCache, bool Stale, DateTimeOffset FetchedAt);

/// <summary>
/// The read-only core contract (<c>/api/content/v1</c>, spec 5.1), named after its OpenAPI operation ids. Screens read
/// through it; <see cref="ClientContentApi"/> implements it over the generated .NET client ExponentialCMS.Client.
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

/// <summary>Adds <c>X-Siteaccess</c> to every request of a site's client (spec 5.1: a site entry may name one).</summary>
public sealed class SiteaccessHandler(string siteaccess, HttpMessageHandler inner) : DelegatingHandler(inner)
{
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        request.Headers.TryAddWithoutValidation("X-Siteaccess", siteaccess);
        return base.SendAsync(request, cancellationToken);
    }
}

/// <summary>
/// The core contract through ExponentialCMS.Client (NuGet), with the app's offline model around it (spec 8): the
/// stored ETag goes out as If-None-Match, a 304 reuses the stored answer, an unreachable site answers from the
/// cache marked stale, and a 401 with a token is refreshed and asked once more. Writes stay on GraphQL.
/// </summary>
public sealed class ClientContentApi : IContentApi
{
    readonly SiteHttp _site;
    readonly ExponentialClient _client;
    readonly string _imageAliases;
    readonly Func<string?>? _language;

    /// <param name="http">The HttpClient of the site (with <see cref="SiteaccessHandler"/> when it names a siteaccess).</param>
    public ClientContentApi(SiteHttp site, HttpClient http, string imageAliases = "small,large", Func<string?>? language = null)
    {
        _site = site;
        _imageAliases = imageAliases;
        _language = language;
        _client = new ExponentialClient(http, new ExponentialClientOptions
        {
            // the API lives at the origin, as SiteDescriptor.ApiBase says
            BaseUrl = new Uri(site.Site.BaseUrl.GetLeftPart(UriPartial.Authority) + "/"),
            TokenProvider = async _ => await site.BearerFor().ConfigureAwait(false),
            UserAgent = "ExponentialWindows",
        });
    }

    string? Lang => _language?.Invoke();

    IEnumerable<KeyValuePair<string, string?>> Q(params (string Key, string? Value)[] items)
    {
        foreach (var (k, v) in items) yield return new(k, v);
        yield return new("imageAliases", _imageAliases);
        if (Lang is { } lang) yield return new("lang", lang);
    }

    /// <summary>One read: cache key, revalidation, the client call, the answer kept as JSON for the screens.</summary>
    async Task<Read<T>> ReadAsync<TModel, T>(string path, IEnumerable<KeyValuePair<string, string?>>? query,
        Func<string?, Task<ExponentialResponse<TModel>>> call, JsonTypeInfo<TModel> info, Func<JsonNode?, T> map,
        bool useCache = true, string? reference = null, bool retried = false)
    {
        var withToken = await _site.BearerFor().ConfigureAwait(false) is not null;
        var key = _site.CacheKey(path, query, withToken);
        var cache = useCache ? _site.Cache : null;
        var stored = cache?.Lookup(key);
        ExponentialResponse<TModel> response;
        try
        {
            response = await call(stored?.Entry.ETag).ConfigureAwait(false);
        }
        catch (ExponentialUnauthorizedException) when (withToken && !retried)
        {
            await _site.BearerFor(forceRefresh: true).ConfigureAwait(false);
            return await ReadAsync(path, query, call, info, map, useCache, reference, retried: true).ConfigureAwait(false);
        }
        catch (ExponentialApiException e)
        {
            throw Map(e);
        }
        catch (Exception e) when (e is HttpRequestException or IOException or TaskCanceledException)
        {
            if (stored is not null) return new Read<T>(map(JsonExtensions_Parse(stored.Data)), true, true, stored.Entry.FetchedAt);
            throw new AppException(AppErrorKind.Offline, inner: e);
        }
        if (response.NotModified && stored is not null)
        {
            cache!.Touch(key);
            return new Read<T>(map(JsonExtensions_Parse(stored.Data)), true, false, DateTimeOffset.UtcNow);
        }
        if (response.Value is null) throw new AppException(AppErrorKind.InvalidResponse);
        var body = JsonSerializer.SerializeToUtf8Bytes(response.Value, info);
        var json = JsonExtensions_Parse(body);
        if (cache is not null) _site.Remember(key, body, response.ETag, withToken, null, reference, json);
        return new Read<T>(map(json), false, false, DateTimeOffset.UtcNow);
    }

    static JsonNode? JsonExtensions_Parse(byte[] data) => Json.JsonExtensions.Parse(data);

    /// <summary>The client's typed errors to the app's (spec section 15).</summary>
    public static AppException Map(ExponentialApiException e) => e switch
    {
        ExponentialDisabledException => new AppException(AppErrorKind.Disabled, e.Problem?.Detail, status: e.StatusCode),
        ExponentialUnauthorizedException => new AppException(AppErrorKind.Unauthorized, e.Problem?.Detail, status: e.StatusCode),
        ExponentialForbiddenException => new AppException(AppErrorKind.Forbidden, e.Problem?.Detail, status: e.StatusCode),
        ExponentialNotFoundException => new AppException(AppErrorKind.NotFound, e.Problem?.Detail, status: e.StatusCode),
        ExponentialRateLimitedException r => new AppException(AppErrorKind.RateLimited, e.Problem?.Detail,
            retryAfterSeconds: r.RetryAfter is { } w ? (int)Math.Ceiling(w.TotalSeconds) : null, status: e.StatusCode),
        ExponentialBadRequestException => new AppException(AppErrorKind.BadInput, e.Problem?.Detail ?? "", status: e.StatusCode),
        ExponentialServerException => new AppException(AppErrorKind.Server, e.Problem?.Detail, requestId: e.RequestId, status: e.StatusCode),
        _ when e.StatusCode is >= 200 and < 300 => new AppException(AppErrorKind.InvalidResponse, e.Message, inner: e),
        _ => AppException.FromStatus(e.StatusCode, null),
    };

    static ContentItem Item(JsonNode? n) => ContentItem.From(n) ?? throw new AppException(AppErrorKind.InvalidResponse);

    static SortField? Sort(string? sort) => sort?.ToUpperInvariant() switch
    {
        "PATH" => SortField.Path, "PUBLISHED" => SortField.Published, "MODIFIED" => SortField.Modified,
        "SECTION" => SortField.Section, "DEPTH" => SortField.Depth, "CLASS_IDENTIFIER" => SortField.ClassIdentifier,
        "CLASS_NAME" => SortField.ClassName, "PRIORITY" => SortField.Priority, "NAME" => SortField.Name, "NODE_ID" => SortField.NodeId,
        _ => null,
    };

    static SortOrder? Order(string? order) => order?.ToUpperInvariant() switch { "ASC" => SortOrder.Asc, "DESC" => SortOrder.Desc, _ => null };

    static string I(int i) => i.ToString(System.Globalization.CultureInfo.InvariantCulture);

    (string, string?)[] ChildrenQuery(int limit, int offset, string? sort, string? order)
        => new (string, string?)[] { ("limit", I(limit)), ("offset", I(offset)), ("sort", sort), ("order", order) };

    public Task<Read<ApiVersionInfo>> GetVersionAsync(CancellationToken ct = default)
        => ReadAsync("version", null, etag => _client.GetVersionWithResponseAsync(etag, ct), ExponentialJsonContext.Default.ContractVersion,
            n => ApiVersionInfo.From(n) ?? throw new AppException(AppErrorKind.InvalidResponse));

    public Task<Read<ContentItem>> ResolvePathAsync(string path, CancellationToken ct = default)
        => ReadAsync("resolve", Q(("path", path)), etag => _client.ResolvePathWithResponseAsync(path, Lang, _imageAliases, etag, ct),
            ExponentialJsonContext.Default.Content, Item);

    public Task<Read<ContentItem>> GetLocationAsync(int locationId, CancellationToken ct = default)
        => ReadAsync($"locations/{locationId}", Q(), etag => _client.GetLocationWithResponseAsync(locationId, Lang, _imageAliases, etag, ct),
            ExponentialJsonContext.Default.Content, Item, reference: $"location:{locationId}");

    public Read<ContentItem>? CachedLocation(int locationId)
        => _site.Cached($"locations/{locationId}", Q()) is { } r && ContentItem.From(r.Json) is { } item ? new Read<ContentItem>(item, true, true, r.FetchedAt) : null;

    public Task<Read<ContentItem>> GetContentAsync(int contentId, CancellationToken ct = default)
        => ReadAsync($"content/{contentId}", Q(), etag => _client.GetContentWithResponseAsync(contentId, Lang, _imageAliases, etag, ct),
            ExponentialJsonContext.Default.Content, Item, reference: $"content:{contentId}");

    public Task<Read<ContentPage>> ListChildrenAsync(int locationId, int limit = 25, int offset = 0, string? sort = null, string? order = null,
        CancellationToken ct = default)
        => ReadAsync($"locations/{locationId}/children", Q(ChildrenQuery(limit, offset, sort, order)),
            etag => _client.ListChildrenWithResponseAsync(locationId, Lang, _imageAliases, limit, offset, null, Sort(sort), Order(order), null, null, etag, ct),
            ExponentialJsonContext.Default.ContentPage, ContentPage.From);

    public Read<ContentPage>? CachedChildren(int locationId, int limit = 25, int offset = 0, string? sort = null, string? order = null)
        => _site.Cached($"locations/{locationId}/children", Q(ChildrenQuery(limit, offset, sort, order))) is { } r
            ? new Read<ContentPage>(ContentPage.From(r.Json), true, true, r.FetchedAt) : null;

    public Task<Read<ContentPage>> SearchAsync(string query, IReadOnlyList<string>? classes = null, int limit = 25, int offset = 0,
        CancellationToken ct = default)
    {
        var cls = classes is { Count: > 0 } ? string.Join(",", classes) : null;
        return ReadAsync("search", Q(("q", query), ("class", cls), ("limit", I(limit)), ("offset", I(offset))),
            etag => _client.SearchWithResponseAsync(query, cls, null, Lang, _imageAliases, limit, offset, null, etag, ct),
            ExponentialJsonContext.Default.ContentPage, ContentPage.From, useCache: false);
    }

    public Task<Read<IReadOnlyList<ContentClassInfo>>> ListClassesAsync(CancellationToken ct = default)
        => ReadAsync<ContentClassList, IReadOnlyList<ContentClassInfo>>("classes", null, etag => _client.ListClassesWithResponseAsync(etag, ct),
            ExponentialJsonContext.Default.ContentClassList,
            n => Json.JsonExtensions.Items(n).Select(ContentClassInfo.From).OfType<ContentClassInfo>().ToList());

    public Task<Read<ContentClassInfo>> GetClassAsync(string identifier, CancellationToken ct = default)
        => ReadAsync($"classes/{Uri.EscapeDataString(identifier)}", null, etag => _client.GetClassWithResponseAsync(identifier, etag, ct),
            ExponentialJsonContext.Default.ContentClass, n => ContentClassInfo.From(n) ?? throw new AppException(AppErrorKind.InvalidResponse));
}

// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json.Nodes;
using Exponential.Core.Auth;
using Exponential.Core.Json;
using Exponential.Core.Sites;

namespace Exponential.Core.Net;

/// <summary>An answer: the JSON, and whether it came from the offline cache (and how old it is).</summary>
public sealed record ApiResponse(JsonNode? Json, byte[] Raw, bool FromCache, bool Stale, DateTimeOffset FetchedAt);

/// <summary>
/// HTTP for one site: bearer token, <c>X-Siteaccess</c>, ETag revalidation through the <see cref="ResponseCache"/>
/// (stale-while-revalidate is the screens' part: they show <see cref="CachedAsync"/>, then call <see cref="GetAsync"/>),
/// one refresh and retry after a 401 for reads, never for writes (spec section 15).
/// </summary>
public sealed class SiteHttp(SiteDescriptor site, SessionManager sessions, HttpClient http, ResponseCache? cache, Func<string?>? userId = null)
{
    public SiteDescriptor Site => site;
    public ResponseCache? Cache => cache;
    string? UserKey => sessions.IsSignedIn(site) ? userId?.Invoke() ?? "signed-in" : null;

    public static string BuildUrl(string baseUrl, IEnumerable<KeyValuePair<string, string?>>? query)
    {
        var parts = query?.Where(p => p.Value is not null).OrderBy(p => p.Key, StringComparer.Ordinal)
            .Select(p => Uri.EscapeDataString(p.Key) + "=" + Uri.EscapeDataString(p.Value!)).ToList();
        return parts is { Count: > 0 } ? baseUrl + (baseUrl.Contains('?') ? "&" : "?") + string.Join("&", parts) : baseUrl;
    }

    /// <summary>The cached answer of a GET, without the network (the "render immediately" half of SWR).</summary>
    public ApiResponse? Cached(string path, IEnumerable<KeyValuePair<string, string?>>? query = null)
    {
        if (cache is null) return null;
        var url = BuildUrl(site.ApiBase + "/" + path.TrimStart('/'), query);
        return cache.Lookup(ResponseCache.Key(url, UserKey)) is { } s
            ? new ApiResponse(JsonExtensions.Parse(s.Data), s.Data, true, true, s.Entry.FetchedAt)
            : null;
    }

    public Task<ApiResponse?> CachedAsync(string path, IEnumerable<KeyValuePair<string, string?>>? query = null) => Task.FromResult(Cached(path, query));

    /// <summary>
    /// GET below <c>/api/content/v1</c>. With a cache: <c>If-None-Match</c>, 304 reuses the stored body, and when the
    /// site cannot be reached the stored answer comes back marked stale.
    /// </summary>
    public async Task<ApiResponse> GetAsync(string path, IEnumerable<KeyValuePair<string, string?>>? query = null,
        bool useCache = true, string? title = null, string? reference = null, CancellationToken ct = default)
    {
        var url = BuildUrl(site.ApiBase + "/" + path.TrimStart('/'), query);
        return await GetUrlAsync(url, useCache, title, reference, false, ct).ConfigureAwait(false);
    }

    async Task<ApiResponse> GetUrlAsync(string url, bool useCache, string? title, string? reference, bool retried, CancellationToken ct)
    {
        var bearer = await sessions.BearerAsync(site, forceRefresh: retried).ConfigureAwait(false);
        var key = ResponseCache.Key(url, bearer is null ? null : UserKey);
        var c = useCache ? cache : null;
        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        Decorate(request, bearer);
        if (c?.ETag(key) is { } etag && EntityTagHeaderValue.TryParse(etag, out var tag)) request.Headers.IfNoneMatch.Add(tag);
        HttpResponseMessage response;
        byte[] body;
        try
        {
            response = await http.SendAsync(request, ct).ConfigureAwait(false);
            body = await response.Content.ReadAsByteArrayAsync(ct).ConfigureAwait(false);
        }
        catch (Exception e) when (!ct.IsCancellationRequested && e is HttpRequestException or IOException or TaskCanceledException)
        {
            if (c?.Lookup(key) is { } stale) return new ApiResponse(JsonExtensions.Parse(stale.Data), stale.Data, true, true, stale.Entry.FetchedAt);
            throw new AppException(AppErrorKind.Offline, inner: e);
        }
        using (response)
        {
            if (response.StatusCode == HttpStatusCode.NotModified && c?.Lookup(key) is { } same)
            {
                c.Touch(key);
                return new ApiResponse(JsonExtensions.Parse(same.Data), same.Data, true, false, DateTimeOffset.UtcNow);
            }
            if (response.StatusCode == HttpStatusCode.Unauthorized && bearer is not null && !retried)
                return await GetUrlAsync(url, useCache, title, reference, true, ct).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode) throw AppException.FromStatus((int)response.StatusCode, body, response.Headers);
            var json = JsonExtensions.Parse(body);
            if (body.Length > 0 && json is null) throw new AppException(AppErrorKind.InvalidResponse);
            c?.Store(key, body, response.Headers.ETag?.ToString(), bearer is not null, title ?? json.Str("name"),
                reference ?? (json.Int("id") is { } cid && json.Get("fields") is not null ? $"content:{cid}" : null), SearchTextOf(json));
            return new ApiResponse(json, body, false, false, DateTimeOffset.UtcNow);
        }
    }

    /// <summary>A write below <c>/api/content/v1</c> (POST, PUT, PATCH, DELETE with a JSON body); never retried.</summary>
    public async Task<JsonNode?> SendAsync(HttpMethod method, string path, JsonNode? body = null, CancellationToken ct = default)
    {
        var bearer = await sessions.BearerAsync(site).ConfigureAwait(false);
        using var request = new HttpRequestMessage(method, site.OperationUrl(path));
        Decorate(request, bearer);
        request.Content = new StringContent((body ?? new JsonObject()).ToJsonString(), Encoding.UTF8, "application/json");
        HttpResponseMessage response;
        byte[] data;
        try
        {
            response = await http.SendAsync(request, ct).ConfigureAwait(false);
            data = await response.Content.ReadAsByteArrayAsync(ct).ConfigureAwait(false);
        }
        catch (Exception e) when (!ct.IsCancellationRequested && e is HttpRequestException or IOException or TaskCanceledException)
        {
            throw new AppException(AppErrorKind.Offline, inner: e);
        }
        using (response)
        {
            if (!response.IsSuccessStatusCode) throw AppException.FromStatus((int)response.StatusCode, data, response.Headers);
            return JsonExtensions.Parse(data);
        }
    }

    /// <summary>The cache key of a GET below <c>/api/content/v1</c> (the same for every reader of the core contract).</summary>
    public string CacheKey(string path, IEnumerable<KeyValuePair<string, string?>>? query, bool withToken)
        => ResponseCache.Key(BuildUrl(site.ApiBase + "/" + path.TrimStart('/'), query), withToken ? UserKey : null);

    /// <summary>Stores an answer read by another client in the site's cache (ETag, private when sent with a token).</summary>
    public void Remember(string key, byte[] body, string? etag, bool withToken, string? title, string? reference, JsonNode? json)
        => cache?.Store(key, body, etag, withToken, title ?? json.Str("name"),
            reference ?? (json.Int("id") is { } cid && json.Get("fields") is not null ? $"content:{cid}" : null), SearchTextOf(json));

    public Task<string?> BearerFor(bool forceRefresh = false) => sessions.BearerAsync(site, forceRefresh);

    internal void Decorate(HttpRequestMessage request, string? bearer)
    {
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        if (bearer is not null) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", bearer);
        if (!string.IsNullOrEmpty(site.Siteaccess)) request.Headers.TryAddWithoutValidation("X-Siteaccess", site.Siteaccess);
    }

    internal Task<string?> BearerAsync(bool forceRefresh = false) => sessions.BearerAsync(site, forceRefresh);

    /// <summary>The name and plain text of a content answer, kept for the offline search.</summary>
    static string? SearchTextOf(JsonNode? json)
    {
        if (json.Str("name") is not { } name) return null;
        var sb = new StringBuilder(name);
        foreach (var (_, value) in json.Get("fields") as JsonObject ?? new JsonObject())
        {
            if (value.Str("text") is { } t) sb.Append(' ').Append(t.Length > 2000 ? t[..2000] : t);
            else if (value is JsonValue && value.Str() is { Length: < 500 } s) sb.Append(' ').Append(s);
        }
        return sb.ToString();
    }
}

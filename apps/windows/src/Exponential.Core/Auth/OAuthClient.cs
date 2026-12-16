// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net.Http.Headers;
using System.Text.Json.Nodes;
using Exponential.Core.Json;
using Exponential.Core.Sites;

namespace Exponential.Core.Auth;

/// <summary>The tokens of one signed-in site (spec 5.3 <c>Session</c>).</summary>
public sealed record TokenSet(string AccessToken, string? RefreshToken, DateTimeOffset? ExpiresAt)
{
    /// <summary>True 60 seconds before the access token runs out (spec section 6, step 5).</summary>
    public bool IsExpired(DateTimeOffset now, int leewaySeconds = 60) => ExpiresAt is { } e && now.AddSeconds(leewaySeconds) >= e;
}

/// <summary>What a signed-in site holds in the Credential Locker: OAuth tokens, or a personal API key (expk_...).</summary>
public sealed record Credential(TokenSet? OAuth, string? ApiKey, string? UserName = null)
{
    public string Bearer => OAuth?.AccessToken ?? ApiKey ?? "";

    public static Credential FromTokens(TokenSet tokens, string? userName = null) => new(tokens, null, userName);

    public static Credential FromApiKey(string key) => new(null, key);

    public string Serialize()
    {
        var o = new JsonObject
        {
            ["accessToken"] = OAuth?.AccessToken,
            ["refreshToken"] = OAuth?.RefreshToken,
            ["expiresAt"] = OAuth?.ExpiresAt?.ToUnixTimeSeconds(),
            ["apiKey"] = ApiKey,
            ["userName"] = UserName,
        };
        return o.ToJsonString();
    }

    public static Credential? Deserialize(string? text)
    {
        if (string.IsNullOrEmpty(text)) return null;
        try
        {
            var n = JsonNode.Parse(text);
            if (n.Str("apiKey") is { Length: > 0 } key) return new Credential(null, key, n.Str("userName"));
            if (n.Str("accessToken") is not { Length: > 0 } access) return null;
            DateTimeOffset? exp = n.Get("expiresAt").Long() is { } s ? DateTimeOffset.FromUnixTimeSeconds(s) : null;
            return new Credential(new TokenSet(access, n.Str("refreshToken"), exp), null, n.Str("userName"));
        }
        catch (System.Text.Json.JsonException)
        {
            return null;
        }
    }
}

public enum OAuthErrorKind { NoClientConfigured, StateMismatch, Authorization, MissingCode, Token, MalformedTokenResponse, Transport, Cancelled }

public sealed class OAuthException(OAuthErrorKind kind, string? code = null, string? description = null, int? status = null)
    : Exception(description ?? code ?? kind.ToString())
{
    public OAuthErrorKind Kind { get; } = kind;
    public string? Code { get; } = code;
    public int? Status { get; } = status;
}

/// <summary>One sign-in attempt: the URL the system browser opens and what the callback must carry.</summary>
public sealed record AuthorizationAttempt(Uri Url, Pkce Pkce, string State, string RedirectUri);

/// <summary>
/// The OAuth 2 authorization code flow with PKCE (spec section 6) against the kernel's <c>/oauth/authorize</c> and
/// <c>/api/auth/v1/oauth/token</c>. The app is a public client: no secret, the code is bound by the PKCE verifier.
/// </summary>
public sealed class OAuthClient(SiteDescriptor site, string redirectUri, HttpClient http, Func<DateTimeOffset>? now = null)
{
    readonly Func<DateTimeOffset> _now = now ?? (() => DateTimeOffset.UtcNow);

    public string RedirectUri => redirectUri;

    public AuthorizationAttempt Begin(Pkce? pkce = null, string? state = null)
    {
        if (string.IsNullOrEmpty(site.ClientId)) throw new OAuthException(OAuthErrorKind.NoClientConfigured);
        pkce ??= Pkce.Create();
        state ??= Pkce.RandomState();
        var query = FormEncode(new SortedDictionary<string, string>(StringComparer.Ordinal)
        {
            ["response_type"] = "code",
            ["client_id"] = site.ClientId!,
            ["redirect_uri"] = redirectUri,
            ["state"] = state,
            ["code_challenge"] = pkce.Challenge,
            ["code_challenge_method"] = Pkce.Method,
        });
        return new AuthorizationAttempt(new Uri(site.AuthorizeUrl + "?" + query), pkce, state, redirectUri);
    }

    /// <summary>The authorization code of the callback URL; checks <c>state</c> (mismatch = abort).</summary>
    public static string CodeFromCallback(Uri callback, string expectedState)
    {
        var q = ParseQuery(callback.Query);
        if (q.TryGetValue("error", out var error))
            throw new OAuthException(OAuthErrorKind.Authorization, error, q.GetValueOrDefault("error_description"));
        if (!q.TryGetValue("state", out var state) || state != expectedState) throw new OAuthException(OAuthErrorKind.StateMismatch);
        if (!q.TryGetValue("code", out var code) || code.Length == 0) throw new OAuthException(OAuthErrorKind.MissingCode);
        return code;
    }

    public Task<TokenSet> ExchangeAsync(string code, string verifier, CancellationToken ct = default) => TokenRequestAsync(new()
    {
        ["grant_type"] = "authorization_code",
        ["client_id"] = site.ClientId ?? "",
        ["code"] = code,
        ["redirect_uri"] = redirectUri,
        ["code_verifier"] = verifier,
    }, ct);

    public async Task<TokenSet> RefreshAsync(TokenSet tokens, CancellationToken ct = default)
    {
        if (tokens.RefreshToken is null) throw new OAuthException(OAuthErrorKind.Token, "invalid_grant", "No refresh token", 400);
        var fresh = await TokenRequestAsync(new()
        {
            ["grant_type"] = "refresh_token",
            ["client_id"] = site.ClientId ?? "",
            ["refresh_token"] = tokens.RefreshToken,
        }, ct).ConfigureAwait(false);
        return fresh.RefreshToken is null ? fresh with { RefreshToken = tokens.RefreshToken } : fresh;
    }

    async Task<TokenSet> TokenRequestAsync(SortedDictionary<string, string> parameters, CancellationToken ct)
    {
        if (string.IsNullOrEmpty(site.ClientId)) throw new OAuthException(OAuthErrorKind.NoClientConfigured);
        using var request = new HttpRequestMessage(HttpMethod.Post, site.TokenUrl)
        {
            Content = new StringContent(FormEncode(parameters), System.Text.Encoding.UTF8, "application/x-www-form-urlencoded"),
        };
        request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/x-www-form-urlencoded");
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        HttpResponseMessage response;
        byte[] body;
        try
        {
            response = await http.SendAsync(request, ct).ConfigureAwait(false);
            body = await response.Content.ReadAsByteArrayAsync(ct).ConfigureAwait(false);
        }
        catch (Exception e) when (e is HttpRequestException or IOException or TaskCanceledException && !ct.IsCancellationRequested)
        {
            throw new OAuthException(OAuthErrorKind.Transport, description: e.Message);
        }
        var json = JsonExtensions.Parse(body);
        if (!response.IsSuccessStatusCode)
            throw new OAuthException(OAuthErrorKind.Token, json.Str("error"), json.Str("error_description"), (int)response.StatusCode);
        if (json.Str("access_token") is not { Length: > 0 } access) throw new OAuthException(OAuthErrorKind.MalformedTokenResponse);
        var expiresIn = json.Get("expires_in").Double();
        return new TokenSet(access, json.Str("refresh_token"), expiresIn is > 0 ? _now().AddSeconds(expiresIn.Value) : null);
    }

    public static string FormEncode(IEnumerable<KeyValuePair<string, string>> parameters)
        => string.Join("&", parameters.Select(p => Uri.EscapeDataString(p.Key) + "=" + Uri.EscapeDataString(p.Value)));

    public static Dictionary<string, string> ParseQuery(string query)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var part in query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var i = part.IndexOf('=');
            var key = Uri.UnescapeDataString((i < 0 ? part : part[..i]).Replace('+', ' '));
            var value = i < 0 ? "" : Uri.UnescapeDataString(part[(i + 1)..].Replace('+', ' '));
            result.TryAdd(key, value);
        }
        return result;
    }
}

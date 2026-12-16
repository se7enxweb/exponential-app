// SPDX-License-Identifier: GPL-2.0-or-later
using System.Collections.Concurrent;
using Exponential.Core.Config;
using Exponential.Core.Sites;

namespace Exponential.Core.Auth;

/// <summary>
/// Where tokens and API keys live: the Windows Credential Locker in the app, memory in tests (spec section 6,
/// "Storage"). Never a file, never a log.
/// </summary>
public interface ISecretStore
{
    Credential? Read(string siteId);
    void Write(string siteId, Credential credential);
    void Remove(string siteId);
}

public sealed class MemorySecretStore : ISecretStore
{
    readonly ConcurrentDictionary<string, string> _items = new();
    public Credential? Read(string siteId) => _items.TryGetValue(siteId, out var s) ? Credential.Deserialize(s) : null;
    public void Write(string siteId, Credential credential) => _items[siteId] = credential.Serialize();
    public void Remove(string siteId) => _items.TryRemove(siteId, out _);
}

/// <summary>
/// The sessions of all sites: bearer tokens for requests, refresh 60 s before expiry or once after a 401, and
/// sign-out when a refresh fails (Reader keeps working anonymously). One refresh per site at a time.
/// </summary>
public sealed class SessionManager(ISecretStore secrets, AppConfig config, HttpClient http, Func<DateTimeOffset>? now = null)
{
    readonly Func<DateTimeOffset> _now = now ?? (() => DateTimeOffset.UtcNow);
    readonly ConcurrentDictionary<string, Task<Credential?>> _refreshing = new();

    /// <summary>Raised with the site id when a session ended because its refresh failed.</summary>
    public event Action<string>? SignedOut;

    public Credential? CredentialFor(SiteDescriptor site) => secrets.Read(site.Id);

    public bool IsSignedIn(SiteDescriptor site) => CredentialFor(site) is not null;

    public string RedirectUriFor(SiteDescriptor site) => site.UseLoopbackRedirect || config.Windows.OAuthRedirect == "loopback"
        ? config.LoopbackRedirectUri
        : config.SchemeRedirectUri;

    public OAuthClient OAuthFor(SiteDescriptor site) => new(site, RedirectUriFor(site), http, _now);

    public async Task CompleteSignInAsync(SiteDescriptor site, AuthorizationAttempt attempt, Uri callback, CancellationToken ct = default)
    {
        var code = OAuthClient.CodeFromCallback(callback, attempt.State);
        var tokens = await new OAuthClient(site, attempt.RedirectUri, http, _now).ExchangeAsync(code, attempt.Pkce.Verifier, ct).ConfigureAwait(false);
        secrets.Write(site.Id, Credential.FromTokens(tokens));
    }

    public void SignInWithApiKey(SiteDescriptor site, string apiKey)
    {
        var key = apiKey.Trim();
        if (key.Length == 0) throw new Net.AppException(Net.AppErrorKind.BadInput, "", field: "apiKey");
        secrets.Write(site.Id, Credential.FromApiKey(key));
    }

    /// <summary>Remembers the display name of the signed-in user next to the tokens.</summary>
    public void RememberUserName(SiteDescriptor site, string? name)
    {
        if (CredentialFor(site) is { } c && c.UserName != name) secrets.Write(site.Id, c with { UserName = name });
    }

    public void SignOut(SiteDescriptor site)
    {
        _refreshing.TryRemove(site.Id, out _);
        secrets.Remove(site.Id);
    }

    /// <summary>The bearer for a request, refreshed when it is about to expire or when <paramref name="forceRefresh"/>.</summary>
    public async Task<string?> BearerAsync(SiteDescriptor site, bool forceRefresh = false)
    {
        var credential = CredentialFor(site);
        if (credential is null) return null;
        if (credential.OAuth is not { } tokens) return credential.Bearer;
        if (!forceRefresh && !tokens.IsExpired(_now())) return tokens.AccessToken;
        var fresh = await _refreshing.GetOrAdd(site.Id, _ => RefreshAsync(site, credential)).ConfigureAwait(false);
        _refreshing.TryRemove(site.Id, out _);
        return fresh?.Bearer;
    }

    async Task<Credential?> RefreshAsync(SiteDescriptor site, Credential credential)
    {
        try
        {
            var fresh = await OAuthFor(site).RefreshAsync(credential.OAuth!).ConfigureAwait(false);
            var updated = credential with { OAuth = fresh };
            secrets.Write(site.Id, updated);
            return updated;
        }
        catch (OAuthException e) when (e.Kind == OAuthErrorKind.Transport)
        {
            return credential; // offline: keep the tokens; the request fails as offline anyway
        }
        catch (OAuthException)
        {
            secrets.Remove(site.Id);
            SignedOut?.Invoke(site.Id);
            return null;
        }
    }
}

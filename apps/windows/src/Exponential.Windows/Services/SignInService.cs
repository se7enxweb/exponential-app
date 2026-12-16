// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Auth;
using Exponential.Core.Sites;

namespace Exponential.Windows.Services;

/// <summary>
/// Sign-in with PKCE through the system browser (spec section 6). The redirect comes back either through the shared
/// custom scheme (protocol activation, handed to the running window) or the fixed loopback port when the site opts in
/// (spec G2 e). The app never sees the password, and 2FA happens on the site's own page.
/// </summary>
public static class SignInService
{
    static TaskCompletionSource<Uri>? _pending;

    /// <summary>A redirect that arrived by protocol activation.</summary>
    public static void DeliverCallback(Uri uri) => _pending?.TrySetResult(uri);

    public static async Task SignInAsync(AppServices app, SiteDescriptor site, CancellationToken ct)
    {
        var sessions = app.Sessions;
        var oauth = sessions.OAuthFor(site);
        var attempt = oauth.Begin();
        Uri callback;
        if (attempt.RedirectUri.StartsWith("http://", StringComparison.Ordinal))
        {
            var listener = new LoopbackListener(app.Config.Windows.LoopbackPort, app.S["winSignInDoneTitle"], app.S["winSignInDoneBody"]);
            var wait = listener.WaitForCallbackAsync(ct);
            if (!await Platform.OpenAsync(attempt.Url)) throw new OAuthException(OAuthErrorKind.Transport, description: "browser");
            callback = await wait;
        }
        else
        {
            var tcs = new TaskCompletionSource<Uri>(TaskCreationOptions.RunContinuationsAsynchronously);
            _pending = tcs;
            using var reg = ct.Register(() => tcs.TrySetCanceled(ct));
            if (!await Platform.OpenAsync(attempt.Url)) throw new OAuthException(OAuthErrorKind.Transport, description: "browser");
            try { callback = await tcs.Task; }
            finally { _pending = null; }
        }
        await sessions.CompleteSignInAsync(site, attempt, callback, ct);
    }

    /// <summary>Sign-out: tokens go, the site's private cache goes, and with set <c>account</c> the server session too.</summary>
    public static async Task SignOutAsync(AppServices app, SiteContext site)
    {
        if (site.SetIsOn("account"))
        {
            try { await site.Reader.RevokeCurrentSessionAsync(); }
            catch (Exception) { }
        }
        app.Sessions.SignOut(site.Site);
        site.Cache.RemovePrivate();
        site.ImageCache.RemovePrivate();
        site.Capabilities = new();
        site.DiscoveredAt = null;
    }
}

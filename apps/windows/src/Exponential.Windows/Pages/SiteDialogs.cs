// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Auth;
using Exponential.Core.Sites;
using Exponential.Core.Storage;
using Exponential.Windows.Services;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;

namespace Exponential.Windows.Pages;

/// <summary>Adding a site (spec section 7) and signing in (section 6).</summary>
public static class SiteDialogs
{
    /// <summary>Asks for an address, checks <c>/version</c>, confirms the name; the id of the new site or null.</summary>
    public static async Task<string?> AddSiteAsync(XamlRoot root, string? initialUrl = null)
    {
        var app = App.Services;
        var s = app.S;
        if (!app.Config.Sites.AllowUserSites) return null;
        var box = new TextBox { Header = s["siteAddHint"], PlaceholderText = "www.example.com", Text = initialUrl ?? "", InputScope = Scope(global::Microsoft.UI.Xaml.Input.InputScopeNameValue.Url) };
        AutomationProperties.SetAutomationId(box, "SiteAddress");
        var status = Ui.Text("", "subhead");
        AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
        var panel = Ui.Column(12, box, status);
        var dialog = new ContentDialog
        {
            XamlRoot = root,
            Title = s["siteAddTitle"],
            Content = panel,
            PrimaryButtonText = s["siteAddCheck"],
            CloseButtonText = s["actionCancel"],
            DefaultButton = ContentDialogButton.Primary,
        };
        SiteProbeResult? found = null;
        string? name = null;
        dialog.PrimaryButtonClick += async (d, args) =>
        {
            if (found is { Outcome: SiteProbeOutcome.Ok }) return; // second press: add
            var deferral = args.GetDeferral();
            args.Cancel = true;
            try
            {
                status.Text = App.Services.S["winChecking"];
#if DEBUG
                const bool allowHttp = true;
#else
                const bool allowHttp = false;
#endif
                var result = await new SiteProbe(app.HttpClient).ProbeAsync(box.Text, allowHttp);
                switch (result.Outcome)
                {
                    case SiteProbeOutcome.Ok:
                        found = result;
                        name = await SiteNameAsync(result.BaseUrl!) ?? result.BaseUrl!.Host;
                        status.Text = s.Get("siteAddFound", ("name", name));
                        d.PrimaryButtonText = s["actionAddSite"];
                        break;
                    case SiteProbeOutcome.InvalidAddress:
                        status.Text = box.Text.TrimStart().StartsWith("http://", StringComparison.OrdinalIgnoreCase) ? s["siteErrorHttps"] : s["siteErrorNotExponential"];
                        break;
                    case SiteProbeOutcome.Unreachable:
                        status.Text = s["errorNetwork"];
                        break;
                    case SiteProbeOutcome.ApiDisabled:
                        status.Text = s["siteErrorDisabled"];
                        break;
                    case SiteProbeOutcome.TooOld:
                        status.Text = s["winSiteTooOld"];
                        break;
                    default:
                        status.Text = s["siteErrorNotExponential"];
                        break;
                }
                Ui.Announce(status, status.Text);
            }
            finally
            {
                deferral.Complete();
            }
        };
        box.TextChanged += (sender_, args_) =>
        {
            if (found is null) return;
            found = null;
            dialog.PrimaryButtonText = s["siteAddCheck"];
            status.Text = "";
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary || found?.BaseUrl is not { } url) return null;
        var id = SiteDescriptor.Slug(url);
        app.Settings.Update(x =>
        {
            var unique = id;
            for (var n = 2; x.Sites.Any(e => e.Id == unique); n++) unique = $"{id}-{n}";
            id = unique;
            x.Sites.Add(new StoredSite { Id = unique, Name = name ?? url.Host, BaseUrl = url.AbsoluteUri, ClientId = SiteDescriptor.DefaultClientId });
        });
        return id;
    }

    static global::Microsoft.UI.Xaml.Input.InputScope Scope(global::Microsoft.UI.Xaml.Input.InputScopeNameValue value)
    {
        var scope = new global::Microsoft.UI.Xaml.Input.InputScope();
        scope.Names.Add(new global::Microsoft.UI.Xaml.Input.InputScopeName(value));
        return scope;
    }

    /// <summary>The root content's name (spec 7: "the name (root content name or host)").</summary>
    static async Task<string?> SiteNameAsync(Uri baseUrl)
    {
        try
        {
            var site = new SiteDescriptor { Id = "probe-" + Guid.NewGuid().ToString("N"), Name = "", BaseUrl = baseUrl };
            var http = new Core.Net.SiteHttp(site, App.Services.Sessions, App.Services.HttpClient, null);
            var root = await new Core.Content.ClientContentApi(http, App.Services.HttpClient).ResolvePathAsync("/");
            return string.IsNullOrWhiteSpace(root.Value.Name) ? null : root.Value.Name;
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// <summary>Sign-in: the site's own page in the system browser; or a personal API key (advanced).</summary>
    public static async Task<bool> SignInAsync(XamlRoot root, SiteContext site)
    {
        var app = App.Services;
        var s = app.S;
        var cts = new CancellationTokenSource();
        var keyBox = new PasswordBox { Header = s["signInApiKey"], PlaceholderText = s["signInApiKeyHint"], Visibility = Visibility.Collapsed };
        AutomationProperties.SetAutomationId(keyBox, "ApiKey");
        var useKey = new HyperlinkButton { Content = s["signInApiKey"] };
        useKey.Click += (_, _) => { keyBox.Visibility = Visibility.Visible; keyBox.Focus(FocusState.Programmatic); };
        var status = Ui.Text("", "subhead");
        AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
        var redirect = app.Sessions.RedirectUriFor(site.Site);
        var panel = Ui.Column(12, Ui.Text(s["signInBody"]), Ui.Text(s.Get("winRedirectNote", ("uri", redirect)), "footnote"), useKey, keyBox, status);
        var dialog = new ContentDialog
        {
            XamlRoot = root,
            Title = s.Get("signInTitle", ("site", site.Site.Name)),
            Content = panel,
            PrimaryButtonText = s["actionSignIn"],
            CloseButtonText = s["actionCancel"],
            DefaultButton = ContentDialogButton.Primary,
        };
        var ok = false;
        dialog.PrimaryButtonClick += async (d, args) =>
        {
            var deferral = args.GetDeferral();
            args.Cancel = true;
            d.IsPrimaryButtonEnabled = false;
            try
            {
                if (keyBox.Visibility == Visibility.Visible && keyBox.Password.Length > 0)
                {
                    app.Sessions.SignInWithApiKey(site.Site, keyBox.Password);
                }
                else
                {
                    status.Text = s["winContinueInBrowser"];
                    Ui.Announce(status, status.Text);
                    await SignInService.SignInAsync(app, site.Site, cts.Token);
                }
                ok = true;
                d.Hide();
            }
            catch (OAuthException e) when (e.Kind == OAuthErrorKind.Authorization && e.Code == "access_denied")
            {
                status.Text = s["winSignInDenied"];
            }
            catch (OAuthException e) when (e.Kind is OAuthErrorKind.Token or OAuthErrorKind.Authorization)
            {
                status.Text = s.Get("winSignInFailed", ("reason", e.Message));
            }
            catch (OperationCanceledException)
            {
                status.Text = "";
            }
            catch (Exception e)
            {
                status.Text = Ui.Message(e);
            }
            finally
            {
                d.IsPrimaryButtonEnabled = true;
                if (!ok) Ui.Announce(status, status.Text);
                deferral.Complete();
            }
        };
        dialog.CloseButtonClick += (_, _) => cts.Cancel();
        await dialog.ShowAsync();
        cts.Cancel();
        if (ok)
        {
            site.Cache.RemovePrivate();
            App.Current?.Window?.Toast(s["winSignedIn"]);
        }
        return ok;
    }
}

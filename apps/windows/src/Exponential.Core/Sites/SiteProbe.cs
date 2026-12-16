// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net.Http.Headers;
using Exponential.Core.Json;

namespace Exponential.Core.Sites;

public enum SiteProbeOutcome { Ok, Unreachable, NotExponential, ApiDisabled, TooOld, InvalidAddress }

public sealed record SiteProbeResult(SiteProbeOutcome Outcome, Uri? BaseUrl, string? Kernel = null, string? Siteaccess = null);

/// <summary>
/// Adding a site (spec section 7): <c>GET {url}/api/content/v1/version</c> must answer JSON with <c>api</c>. Failures
/// are told apart: not reachable, not Exponential, API switched off, too old.
/// </summary>
public sealed class SiteProbe(HttpClient http)
{
    public async Task<SiteProbeResult> ProbeAsync(string input, bool allowHttp = false, CancellationToken ct = default)
    {
        if (SiteDescriptor.NormalizeBaseUrl(input, allowHttp) is not { } baseUrl) return new(SiteProbeOutcome.InvalidAddress, null);
        var site = new SiteDescriptor { Id = "probe", Name = "", BaseUrl = baseUrl };
        using var request = new HttpRequestMessage(HttpMethod.Get, site.ApiBase + "/version");
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
        cts.CancelAfter(TimeSpan.FromSeconds(20));
        try
        {
            using var response = await http.SendAsync(request, cts.Token).ConfigureAwait(false);
            var body = await response.Content.ReadAsByteArrayAsync(cts.Token).ConfigureAwait(false);
            return Classify((int)response.StatusCode, body, response.Headers, baseUrl);
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException or IOException && !ct.IsCancellationRequested)
        {
            return new(SiteProbeOutcome.Unreachable, baseUrl);
        }
    }

    public static SiteProbeResult Classify(int status, byte[] body, HttpResponseHeaders? headers, Uri baseUrl)
    {
        var json = JsonExtensions.Parse(body);
        var poweredBy = (headers is not null && headers.TryGetValues("X-Powered-By", out var p) && p.Any(v => v.Contains("exponential", StringComparison.OrdinalIgnoreCase)))
            || (headers is not null && headers.Contains("X-Exponential-Schema"));
        if (status == 200 && json.Int("api") is not null)
            return new(SiteProbeOutcome.Ok, baseUrl, json.Str("kernel"), json.Str("siteaccess"));
        if (json.Str("code") is { } code && code.Equals("disabled", StringComparison.OrdinalIgnoreCase)) return new(SiteProbeOutcome.ApiDisabled, baseUrl);
        if (status is 404 or 410)
            return new(poweredBy || json.Get("error_message") is not null ? SiteProbeOutcome.TooOld : SiteProbeOutcome.NotExponential, baseUrl);
        if (status == 403 && poweredBy) return new(SiteProbeOutcome.ApiDisabled, baseUrl);
        return new(poweredBy ? SiteProbeOutcome.TooOld : SiteProbeOutcome.NotExponential, baseUrl);
    }
}

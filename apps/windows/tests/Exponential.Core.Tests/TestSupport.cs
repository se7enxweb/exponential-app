// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Text;
using Exponential.Core.Auth;
using Exponential.Core.Config;
using Exponential.Core.Net;
using Exponential.Core.Sites;

namespace Exponential.Core.Tests;

/// <summary>An HTTP handler that answers from a function and records the requests.</summary>
public sealed class FakeHandler(Func<HttpRequestMessage, HttpResponseMessage> answer) : HttpMessageHandler
{
    public List<(HttpRequestMessage Request, string? Body)> Requests { get; } = new();

    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var body = request.Content is null ? null : await request.Content.ReadAsStringAsync(cancellationToken);
        Requests.Add((request, body));
        return answer(request);
    }

    public static HttpResponseMessage Json(string json, HttpStatusCode status = HttpStatusCode.OK, string? etag = null)
    {
        var r = new HttpResponseMessage(status) { Content = new StringContent(json, Encoding.UTF8, "application/json") };
        if (etag is not null) r.Headers.ETag = new System.Net.Http.Headers.EntityTagHeaderValue(etag);
        return r;
    }
}

public static class Fixtures
{
    public static string Read(string name) => File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "fixtures", name));

    public static SiteDescriptor Demo => new() { Id = "demo", Name = "Demo", BaseUrl = new Uri("https://demo.exponential.earth") };

    public static AppConfig Config => AppConfig.LoadEmbedded();

    public static (SiteHttp Http, FakeHandler Handler, SessionManager Sessions, MemorySecretStore Secrets) Http(
        Func<HttpRequestMessage, HttpResponseMessage> answer, ResponseCache? cache = null)
    {
        var handler = new FakeHandler(answer);
        var client = new HttpClient(handler);
        var secrets = new MemorySecretStore();
        var sessions = new SessionManager(secrets, Config, client);
        return (new SiteHttp(Demo, sessions, client, cache), handler, sessions, secrets);
    }
}

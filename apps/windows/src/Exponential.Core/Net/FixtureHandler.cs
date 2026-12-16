// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Text;
using System.Text.RegularExpressions;

namespace Exponential.Core.Net;

/// <summary>
/// Answers requests from the recorded answers of the demo site (<c>contract/fixtures</c>), for UI tests that must not
/// depend on a live server (spec 19). Switched on only by the environment variable <c>EXPONENTIAL_FIXTURES_DIR</c>;
/// no fixtures ship in a package. Anything not recorded answers like an anonymous reader would see it.
/// </summary>
public sealed partial class FixtureHandler(string directory) : HttpMessageHandler
{
    /// <summary>The GraphQL Session answer of an anonymous reader on the demo site.</summary>
    public const string AnonymousSession =
        """{"data":{"currentUser":{"id":10,"login":"anonymous","name":"Anonymous User","anonymous":true,"signedInBy":"anonymous"},"siteaccess":{"name":"site","languages":["eng-US"],"rootNodeId":97,"schemaHash":null},"translations":[{"code":"eng-US","name":"English (American)"}]}}""";

    [GeneratedRegex(@"/api/content/v1/locations/(\d+)(/children)?$")]
    private static partial Regex LocationPath();

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var path = request.RequestUri?.AbsolutePath ?? "";
        if (request.Method == HttpMethod.Post && path.EndsWith("/api/graphql", StringComparison.Ordinal))
            return Task.FromResult(Json(AnonymousSession));
        if (path.EndsWith("/api/content/v1/version", StringComparison.Ordinal)) return Task.FromResult(File("version.json"));
        if (path.EndsWith("/api/content/v1/resolve", StringComparison.Ordinal)) return Task.FromResult(File("resolve-root.json"));
        if (path.EndsWith("/api/content/v1/classes", StringComparison.Ordinal) || path.Contains("/api/content/v1/classes/", StringComparison.Ordinal))
            return Task.FromResult(Problem(HttpStatusCode.Forbidden, "forbidden"));
        if (LocationPath().Match(path) is { Success: true } m)
        {
            var id = m.Groups[1].Value;
            var children = m.Groups[2].Success;
            var name = children ? $"children-{id}.json" : id == "97" ? "resolve-root.json" : $"location-{id}.json";
            if (System.IO.File.Exists(System.IO.Path.Combine(directory, name))) return Task.FromResult(File(name));
            if (!children && ChildOfARecordedList(id) is { } child) return Task.FromResult(Json(child));
            return Task.FromResult(Problem(HttpStatusCode.NotFound, "not_found"));
        }
        if (path.Contains("/api/", StringComparison.Ordinal))
            return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound) { Content = new StringContent("""{"error_message":"Not Found"}""", Encoding.UTF8, "application/json") });
        return Task.FromResult(new HttpResponseMessage(HttpStatusCode.NotFound));
    }

    /// <summary>A content item of a recorded children list, by its location id (the lists carry whole items).</summary>
    string? ChildOfARecordedList(string locationId)
    {
        foreach (var file in System.IO.Directory.GetFiles(directory, "children-*.json"))
        {
            var list = System.Text.Json.Nodes.JsonNode.Parse(System.IO.File.ReadAllText(file));
            foreach (var item in list?["items"]?.AsArray() ?? new System.Text.Json.Nodes.JsonArray())
                if (item?["location"]?["id"]?.ToString() == locationId) return item.ToJsonString();
        }
        return null;
    }

    HttpResponseMessage File(string name) => Json(System.IO.File.ReadAllText(System.IO.Path.Combine(directory, name)));

    static HttpResponseMessage Json(string json) => new(HttpStatusCode.OK) { Content = new StringContent(json, Encoding.UTF8, "application/json") };

    static HttpResponseMessage Problem(HttpStatusCode status, string code) => new(status)
    {
        Content = new StringContent($$"""{"type":"about:blank","title":"{{code}}","status":{{(int)status}},"code":"{{code}}"}""", Encoding.UTF8, "application/problem+json"),
    };
}

// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json.Nodes;
using Exponential.Core.Json;
using Exponential.Core.Net;

namespace Exponential.Core.GraphQL;

/// <summary>
/// The shared GraphQL documents of the repository (<c>contract/graphql</c>, spec 5.2), embedded in the build so every
/// platform sends identical operations.
/// </summary>
public static class GraphQLDocuments
{
    static readonly Lazy<string> _all = new(() =>
    {
        var sb = new StringBuilder();
        foreach (var name in Config.AppConfig.ResourceNames("graphql/").OrderBy(n => n, StringComparer.Ordinal))
        {
            using var s = Config.AppConfig.Resource(name)!;
            using var r = new StreamReader(s);
            sb.Append(r.ReadToEnd()).Append('\n');
        }
        return sb.ToString();
    });

    public static string All => _all.Value;

    /// <summary>The text of one operation, found by its name among the top-level query/mutation definitions.</summary>
    public static string? Operation(string name, string? source = null)
    {
        source ??= All;
        var operations = new List<string>();
        var current = new StringBuilder();
        var depth = 0;
        foreach (var line in source.Replace("\r\n", "\n").Split('\n'))
        {
            var trimmed = line.Trim();
            if (depth == 0 && (trimmed.StartsWith("query ") || trimmed.StartsWith("mutation ") || trimmed.StartsWith("subscription ")))
            {
                if (current.ToString().Trim().Length > 0) operations.Add(current.ToString());
                current.Clear();
            }
            if (depth == 0 && trimmed.StartsWith('#')) continue;
            current.Append(line).Append('\n');
            foreach (var ch in line)
            {
                if (ch == '{') depth++;
                if (ch == '}') depth--;
            }
        }
        if (current.ToString().Trim().Length > 0) operations.Add(current.ToString());
        foreach (var op in operations)
        {
            var head = op.Trim();
            foreach (var keyword in new[] { "query ", "mutation ", "subscription " })
            {
                if (!head.StartsWith(keyword)) continue;
                var opName = new string(head[keyword.Length..].TakeWhile(c => char.IsLetterOrDigit(c) || c == '_').ToArray());
                if (opName == name) return head;
            }
        }
        return null;
    }
}

/// <summary>A file part of a GraphQL multipart request (spec E4).</summary>
public sealed record GraphQLUpload(byte[] Data, string FileName, string MimeType, string VariablePath = "variables.file");

/// <summary>
/// The thin GraphQL helper of spec 5.1: POST {site}/api/graphql with the shared documents, bearer token, errors mapped
/// as spec section 15 says. A read is repeated once after a refresh on 401; a mutation never is.
/// </summary>
public sealed class GraphQLClient(SiteHttp site, HttpClient http)
{
    public Task<JsonNode?> RunAsync(string operationName, JsonObject? variables = null, IReadOnlyList<GraphQLUpload>? uploads = null,
        CancellationToken ct = default)
    {
        var query = GraphQLDocuments.Operation(operationName)
            ?? throw new AppException(AppErrorKind.NotSupported, $"GraphQL operation {operationName}");
        return ExecuteAsync(query, operationName, variables ?? new JsonObject(), uploads ?? Array.Empty<GraphQLUpload>(), false, ct);
    }

    async Task<JsonNode?> ExecuteAsync(string query, string operationName, JsonObject variables, IReadOnlyList<GraphQLUpload> uploads,
        bool retried, CancellationToken ct)
    {
        var bearer = await site.BearerAsync(retried).ConfigureAwait(false);
        using var request = new HttpRequestMessage(HttpMethod.Post, site.Site.GraphQLUrl);
        site.Decorate(request, bearer);
        var vars = (JsonObject)variables.DeepClone();
        if (uploads.Count == 0)
        {
            var payload = new JsonObject { ["query"] = query, ["operationName"] = operationName, ["variables"] = vars };
            request.Content = new StringContent(payload.ToJsonString(), Encoding.UTF8, "application/json");
        }
        else
        {
            foreach (var u in uploads)
            {
                var parts = u.VariablePath.Split('.');
                if (parts.Length == 2) vars[parts[1]] = null;
            }
            var payload = new JsonObject { ["query"] = query, ["operationName"] = operationName, ["variables"] = vars };
            request.Content = MultipartBody(payload, uploads);
        }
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
            if (response.StatusCode == HttpStatusCode.Unauthorized && bearer is not null && !retried && uploads.Count == 0
                && query.TrimStart().StartsWith("query", StringComparison.Ordinal))
                return await ExecuteAsync(query, operationName, variables, uploads, true, ct).ConfigureAwait(false);
            var body = JsonExtensions.Parse(data) as JsonObject;
            if (body is null) throw AppException.FromStatus((int)response.StatusCode >= 400 ? (int)response.StatusCode : 500, data, response.Headers);
            if (body.Get("errors") is JsonArray { Count: > 0 } errors)
            {
                var e = errors[0];
                var ext = e.Get("extensions");
                throw AppException.FromGraphQL(ext.Str("code"), e.Str("message") ?? "", ext.Str("field"), ext.Str("requestId"));
            }
            if (!response.IsSuccessStatusCode) throw AppException.FromStatus((int)response.StatusCode, data, response.Headers);
            return body.Get("data");
        }
    }

    /// <summary>The GraphQL multipart request spec: operations, map, then the files in parts "0", "1" ...</summary>
    public static MultipartFormDataContent MultipartBody(JsonObject payload, IReadOnlyList<GraphQLUpload> uploads)
    {
        var content = new MultipartFormDataContent("exp-" + Guid.NewGuid().ToString("N"));
        static HttpContent Part(HttpContent part, string name, string? fileName = null)
        {
            // quoted names, no filename*: what every PHP multipart parser reads
            part.Headers.ContentDisposition = new ContentDispositionHeaderValue("form-data")
            {
                Name = "\"" + name + "\"",
                FileName = fileName is null ? null : "\"" + fileName + "\"",
            };
            return part;
        }
        content.Add(Part(new StringContent(payload.ToJsonString(), Encoding.UTF8, "application/json"), "operations"));
        var map = new JsonObject();
        for (var i = 0; i < uploads.Count; i++) map[i.ToString(System.Globalization.CultureInfo.InvariantCulture)] = new JsonArray((JsonNode)uploads[i].VariablePath);
        content.Add(Part(new StringContent(map.ToJsonString(), Encoding.UTF8, "application/json"), "map"));
        for (var i = 0; i < uploads.Count; i++)
        {
            var file = new ByteArrayContent(uploads[i].Data);
            file.Headers.ContentType = MediaTypeHeaderValue.Parse(uploads[i].MimeType);
            var safe = uploads[i].FileName.Replace("\"", "").Replace("\r", "").Replace("\n", "").Replace("\\", "");
            content.Add(Part(file, i.ToString(System.Globalization.CultureInfo.InvariantCulture), safe));
        }
        return content;
    }
}

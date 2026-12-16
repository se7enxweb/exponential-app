// SPDX-License-Identifier: GPL-2.0-or-later
using System.Text.Json.Nodes;
using Exponential.Core.Config;
using Exponential.Core.GraphQL;
using Exponential.Core.Json;
using Exponential.Core.Net;

namespace Exponential.Core.Operations;

public enum AppMode { Reader, Editor, Admin }

/// <summary>
/// Who is signed in and what the site offers (spec section 15): the GraphQL <c>Session</c> query, the feature sets of
/// <c>/operations</c>, and <c>access.check</c> when that set is on.
/// </summary>
public sealed record SiteCapabilities
{
    public sealed record UserInfo(int Id, string? Login, string Name, bool Anonymous);

    public UserInfo? User { get; init; }
    public string? SiteaccessName { get; init; }
    public IReadOnlyList<string> Languages { get; init; } = Array.Empty<string>();
    public IReadOnlyList<(string Code, string Name)> Translations { get; init; } = Array.Empty<(string, string)>();
    public int? RootNodeId { get; init; }
    public bool GraphQLAvailable { get; init; }
    /// <summary>The feature sets on for this requester; empty when <c>/operations</c> answers 404 (gap G15).</summary>
    public IReadOnlySet<string> FeatureSets { get; init; } = new HashSet<string>();
    /// <summary>access.check answers per "module/function": yes, limited, no.</summary>
    public IReadOnlyDictionary<string, string> Functions { get; init; } = new Dictionary<string, string>();

    public static readonly string[] EditorFunctions = { "content/create", "content/edit" };
    public static readonly string[] AdminFunctions = { "setup/managecache", "setup/system_info", "user/read" };
    public static readonly IReadOnlySet<string> AdminSets = new HashSet<string> { "editorial", "notifications", "users", "cache", "health", "analytics" };

    public bool IsSignedIn => User is { Anonymous: false };

    public bool SetIsOn(string set) => FeatureSets.Contains(set);

    public bool Allows(string function) => Functions.TryGetValue(function, out var a) && a is "yes" or "limited";

    /// <summary>Spec section 2: Editor when access.check allows content/create or content/edit, or (without the set)
    /// when signed in and GraphQL mutations are on.</summary>
    public bool EditorAvailable
    {
        get
        {
            if (!IsSignedIn) return false;
            if (SetIsOn("access") && Functions.Count > 0) return EditorFunctions.Any(Allows);
            return GraphQLAvailable;
        }
    }

    /// <summary>Spec section 2: Admin when access.check allows one admin function, or any admin set answers.</summary>
    public bool AdminAvailable
    {
        get
        {
            if (!IsSignedIn) return false;
            if (SetIsOn("access") && Functions.Count > 0 && AdminFunctions.Any(Allows)) return true;
            return FeatureSets.Overlaps(AdminSets);
        }
    }

    /// <summary>The modes this user can use here; <c>modes.*: false</c> of the configuration removes a mode completely.</summary>
    public IReadOnlyList<AppMode> AvailableModes(AppConfig.ModesConfig config)
    {
        var modes = new List<AppMode>();
        if (config.Reader) modes.Add(AppMode.Reader);
        if (config.Editor && EditorAvailable) modes.Add(AppMode.Editor);
        if (config.Admin && AdminAvailable) modes.Add(AppMode.Admin);
        if (modes.Count == 0) modes.Add(AppMode.Reader);
        return modes;
    }

    public SiteCapabilities ApplySession(JsonNode? data)
    {
        var u = data.Get("currentUser");
        var translations = data.Get("translations").Array()
            .Where(t => t.Str("code") is not null)
            .Select(t => (t.Str("code")!, t.Str("name") ?? t.Str("code")!)).ToList();
        return this with
        {
            User = u.Int("id") is { } id ? new UserInfo(id, u.Str("login"), u.Str("name") ?? "", u.Bool("anonymous") ?? true) : User,
            SiteaccessName = data.Path("siteaccess", "name").Str() ?? SiteaccessName,
            Languages = data.Path("siteaccess", "languages").Array().Select(l => l.Str()).OfType<string>().ToList(),
            RootNodeId = data.Path("siteaccess", "rootNodeId").Int() ?? RootNodeId,
            Translations = translations,
            GraphQLAvailable = true,
        };
    }

    /// <summary>Reads <c>/operations</c>: <c>{"sets":[{"set":"health"}], ...}</c>.</summary>
    public SiteCapabilities ApplyOperations(JsonNode? data)
        => this with { FeatureSets = data.Get("sets").Array().Select(s => s.Str("set") ?? s.Str()).OfType<string>().ToHashSet() };

    /// <summary>Reads <c>access.check</c>: <c>{"items":[{"module":"content","function":"create","access":"yes"}]}</c>.</summary>
    public SiteCapabilities ApplyAccessCheck(JsonNode? data)
    {
        var f = new Dictionary<string, string>(Functions);
        foreach (var item in data.Get("items").Array())
            if (item.Str("module") is { } m && item.Str("function") is { } fn) f[$"{m}/{fn}"] = item.Str("access") ?? "no";
        return this with { Functions = f };
    }

    /// <summary>
    /// Asks the site (on site switch and every 30 minutes). Parts that fail stay empty; only a site that cannot be
    /// reached at all throws.
    /// </summary>
    public static async Task<SiteCapabilities> DiscoverAsync(SiteHttp http, GraphQLClient graphQL, CancellationToken ct = default)
    {
        var result = new SiteCapabilities();
        try
        {
            result = result.ApplySession(await graphQL.RunAsync("Session", ct: ct).ConfigureAwait(false));
        }
        catch (AppException e) when (e.Kind == AppErrorKind.Offline)
        {
            throw;
        }
        catch (AppException)
        {
            // GraphQL off or refused: Reader still works over REST
        }
        try
        {
            result = result.ApplyOperations((await http.GetAsync("operations", useCache: false, ct: ct).ConfigureAwait(false)).Json);
        }
        catch (AppException e) when (e.Kind != AppErrorKind.Offline)
        {
            // 404: no feature sets (gap G15)
        }
        if (result.SetIsOn("access") && result.IsSignedIn)
        {
            try
            {
                var functions = string.Join(",", EditorFunctions.Concat(AdminFunctions));
                var check = await http.GetAsync("access/check", new[] { new KeyValuePair<string, string?>("functions", functions) }, useCache: false, ct: ct)
                    .ConfigureAwait(false);
                result = result.ApplyAccessCheck(check.Json);
            }
            catch (AppException e) when (e.Kind != AppErrorKind.Offline)
            {
            }
        }
        return result;
    }
}

/// <summary>What the requester may do at one node (<c>access.capabilities</c>), for E2 and the actions of R3/E5.</summary>
public sealed record NodeCapabilities(int NodeId, bool Read, bool Edit, bool Remove, bool Hide, bool Move, bool AddLocation,
    bool Create, IReadOnlyList<string> CreateClasses, IReadOnlyList<string> EditLanguages, IReadOnlyList<string> CreateLanguages, bool Diff)
{
    public static NodeCapabilities From(JsonNode? n) => new(
        n.Int("nodeId") ?? 0, n.Bool("read") ?? false, n.Bool("edit") ?? false, n.Bool("remove") ?? false, n.Bool("hide") ?? false,
        n.Bool("move") ?? false, n.Bool("addLocation") ?? false, n.Bool("create") ?? false,
        Strings(n.Get("createClasses")), Strings(n.Get("editLanguages")), Strings(n.Get("createLanguages")), n.Bool("diff") ?? false);

    static IReadOnlyList<string> Strings(JsonNode? a) => a.Array().Select(x => x.Str()).OfType<string>().ToList();

    /// <summary>Without the <c>access</c> set: everything is offered and the server's refusal is shown (spec E2).</summary>
    public static NodeCapabilities Unknown(int nodeId) => new(nodeId, true, true, true, true, true, true, true,
        Array.Empty<string>(), Array.Empty<string>(), Array.Empty<string>(), true);
}

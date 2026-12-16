// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;
using Exponential.Core.Content;
using Exponential.Core.Json;
using Exponential.Core.Net;

namespace Exponential.Core.Operations;

static class Q
{
    public static KeyValuePair<string, string?>[] Of(params (string Key, string? Value)[] items)
        => items.Select(i => new KeyValuePair<string, string?>(i.Key, i.Value)).ToArray();

    public static string I(int i) => i.ToString(CultureInfo.InvariantCulture);
}

/// <summary>
/// The feature-set operations of Admin mode (spec A1–A6, 5.2), plain HTTP + JSON until the contract carries them
/// (gap G1). Answers stay JSON; the screens read the documented keys.
/// </summary>
public sealed class AdminService(SiteHttp http)
{
    /// <summary>The set each admin screen needs; a screen whose set is off explains it instead (spec section 15).</summary>
    public static string? SetFor(string screen) => screen switch
    {
        "approvals" => "editorial",
        "notifications" => "notifications",
        "users" => "users",
        "cache" => "cache",
        "system" => "health",
        _ => null,
    };

    async Task<JsonNode?> Get(string path, params (string, string?)[] query)
        => (await http.GetAsync(path, Q.Of(query), useCache: false).ConfigureAwait(false)).Json;

    // A1, A6
    public Task<JsonNode?> HealthStatusAsync() => Get("health/status");
    public Task<JsonNode?> HealthReadyAsync() => Get("health/ready");
    public Task<JsonNode?> OperationsAsync() => Get("operations");

    // A2
    public Task<JsonNode?> InboxAsync(bool approverOnly = true) => approverOnly ? Get("editorial/inbox", ("role", "approver")) : Get("editorial/inbox");
    public Task<JsonNode?> ApproveAsync(int item, string? comment)
        => http.SendAsync(HttpMethod.Post, $"editorial/approvals/{item}/approve", comment is null ? null : new JsonObject { ["comment"] = comment });
    public Task<JsonNode?> RejectAsync(int item, string? comment)
        => http.SendAsync(HttpMethod.Post, $"editorial/approvals/{item}/reject", comment is null ? null : new JsonObject { ["comment"] = comment });
    public Task<JsonNode?> CommentAsync(int item, string text)
        => http.SendAsync(HttpMethod.Post, $"editorial/approvals/{item}/comments", new JsonObject { ["text"] = text });

    // A3
    public Task<JsonNode?> NotificationsAsync(bool unreadOnly, int offset = 0)
        => Get("notifications/notifications", ("limit", "50"), ("offset", Q.I(offset)), ("state", unreadOnly ? "unread" : null));
    public async Task<int?> UnreadCountAsync()
    {
        var a = await Get("notifications/unread-count").ConfigureAwait(false);
        return a.Int("unread") ?? a.Int("count") ?? a.Int();
    }
    public Task<JsonNode?> MarkReadAsync(int id, bool read = true)
        => http.SendAsync(HttpMethod.Post, $"notifications/notifications/{id}/read", new JsonObject { ["read"] = read });
    public Task<JsonNode?> MarkAllReadAsync() => http.SendAsync(HttpMethod.Post, "notifications/read-all");
    public Task<JsonNode?> DismissAsync(int id) => http.SendAsync(HttpMethod.Delete, $"notifications/notifications/{id}");
    public Task<JsonNode?> NotificationTypesAsync() => Get("notifications/types");
    public Task<JsonNode?> NotificationPreferencesAsync() => Get("notifications/preferences");
    public Task<JsonNode?> SetNotificationPreferencesAsync(JsonObject preferences)
        => http.SendAsync(HttpMethod.Post, "notifications/preferences", preferences);

    // A4
    public Task<JsonNode?> UsersAsync(string query, int offset = 0)
        => Get("users", ("limit", "50"), ("offset", Q.I(offset)), ("q", string.IsNullOrWhiteSpace(query) ? null : query.Trim()));
    public Task<JsonNode?> UserAsync(int id) => Get($"users/{id}");
    public Task<JsonNode?> GroupsAsync() => Get("users/groups");

    // A5
    public Task<JsonNode?> CacheStatusAsync() => Get("cache/status");
    public Task<JsonNode?> PurgeAsync(IReadOnlyList<string> tags, bool all, int? subtreeNodeId = null, bool dryRun = false)
    {
        var body = new JsonObject
        {
            ["tags"] = new JsonArray(tags.Select(t => (JsonNode)t).ToArray()),
            ["all"] = all,
            ["dryRun"] = dryRun,
        };
        if (subtreeNodeId is not null) body["subtree"] = subtreeNodeId;
        return http.SendAsync(HttpMethod.Post, "cache/purge", body);
    }

    // A1
    public Task<JsonNode?> PublishingAsync(int days, DateTimeOffset? now = null)
    {
        var to = (now ?? DateTimeOffset.UtcNow).UtcDateTime.Date;
        var from = to.AddDays(-(days - 1));
        return Get("analytics/publishing", ("from", from.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)), ("to", to.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture)));
    }
    public Task<JsonNode?> PopularAsync(int limit = 5) => Get("analytics/popular", ("limit", Q.I(limit)));

    /// <summary>Total published in an analytics.publishing answer (any of the documented shapes).</summary>
    public static int PublishedTotal(JsonNode? answer)
    {
        if (answer.Int("total") is { } t) return t;
        var days = answer.Get("days") is JsonArray d ? d.ToList() : answer.Items();
        return days.Sum(day => day.Int("count") ?? day.Int("total") ?? 0);
    }

    /// <summary>Overall health: ok unless a check failed; null when unknown.</summary>
    public static bool? HealthIsOk(JsonNode? status)
    {
        if (status.Str("status") is { } s) return string.Equals(s, "ok", StringComparison.OrdinalIgnoreCase);
        var checks = status.Get("checks").Array();
        if (checks.Count == 0) return null;
        return checks.All(c => c.Bool("ok") ?? string.Equals(c.Str("status"), "ok", StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>The diagnostic summary A6 copies: versions, hashes, sets, checks; no secrets, no personal data.</summary>
    public static string DiagnosticSummary(Sites.SiteDescriptor site, ApiVersionInfo? version, JsonNode? health, IEnumerable<string> sets,
        string appVersion)
    {
        var sb = new StringBuilder();
        sb.Append("App: Exponential for Windows ").Append(appVersion).Append('\n');
        sb.Append("Site: ").Append(site.BaseUrl.Host).Append('\n');
        if (version is not null)
        {
            sb.Append("Kernel: ").Append(version.Kernel).Append('\n');
            sb.Append("Siteaccess: ").Append(version.Siteaccess).Append('\n');
            sb.Append("API: ").Append(version.Api).Append(" (schema ").Append(version.SchemaHash).Append(")\n");
        }
        var list = sets.OrderBy(s => s, StringComparer.Ordinal).ToList();
        sb.Append("Feature sets: ").Append(list.Count == 0 ? "none" : string.Join(", ", list)).Append('\n');
        if (health.Str("php") is { } php) sb.Append("PHP: ").Append(php).Append('\n');
        foreach (var c in health.Get("checks").Array())
            if (c.Str("name") is { } name)
                sb.Append("Check ").Append(name).Append(": ").Append((c.Bool("ok") ?? false) ? "ok" : "failed").Append('\n');
        return sb.ToString().TrimEnd('\n');
    }
}

/// <summary>E1, E3, E7 through the set <c>editorial</c> (kernel doc versions-and-editorial.md).</summary>
public sealed class EditorialService(SiteHttp http)
{
    async Task<JsonNode?> Get(string path, params (string, string?)[] query)
        => (await http.GetAsync(path, Q.Of(query), useCache: false).ConfigureAwait(false)).Json;

    public async Task<IReadOnlyList<JsonNode?>> VersionsAsync(int objectId, string? status = null)
        => (await Get($"editorial/objects/{objectId}/versions", ("limit", "50"), ("status", status)).ConfigureAwait(false)).Items();

    public Task<JsonNode?> VersionAsync(int objectId, int version) => Get($"editorial/objects/{objectId}/versions/{version}");

    /// <summary>Per field: identifier, datatype, from, to, changed.</summary>
    public Task<JsonNode?> DiffAsync(int objectId, int from, int? to, string? language = null)
        => Get($"editorial/objects/{objectId}/diff", ("from", Q.I(from)), ("to", to is null ? null : Q.I(to.Value)), ("language", language));

    /// <summary>"Restore as new draft" of an archived version, or a new draft of the current one.</summary>
    public Task<JsonNode?> CreateDraftAsync(int objectId, int? fromVersion, string? language)
    {
        var body = new JsonObject();
        if (fromVersion is not null) body["fromVersion"] = fromVersion;
        if (language is not null) body["language"] = language;
        return http.SendAsync(HttpMethod.Post, $"editorial/objects/{objectId}/drafts", body);
    }

    public Task<JsonNode?> DiscardAsync(int objectId, int version)
        => http.SendAsync(HttpMethod.Post, $"editorial/objects/{objectId}/versions/{version}/discard");

    public Task<JsonNode?> EditingAsync(int objectId) => Get($"editorial/objects/{objectId}/editing");

    public Task<JsonNode?> ScheduleAsync(int objectId) => Get($"editorial/objects/{objectId}/schedule");

    public Task<JsonNode?> SetScheduleAsync(int objectId, int version, DateTimeOffset? publishAt, DateTimeOffset? takeDownAt, bool clearTakeDown)
    {
        var body = new JsonObject();
        if (publishAt is not null) body["publishAt"] = publishAt.Value.ToString("o", CultureInfo.InvariantCulture);
        if (takeDownAt is not null) body["takeDownAt"] = takeDownAt.Value.ToString("o", CultureInfo.InvariantCulture);
        else if (clearTakeDown) body["takeDownAt"] = null;
        return http.SendAsync(HttpMethod.Post, $"editorial/objects/{objectId}/versions/{version}/schedule", body);
    }

    /// <summary>The edit lock (with content edit locks on): <c>held</c>, <c>userName</c>, <c>mine</c>.</summary>
    public Task<JsonNode?> LockAsync(int objectId, string? language) => Get($"editorial/objects/{objectId}/lock", ("language", language));

    /// <summary>Takes or extends the lock; a 409 carries the holder (<see cref="LockHolder"/>).</summary>
    public Task<JsonNode?> AcquireLockAsync(int objectId, string? language)
        => http.SendAsync(HttpMethod.Post, $"editorial/objects/{objectId}/lock", language is null ? null : new JsonObject { ["language"] = language });

    public Task<JsonNode?> ReleaseLockAsync(int objectId, string? language)
        => http.SendAsync(HttpMethod.Post, $"editorial/objects/{objectId}/lock/release", language is null ? null : new JsonObject { ["language"] = language });

    /// <summary>The name of whoever else holds a lock answer, or null when it is free or mine.</summary>
    public static string? LockHolder(JsonNode? lockAnswer)
    {
        var l = lockAnswer.Get("lock") ?? lockAnswer;
        if (!(l.Bool("held") ?? false) || (l.Bool("mine") ?? false)) return null;
        return l.Str("userName") ?? l.Str("userId") ?? "";
    }

    /// <summary>Recent drafts of the requester on one object (for E1, gap G3).</summary>
    public async Task<IReadOnlyList<JsonNode?>> MyDraftsAsync(int objectId)
        => (await VersionsAsync(objectId, "draft").ConfigureAwait(false)).Where(v => v.Bool("mine") ?? true).ToList();
}

/// <summary>Server bookmarks (set <c>bookmarks</c>, spec R5) and capabilities per node (set <c>access</c>).</summary>
public sealed class ReaderService(SiteHttp http)
{
    public async Task<IReadOnlyList<JsonNode?>> BookmarksAsync()
        => (await http.GetAsync("bookmarks/bookmarks", Q.Of(("limit", "200")), useCache: false).ConfigureAwait(false)).Json.Items();

    public Task<JsonNode?> AddBookmarkAsync(int nodeId) => http.SendAsync(HttpMethod.Post, "bookmarks/bookmarks", new JsonObject { ["nodeId"] = nodeId, ["folderId"] = 0 });

    public Task<JsonNode?> RemoveBookmarkAsync(int id) => http.SendAsync(HttpMethod.Delete, $"bookmarks/bookmarks/{id}");

    public async Task<IReadOnlyList<NodeCapabilities>> CapabilitiesAsync(IEnumerable<int> nodeIds)
    {
        var ids = string.Join(",", nodeIds.Take(50).Select(Q.I));
        var a = (await http.GetAsync("access/capabilities", Q.Of(("nodeIds", ids)), useCache: false).ConfigureAwait(false)).Json;
        return a.Get("nodes").Array().Select(NodeCapabilities.From).ToList();
    }

    public async Task<IReadOnlyList<string>> SuggestAsync(string q)
    {
        var a = (await http.GetAsync("search/suggest", Q.Of(("q", q)), useCache: false).ConfigureAwait(false)).Json;
        return a.Items().Select(i => i.Str("text") ?? i.Str("term") ?? i.Str()).OfType<string>().ToList();
    }

    /// <summary>Signs the current session out on the server (set <c>account</c>, spec section 6, Sign-out).</summary>
    public async Task RevokeCurrentSessionAsync()
    {
        var sessions = (await http.GetAsync("account/sessions", useCache: false).ConfigureAwait(false)).Json;
        var current = sessions.Items().FirstOrDefault(s => s.Bool("current") ?? false);
        if (current.Str("id") is { } id) await http.SendAsync(HttpMethod.Delete, $"account/sessions/{Uri.EscapeDataString(id)}").ConfigureAwait(false);
    }

    public async Task<JsonNode?> AccountMeAsync() => (await http.GetAsync("account/me", useCache: false).ConfigureAwait(false)).Json;
}

// SPDX-License-Identifier: GPL-2.0-or-later
using System.Text.Json;
using Exponential.Core.Content;
using Exponential.Core.Net;

namespace Exponential.Core.Storage;

/// <summary>A JSON file in the app's local data folder, written atomically; a damaged file reads as the default.</summary>
public sealed class JsonFileStore<T>(string? path, Func<T> fallback) where T : class
{
    static readonly JsonSerializerOptions Options = new(JsonSerializerDefaults.Web) { WriteIndented = true };
    readonly object _lock = new();
    T? _value;

    public T Value
    {
        get
        {
            lock (_lock)
            {
                if (_value is not null) return _value;
                if (path is not null && File.Exists(path))
                {
                    try { _value = JsonSerializer.Deserialize<T>(File.ReadAllText(path), Options); }
                    catch (JsonException) { _value = null; }
                }
                return _value ??= fallback();
            }
        }
    }

    public void Save(T value)
    {
        lock (_lock)
        {
            _value = value;
            if (path is null) return;
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            ResponseCache.AtomicWrite(path, JsonSerializer.SerializeToUtf8Bytes(value, Options));
        }
    }

    public void Update(Action<T> change)
    {
        lock (_lock)
        {
            var v = Value;
            change(v);
            Save(v);
        }
    }
}

/// <summary>Spec 5.3 <c>Bookmark</c>.</summary>
public sealed class Bookmark
{
    public string SiteId { get; set; } = "";
    public int ContentId { get; set; }
    public int? LocationId { get; set; }
    public string Name { get; set; } = "";
    public string ClassIdentifier { get; set; } = "";
    public DateTimeOffset AddedAt { get; set; } = DateTimeOffset.UtcNow;
    /// <summary>The id of the server bookmark (set <c>bookmarks</c>), when synced.</summary>
    public int? ServerId { get; set; }
}

/// <summary>A site the user added or the configuration presets, as stored (spec section 7).</summary>
public sealed class StoredSite
{
    public string Id { get; set; } = "";
    public string Name { get; set; } = "";
    public string BaseUrl { get; set; } = "";
    public string? Siteaccess { get; set; }
    public string? ClientId { get; set; }
    public bool IsPreset { get; set; }
    public bool UseLoopbackRedirect { get; set; }
    public int RootLocationId { get; set; } = 2;
}

/// <summary>Everything the app keeps per device (S1).</summary>
public sealed class AppSettings
{
    public List<StoredSite> Sites { get; set; } = new();
    public string? CurrentSiteId { get; set; }
    /// <summary>The last used mode per site (spec section 2).</summary>
    public Dictionary<string, string> LastMode { get; set; } = new();
    /// <summary>system, light, dark</summary>
    public string Theme { get; set; } = "system";
    public bool HighContrast { get; set; }
    /// <summary>"system", "en", "de"</summary>
    public string Language { get; set; } = "system";
    /// <summary>In-app text size override, 0.85 to 2.0 (1.0: follows the system).</summary>
    public double TextScale { get; set; } = 1.0;
    public long OfflineLimitBytes { get; set; } = 200L * 1024 * 1024;
    public bool DataSaver { get; set; }
    public bool RefreshPinnedOnWifiOnly { get; set; } = true;
    public List<string> RecentSearches { get; set; } = new();
    public Dictionary<string, int> LastMediaFolder { get; set; } = new();
    public List<int> RecentParents { get; set; } = new();
}

/// <summary>The device's drafts (E1): one file per site, autosaved every 5 seconds and on background.</summary>
public sealed class DraftStore(string? directory)
{
    readonly Dictionary<string, JsonFileStore<List<LocalDraft>>> _sites = new();

    JsonFileStore<List<LocalDraft>> For(string siteId)
    {
        lock (_sites)
        {
            if (!_sites.TryGetValue(siteId, out var s))
                _sites[siteId] = s = new JsonFileStore<List<LocalDraft>>(directory is null ? null : Path.Combine(directory, siteId, "drafts.json"), () => new());
            return s;
        }
    }

    public IReadOnlyList<LocalDraft> All(string siteId) => For(siteId).Value.OrderByDescending(d => d.Modified).ToList();

    public LocalDraft? Get(string siteId, Guid id) => For(siteId).Value.FirstOrDefault(d => d.Id == id);

    public LocalDraft? FindByContent(string siteId, int contentId, string? language)
        => For(siteId).Value.FirstOrDefault(d => d.ContentId == contentId && (language is null || d.Language == language));

    public void Save(LocalDraft draft)
    {
        draft.Modified = DateTimeOffset.UtcNow;
        For(draft.SiteId).Update(list =>
        {
            list.RemoveAll(d => d.Id == draft.Id);
            list.Add(draft);
        });
    }

    public void Remove(string siteId, Guid id) => For(siteId).Update(list => list.RemoveAll(d => d.Id == id));

    public IReadOnlyList<LocalDraft> PendingSaves(string siteId) => For(siteId).Value.Where(d => d.PendingSave).OrderBy(d => d.Modified).ToList();
}

/// <summary>Local bookmarks per site (R5).</summary>
public sealed class BookmarkStore(string? directory)
{
    readonly Dictionary<string, JsonFileStore<List<Bookmark>>> _sites = new();

    JsonFileStore<List<Bookmark>> For(string siteId)
    {
        lock (_sites)
        {
            if (!_sites.TryGetValue(siteId, out var s))
                _sites[siteId] = s = new JsonFileStore<List<Bookmark>>(directory is null ? null : Path.Combine(directory, siteId, "bookmarks.json"), () => new());
            return s;
        }
    }

    public IReadOnlyList<Bookmark> All(string siteId) => For(siteId).Value.OrderByDescending(b => b.AddedAt).ToList();

    public bool Contains(string siteId, int contentId) => For(siteId).Value.Any(b => b.ContentId == contentId);

    public void Add(Bookmark b) => For(b.SiteId).Update(list => { list.RemoveAll(x => x.ContentId == b.ContentId); list.Add(b); });

    public void Remove(string siteId, int contentId) => For(siteId).Update(list => list.RemoveAll(x => x.ContentId == contentId));

    /// <summary>Merge with the server's bookmarks: the server wins on conflict (spec R5).</summary>
    public void Merge(string siteId, IEnumerable<Bookmark> server)
    {
        For(siteId).Update(list =>
        {
            foreach (var s in server)
            {
                list.RemoveAll(x => x.LocationId == s.LocationId && s.LocationId is not null || x.ServerId == s.ServerId && s.ServerId is not null);
                list.Add(s);
            }
        });
    }
}

/// <summary>Recent searches (R4): at most 20, newest first, clearable.</summary>
public static class RecentSearches
{
    public const int Max = 20;

    public static List<string> Add(List<string> list, string query)
    {
        var q = query.Trim();
        if (q.Length < 2) return list;
        list.RemoveAll(x => string.Equals(x, q, StringComparison.CurrentCultureIgnoreCase));
        list.Insert(0, q);
        if (list.Count > Max) list.RemoveRange(Max, list.Count - Max);
        return list;
    }
}

/// <summary>The backoff of the upload queue (spec section 8): 5 s, 30 s, 2 min, 10 min; then manual.</summary>
public static class UploadBackoff
{
    static readonly TimeSpan[] Steps = { TimeSpan.FromSeconds(5), TimeSpan.FromSeconds(30), TimeSpan.FromMinutes(2), TimeSpan.FromMinutes(10) };

    /// <summary>The wait before attempt <paramref name="failures"/> + 1, or null when it is the user's turn.</summary>
    public static TimeSpan? Next(int failures) => failures >= 1 && failures <= Steps.Length ? Steps[failures - 1] : null;
}

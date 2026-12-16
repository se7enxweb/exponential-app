// SPDX-License-Identifier: GPL-2.0-or-later
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Exponential.Core.Net;

/// <summary>
/// The offline cache of spec section 8: every read answer stored with its ETag; a 304 reuses the stored body;
/// stale answers when offline; LRU eviction of unpinned entries above the limit; pinned entries never evicted;
/// sign-out removes what was fetched with a token. One instance per site (sites never mix data).
/// </summary>
public sealed class ResponseCache
{
    public sealed class Entry
    {
        public string Key { get; set; } = "";
        public string? ETag { get; set; }
        public DateTimeOffset FetchedAt { get; set; }
        public DateTimeOffset LastAccess { get; set; }
        public long Bytes { get; set; }
        public bool Pinned { get; set; }
        public bool IsPrivate { get; set; }
        /// <summary>A display name for the offline list (R5).</summary>
        public string? Title { get; set; }
        /// <summary>What the entry is (content id / location id) so R5 can open it.</summary>
        public string? Ref { get; set; }
        /// <summary>Plain text of the answer, for the offline search (spec section 8).</summary>
        public string? SearchText { get; set; }
    }

    public sealed record Stored(byte[] Data, Entry Entry);

    readonly string? _directory;
    readonly Func<DateTimeOffset> _now;
    readonly Dictionary<string, Entry> _index;
    readonly Dictionary<string, byte[]> _memory = new();
    readonly object _lock = new();

    public long LimitBytes { get; private set; }

    /// <param name="directory">null: memory only (tests).</param>
    public ResponseCache(string? directory, long limitBytes = 200L * 1024 * 1024, Func<DateTimeOffset>? now = null)
    {
        _directory = directory;
        _now = now ?? (() => DateTimeOffset.UtcNow);
        LimitBytes = limitBytes;
        _index = new Dictionary<string, Entry>(StringComparer.Ordinal);
        if (directory is null) return;
        Directory.CreateDirectory(directory);
        var indexFile = Path.Combine(directory, "index.json");
        if (!File.Exists(indexFile)) return;
        try
        {
            var saved = JsonSerializer.Deserialize<List<Entry>>(File.ReadAllText(indexFile));
            if (saved is not null) foreach (var e in saved) _index[e.Key] = e;
        }
        catch (JsonException)
        {
            // a damaged index: start empty, the bodies are found again as they are fetched
        }
    }

    /// <summary>Key: method + URL (path and query) + user (spec section 8).</summary>
    public static string Key(string url, string? userId, string method = "GET") => $"{method.ToUpperInvariant()} {url}|{userId ?? "anonymous"}";

    public void SetLimit(long bytes)
    {
        lock (_lock) { LimitBytes = bytes; Evict(); SaveIndex(); }
    }

    public Stored? Lookup(string key)
    {
        lock (_lock)
        {
            if (!_index.TryGetValue(key, out var entry)) return null;
            var data = Body(key);
            if (data is null) { _index.Remove(key); return null; }
            entry.LastAccess = _now();
            return new Stored(data, entry);
        }
    }

    public string? ETag(string key)
    {
        lock (_lock) return _index.TryGetValue(key, out var e) ? e.ETag : null;
    }

    public void Store(string key, byte[] data, string? etag, bool isPrivate, string? title = null, string? reference = null, string? searchText = null)
    {
        lock (_lock)
        {
            _index.TryGetValue(key, out var old);
            _index[key] = new Entry
            {
                Key = key,
                ETag = etag,
                FetchedAt = _now(),
                LastAccess = _now(),
                Bytes = data.LongLength,
                Pinned = old?.Pinned ?? false,
                IsPrivate = isPrivate,
                Title = title ?? old?.Title,
                Ref = reference ?? old?.Ref,
                SearchText = searchText ?? old?.SearchText,
            };
            WriteBody(key, data);
            Evict();
            SaveIndex();
        }
    }

    /// <summary>A 304 answer: the stored body is current again.</summary>
    public void Touch(string key)
    {
        lock (_lock)
        {
            if (!_index.TryGetValue(key, out var e)) return;
            e.FetchedAt = _now();
            e.LastAccess = _now();
            SaveIndex();
        }
    }

    public void SetPinned(string key, bool pinned, string? title = null, string? reference = null)
    {
        lock (_lock)
        {
            if (!_index.TryGetValue(key, out var e)) return;
            e.Pinned = pinned;
            if (title is not null) e.Title = title;
            if (reference is not null) e.Ref = reference;
            if (!pinned) Evict();
            SaveIndex();
        }
    }

    public bool IsPinned(string key)
    {
        lock (_lock) return _index.TryGetValue(key, out var e) && e.Pinned;
    }

    public IReadOnlyList<Entry> PinnedEntries()
    {
        lock (_lock) return _index.Values.Where(e => e.Pinned).OrderByDescending(e => e.FetchedAt).ToList();
    }

    public IReadOnlyList<Entry> AllEntries()
    {
        lock (_lock) return _index.Values.ToList();
    }

    public long TotalBytes
    {
        get { lock (_lock) return _index.Values.Sum(e => e.Bytes); }
    }

    /// <summary>Sign-out: everything fetched with a token goes (spec section 8).</summary>
    public void RemovePrivate()
    {
        lock (_lock)
        {
            foreach (var key in _index.Values.Where(e => e.IsPrivate).Select(e => e.Key).ToList()) Remove(key);
            SaveIndex();
        }
    }

    public void RemoveAll(bool keepPinned = false)
    {
        lock (_lock)
        {
            foreach (var key in _index.Values.Where(e => !(keepPinned && e.Pinned)).Select(e => e.Key).ToList()) Remove(key);
            SaveIndex();
        }
    }

    /// <summary>Offline search (spec section 8): names and text of cached items.</summary>
    public IReadOnlyList<Entry> SearchLocal(string query)
    {
        var words = query.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        lock (_lock)
        {
            return _index.Values
                .Where(e => e.Title is not null && e.Ref is not null)
                .Where(e => words.All(w => (e.Title + " " + e.SearchText).Contains(w, StringComparison.CurrentCultureIgnoreCase)))
                .OrderByDescending(e => e.LastAccess)
                .ToList();
        }
    }

    void Remove(string key)
    {
        _index.Remove(key);
        _memory.Remove(key);
        if (FilePath(key) is { } p && File.Exists(p)) File.Delete(p);
    }

    void Evict()
    {
        var total = _index.Values.Sum(e => e.Bytes);
        if (total <= LimitBytes) return;
        foreach (var e in _index.Values.Where(e => !e.Pinned).OrderBy(e => e.LastAccess).ToList())
        {
            Remove(e.Key);
            total -= e.Bytes;
            if (total <= LimitBytes) break;
        }
    }

    public static string FileName(string key) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(key))).ToLowerInvariant() + ".body";

    string? FilePath(string key) => _directory is null ? null : Path.Combine(_directory, FileName(key));

    byte[]? Body(string key)
    {
        if (_memory.TryGetValue(key, out var data)) return data;
        var p = FilePath(key);
        return p is not null && File.Exists(p) ? File.ReadAllBytes(p) : null;
    }

    void WriteBody(string key, byte[] data)
    {
        if (FilePath(key) is { } p) AtomicWrite(p, data);
        else _memory[key] = data;
    }

    void SaveIndex()
    {
        if (_directory is null) return;
        AtomicWrite(Path.Combine(_directory, "index.json"), JsonSerializer.SerializeToUtf8Bytes(_index.Values.ToList()));
    }

    internal static void AtomicWrite(string path, byte[] data)
    {
        var tmp = path + ".tmp";
        File.WriteAllBytes(tmp, data);
        File.Move(tmp, path, overwrite: true);
    }
}

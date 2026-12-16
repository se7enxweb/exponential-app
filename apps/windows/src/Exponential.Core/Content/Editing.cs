// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using Exponential.Core.GraphQL;
using Exponential.Core.Json;
using Exponential.Core.Net;

namespace Exponential.Core.Content;

/// <summary>A new file for an ezimage / ezbinaryfile / ezmedia field, kept in the app's storage until it is sent.</summary>
public sealed record PendingUpload(string FileName, string MimeType, string LocalPath);

/// <summary>
/// The value of one field in the editor (spec section 9) and its encoding as a GraphQL <c>FieldInput</c> in the
/// datatype's string format (kernel doc/eng-us/headless/datatypes.md, "Writing fields"). Stored as JSON with the
/// draft, so typing survives a restart.
/// </summary>
public sealed class EditorValue
{
    /// <summary>text, richText, integer, decimal, boolean, date, dateTime, time, url, selection, relation, relations,
    /// keywords, file, country, author, geo, price, matrix, unsupported</summary>
    public string Kind { get; set; } = "unsupported";
    public string? Text { get; set; }
    public string? Label { get; set; }
    public long? Integer { get; set; }
    public double? Decimal { get; set; }
    public bool Flag { get; set; }
    /// <summary>Unix seconds (date, dateTime) or seconds since midnight (time).</summary>
    public long? Seconds { get; set; }
    public List<string> List { get; set; } = new();
    public List<int> Ids { get; set; } = new();
    public PendingUpload? Upload { get; set; }
    /// <summary>Rows of cells (ezauthor: name, email, id; ezmatrix: the columns).</summary>
    public List<List<string>> Rows { get; set; } = new();
    public double? Latitude { get; set; }
    public double? Longitude { get; set; }

    public static readonly IReadOnlySet<string> CoreDatatypes = new HashSet<string>
    {
        "ezstring", "eztext", "ezxmltext", "ezrichtext", "ezinteger", "ezfloat", "ezboolean", "ezdate", "ezdatetime", "eztime",
        "ezemail", "ezurl", "ezimage", "ezbinaryfile", "ezselection", "ezobjectrelation", "ezobjectrelationlist", "ezkeyword",
    };

    public static readonly IReadOnlySet<string> ExtendedDatatypes = new HashSet<string>
    {
        "ezmedia", "ezcountry", "ezauthor", "ezgmaplocation", "ezprice", "ezmultiprice", "ezmatrix", "ezisbn",
    };

    public static string KindOf(string datatype) => datatype switch
    {
        "ezstring" or "eztext" or "ezemail" or "ezisbn" => "text",
        "ezxmltext" or "ezrichtext" => "richText",
        "ezinteger" => "integer",
        "ezfloat" => "decimal",
        "ezboolean" => "boolean",
        "ezdate" => "date",
        "ezdatetime" => "dateTime",
        "eztime" => "time",
        "ezurl" => "url",
        "ezselection" => "selection",
        "ezobjectrelation" => "relation",
        "ezobjectrelationlist" => "relations",
        "ezkeyword" => "keywords",
        "ezimage" or "ezbinaryfile" or "ezmedia" => "file",
        "ezcountry" => "country",
        "ezauthor" => "author",
        "ezgmaplocation" => "geo",
        "ezprice" or "ezmultiprice" => "price",
        "ezmatrix" => "matrix",
        _ => "unsupported",
    };

    public static EditorValue Empty(string datatype) => new() { Kind = KindOf(datatype), Text = "" };

    /// <summary>The editor value of a stored field as the core contract or GraphQL <c>formFields.value</c> reads it.</summary>
    public static EditorValue From(JsonNode? json, string datatype)
    {
        var v = Empty(datatype);
        if (json.IsNull()) return v;
        switch (v.Kind)
        {
            case "text":
                v.Text = json.Str() ?? "";
                break;
            case "richText":
                var html = json.Str("html") ?? json.Str() ?? "";
                v.Text = RichText.RichTextMarkup.FromHtml(html);
                break;
            case "integer":
                v.Integer = json.Long();
                break;
            case "decimal":
                v.Decimal = json.Double();
                break;
            case "boolean":
                v.Flag = json.Bool() ?? false;
                break;
            case "date":
            case "dateTime":
                v.Seconds = json.Str() is { } ds && FieldInterpreter.ParseIsoDate(ds) is { } d ? d.ToUnixTimeSeconds() : json.Long();
                if (v.Seconds == 0) v.Seconds = null;
                break;
            case "time":
                if (json.Str() is { } ts && ts.Contains(':'))
                {
                    var p = ts.Split(':').Select(x => int.TryParse(x, out var i) ? i : 0).ToArray();
                    v.Seconds = p[0] * 3600 + p[1] * 60 + (p.Length > 2 ? p[2] : 0);
                }
                else v.Seconds = json.Long();
                break;
            case "url":
                v.Text = json.Str("url") ?? json.Str() ?? "";
                v.Label = json.Str("text") ?? "";
                if (json.Kind() == System.Text.Json.JsonValueKind.String && v.Text.Contains('|'))
                {
                    var parts = v.Text.Split('|', 2);
                    v.Text = parts[0];
                    v.Label = parts[1];
                }
                break;
            case "selection":
                v.List = json.Kind() == System.Text.Json.JsonValueKind.String
                    ? (json.Str() ?? "").Split('|', StringSplitOptions.RemoveEmptyEntries).ToList()
                    : json.Array().Select(o => o.Str("name") ?? o.Str()).OfType<string>().ToList();
                break;
            case "relation":
                v.Ids = (json.Int("id") ?? json.Int()) is { } rid && rid > 0 ? new List<int> { rid } : new List<int>();
                break;
            case "relations":
                v.Ids = json.Kind() == System.Text.Json.JsonValueKind.String
                    ? (json.Str() ?? "").Split('-', StringSplitOptions.RemoveEmptyEntries).Select(s => int.TryParse(s, out var i) ? i : 0).Where(i => i > 0).ToList()
                    : json.Array().Select(o => o.Int("id") ?? o.Int()).OfType<int>().ToList();
                break;
            case "keywords":
                v.List = json is JsonArray ka
                    ? ka.Select(k => k.Str()).OfType<string>().ToList()
                    : (json.Str() ?? "").Split(',').Select(k => k.Trim()).Where(k => k.Length > 0).ToList();
                break;
            case "file":
                v.Text = json.Str("alt") ?? "";
                v.Label = json.Str("url") ?? json.Str("fileName");
                break;
            case "country":
                v.List = json is JsonArray ca
                    ? ca.Select(c => c.Str("alpha2") ?? c.Str("code") ?? c.Str()).OfType<string>().ToList()
                    : (json.Str() ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries).Select(s => s.Trim()).ToList();
                break;
            case "author":
                v.Rows = json.Array().Select(a => new List<string> { a.Str("name") ?? "", a.Str("email") ?? "", a.Str("id") ?? "" }).ToList();
                break;
            case "geo":
                v.Latitude = json.Get("latitude").Double();
                v.Longitude = json.Get("longitude").Double();
                v.Text = json.Str("address") ?? "";
                break;
            case "price":
                v.Decimal = json.Get("price").Double() ?? json.Get("amount").Double() ?? json.Double();
                v.Integer = json.Get("vatTypeId").Long() ?? json.Get("vatType").Long();
                v.Flag = json.Bool("isVatIncluded") ?? json.Bool("vatIncluded") ?? true;
                break;
            case "matrix":
                v.Rows = json.Get("rows").Array().Select(r => r.Array().Select(c => c.Str() ?? "").ToList()).ToList();
                v.List = json.Get("columns").Array().Select(c => c.Str("name") ?? c.Str() ?? "").ToList();
                break;
            default:
                v.Text = json.Describe();
                break;
        }
        return v;
    }

    /// <summary>True when nothing is entered (the required check before sending).</summary>
    [JsonIgnore]
    public bool IsEmpty => Kind switch
    {
        "text" or "richText" or "url" => string.IsNullOrWhiteSpace(Text),
        "integer" => Integer is null,
        "decimal" or "price" => Decimal is null,
        "boolean" => false,
        "date" or "dateTime" or "time" => Seconds is null,
        "selection" or "keywords" or "country" => List.Count == 0,
        "relation" or "relations" => Ids.Count == 0,
        "file" => Upload is null && string.IsNullOrEmpty(Label),
        "author" or "matrix" => Rows.Count == 0,
        "geo" => Latitude is null || Longitude is null,
        _ => true,
    };

    /// <summary>The <c>FieldInput</c> of this value; null when nothing is to be written (Generic editor, a file field
    /// without a new file).</summary>
    public FieldInputPayload? ToFieldInput(string identifier)
    {
        FieldInputPayload Plain(string value) => new(identifier, value);
        var inv = CultureInfo.InvariantCulture;
        switch (Kind)
        {
            case "text": return Plain(Text ?? "");
            case "richText": return new FieldInputPayload(identifier, RichText.RichTextMarkup.ToHtml(Text ?? ""), "HTML");
            case "integer": return Plain(Integer?.ToString(inv) ?? "");
            case "decimal": return Plain(Decimal is { } d ? DecimalString(d) : "");
            case "boolean": return Plain(Flag ? "1" : "0");
            case "date":
            case "dateTime": return Plain(Seconds?.ToString(inv) ?? "");
            case "time":
                if (Seconds is not { } t) return Plain("");
                return Plain(string.Format(inv, "{0:00}:{1:00}", t / 3600, t / 60 % 60));
            case "url": return Plain(string.IsNullOrEmpty(Label) ? Text ?? "" : $"{Text}|{Label}");
            case "selection": return Plain(string.Join("|", List));
            case "relation": return Plain(Ids.Count > 0 ? Ids[0].ToString(inv) : "");
            case "relations": return Plain(string.Join("-", Ids.Select(i => i.ToString(inv))));
            case "keywords": return Plain(string.Join(", ", List));
            case "file":
                if (Upload is null) return null;
                return new FieldInputPayload(identifier, string.IsNullOrEmpty(Text) ? Upload.FileName : Text!, null, Upload);
            case "country": return Plain(string.Join(",", List));
            case "author": return Plain(string.Join("&", Rows.Select(r => string.Join("|", Pad(r, 3)))));
            case "geo":
                if (Latitude is null || Longitude is null) return Plain("");
                return Plain($"1|#{Latitude.Value.ToString(inv)}|#{Longitude.Value.ToString(inv)}|#{Text}");
            case "price": return Plain(Decimal is { } p ? $"{DecimalString(p)}|{Integer?.ToString(inv) ?? ""}|{(Flag ? 1 : 0)}" : "");
            case "matrix": return Plain(string.Join("&", Rows.Select(r => string.Join("|", r))));
            default: return null;
        }
    }

    static IEnumerable<string> Pad(List<string> row, int n) => row.Concat(Enumerable.Repeat("", Math.Max(0, n - row.Count))).Take(n);

    /// <summary>"3.5": always a dot, no grouping, whatever the locale (spec section 9).</summary>
    public static string DecimalString(double value)
        => value == Math.Round(value) && Math.Abs(value) < 1e15 ? ((long)value).ToString(CultureInfo.InvariantCulture) : value.ToString("R", CultureInfo.InvariantCulture);

    public EditorValue Clone() => new()
    {
        Kind = Kind, Text = Text, Label = Label, Integer = Integer, Decimal = Decimal, Flag = Flag, Seconds = Seconds,
        List = new(List), Ids = new(Ids), Upload = Upload, Rows = Rows.Select(r => new List<string>(r)).ToList(),
        Latitude = Latitude, Longitude = Longitude,
    };
}

/// <summary>One <c>FieldInput</c> of a mutation; an upload goes into the multipart body.</summary>
public sealed record FieldInputPayload(string Identifier, string Value, string? Format = null, PendingUpload? Upload = null)
{
    public JsonObject ToJson()
    {
        var o = new JsonObject { ["identifier"] = Identifier, ["value"] = Value };
        if (Format is not null) o["format"] = Format;
        if (Upload is not null) o["upload"] = null;
        return o;
    }
}

/// <summary>
/// A draft the editor keeps on the device (spec E1, E3: autosave, never lose typing). Spec 5.3 <c>DraftRef</c> is its
/// summary.
/// </summary>
public sealed class LocalDraft
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string SiteId { get; set; } = "";
    /// <summary>Null until the server object exists (created on the first save).</summary>
    public int? ContentId { get; set; }
    public int? ParentLocationId { get; set; }
    public string ClassIdentifier { get; set; } = "";
    public string ClassName { get; set; } = "";
    public string? Language { get; set; }
    public string Name { get; set; } = "";
    public Dictionary<string, EditorValue> Values { get; set; } = new();
    /// <summary>The server's draft version once saved there.</summary>
    public int? ServerVersion { get; set; }
    /// <summary>The published version the edit started from, for publishDraft's expectedVersion.</summary>
    public int? BaseVersion { get; set; }
    /// <summary>"app-{uuid}": a retry after a lost answer is refused instead of duplicated (spec section 15).</summary>
    public string RemoteId { get; set; } = "";
    public DateTimeOffset Modified { get; set; } = DateTimeOffset.UtcNow;
    public bool HasUnsentChanges { get; set; } = true;
    /// <summary>A save waiting for a connection (spec section 8).</summary>
    public bool PendingSave { get; set; }
    /// <summary>A new translation (E6): the first write is translateContent.</summary>
    public bool IsTranslation { get; set; }

    public static LocalDraft New(string siteId, int? parentLocationId, string classIdentifier, string className, string? language)
    {
        var d = new LocalDraft { SiteId = siteId, ParentLocationId = parentLocationId, ClassIdentifier = classIdentifier, ClassName = className, Language = language };
        d.RemoteId = "app-" + d.Id.ToString("D").ToLowerInvariant();
        return d;
    }

    public bool LocalOnly => ContentId is null;
}

/// <summary>The outcome of a write (spec E3: PUBLISHED, PENDING, CANCELLED, DRAFT).</summary>
public sealed record WriteResult(string Status, int? ContentId, int? NodeId, int? Version)
{
    public static WriteResult? From(JsonNode? n) => n.Str("status") is { } s ? new WriteResult(s.ToUpperInvariant(), n.Int("contentId"), n.Int("nodeId"), n.Int("version")) : null;

    public bool IsPublished => Status == "PUBLISHED";
    public bool IsPending => Status == "PENDING";
    public bool IsCancelled => Status == "CANCELLED";
}

/// <summary>The writes of Editor mode through the shared GraphQL documents (spec 5.2, E3–E6).</summary>
public sealed class ContentWriter(GraphQLClient graphQL, Func<string, byte[]>? readFile = null)
{
    readonly Func<string, byte[]> _readFile = readFile ?? System.IO.File.ReadAllBytes;

    public static IReadOnlyList<FieldInputPayload> FieldInputs(LocalDraft draft, IReadOnlyList<string> fieldOrder)
    {
        var order = fieldOrder.Count == 0 ? draft.Values.Keys.OrderBy(k => k, StringComparer.Ordinal).ToList() : fieldOrder;
        return order.Where(draft.Values.ContainsKey).Select(id => draft.Values[id].ToFieldInput(id)).OfType<FieldInputPayload>().ToList();
    }

    async Task<WriteResult> RunAsync(string operation, string resultKey, JsonObject vars, IReadOnlyList<FieldInputPayload> fields, CancellationToken ct)
    {
        vars["fields"] = new JsonArray(fields.Select(f => (JsonNode)f.ToJson()).ToArray());
        var uploads = new List<GraphQLUpload>();
        for (var i = 0; i < fields.Count; i++)
            if (fields[i].Upload is { } u)
                uploads.Add(new GraphQLUpload(_readFile(u.LocalPath), u.FileName, u.MimeType, $"variables.fields.{i}.upload"));
        var data = await graphQL.RunAsync(operation, vars, uploads, ct).ConfigureAwait(false);
        return WriteResult.From(data.Get(resultKey)) ?? throw new AppException(AppErrorKind.InvalidResponse);
    }

    async Task<WriteResult> ActionAsync(string operation, string resultKey, JsonObject vars, CancellationToken ct)
    {
        var data = await graphQL.RunAsync(operation, vars, null, ct).ConfigureAwait(false);
        return WriteResult.From(data.Get(resultKey)) ?? throw new AppException(AppErrorKind.InvalidResponse);
    }

    public Task<WriteResult> CreateAsync(LocalDraft draft, IReadOnlyList<string> fieldOrder, bool publish, CancellationToken ct = default)
    {
        if (draft.ParentLocationId is not { } parent) throw new AppException(AppErrorKind.BadInput, "");
        var vars = new JsonObject
        {
            ["parentId"] = parent, ["classIdentifier"] = draft.ClassIdentifier, ["remoteId"] = draft.RemoteId, ["publish"] = publish,
        };
        if (draft.Language is not null) vars["language"] = draft.Language;
        return RunAsync("CreateContent", "createContent", vars, FieldInputs(draft, fieldOrder), ct);
    }

    public Task<WriteResult> UpdateAsync(LocalDraft draft, IReadOnlyList<string> fieldOrder, bool publish, CancellationToken ct = default)
    {
        if (draft.ContentId is not { } id) throw new AppException(AppErrorKind.BadInput, "");
        var vars = new JsonObject { ["id"] = id, ["publish"] = publish };
        if (draft.Language is not null) vars["language"] = draft.Language;
        return RunAsync("UpdateContent", "updateContent", vars, FieldInputs(draft, fieldOrder), ct);
    }

    public Task<WriteResult> TranslateAsync(LocalDraft draft, IReadOnlyList<string> fieldOrder, bool publish, CancellationToken ct = default)
    {
        if (draft.ContentId is not { } id || draft.Language is null) throw new AppException(AppErrorKind.BadInput, "");
        var vars = new JsonObject { ["id"] = id, ["language"] = draft.Language, ["publish"] = publish };
        return RunAsync("TranslateContent", "translateContent", vars, FieldInputs(draft, fieldOrder), ct);
    }

    /// <summary>Edit the draft in place (needs DraftEditing on the site, gap G4).</summary>
    public Task<WriteResult> UpdateDraftAsync(LocalDraft draft, IReadOnlyList<string> fieldOrder, CancellationToken ct = default)
    {
        if (draft.ContentId is not { } id || draft.ServerVersion is not { } version) throw new AppException(AppErrorKind.BadInput, "");
        var vars = new JsonObject { ["id"] = id, ["version"] = version };
        if (draft.Language is not null) vars["language"] = draft.Language;
        return RunAsync("UpdateDraft", "updateDraft", vars, FieldInputs(draft, fieldOrder), ct);
    }

    public Task<WriteResult> PublishDraftAsync(int contentId, int version, int? expectedVersion, CancellationToken ct = default)
    {
        var vars = new JsonObject { ["id"] = contentId, ["version"] = version };
        if (expectedVersion is not null) vars["expectedVersion"] = expectedVersion;
        return ActionAsync("PublishDraft", "publishDraft", vars, ct);
    }

    public Task<WriteResult> DiscardDraftAsync(int contentId, int version, CancellationToken ct = default)
        => ActionAsync("DiscardDraft", "discardDraft", new JsonObject { ["id"] = contentId, ["version"] = version }, ct);

    public async Task<(string Token, string? Expires)> CreatePreviewTokenAsync(int contentId, int? version, string? language, CancellationToken ct = default)
    {
        var vars = new JsonObject { ["id"] = contentId, ["ttl"] = 900 };
        if (version is not null) vars["version"] = version;
        if (language is not null) vars["language"] = language;
        var data = await graphQL.RunAsync("CreatePreviewToken", vars, null, ct).ConfigureAwait(false);
        var t = data.Get("createPreviewToken");
        return (t.Str("token") ?? throw new AppException(AppErrorKind.InvalidResponse), t.Str("expires"));
    }

    // E5 Locations
    public Task<WriteResult> HideAsync(int nodeId, CancellationToken ct = default) => ActionAsync("HideContent", "hideContent", new JsonObject { ["nodeId"] = nodeId }, ct);
    public Task<WriteResult> RevealAsync(int nodeId, CancellationToken ct = default) => ActionAsync("RevealContent", "revealContent", new JsonObject { ["nodeId"] = nodeId }, ct);
    public Task<WriteResult> TrashAsync(int nodeId, CancellationToken ct = default)
        => ActionAsync("DeleteLocation", "deleteContent", new JsonObject { ["nodeId"] = nodeId, ["trash"] = true }, ct);
    public Task<WriteResult> MoveAsync(int nodeId, int newParentId, CancellationToken ct = default)
        => ActionAsync("MoveContent", "moveContent", new JsonObject { ["nodeId"] = nodeId, ["newParentId"] = newParentId }, ct);
    public Task<WriteResult> AddLocationAsync(int contentId, int parentId, CancellationToken ct = default)
        => ActionAsync("AddLocation", "addLocation", new JsonObject { ["id"] = contentId, ["parentId"] = parentId }, ct);

    /// <summary>E4: one image as a new image object below <paramref name="parentId"/>.</summary>
    public async Task<WriteResult> UploadImageAsync(byte[] data, string fileName, string mimeType, int parentId, string? name, string? alt,
        string? language, CancellationToken ct = default)
    {
        var vars = new JsonObject { ["parentId"] = parentId, ["publish"] = true };
        if (!string.IsNullOrEmpty(name)) vars["name"] = name;
        if (alt is not null) vars["alt"] = alt;
        if (language is not null) vars["language"] = language;
        var result = await graphQL.RunAsync("UploadImage", vars, new[] { new GraphQLUpload(data, fileName, mimeType) }, ct).ConfigureAwait(false);
        return WriteResult.From(result.Get("uploadImage")) ?? throw new AppException(AppErrorKind.InvalidResponse);
    }

    /// <summary>Reads one version (a draft) with its form fields (GraphQL <c>ContentVersion</c>).</summary>
    public async Task<JsonNode?> ReadVersionAsync(int contentId, int? version, string? language, CancellationToken ct = default)
    {
        var vars = new JsonObject { ["id"] = contentId };
        if (version is not null) vars["version"] = version;
        if (language is not null) vars["language"] = language;
        var data = await graphQL.RunAsync("ContentVersion", vars, null, ct).ConfigureAwait(false);
        return data.Get("content");
    }
}

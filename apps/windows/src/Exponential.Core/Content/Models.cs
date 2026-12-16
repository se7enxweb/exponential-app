// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using System.Text.Json.Nodes;
using Exponential.Core.Json;

namespace Exponential.Core.Content;

/// <summary>A location (node) of the core contract (<c>Location</c>).</summary>
public sealed record LocationInfo(int Id, int? ParentId, int ContentId, int Depth, string PathString, int Priority,
    bool Hidden, bool Invisible, string? UrlAlias)
{
    public static LocationInfo? From(JsonNode? n) => n.Int("id") is not { } id ? null : new LocationInfo(
        id, n.Int("parentId"), n.Int("contentId") ?? 0, n.Int("depth") ?? 0, n.Str("pathString") ?? "",
        n.Int("priority") ?? 0, n.Bool("hidden") ?? false, n.Bool("invisible") ?? false, n.Str("urlAlias"));

    /// <summary>The location ids above this one, root first, from <c>pathString</c> (/1/2/97/100/ -> 1, 2, 97).</summary>
    public IReadOnlyList<int> AncestorIds => PathString.Split('/', StringSplitOptions.RemoveEmptyEntries)
        .Select(s => int.TryParse(s, NumberStyles.Integer, CultureInfo.InvariantCulture, out var i) ? i : 0)
        .Where(i => i > 0 && i != Id).ToList();
}

/// <summary>
/// A content item of the core contract (<c>Content</c>, spec 5.3 <c>ContentItem</c>). The fields depend on the class,
/// so they stay JSON in the order the server sent them (the class order, spec gap G14).
/// </summary>
public sealed record ContentItem(int Id, string RemoteId, string ClassIdentifier, string ClassName, string Name,
    string Language, IReadOnlyList<string> Languages, string MainLanguage, DateTimeOffset? Published, DateTimeOffset? Modified,
    int? OwnerId, int? MainLocationId, string? Url, LocationInfo? Location, JsonObject Fields)
{
    public static ContentItem? From(JsonNode? n)
    {
        if (n.Int("id") is not { } id) return null;
        return new ContentItem(
            id,
            n.Str("remoteId") ?? "",
            n.Str("classIdentifier") ?? "",
            n.Str("className") ?? n.Str("classIdentifier") ?? "",
            n.Str("name") ?? "",
            n.Str("language") ?? "",
            n.Get("languages").Array().Select(l => l.Str()).OfType<string>().ToList(),
            n.Str("mainLanguage") ?? n.Str("language") ?? "",
            ParseDate(n.Str("published")),
            ParseDate(n.Str("modified")),
            n.Int("ownerId"),
            n.Int("mainLocationId"),
            n.Str("url"),
            LocationInfo.From(n.Get("location")),
            n.Get("fields") as JsonObject ?? new JsonObject());
    }

    public int? LocationId => Location?.Id ?? MainLocationId;

    public ContentRef Ref => new(Id, LocationId, Name, ClassIdentifier);

    /// <summary>The first image field (R1 hero, card thumbnails).</summary>
    public FieldValue.Image? FirstImage()
    {
        foreach (var (key, value) in Fields)
            if (FieldInterpreter.Interpret(value) is FieldValue.Image img && !FieldInterpreter.ReaderHiddenFields.Contains(key)) return img;
        foreach (var (_, value) in Fields)
            if (FieldInterpreter.Interpret(value) is FieldValue.Image img) return img;
        return null;
    }

    /// <summary>A short text for cards: the first plain or rich text field that is not the name.</summary>
    public string? Summary(int max = 180)
    {
        foreach (var (key, value) in Fields)
        {
            if (FieldInterpreter.ReaderHiddenFields.Contains(key) && key != "teaser_intro") continue;
            var text = FieldInterpreter.Interpret(value) switch
            {
                FieldValue.RichText r => r.PlainText,
                FieldValue.Text t when t.Value != Name && t.Value.Length > 40 => t.Value,
                _ => null,
            };
            if (string.IsNullOrWhiteSpace(text)) continue;
            text = text.Trim().ReplaceLineEndings(" ");
            return text.Length <= max ? text : text[..max].TrimEnd() + "…";
        }
        return null;
    }

    public static DateTimeOffset? ParseDate(string? s)
        => s is not null && DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d : null;
}

/// <summary>Spec 5.3 <c>ContentRef</c>.</summary>
public sealed record ContentRef(int ContentId, int? LocationId, string Name, string ClassIdentifier);

/// <summary>A page of a list answer (<c>ContentPage</c>).</summary>
public sealed record ContentPage(IReadOnlyList<ContentItem> Items, int Total, int Limit, int Offset, string? NextCursor)
{
    public static ContentPage From(JsonNode? n) => new(
        n.Get("items").Array().Select(ContentItem.From).OfType<ContentItem>().ToList(),
        n.Int("total") ?? 0, n.Int("limit") ?? 0, n.Int("offset") ?? 0, n.Str("nextCursor"));

    public bool HasMore => NextCursor is not null || Offset + Items.Count < Total;
}

/// <summary>A field of the class contract (<c>ContentClassField</c>).</summary>
public sealed record ClassField(string Identifier, string Name, string? Description, string Datatype, bool Required,
    bool Translatable, IReadOnlyList<SelectionOption> Options)
{
    public static ClassField From(JsonNode? n) => new(
        n.Str("identifier") ?? "", n.Str("name") ?? n.Str("identifier") ?? "", n.Str("description"), n.Str("datatype") ?? "",
        n.Bool("required") ?? false, n.Bool("translatable") ?? true,
        n.Get("options").Array().Select(o => new SelectionOption(o.Int("id") ?? 0, o.Str("name") ?? o.Str("identifier") ?? "")).ToList());
}

public sealed record SelectionOption(int Id, string Name);

/// <summary>A class of the contract (<c>ContentClass</c>).</summary>
public sealed record ContentClassInfo(string Identifier, string Name, string? Description, bool Container, IReadOnlyList<ClassField> Fields)
{
    public static ContentClassInfo? From(JsonNode? n) => n.Str("identifier") is not { } id ? null : new ContentClassInfo(
        id, n.Str("name") ?? id, n.Str("description"), n.Bool("container") ?? false,
        n.Get("fields").Array().Select(ClassField.From).ToList());
}

/// <summary>The contract versions (<c>GET /version</c>).</summary>
public sealed record ApiVersionInfo(int Api, string SchemaHash, string Kernel, string Siteaccess, bool GraphQLEnabled, int Classes)
{
    public static ApiVersionInfo? From(JsonNode? n) => n.Int("api") is not { } api ? null : new ApiVersionInfo(
        api, n.Str("schemaHash") ?? "", n.Str("kernel") ?? "", n.Str("siteaccess") ?? "",
        n.Path("graphql", "enabled").Bool() ?? false, n.Int("classes") ?? 0);
}

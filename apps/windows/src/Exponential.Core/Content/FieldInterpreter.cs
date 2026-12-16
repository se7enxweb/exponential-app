// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using Exponential.Core.Json;

namespace Exponential.Core.Content;

/// <summary>
/// A field as Reader shows it (spec R3: "each through its renderer"). The core contract sends every value in the
/// datatype's JSON shape without the datatype name, so the shape is recognised; with the class contract the datatype
/// decides.
/// </summary>
public abstract record FieldValue
{
    public sealed record Text(string Value) : FieldValue;
    public sealed record RichText(string Html, string PlainText) : FieldValue;
    public sealed record Image(string Url, string? Alt, int? Width, int? Height, IReadOnlyDictionary<string, string> Variations) : FieldValue
    {
        /// <summary>The variation of an alias, else the original.</summary>
        public string UrlFor(string? alias) => alias is not null && Variations.TryGetValue(alias, out var u) ? u : Url;
    }
    public sealed record Relations(IReadOnlyList<Reference> Items) : FieldValue;
    public sealed record Link(string Url, string? Label) : FieldValue;
    public sealed record Boolean(bool Value) : FieldValue;
    public sealed record Number(double Value) : FieldValue;
    public sealed record Date(DateTimeOffset Value) : FieldValue;
    public sealed record Tags(IReadOnlyList<string> Keywords) : FieldValue;
    public sealed record Selection(IReadOnlyList<string> Names) : FieldValue;
    public sealed record Email(string Address) : FieldValue;
    public sealed record GeoLocation(double Latitude, double Longitude, string? Address) : FieldValue;
    public sealed record File(string Url, string? FileName, long? Size, string? MimeType) : FieldValue;
    /// <summary>A value the app has no renderer for: its text form, never dropped silently.</summary>
    public sealed record Other(string Value) : FieldValue;

    public sealed record Reference(int Id, string Name, string ClassIdentifier, int? MainLocationId, string? Url);
}

public static class FieldInterpreter
{
    /// <summary>Layout and SEO data of the site, not content: never shown in the reading view.</summary>
    public static readonly IReadOnlySet<string> ReaderHiddenFields = new HashSet<string>
    {
        "metadata", "css_class", "url_text", "internal_redirect", "external_redirect", "show_children",
        "children_class_filter_include", "fetch_subtree", "page_limit", "grid_columns", "view_type",
        "honeypot_field_name", "honeypot_field_label", "gtm_event_prefix", "referer", "newsletter_1_group_ids",
        "sponsored_content_disclosure", "teaser_title", "teaser_intro", "teaser_image",
    };

    /// <summary>Datatypes never shown or edited (spec section 9).</summary>
    public static readonly IReadOnlySet<string> HiddenDatatypes = new HashSet<string> { "ezuser", "ezpassword" };

    /// <summary>Interprets one value; null for an empty one (nothing to show).</summary>
    public static FieldValue? Interpret(JsonNode? value, string? datatype = null)
    {
        if (datatype is not null && HiddenDatatypes.Contains(datatype)) return null;
        switch (value.Kind())
        {
            case JsonValueKind.Null:
            case JsonValueKind.Undefined:
                return null;
            case JsonValueKind.True: return new FieldValue.Boolean(true);
            case JsonValueKind.False: return new FieldValue.Boolean(false);
            case JsonValueKind.Number:
                if (datatype is "ezdate" or "ezdatetime" && value.Long() is { } ts) return new FieldValue.Date(DateTimeOffset.FromUnixTimeSeconds(ts));
                if (datatype == "ezboolean") return new FieldValue.Boolean(value.Bool() ?? false);
                return new FieldValue.Number(value.Double() ?? 0);
            case JsonValueKind.String:
                return InterpretString(value.Str() ?? "", datatype);
            case JsonValueKind.Array:
            {
                var items = value.Array();
                if (items.Count == 0) return null;
                var refs = items.Select(Reference).ToList();
                if (refs.All(r => r is not null)) return new FieldValue.Relations(refs.OfType<FieldValue.Reference>().ToList());
                var strings = items.Select(i => i.Kind() == JsonValueKind.String ? i.Str() : i.Str("name") ?? i.Str("text") ?? i.Str("value"))
                    .OfType<string>().ToList();
                if (strings.Count > 0) return datatype is "ezkeyword" or "eztags" ? new FieldValue.Tags(strings) : new FieldValue.Selection(strings);
                return new FieldValue.Other(value.Describe());
            }
            case JsonValueKind.Object:
                return InterpretObject((JsonObject)value!, datatype);
            default:
                return null;
        }
    }

    static FieldValue? InterpretString(string s, string? datatype)
    {
        var t = s.Trim();
        if (t.Length == 0) return null;
        switch (datatype)
        {
            case "eztags": return new FieldValue.Tags(TagKeywords(t));
            case "ezemail": return new FieldValue.Email(t);
            case "ezkeyword": return new FieldValue.Tags(t.Split(',').Select(k => k.Trim()).Where(k => k.Length > 0).ToList());
        }
        if (datatype is null or "ezdate" or "ezdatetime" && ParseIsoDate(t) is { } d) return new FieldValue.Date(d);
        if (datatype is null)
        {
            if (t.Contains("|#") && TagKeywords(t) is { Count: > 0 } k) return new FieldValue.Tags(k);
            if (!t.Contains(' ') && Uri.TryCreate(t, UriKind.Absolute, out var u) && (u.Scheme == "http" || u.Scheme == "https"))
                return new FieldValue.Link(t, null);
            if (!t.Contains(' ') && t.Contains('@') && t.IndexOf('@') > 0 && t.LastIndexOf('.') > t.IndexOf('@')) return new FieldValue.Email(t);
        }
        return new FieldValue.Text(t);
    }

    static FieldValue? InterpretObject(JsonObject d, string? datatype)
    {
        if (d.ContainsKey("html") || d.ContainsKey("xml"))
        {
            var html = d.Str("html") ?? "";
            var text = d.Str("text") ?? "";
            if (string.IsNullOrWhiteSpace(html) && string.IsNullOrWhiteSpace(text)) return null;
            return new FieldValue.RichText(html, text);
        }
        if (d.ContainsKey("variations") || (d.ContainsKey("mimeType") && d.ContainsKey("width")))
        {
            if (d.Str("url") is not { Length: > 0 } url) return null;
            var variations = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (var v in d.Get("variations").Array())
                if (v.Str("alias") is { } alias && v.Str("url") is { Length: > 0 } vu) variations[alias] = vu;
            return new FieldValue.Image(url, d.Str("alt"), d.Int("width"), d.Int("height"), variations);
        }
        if (Reference(d) is { } r) return new FieldValue.Relations(new[] { r });
        if (d.Str("url") is { Length: > 0 } fileUrl && (d.ContainsKey("fileName") || d.ContainsKey("filesize") || d.ContainsKey("size")))
            return new FieldValue.File(fileUrl, d.Str("fileName") ?? d.Str("originalFileName"), d.Get("filesize").Long() ?? d.Get("size").Long(), d.Str("mimeType"));
        if (d.Str("url") is { Length: > 0 } linkUrl && (d.ContainsKey("text") || d.Count <= 2))
            return new FieldValue.Link(linkUrl, d.Str("text") is { Length: > 0 } label ? label : null);
        if (d.Get("latitude").Double() is { } lat && d.Get("longitude").Double() is { } lon)
            return new FieldValue.GeoLocation(lat, lon, d.Str("address"));
        if (datatype is "ezkeyword" or "eztags" && d.Get("keywords") is JsonArray kw)
            return new FieldValue.Tags(kw.Select(k => k.Str()).OfType<string>().ToList());
        var described = d.Describe();
        return described.Length == 0 ? null : new FieldValue.Other(described);
    }

    static FieldValue.Reference? Reference(JsonNode? value)
    {
        if (value is not JsonObject d || d.Int("id") is not { } id || d.Str("name") is not { } name || d.Str("classIdentifier") is not { } cls)
            return null;
        return new FieldValue.Reference(id, name, cls, d.Int("mainLocationId"), d.Str("url"));
    }

    /// <summary>The keywords of an eztags string: <c>ids|#keywords|#parent ids|#locales</c>, each part n long (gap G11).</summary>
    public static IReadOnlyList<string> TagKeywords(string s)
    {
        var parts = s.Split("|#");
        if (parts.Length < 4 || parts.Length % 4 != 0) return Array.Empty<string>();
        var n = parts.Length / 4;
        if (!parts.Take(n).All(p => int.TryParse(p, NumberStyles.Integer, CultureInfo.InvariantCulture, out _))) return Array.Empty<string>();
        return parts.Skip(n).Take(n).ToList();
    }

    public static DateTimeOffset? ParseIsoDate(string s)
    {
        if (s.Length is < 10 or > 35 || !char.IsDigit(s[0]) || !s.Contains('-')) return null;
        if (s.Length == 10 && DateTime.TryParseExact(s, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var day))
            return new DateTimeOffset(day.ToUniversalTime());
        return s.Length > 10 && s.Contains('T') && DateTimeOffset.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) ? d : null;
    }

    /// <summary>A readable name for a field identifier when the class contract is not readable (gap G14): full_intro -> Full intro.</summary>
    public static string Humanize(string identifier)
    {
        var words = identifier.Replace('_', ' ').Replace('-', ' ');
        return words.Length == 0 ? identifier : char.ToUpperInvariant(words[0]) + words[1..];
    }
}

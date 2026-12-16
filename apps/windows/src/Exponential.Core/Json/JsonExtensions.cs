// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Exponential.Core.Json;

/// <summary>
/// Lenient readers for answers of the site: a number sent as a string, or as the other numeric kind, still reads.
/// Feature-set answers are not in the contract yet (spec gap G1), so screens read them as JSON.
/// </summary>
public static class JsonExtensions
{
    public static readonly JsonSerializerOptions Options = new(JsonSerializerDefaults.Web)
    {
        WriteIndented = false,
    };

    public static JsonNode? Get(this JsonNode? node, string key)
        => node is JsonObject o && o.TryGetPropertyValue(key, out var v) ? v : null;

    public static JsonNode? Path(this JsonNode? node, params string[] keys)
    {
        var current = node;
        foreach (var key in keys) current = current.Get(key);
        return current;
    }

    /// <summary>The JSON kind of a node; Null for a missing node.</summary>
    public static JsonValueKind Kind(this JsonNode? node) => node is null ? JsonValueKind.Null : node.GetValueKind();

    public static string? Str(this JsonNode? node)
    {
        if (node is not JsonValue v) return null;
        return node.Kind() switch
        {
            JsonValueKind.String => v.TryGetValue<string>(out var s) ? s : v.ToString(),
            JsonValueKind.Number => v.ToJsonString(),
            JsonValueKind.True => "true",
            JsonValueKind.False => "false",
            _ => null,
        };
    }

    public static string? Str(this JsonNode? node, string key) => node.Get(key).Str();

    public static long? Long(this JsonNode? node)
    {
        if (node is not JsonValue) return null;
        switch (node.Kind())
        {
            case JsonValueKind.Number:
                var raw = node.ToJsonString();
                if (long.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out var l)) return l;
                if (double.TryParse(raw, NumberStyles.Float, CultureInfo.InvariantCulture, out var d)) return (long)Math.Round(d);
                return null;
            case JsonValueKind.String:
                return long.TryParse(node.Str(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var s) ? s : null;
            default:
                return null;
        }
    }

    public static int? Int(this JsonNode? node) => node.Long() is { } l && l is >= int.MinValue and <= int.MaxValue ? (int)l : null;

    public static int? Int(this JsonNode? node, string key) => node.Get(key).Int();

    public static double? Double(this JsonNode? node)
    {
        if (node is not JsonValue) return null;
        return node.Kind() switch
        {
            JsonValueKind.Number or JsonValueKind.String when double.TryParse(node.Str(), NumberStyles.Float, CultureInfo.InvariantCulture, out var d) => d,
            _ => null,
        };
    }

    public static bool? Bool(this JsonNode? node)
    {
        if (node is not JsonValue) return null;
        return node.Kind() switch
        {
            JsonValueKind.True => true,
            JsonValueKind.False => false,
            JsonValueKind.Number => node.Double() is { } d && d != 0,
            JsonValueKind.String => node.Str() is "1" || string.Equals(node.Str(), "true", StringComparison.OrdinalIgnoreCase),
            _ => null,
        };
    }

    public static bool? Bool(this JsonNode? node, string key) => node.Get(key).Bool();

    public static IReadOnlyList<JsonNode?> Array(this JsonNode? node) => node is JsonArray a ? a.ToList() : System.Array.Empty<JsonNode?>();

    /// <summary>The items of a list answer: <c>items</c>, else the answer itself when it is an array.</summary>
    public static IReadOnlyList<JsonNode?> Items(this JsonNode? node) => node.Get("items") is JsonArray a ? a.ToList() : node.Array();

    public static bool IsNull(this JsonNode? node) => node.Kind() == JsonValueKind.Null;

    public static JsonNode? Parse(byte[] data)
    {
        if (data.Length == 0) return null;
        try { return JsonNode.Parse(data); }
        catch (JsonException) { return null; }
    }

    /// <summary>A readable text form of any value; never dropped silently (Generic renderer and editor).</summary>
    public static string Describe(this JsonNode? node)
    {
        switch (node)
        {
            case null: return "";
            case JsonArray a: return string.Join(", ", a.Select(Describe).Where(s => s.Length > 0));
            case JsonObject o:
                return string.Join("; ", o.OrderBy(p => p.Key, StringComparer.Ordinal)
                    .Select(p => (p.Key, Value: Describe(p.Value)))
                    .Where(p => p.Value.Length > 0)
                    .Select(p => $"{p.Key}: {p.Value}"));
            default: return node.Str() ?? "";
        }
    }
}

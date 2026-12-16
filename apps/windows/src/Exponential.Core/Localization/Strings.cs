// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;
using Exponential.Core.Config;
using Exponential.Core.Json;

namespace Exponential.Core.Localization;

/// <summary>
/// The message catalogs (spec section 13): the shared <c>l10n/app_{locale}.arb</c> of the repository, with the
/// Windows overlay <c>apps/windows/l10n/app_{locale}.arb</c> on top (texts that name Windows build steps, and the
/// few strings only this app shows). ICU placeholders and plurals; a missing German key falls back to English.
/// </summary>
public sealed class Strings
{
    readonly Dictionary<string, string> _messages;
    readonly Dictionary<string, string> _fallback;

    public string Locale { get; }
    public CultureInfo Culture { get; }

    Strings(string locale, Dictionary<string, string> messages, Dictionary<string, string> fallback)
    {
        Locale = locale;
        Culture = CultureInfo.GetCultureInfo(locale);
        _messages = messages;
        _fallback = fallback;
    }

    public static IReadOnlyList<string> Available => new[] { "en", "de" };

    /// <summary>The catalog of a locale ("de", "de-AT" -> de; anything unknown -> en).</summary>
    public static Strings Load(string locale)
    {
        var lang = locale.Split('-', '_')[0].ToLowerInvariant();
        if (!Available.Contains(lang)) lang = "en";
        var en = Read("en");
        return new Strings(lang, lang == "en" ? en : Read(lang), en);
    }

    static Dictionary<string, string> Read(string lang)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var name in new[] { $"l10n/app_{lang}.arb", $"l10n-windows/app_{lang}.arb" })
        {
            using var s = AppConfig.Resource(name);
            if (s is null) continue;
            using var r = new StreamReader(s);
            if (JsonNode.Parse(r.ReadToEnd()) is not JsonObject o) continue;
            foreach (var (key, value) in o)
                if (!key.StartsWith('@') && value.Str() is { } text) result[key] = text;
        }
        return result;
    }

    public IReadOnlyCollection<string> Keys => _messages.Keys;

    public bool Has(string key) => _messages.ContainsKey(key) || _fallback.ContainsKey(key);

    /// <summary>The message of a key with its placeholders; the key itself when no catalog has it (never empty).</summary>
    public string this[string key] => Get(key);

    public string Get(string key, params (string Name, object? Value)[] args)
    {
        var pattern = _messages.TryGetValue(key, out var m) ? m : _fallback.TryGetValue(key, out var f) ? f : key;
        return args.Length == 0 && !pattern.Contains('{') ? pattern : Format(pattern, args.ToDictionary(a => a.Name, a => a.Value), Culture);
    }

    /// <summary>A small ICU MessageFormat: {name}, {count, plural, =0{…} one{…} other{… # …}}, {x, select, a{…} other{…}}.</summary>
    public static string Format(string pattern, IReadOnlyDictionary<string, object?> args, CultureInfo culture)
    {
        var sb = new StringBuilder();
        var i = 0;
        while (i < pattern.Length)
        {
            var c = pattern[i];
            if (c != '{') { sb.Append(c); i++; continue; }
            var end = MatchingBrace(pattern, i);
            if (end < 0) { sb.Append(pattern[i..]); break; }
            sb.Append(Argument(pattern[(i + 1)..end], args, culture));
            i = end + 1;
        }
        return sb.ToString();
    }

    static int MatchingBrace(string s, int open)
    {
        var depth = 0;
        for (var i = open; i < s.Length; i++)
        {
            if (s[i] == '{') depth++;
            else if (s[i] == '}' && --depth == 0) return i;
        }
        return -1;
    }

    static string Argument(string body, IReadOnlyDictionary<string, object?> args, CultureInfo culture)
    {
        var parts = body.Split(',', 3);
        var name = parts[0].Trim();
        args.TryGetValue(name, out var value);
        if (parts.Length < 3) return value switch
        {
            null => "{" + name + "}",
            IFormattable fmt => fmt.ToString(null, culture),
            _ => value.ToString() ?? "",
        };
        var kind = parts[1].Trim();
        var options = Options(parts[2]);
        if (kind == "plural")
        {
            var n = Convert.ToDecimal(value ?? 0, CultureInfo.InvariantCulture);
            var key = options.ContainsKey("=" + n.ToString(CultureInfo.InvariantCulture)) ? "=" + n.ToString(CultureInfo.InvariantCulture)
                : n == 1 && options.ContainsKey("one") ? "one" : "other";
            var text = options.TryGetValue(key, out var t) ? t : "";
            return Format(text.Replace("#", n.ToString("N0", culture)), args, culture);
        }
        var sel = value?.ToString() ?? "other";
        return Format(options.TryGetValue(sel, out var s) ? s : options.GetValueOrDefault("other", ""), args, culture);
    }

    static Dictionary<string, string> Options(string s)
    {
        var result = new Dictionary<string, string>(StringComparer.Ordinal);
        var i = 0;
        while (i < s.Length)
        {
            while (i < s.Length && char.IsWhiteSpace(s[i])) i++;
            var keyStart = i;
            while (i < s.Length && s[i] != '{' && !char.IsWhiteSpace(s[i])) i++;
            var key = s[keyStart..i];
            while (i < s.Length && s[i] != '{') i++;
            if (i >= s.Length) break;
            var end = MatchingBrace(s, i);
            if (end < 0) break;
            result[key] = s[(i + 1)..end];
            i = end + 1;
        }
        return result;
    }
}

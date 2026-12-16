// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using System.Text.Json.Nodes;
using Exponential.Core.Config;
using Exponential.Core.Json;

namespace Exponential.Core.Design;

/// <summary>An sRGB color.</summary>
public readonly record struct Rgb(byte R, byte G, byte B)
{
    public static Rgb Parse(string hex)
    {
        var h = hex.Trim().TrimStart('#');
        if (h.Length == 3) h = string.Concat(h.Select(c => $"{c}{c}"));
        if (h.Length != 6 || !int.TryParse(h, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var v))
            throw new FormatException($"Not a color: {hex}");
        return new Rgb((byte)(v >> 16), (byte)(v >> 8 & 0xFF), (byte)(v & 0xFF));
    }

    public override string ToString() => $"#{R:X2}{G:X2}{B:X2}";

    static double Channel(byte c)
    {
        var s = c / 255.0;
        return s <= 0.04045 ? s / 12.92 : Math.Pow((s + 0.055) / 1.055, 2.4);
    }

    /// <summary>WCAG relative luminance.</summary>
    public double Luminance => 0.2126 * Channel(R) + 0.7152 * Channel(G) + 0.0722 * Channel(B);

    /// <summary>WCAG contrast ratio, 1 to 21.</summary>
    public static double Contrast(Rgb a, Rgb b)
    {
        var (l1, l2) = (a.Luminance, b.Luminance);
        return (Math.Max(l1, l2) + 0.05) / (Math.Min(l1, l2) + 0.05);
    }
}

/// <summary>
/// The design tokens (spec section 11, <c>design/tokens.json</c>): colors for light and dark, spacing, radius,
/// type scale and motion. A white-label configuration overrides the brand group only.
/// </summary>
public sealed class DesignTokens
{
    public required IReadOnlyDictionary<string, string> Light { get; init; }
    public required IReadOnlyDictionary<string, string> Dark { get; init; }
    public required IReadOnlyDictionary<string, double> Space { get; init; }
    public required IReadOnlyDictionary<string, double> Radius { get; init; }
    /// <summary>Type scale: name -> (size, line height) in px; spec 11 "Typography".</summary>
    public required IReadOnlyDictionary<string, (double Size, double LineHeight)> Type { get; init; }

    static readonly Dictionary<string, (double, double)> DefaultType = new()
    {
        ["display"] = (34, 41), ["title1"] = (28, 34), ["title2"] = (22, 28), ["title3"] = (20, 25), ["headline"] = (17, 22),
        ["body"] = (17, 24), ["reading"] = (18, 28), ["callout"] = (16, 21), ["subhead"] = (15, 20), ["footnote"] = (13, 18), ["caption"] = (12, 16),
    };

    public static DesignTokens LoadEmbedded(AppConfig.BrandInfo? brand = null)
    {
        using var s = AppConfig.Resource("design/tokens.json") ?? throw new InvalidOperationException("design/tokens.json is not embedded");
        using var r = new StreamReader(s);
        return Parse(r.ReadToEnd(), brand);
    }

    public static DesignTokens Parse(string json, AppConfig.BrandInfo? brand = null)
    {
        var root = JsonNode.Parse(json);
        var brandColors = new Dictionary<string, string>
        {
            ["primary"] = brand?.Primary ?? root.Path("brand", "primary").Get("$value").Str() ?? "#F15A28",
            ["secondary"] = brand?.Secondary ?? root.Path("brand", "secondary").Get("$value").Str() ?? "#1F5FD6",
        };
        IReadOnlyDictionary<string, string> Colors(string scheme)
        {
            var d = new Dictionary<string, string>();
            if (root.Path("color", scheme) is JsonObject o)
                foreach (var (k, v) in o)
                {
                    if (k.StartsWith('$')) continue;
                    var value = v.Get("$value").Str() ?? v.Str();
                    if (value is null) continue;
                    if (value.StartsWith('{') && value.EndsWith('}'))
                    {
                        var refName = value.Trim('{', '}').Split('.').Last();
                        value = brandColors.GetValueOrDefault(refName, brandColors["primary"]);
                    }
                    d[k] = value;
                }
            return d;
        }
        IReadOnlyDictionary<string, double> Numbers(string group)
        {
            var d = new Dictionary<string, double>();
            if (root.Get(group) is JsonObject o)
                foreach (var (k, v) in o)
                    if (!k.StartsWith('$') && (v.Get("$value").Double() ?? v.Double()) is { } n) d[k] = n;
            return d;
        }
        var light = Colors("light");
        // The brand is adjusted to meet 4.5:1 against the surface it sits on (spec 11, the same rule on every platform).
        var adjustedLight = new Dictionary<string, string>(light);
        if (adjustedLight.TryGetValue("primary", out var p) && adjustedLight.TryGetValue("background", out var bg))
            adjustedLight["primaryText"] = Accessible.Adjust(Rgb.Parse(p), Rgb.Parse(bg), 4.5).ToString();
        var dark = new Dictionary<string, string>(Colors("dark"));
        // a white-label primary: dark mode takes it lightened by 45 % toward white (the rule of tokens.json)
        var tokenPrimary = root.Path("brand", "primary").Get("$value").Str();
        if (brand is not null && !string.Equals(brand.Primary, tokenPrimary, StringComparison.OrdinalIgnoreCase))
        {
            var lighter = Accessible.TowardWhite(Rgb.Parse(brand.Primary), 0.45).ToString();
            dark["primary"] = lighter;
            dark["focus"] = lighter;
        }
        if (dark.TryGetValue("primary", out var dp) && dark.TryGetValue("background", out var dbg))
            dark["primaryText"] = Accessible.Adjust(Rgb.Parse(dp), Rgb.Parse(dbg), 4.5).ToString();
        return new DesignTokens
        {
            Light = adjustedLight,
            Dark = dark,
            Space = Numbers("space"),
            Radius = Numbers("radius"),
            Type = DefaultType,
        };
    }
}

/// <summary>Lighten or darken a color until it meets a contrast ratio (spec 11: white-label colors stay accessible).</summary>
public static class Accessible
{
    public static Rgb Adjust(Rgb color, Rgb against, double ratio)
    {
        if (Rgb.Contrast(color, against) >= ratio) return color;
        var darken = against.Luminance > 0.5;
        var c = color;
        for (var step = 0; step < 100 && Rgb.Contrast(c, against) < ratio; step++)
        {
            c = darken
                ? new Rgb((byte)(c.R * 0.95), (byte)(c.G * 0.95), (byte)(c.B * 0.95))
                : new Rgb((byte)Math.Min(255, c.R + (255 - c.R) * 0.08 + 1), (byte)Math.Min(255, c.G + (255 - c.G) * 0.08 + 1),
                    (byte)Math.Min(255, c.B + (255 - c.B) * 0.08 + 1));
        }
        return c;
    }

    /// <summary>Each channel c + (255 - c) * share (tokens.json: the dark primary is the brand lightened 45 %).</summary>
    public static Rgb TowardWhite(Rgb c, double share)
    {
        static byte L(byte v, double s) => (byte)Math.Round(v + (255 - v) * s);
        return new Rgb(L(c.R, share), L(c.G, share), L(c.B, share));
    }

    /// <summary>Black or white text, whichever reads better on a fill.</summary>
    public static Rgb OnColor(Rgb fill) => Rgb.Contrast(new Rgb(255, 255, 255), fill) >= Rgb.Contrast(new Rgb(0x14, 0x17, 0x1C), fill)
        ? new Rgb(255, 255, 255) : new Rgb(0x14, 0x17, 0x1C);
}

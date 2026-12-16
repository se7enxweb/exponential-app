// SPDX-License-Identifier: GPL-2.0-or-later
using System.Text.Json.Nodes;
using Exponential.Core.Json;

namespace Exponential.Core.Config;

/// <summary>
/// The generated build-info file of spec S2 (<c>build_info.json</c>, written by <c>tool/build_info.py</c> in CI before
/// every build). Never typed by hand.
/// </summary>
public sealed record BuildInfo(
    string Version,
    string Line,
    string? Branch,
    string? Commit,
    string? Tag,
    string Released,
    string BuildDate,
    IReadOnlyList<string> Contributors)
{
    public static BuildInfo Development(string version) => new(version, LineOf(version), null, null, null,
        DateTime.UtcNow.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture), DateTime.UtcNow.ToString("yyyy-MM-ddTHH:mm:ssZ", System.Globalization.CultureInfo.InvariantCulture), new[] { "7x" });

    public static BuildInfo Parse(string json, string fallbackVersion)
    {
        var n = JsonNode.Parse(json);
        var version = n.Str("version") ?? fallbackVersion;
        return new BuildInfo(
            version,
            n.Str("line") ?? LineOf(version),
            n.Str("branch"),
            n.Str("commit"),
            n.Str("tag"),
            n.Str("released") ?? "",
            n.Str("buildDate") ?? "",
            n.Get("contributors").Array().Select(c => c.Str()).OfType<string>().ToList());
    }

    public static string LineOf(string version) => string.Join('.', version.Split('.').Take(2));

    public bool IsRelease => !string.IsNullOrEmpty(Tag);

    /// <summary>"0.1 · main · a1b2c3d"</summary>
    public string BranchVersion => string.Join(" · ", new[] { Line, Branch, Commit }.Where(s => !string.IsNullOrEmpty(s)));

    public int BuildYear => DateTime.TryParse(BuildDate, System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.AdjustToUniversal, out var d) ? d.Year : DateTime.UtcNow.Year;
}

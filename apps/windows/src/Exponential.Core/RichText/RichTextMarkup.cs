// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Text;

namespace Exponential.Core.RichText;

/// <summary>
/// The plain-text form the rich text editor works on (spec section 9, ezxmltext: paragraphs, H2–H4, bold, italic,
/// link, bulleted and numbered lists, quote), the same syntax the other platform apps use
/// (<c>editorRichHelp</c>), and its conversion to the simple HTML the kernel takes (<c>format: HTML</c>) and back.
/// <code>
/// ## Heading   ### Heading 3   #### Heading 4
/// **bold**  *italic*  [text](https://link)
/// - item       1. item         > quote
/// </code>
/// Paragraphs are separated by an empty line. Anything else is text, escaped.
/// </summary>
public static class RichTextMarkup
{
    public static string FromHtml(string html) => FromBlocks(RichTextParser.Parse(html));

    public static string FromBlocks(IEnumerable<RichBlock> blocks)
        => string.Join("\n\n", blocks.Select(Block).Where(s => !string.IsNullOrEmpty(s)));

    static string? Block(RichBlock block) => block switch
    {
        RichBlock.Paragraph p => Inline(p.Inlines),
        RichBlock.Heading h => new string('#', Math.Clamp(h.Level, 2, 4)) + " " + Inline(h.Inlines),
        RichBlock.ListBlock l => string.Join("\n", l.Items.Select((item, i) =>
            (l.Ordered ? $"{i + 1}. " : "- ") + string.Join(" ", item.Select(b => b is RichBlock.Paragraph p ? Inline(p.Inlines) : Block(b))))),
        RichBlock.Quote q => string.Join("\n>\n", q.Blocks.Select(Block).Where(s => s is not null).Select(s => "> " + s)),
        RichBlock.Code c => c.Text,
        RichBlock.Table t => string.Join("\n", t.Rows.Select(r => string.Join(" | ", r.Select(Inline)))),
        _ => null,
    };

    static string Inline(IReadOnlyList<RichInline> inlines) => string.Concat(inlines.Select(i =>
    {
        var t = i.Text;
        if (t == "\n") return "\n";
        if (i.Style.HasFlag(InlineStyle.Italic)) t = $"*{t}*";
        if (i.Style.HasFlag(InlineStyle.Bold)) t = $"**{t}**";
        if (i.Link is not null) t = $"[{t}]({i.Link})";
        return t;
    }));

    public static string ToHtml(string markup)
    {
        var output = new List<string>();
        foreach (var raw in markup.Replace("\r\n", "\n").Replace('\r', '\n').Split("\n\n"))
        {
            var lines = raw.Split('\n').Where(l => l.Length > 0).ToList();
            if (lines.Count == 0 || lines.All(string.IsNullOrWhiteSpace)) continue;
            if (lines.All(l => l.StartsWith("- ") || l.StartsWith("* ")))
                output.Add("<ul>" + string.Concat(lines.Select(l => "<li>" + InlineHtml(l[2..]) + "</li>")) + "</ul>");
            else if (lines.All(l => OrderedItem(l) is not null))
                output.Add("<ol>" + string.Concat(lines.Select(l => "<li>" + InlineHtml(OrderedItem(l)!) + "</li>")) + "</ol>");
            else if (lines.All(l => l.StartsWith('>')))
            {
                var text = lines.Select(l => l[1..].Trim()).Where(l => l.Length > 0);
                output.Add("<blockquote><p>" + string.Join("<br/>", text.Select(InlineHtml)) + "</p></blockquote>");
            }
            else if (lines.Count == 1 && Heading(lines[0]) is { } h)
                output.Add($"<h{h.Level}>" + InlineHtml(h.Text) + $"</h{h.Level}>");
            else
                output.Add("<p>" + string.Join("<br/>", lines.Select(InlineHtml)) + "</p>");
        }
        return string.Join("\n", output);
    }

    static (int Level, string Text)? Heading(string line)
    {
        foreach (var level in new[] { 4, 3, 2 })
        {
            var prefix = new string('#', level) + " ";
            if (line.StartsWith(prefix, StringComparison.Ordinal)) return (level, line[prefix.Length..]);
        }
        return line.StartsWith("# ", StringComparison.Ordinal) ? (2, line[2..]) : null;
    }

    static string? OrderedItem(string line)
    {
        var digits = line.TakeWhile(char.IsAsciiDigit).Count();
        if (digits == 0 || !line[digits..].StartsWith(". ", StringComparison.Ordinal)) return null;
        return line[(digits + 2)..];
    }

    static string Escape(string s) => WebUtility.HtmlEncode(s);

    /// <summary>**bold**, *italic*, [text](url) inside a line; the rest escaped. Only http(s) and mailto links.</summary>
    public static string InlineHtml(string text)
    {
        var sb = new StringBuilder();
        var i = 0;
        while (i < text.Length)
        {
            if (text.AsSpan(i).StartsWith("**") && text.IndexOf("**", i + 2, StringComparison.Ordinal) is var end && end > i + 2)
            {
                sb.Append("<strong>").Append(InlineHtml(text[(i + 2)..end])).Append("</strong>");
                i = end + 2;
            }
            else if (text[i] == '*' && text.IndexOf('*', i + 1) is var e && e > i + 1)
            {
                sb.Append("<em>").Append(InlineHtml(text[(i + 1)..e])).Append("</em>");
                i = e + 1;
            }
            else if (text[i] == '[' && LinkAt(text, i) is { } link)
            {
                sb.Append("<a href=\"").Append(Escape(link.Url)).Append("\">").Append(InlineHtml(link.Label)).Append("</a>");
                i = link.End;
            }
            else
            {
                sb.Append(Escape(text[i].ToString()));
                i++;
            }
        }
        return sb.ToString();
    }

    static (string Label, string Url, int End)? LinkAt(string text, int start)
    {
        var close = text.IndexOf("](", start + 1, StringComparison.Ordinal);
        if (close < 0) return null;
        var end = text.IndexOf(')', close + 2);
        if (end < 0) return null;
        var url = text[(close + 2)..end].Trim();
        if (!(url.StartsWith("https://", StringComparison.OrdinalIgnoreCase) || url.StartsWith("http://", StringComparison.OrdinalIgnoreCase)
              || url.StartsWith("mailto:", StringComparison.OrdinalIgnoreCase) || url.StartsWith('/')))
            return null;
        return (text[(start + 1)..close], url, end + 1);
    }

    /// <summary>Wraps the selection of a text editor in markup (toolbar buttons): returns the new text and caret.</summary>
    public static (string Text, int SelectionStart, int SelectionLength) Apply(string text, int start, int length, string action)
    {
        start = Math.Clamp(start, 0, text.Length);
        length = Math.Clamp(length, 0, text.Length - start);
        var selected = text.Substring(start, length);
        string Wrap(string before, string after, string placeholder)
        {
            var inner = selected.Length > 0 ? selected : placeholder;
            return before + inner + after;
        }
        int lineStart = text.LastIndexOf('\n', Math.Max(0, start - 1)) is var ls && ls >= 0 && start > 0 ? ls + 1 : 0;
        switch (action)
        {
            case "bold":
            {
                var w = Wrap("**", "**", "bold");
                return (text[..start] + w + text[(start + length)..], start + 2, w.Length - 4);
            }
            case "italic":
            {
                var w = Wrap("*", "*", "italic");
                return (text[..start] + w + text[(start + length)..], start + 1, w.Length - 2);
            }
            case "link":
            {
                var w = Wrap("[", "](https://)", "text");
                return (text[..start] + w + text[(start + length)..], start + w.Length - 9, 8);
            }
            case "heading" or "bullet" or "numbered" or "quote":
            {
                var prefix = action switch { "heading" => "## ", "bullet" => "- ", "numbered" => "1. ", _ => "> " };
                var newText = text[..lineStart] + prefix + text[lineStart..];
                return (newText, start + prefix.Length, length);
            }
            default:
                return (text, start, length);
        }
    }
}

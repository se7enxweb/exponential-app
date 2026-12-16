// SPDX-License-Identifier: GPL-2.0-or-later
using System.Text;
using AngleSharp.Dom;
using AngleSharp.Html.Parser;

namespace Exponential.Core.RichText;

[Flags]
public enum InlineStyle { None = 0, Bold = 1, Italic = 2, Underline = 4, Strike = 8, Code = 16 }

/// <summary>A run of text with one style and an optional link target. "\n" is a line break.</summary>
public sealed record RichInline(string Text, InlineStyle Style = InlineStyle.None, string? Link = null);

/// <summary>The block model a native renderer draws (spec section 10); never a web view.</summary>
public abstract record RichBlock
{
    public sealed record Paragraph(IReadOnlyList<RichInline> Inlines) : RichBlock;
    public sealed record Heading(int Level, IReadOnlyList<RichInline> Inlines) : RichBlock;
    public sealed record ListBlock(bool Ordered, IReadOnlyList<IReadOnlyList<RichBlock>> Items) : RichBlock;
    public sealed record Quote(IReadOnlyList<RichBlock> Blocks) : RichBlock;
    public sealed record Code(string Text) : RichBlock;
    public sealed record Table(IReadOnlyList<IReadOnlyList<IReadOnlyList<RichInline>>> Rows, bool HasHeader) : RichBlock;
    public sealed record Image(string Src, string? Alt, string? Caption) : RichBlock;
    public sealed record Rule : RichBlock;
}

/// <summary>
/// Parses the <c>html</c> form of a rich text field into blocks: p, h1–h6, strong/b, em/i, u, s, a, ul, ol, li,
/// blockquote, pre, code, table, img, figure/figcaption, hr, br. Unknown tags render their text (spec section 10).
/// </summary>
public static class RichTextParser
{
    static readonly HtmlParser Parser = new();

    public static IReadOnlyList<RichBlock> Parse(string html)
    {
        if (string.IsNullOrWhiteSpace(html)) return Array.Empty<RichBlock>();
        var doc = Parser.ParseDocument("<!DOCTYPE html><html><body>" + html + "</body></html>");
        var blocks = new List<RichBlock>();
        ParseBlocks(doc.Body!.ChildNodes, blocks);
        return blocks;
    }

    static readonly HashSet<string> BlockTags = new(StringComparer.OrdinalIgnoreCase)
    {
        "p", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "blockquote", "pre", "table", "figure", "hr", "div", "section",
        "article", "header", "footer", "aside", "img", "dl", "nav", "main",
    };

    static void ParseBlocks(INodeList nodes, List<RichBlock> blocks)
    {
        var pending = new List<RichInline>();
        void Flush()
        {
            var trimmed = TrimInlines(pending);
            if (trimmed.Count > 0) blocks.Add(new RichBlock.Paragraph(trimmed));
            pending = new List<RichInline>();
        }

        foreach (var node in nodes)
        {
            if (node is IElement el && BlockTags.Contains(el.LocalName))
            {
                Flush();
                ParseBlockElement(el, blocks);
            }
            else
            {
                CollectInlines(node, InlineStyle.None, null, pending);
            }
        }
        Flush();
    }

    static void ParseBlockElement(IElement el, List<RichBlock> blocks)
    {
        switch (el.LocalName.ToLowerInvariant())
        {
            case "p":
            {
                // a paragraph may hold an image or an embed: split those out as blocks
                if (el.QuerySelector("img") is not null) { ParseBlocks(el.ChildNodes, blocks); return; }
                var inlines = TrimInlines(Inlines(el));
                if (inlines.Count > 0) blocks.Add(new RichBlock.Paragraph(inlines));
                return;
            }
            case "h1" or "h2" or "h3" or "h4" or "h5" or "h6":
            {
                var inlines = TrimInlines(Inlines(el));
                if (inlines.Count > 0) blocks.Add(new RichBlock.Heading(el.LocalName[1] - '0', inlines));
                return;
            }
            case "ul" or "ol":
            {
                var items = new List<IReadOnlyList<RichBlock>>();
                foreach (var li in el.Children.Where(c => c.LocalName == "li"))
                {
                    var inner = new List<RichBlock>();
                    ParseBlocks(li.ChildNodes, inner);
                    items.Add(inner);
                }
                if (items.Count > 0) blocks.Add(new RichBlock.ListBlock(el.LocalName == "ol", items));
                return;
            }
            case "blockquote":
            {
                var inner = new List<RichBlock>();
                ParseBlocks(el.ChildNodes, inner);
                if (inner.Count > 0) blocks.Add(new RichBlock.Quote(inner));
                return;
            }
            case "pre":
                blocks.Add(new RichBlock.Code(el.TextContent.TrimEnd('\n')));
                return;
            case "hr":
                blocks.Add(new RichBlock.Rule());
                return;
            case "img":
                if (el.GetAttribute("src") is { Length: > 0 } src) blocks.Add(new RichBlock.Image(src, el.GetAttribute("alt"), null));
                return;
            case "figure":
            {
                var img = el.QuerySelector("img");
                var caption = el.QuerySelector("figcaption")?.TextContent.Trim();
                if (img?.GetAttribute("src") is { Length: > 0 } fsrc) blocks.Add(new RichBlock.Image(fsrc, img.GetAttribute("alt"), string.IsNullOrEmpty(caption) ? null : caption));
                else if (!string.IsNullOrEmpty(caption)) blocks.Add(new RichBlock.Paragraph(new[] { new RichInline(caption) }));
                return;
            }
            case "table":
            {
                var rows = new List<IReadOnlyList<IReadOnlyList<RichInline>>>();
                var hasHeader = false;
                foreach (var tr in el.QuerySelectorAll("tr"))
                {
                    var cells = tr.Children.Where(c => c.LocalName is "td" or "th").ToList();
                    if (rows.Count == 0 && cells.Count > 0 && cells.All(c => c.LocalName == "th")) hasHeader = true;
                    rows.Add(cells.Select(c => (IReadOnlyList<RichInline>)TrimInlines(Inlines(c))).ToList());
                }
                if (rows.Count > 0) blocks.Add(new RichBlock.Table(rows, hasHeader));
                return;
            }
            default:
                ParseBlocks(el.ChildNodes, blocks);
                return;
        }
    }

    static List<RichInline> Inlines(INode node)
    {
        var list = new List<RichInline>();
        foreach (var child in node.ChildNodes) CollectInlines(child, InlineStyle.None, null, list);
        return list;
    }

    static void CollectInlines(INode node, InlineStyle style, string? link, List<RichInline> into)
    {
        switch (node)
        {
            case IText text:
                var t = CollapseWhitespace(text.Data);
                if (t.Length > 0) Append(into, new RichInline(t, style, link));
                return;
            case IElement el:
                var s = style;
                var l = link;
                switch (el.LocalName.ToLowerInvariant())
                {
                    case "br": Append(into, new RichInline("\n", style, link)); return;
                    case "strong" or "b": s |= InlineStyle.Bold; break;
                    case "em" or "i": s |= InlineStyle.Italic; break;
                    case "u": s |= InlineStyle.Underline; break;
                    case "s" or "strike" or "del": s |= InlineStyle.Strike; break;
                    case "code" or "kbd" or "samp": s |= InlineStyle.Code; break;
                    case "a": l = el.GetAttribute("href") ?? link; break;
                    case "script" or "style": return;
                    case "img":
                        if (el.GetAttribute("alt") is { Length: > 0 } alt) Append(into, new RichInline(alt, style, link));
                        return;
                }
                foreach (var c in el.ChildNodes) CollectInlines(c, s, l, into);
                return;
        }
    }

    static void Append(List<RichInline> into, RichInline inline)
    {
        if (into.Count > 0 && into[^1].Style == inline.Style && into[^1].Link == inline.Link && inline.Text != "\n" && into[^1].Text != "\n")
            into[^1] = into[^1] with { Text = into[^1].Text + inline.Text };
        else
            into.Add(inline);
    }

    static string CollapseWhitespace(string s)
    {
        var sb = new StringBuilder(s.Length);
        var space = false;
        foreach (var c in s)
        {
            if (char.IsWhiteSpace(c)) { if (!space) sb.Append(' '); space = true; }
            else { sb.Append(c); space = false; }
        }
        return sb.ToString();
    }

    static List<RichInline> TrimInlines(List<RichInline> inlines)
    {
        var list = new List<RichInline>(inlines);
        while (list.Count > 0 && (list[0].Text == "\n" || string.IsNullOrWhiteSpace(list[0].Text))) list.RemoveAt(0);
        while (list.Count > 0 && (list[^1].Text == "\n" || string.IsNullOrWhiteSpace(list[^1].Text))) list.RemoveAt(list.Count - 1);
        if (list.Count == 0) return list;
        list[0] = list[0] with { Text = list[0].Text.TrimStart() };
        list[^1] = list[^1] with { Text = list[^1].Text.TrimEnd() };
        return list;
    }

    /// <summary>The plain text of blocks (live regions, search, copy).</summary>
    public static string PlainText(IEnumerable<RichBlock> blocks)
    {
        var sb = new StringBuilder();
        foreach (var b in blocks)
        {
            switch (b)
            {
                case RichBlock.Paragraph p: sb.AppendLine(string.Concat(p.Inlines.Select(i => i.Text))); break;
                case RichBlock.Heading h: sb.AppendLine(string.Concat(h.Inlines.Select(i => i.Text))); break;
                case RichBlock.ListBlock l: foreach (var item in l.Items) sb.Append("• ").Append(PlainText(item)); break;
                case RichBlock.Quote q: sb.Append(PlainText(q.Blocks)); break;
                case RichBlock.Code c: sb.AppendLine(c.Text); break;
                case RichBlock.Table t: foreach (var row in t.Rows) sb.AppendLine(string.Join("\t", row.Select(c => string.Concat(c.Select(i => i.Text))))); break;
                case RichBlock.Image i when i.Alt is not null: sb.AppendLine(i.Alt); break;
            }
        }
        return sb.ToString();
    }
}

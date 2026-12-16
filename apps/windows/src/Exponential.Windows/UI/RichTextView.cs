// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.RichText;
using Exponential.Windows.Services;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace Exponential.Windows.UI;

/// <summary>
/// The native rich text renderer of spec section 10 (never a web view): paragraphs, headings, lists, quotes, code,
/// tables with horizontal scrolling, images with their alt text, rules. Links to the same site open in the app.
/// </summary>
public static class RichTextView
{
    public static FrameworkElement Render(string html, SiteContext site, Action<Uri> openLink)
        => Render(RichTextParser.Parse(html), site, openLink);

    public static FrameworkElement Render(IReadOnlyList<RichBlock> blocks, SiteContext site, Action<Uri> openLink)
    {
        var panel = new StackPanel { Spacing = 12 };
        foreach (var b in blocks) panel.Children.Add(Block(b, site, openLink));
        return panel;
    }

    static FrameworkElement Block(RichBlock block, SiteContext site, Action<Uri> openLink)
    {
        switch (block)
        {
            case RichBlock.Paragraph p:
                return Paragraph(p.Inlines, "reading", site, openLink);
            case RichBlock.Heading h:
            {
                var style = h.Level switch { 1 => "title1", 2 => "title2", 3 => "title3", _ => "headline" };
                var rtb = Paragraph(h.Inlines, style, site, openLink);
                rtb.FontWeight = FontWeights.SemiBold;
                AutomationProperties.SetHeadingLevel(rtb, (Microsoft.UI.Xaml.Automation.Peers.AutomationHeadingLevel)Math.Clamp(h.Level + 1, 2, 9));
                return rtb;
            }
            case RichBlock.ListBlock l:
            {
                var list = new StackPanel { Spacing = 6 };
                for (var i = 0; i < l.Items.Count; i++)
                {
                    var g = new Grid { ColumnSpacing = 8 };
                    g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(28) });
                    g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    var marker = Ui.Text(l.Ordered ? $"{i + 1}." : "•", "reading");
                    marker.HorizontalAlignment = HorizontalAlignment.Right;
                    AutomationProperties.SetAccessibilityView(marker, AccessibilityView.Raw);
                    g.Children.Add(marker);
                    var content = Render(l.Items[i], site, openLink);
                    Grid.SetColumn(content, 1);
                    g.Children.Add(content);
                    AutomationProperties.SetPositionInSet(g, i + 1);
                    AutomationProperties.SetSizeOfSet(g, l.Items.Count);
                    list.Children.Add(g);
                }
                return list;
            }
            case RichBlock.Quote q:
                return new Border
                {
                    BorderBrush = Ui.Brush("primary"),
                    BorderThickness = new Thickness(4, 0, 0, 0),
                    Padding = new Thickness(16, 4, 0, 4),
                    Child = Render(q.Blocks, site, openLink),
                };
            case RichBlock.Code c:
                return new Border
                {
                    Background = Ui.Brush("surfaceSunken"),
                    CornerRadius = Ui.Radius("sm"),
                    Padding = new Thickness(12),
                    Child = new ScrollViewer
                    {
                        HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                        VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                        HorizontalScrollMode = ScrollMode.Enabled,
                        Content = Ui.Text(c.Text, "mono", wrap: false, selectable: true),
                    },
                };
            case RichBlock.Table t:
            {
                var grid = new Grid { ColumnSpacing = 0, RowSpacing = 0, BorderBrush = Ui.Brush("border"), BorderThickness = new Thickness(1, 1, 0, 0) };
                var cols = t.Rows.Max(r => r.Count);
                for (var c = 0; c < cols; c++) grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto, MinWidth = 80 });
                for (var r = 0; r < t.Rows.Count; r++)
                {
                    grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
                    for (var c = 0; c < t.Rows[r].Count; c++)
                    {
                        var cell = Paragraph(t.Rows[r][c], "body", site, openLink);
                        if (r == 0 && t.HasHeader) cell.FontWeight = FontWeights.SemiBold;
                        cell.MaxWidth = 360;
                        var border = new Border
                        {
                            Child = cell,
                            Padding = new Thickness(8),
                            BorderBrush = Ui.Brush("border"),
                            BorderThickness = new Thickness(0, 0, 1, 1),
                            Background = r == 0 && t.HasHeader ? Ui.Brush("surfaceSunken") : null,
                        };
                        Grid.SetRow(border, r);
                        Grid.SetColumn(border, c);
                        grid.Children.Add(border);
                    }
                }
                var scroll = new ScrollViewer
                {
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    HorizontalScrollMode = ScrollMode.Enabled,
                    Content = grid,
                };
                AutomationProperties.SetName(scroll, App.Services.S["winTable"]);
                return scroll;
            }
            case RichBlock.Image img:
            {
                var image = new Image { Stretch = Stretch.Uniform, MaxHeight = 480, HorizontalAlignment = HorizontalAlignment.Left };
                if (string.IsNullOrEmpty(img.Alt)) AutomationProperties.SetAccessibilityView(image, AccessibilityView.Raw);
                else AutomationProperties.SetName(image, img.Alt);
                ImageLoader.Load(image, site, img.Src);
                var panel = new StackPanel { Spacing = 4 };
                panel.Children.Add(image);
                if (img.Caption is { } cap) panel.Children.Add(Ui.Text(cap, "footnote"));
                return panel;
            }
            case RichBlock.Rule:
                return new Rectangle { Height = 1, Fill = Ui.Brush("border"), Margin = new Thickness(0, 8, 0, 8) };
            default:
                return new Grid();
        }
    }

    static RichTextBlock Paragraph(IReadOnlyList<RichInline> inlines, string style, SiteContext site, Action<Uri> openLink)
    {
        var template = Ui.Text("", style);
        var rtb = new RichTextBlock
        {
            FontSize = template.FontSize,
            LineHeight = template.LineHeight,
            TextWrapping = TextWrapping.Wrap,
            IsTextSelectionEnabled = true,
            Foreground = template.Foreground,
        };
        var paragraph = new Paragraph();
        foreach (var i in inlines)
        {
            if (i.Text == "\n") { paragraph.Inlines.Add(new LineBreak()); continue; }
            Inline run = new Run { Text = i.Text };
            if (i.Style.HasFlag(InlineStyle.Code)) ((Run)run).FontFamily = new FontFamily("Cascadia Code, Consolas");
            if (i.Style.HasFlag(InlineStyle.Strike)) ((Run)run).TextDecorations = global::Windows.UI.Text.TextDecorations.Strikethrough;
            if (i.Style.HasFlag(InlineStyle.Underline) && i.Link is null) run = Wrap(new Underline(), run);
            if (i.Style.HasFlag(InlineStyle.Italic)) run = Wrap(new Italic(), run);
            if (i.Style.HasFlag(InlineStyle.Bold)) run = Wrap(new Bold(), run);
            if (i.Link is { } href && site.Site.WebUrl(href) is { } url)
            {
                var link = new Hyperlink { Foreground = Ui.Brush("primaryText") };
                link.Inlines.Add(run);
                link.Click += (_, _) => openLink(url);
                ToolTipService.SetToolTip(link, url.AbsoluteUri);
                paragraph.Inlines.Add(link);
            }
            else
            {
                paragraph.Inlines.Add(run);
            }
        }
        rtb.Blocks.Add(paragraph);
        return rtb;
    }

    static Inline Wrap(Span span, Inline inner)
    {
        span.Inlines.Add(inner);
        return span;
    }
}

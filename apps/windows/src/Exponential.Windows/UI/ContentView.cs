// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using Exponential.Core.Content;
using Exponential.Core.Routing;
using Exponential.Windows.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace Exponential.Windows.UI;

/// <summary>
/// R3 Content: the meta line, then the fields in class order, each through its renderer (spec R3, section 10):
/// rich text, images (gallery with zoom), media, files, relations, links, dates, maps, tags (chips that search).
/// </summary>
public static class ContentView
{
    public static FrameworkElement Build(ContentItem item, SiteContext site, IReadOnlyList<ContentClassInfo>? classes, Action<Route> navigate,
        Action<Uri> openLink, XamlRoot root)
    {
        var s = App.Services.S;
        var panel = new StackPanel { Spacing = 16 };
        var cls = classes?.FirstOrDefault(c => c.Identifier == item.ClassIdentifier);

        // meta line: class, published, languages
        var meta = new List<string> { item.ClassName };
        if (item.Published is { } p) meta.Add(s.Get("contentPublished", ("date", Ui.Date(p))));
        if (item.Languages.Count > 1) meta.Add(string.Join(", ", item.Languages));
        var metaText = Ui.Text(string.Join(" · ", meta), "subhead");
        AutomationProperties.SetAutomationId(metaText, "ContentMeta");
        panel.Children.Add(metaText);
        if (item.Location is { Hidden: true } or { Invisible: true } && site.IsSignedIn)
            panel.Children.Add(Chip(s["contentHidden"], "hide"));

        var images = item.Fields.Select(f => FieldInterpreter.Interpret(f.Value, Datatype(cls, f.Key))).OfType<FieldValue.Image>().ToList();
        foreach (var (key, value) in item.Fields)
        {
            if (FieldInterpreter.ReaderHiddenFields.Contains(key)) continue;
            var datatype = Datatype(cls, key);
            var field = FieldInterpreter.Interpret(value, datatype);
            if (field is null) continue;
            // the name is the title already
            if (field is FieldValue.Text t && (t.Value == item.Name) && (key is "title" or "name" or "short_name")) continue;
            var label = cls?.Fields.FirstOrDefault(f => f.Identifier == key)?.Name ?? FieldInterpreter.Humanize(key);
            var rendered = Render(field, label, site, images, navigate, openLink, root);
            if (rendered is null) continue;
            var block = new StackPanel { Spacing = 6 };
            if (field is not FieldValue.RichText and not FieldValue.Image)
            {
                var l = Ui.Text(label, "footnote");
                AutomationProperties.SetAccessibilityView(l, AccessibilityView.Raw);
                block.Children.Add(l);
                AutomationProperties.SetName(rendered, label);
            }
            block.Children.Add(rendered);
            panel.Children.Add(block);
        }
        return panel;
    }

    static string? Datatype(ContentClassInfo? cls, string key) => cls?.Fields.FirstOrDefault(f => f.Identifier == key)?.Datatype;

    static FrameworkElement Chip(string text, string icon)
    {
        var b = new Border
        {
            Background = Ui.Brush("surfaceSunken"),
            CornerRadius = new CornerRadius(12),
            Padding = new Thickness(10, 4, 10, 4),
            HorizontalAlignment = HorizontalAlignment.Left,
            Child = Ui.Row(6, Ui.Icon(icon, 12), Ui.Text(text, "footnote", "textPrimary", wrap: false)),
        };
        AutomationProperties.SetName(b, text);
        return b;
    }

    static FrameworkElement? Render(FieldValue field, string label, SiteContext site, IReadOnlyList<FieldValue.Image> images,
        Action<Route> navigate, Action<Uri> openLink, XamlRoot root)
    {
        var s = App.Services.S;
        var c = CultureInfo.CurrentCulture;
        switch (field)
        {
            case FieldValue.RichText r:
                return string.IsNullOrWhiteSpace(r.Html) ? Ui.Text(r.PlainText, "reading", selectable: true) : RichTextView.Render(r.Html, site, openLink);
            case FieldValue.Text t:
                return Ui.Text(t.Value, "reading", selectable: true);
            case FieldValue.Image img:
            {
                if (!ImageLoader.ImagesAllowed && site.ImageCache.Lookup(Core.Net.ResponseCache.Key(site.Site.WebUrl(img.UrlFor(App.Services.Config.Media.ImageAlias))?.AbsoluteUri ?? "", null)) is null)
                    return null;
                var image = new Image { Stretch = Stretch.Uniform, MaxHeight = 520, HorizontalAlignment = HorizontalAlignment.Left };
                var alt = string.IsNullOrWhiteSpace(img.Alt) ? null : img.Alt;
                ImageLoader.Load(image, site, img.UrlFor(App.Services.Config.Media.ImageAlias));
                var index = images.ToList().IndexOf(img);
                var button = new Button
                {
                    Content = image,
                    Padding = new Thickness(0),
                    Background = null,
                    BorderThickness = new Thickness(0),
                    HorizontalAlignment = HorizontalAlignment.Left,
                };
                AutomationProperties.SetName(button, (alt ?? label) + ". " + s.Get("contentImageCount", ("index", index + 1), ("count", images.Count)));
                ToolTipService.SetToolTip(button, alt ?? label);
                button.Click += async (_, _) => await GalleryDialog.ShowAsync(root, site, images, Math.Max(0, index));
                return button;
            }
            case FieldValue.Relations rel:
            {
                var list = new StackPanel { Spacing = 8 };
                foreach (var item in rel.Items)
                {
                    var target = item.MainLocationId is { } loc ? (Route)new Route.Location(loc) : new Route.Content(item.Id);
                    list.Children.Add(Ui.Card(Ui.Row(12, Ui.Icon("file"), Ui.Column(2, Ui.Text(item.Name, "bodyStrong"), Ui.Text(item.ClassIdentifier, "footnote"))),
                        () => navigate(target), item.Name));
                }
                return list;
            }
            case FieldValue.Link link:
            {
                if (!Uri.TryCreate(link.Url, UriKind.Absolute, out var u)) return Ui.Text(link.Url, "reading");
                var h = new HyperlinkButton { Content = link.Label ?? link.Url, Padding = new Thickness(0, 4, 0, 4) };
                h.Click += (_, _) => openLink(u);
                ToolTipService.SetToolTip(h, link.Url);
                return h;
            }
            case FieldValue.File file:
            {
                var name = file.FileName ?? label;
                var size = file.Size is { } b ? " (" + Ui.Bytes(b) + ")" : "";
                if (file.MimeType is { } mime && (mime.StartsWith("video/") || mime.StartsWith("audio/")) && site.Site.WebUrl(file.Url) is { } mediaUrl)
                {
                    var player = new MediaPlayerElement
                    {
                        Source = global::Windows.Media.Core.MediaSource.CreateFromUri(mediaUrl),
                        AreTransportControlsEnabled = true,
                        MaxHeight = 420,
                        HorizontalAlignment = HorizontalAlignment.Left,
                    };
                    AutomationProperties.SetName(player, name);
                    return player;
                }
                return Ui.Button(s["contentOpenFile"] + ": " + name + size, "download", () =>
                {
                    if (site.Site.WebUrl(file.Url) is { } fu) _ = Platform.OpenAsync(fu);
                });
            }
            case FieldValue.Boolean b:
                return Ui.Row(8, Ui.Icon(b.Value ? "success" : "close"), Ui.Text(b.Value ? s["winYes"] : s["winNo"], "reading"));
            case FieldValue.Number n:
                return Ui.Text(n.Value.ToString("G", c), "reading");
            case FieldValue.Date d:
                return Ui.Text(d.Value.TimeOfDay == TimeSpan.Zero && d.Value.Offset == TimeSpan.Zero ? Ui.Date(d.Value) : Ui.When(d.Value), "reading");
            case FieldValue.Email e:
            {
                var h = new HyperlinkButton { Content = e.Address, NavigateUri = new Uri("mailto:" + e.Address), Padding = new Thickness(0, 4, 0, 4) };
                return h;
            }
            case FieldValue.GeoLocation g:
            {
                var text = (g.Address is { Length: > 0 } a ? a + " · " : "") + g.Latitude.ToString("0.#####", c) + ", " + g.Longitude.ToString("0.#####", c);
                var inv = CultureInfo.InvariantCulture;
                var maps = new Uri($"bingmaps:?collection=point.{g.Latitude.ToString(inv)}_{g.Longitude.ToString(inv)}&lvl=15");
                return Ui.Column(6, Ui.Text(text, "reading", selectable: true), Ui.Button(s["winOpenInMaps"], "map", () => _ = Platform.OpenAsync(maps)));
            }
            case FieldValue.Tags tags:
            {
                var wrap = new ItemsWrap();
                foreach (var k in tags.Keywords)
                {
                    var chip = new Button { Content = Ui.Row(4, Ui.Icon("tag", 12), Ui.Text(k, "footnote", "textPrimary", wrap: false)), MinHeight = 32, CornerRadius = new CornerRadius(16) };
                    AutomationProperties.SetName(chip, k);
                    chip.Click += (_, _) => navigate(new Route.Search(k, Array.Empty<string>()));
                    wrap.Add(chip);
                }
                return wrap.Panel;
            }
            case FieldValue.Selection sel:
                return Ui.Text(string.Join(", ", sel.Names), "reading");
            case FieldValue.Other o:
                return Ui.Text(o.Value, "body", "textSecondary", selectable: true);
            default:
                return null;
        }
    }
}

/// <summary>A wrapping row of chips: flows like text (tags, class filters).</summary>
public sealed class ItemsWrap
{
    public WrapPanel Panel { get; } = new();

    public void Add(UIElement e) => Panel.Children.Add(e);
}

/// <summary>Lays children out left to right and wraps to the next line.</summary>
public sealed class WrapPanel : Panel
{
    public double Spacing { get; set; } = 8;

    protected override global::Windows.Foundation.Size MeasureOverride(global::Windows.Foundation.Size available)
    {
        double x = 0, y = 0, line = 0, width = 0;
        foreach (var child in Children)
        {
            child.Measure(new global::Windows.Foundation.Size(available.Width, double.PositiveInfinity));
            var d = child.DesiredSize;
            if (x > 0 && x + d.Width > available.Width) { y += line + Spacing; x = 0; line = 0; }
            x += d.Width + Spacing;
            line = Math.Max(line, d.Height);
            width = Math.Max(width, x - Spacing);
        }
        return new global::Windows.Foundation.Size(double.IsInfinity(available.Width) ? width : Math.Min(width, available.Width), y + line);
    }

    protected override global::Windows.Foundation.Size ArrangeOverride(global::Windows.Foundation.Size final)
    {
        double x = 0, y = 0, line = 0;
        foreach (var child in Children)
        {
            var d = child.DesiredSize;
            if (x > 0 && x + d.Width > final.Width) { y += line + Spacing; x = 0; line = 0; }
            child.Arrange(new global::Windows.Foundation.Rect(x, y, d.Width, d.Height));
            x += d.Width + Spacing;
            line = Math.Max(line, d.Height);
        }
        return final;
    }
}

/// <summary>All images of an object, swipe through, zoom (pinch, Ctrl + wheel), alt text announced (spec R3).</summary>
public static class GalleryDialog
{
    public static async Task ShowAsync(XamlRoot root, SiteContext site, IReadOnlyList<FieldValue.Image> images, int start)
    {
        var s = App.Services.S;
        var flip = new FlipView { Height = 560, MinWidth = 640 };
        for (var i = 0; i < images.Count; i++)
        {
            var img = images[i];
            var image = new Image { Stretch = Stretch.Uniform };
            var name = (string.IsNullOrWhiteSpace(img.Alt) ? "" : img.Alt + ". ") + s.Get("contentImageCount", ("index", i + 1), ("count", images.Count));
            AutomationProperties.SetName(image, name);
            ImageLoader.Load(image, site, img.Url);
            var zoom = new ScrollViewer
            {
                ZoomMode = ZoomMode.Enabled,
                MinZoomFactor = 1,
                MaxZoomFactor = 6,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollMode = ScrollMode.Auto,
                VerticalScrollMode = ScrollMode.Auto,
                Content = image,
            };
            AutomationProperties.SetName(zoom, name);
            flip.Items.Add(zoom);
        }
        flip.SelectedIndex = Math.Clamp(start, 0, Math.Max(0, images.Count - 1));
        var dialog = new ContentDialog
        {
            XamlRoot = root,
            Content = flip,
            CloseButtonText = s["actionClose"],
            DefaultButton = ContentDialogButton.Close,
            FullSizeDesired = true,
        };
        dialog.Resources["ContentDialogMaxWidth"] = 1400.0;
        await dialog.ShowAsync();
    }
}

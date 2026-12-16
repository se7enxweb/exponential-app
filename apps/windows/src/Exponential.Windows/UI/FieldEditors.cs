// SPDX-License-Identifier: GPL-2.0-or-later
using System.Globalization;
using Exponential.Core.Content;
using Exponential.Core.RichText;
using Exponential.Windows.Pages;
using Exponential.Windows.Services;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace Exponential.Windows.UI;

/// <summary>
/// The field editors of spec section 9, one per datatype (Core and Extended; anything else is the Generic editor:
/// the stored value read-only and "Edit on the website"). Each editor writes into its <see cref="EditorValue"/> and
/// calls <c>changed</c>; the value's encoding to the write format lives in Exponential.Core and is unit tested.
/// </summary>
public static class FieldEditors
{
    public sealed record Context(SiteContext Site, XamlRoot Root, Window Window, string? Language, Action Changed, int? ContentId);

    /// <summary>The editor of one field: label with required marker, the control, the description as help text, and
    /// a place for the server's message about the field.</summary>
    public static (FrameworkElement Element, TextBlock Error) Build(ClassField field, EditorValue value, Context ctx)
    {
        var s = App.Services.S;
        var label = field.Name + (field.Required ? " *" : "");
        var panel = new StackPanel { Spacing = 6 };
        var header = Ui.Text(label, "bodyStrong");
        AutomationProperties.SetAccessibilityView(header, AccessibilityView.Raw);
        panel.Children.Add(header);
        var control = Control(field, value, ctx, label);
        AutomationProperties.SetName(control, field.Name);
        AutomationProperties.SetIsRequiredForForm(control, field.Required);
        AutomationProperties.SetAutomationId(control, "Field_" + field.Identifier);
        if (!string.IsNullOrWhiteSpace(field.Description))
        {
            var help = Ui.Text(field.Description!, "footnote");
            AutomationProperties.SetHelpText(control, field.Description!);
            panel.Children.Add(control);
            panel.Children.Add(help);
        }
        else
        {
            panel.Children.Add(control);
        }
        var error = Ui.Text("", "footnote", "danger");
        error.Visibility = Visibility.Collapsed;
        AutomationProperties.SetLiveSetting(error, AutomationLiveSetting.Assertive);
        panel.Children.Add(error);
        return (panel, error);
    }

    static FrameworkElement Control(ClassField field, EditorValue v, Context ctx, string label)
    {
        var s = App.Services.S;
        var c = CultureInfo.CurrentCulture;
        switch (v.Kind)
        {
            case "text":
            {
                var multi = field.Datatype == "eztext";
                var box = new TextBox
                {
                    Text = v.Text ?? "",
                    AcceptsReturn = multi,
                    TextWrapping = multi ? TextWrapping.Wrap : TextWrapping.NoWrap,
                    MinHeight = multi ? 120 : Ui.Target,
                };
                if (field.Datatype == "ezemail") box.InputScope = Scope(Microsoft.UI.Xaml.Input.InputScopeNameValue.EmailSmtpAddress);
                box.TextChanged += (_, _) => { v.Text = box.Text; ctx.Changed(); };
                return box;
            }
            case "richText":
                return RichTextEditor(v, ctx);
            case "integer":
            {
                var nb = new NumberBox
                {
                    Value = v.Integer is { } i ? i : double.NaN,
                    SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Compact,
                    NumberFormatter = new global::Windows.Globalization.NumberFormatting.DecimalFormatter { FractionDigits = 0, IsGrouped = false },
                    MinHeight = Ui.Target,
                };
                nb.ValueChanged += (_, _) => { v.Integer = double.IsNaN(nb.Value) ? null : (long)Math.Round(nb.Value); ctx.Changed(); };
                return nb;
            }
            case "decimal":
            {
                // locale-aware input; written with a dot (spec 9)
                var nb = new NumberBox { Value = v.Decimal ?? double.NaN, MinHeight = Ui.Target };
                nb.ValueChanged += (_, _) => { v.Decimal = double.IsNaN(nb.Value) ? null : nb.Value; ctx.Changed(); };
                return nb;
            }
            case "boolean":
            {
                var t = new ToggleSwitch { IsOn = v.Flag, OnContent = s["winYes"], OffContent = s["winNo"] };
                t.Toggled += (_, _) => { v.Flag = t.IsOn; ctx.Changed(); };
                return t;
            }
            case "date":
            {
                var dp = new CalendarDatePicker { Date = v.Seconds is { } sec ? DateTimeOffset.FromUnixTimeSeconds(sec).ToLocalTime() : null, MinHeight = Ui.Target };
                dp.DateChanged += (sender_, args) =>
                {
                    v.Seconds = args.NewDate is { } d ? new DateTimeOffset(d.Date, TimeSpan.Zero).ToUnixTimeSeconds() : null;
                    ctx.Changed();
                };
                return dp;
            }
            case "dateTime":
            {
                // device time zone, shown (spec 9)
                var local = v.Seconds is { } sec ? DateTimeOffset.FromUnixTimeSeconds(sec).ToLocalTime() : (DateTimeOffset?)null;
                var dp = new CalendarDatePicker { Date = local, MinHeight = Ui.Target };
                var tp = new TimePicker { SelectedTime = local?.TimeOfDay, MinHeight = Ui.Target };
                var zone = Ui.Text(TimeZoneInfo.Local.DisplayName, "footnote");
                void Update()
                {
                    if (dp.Date is not { } d) { v.Seconds = null; ctx.Changed(); return; }
                    var time = tp.SelectedTime ?? TimeSpan.Zero;
                    var dt = new DateTime(d.Year, d.Month, d.Day, time.Hours, time.Minutes, 0, DateTimeKind.Local);
                    v.Seconds = new DateTimeOffset(dt).ToUnixTimeSeconds();
                    ctx.Changed();
                }
                dp.DateChanged += (_, _) => Update();
                tp.SelectedTimeChanged += (_, _) => Update();
                AutomationProperties.SetName(tp, field.Name);
                return Ui.Row(8, dp, tp, zone);
            }
            case "time":
            {
                var tp = new TimePicker { SelectedTime = v.Seconds is { } sec ? TimeSpan.FromSeconds(sec) : null, MinHeight = Ui.Target };
                tp.SelectedTimeChanged += (_, _) => { v.Seconds = tp.SelectedTime is { } t ? (long)t.TotalSeconds : null; ctx.Changed(); };
                return tp;
            }
            case "url":
            {
                var url = new TextBox { Header = "URL", Text = v.Text ?? "", InputScope = Scope(Microsoft.UI.Xaml.Input.InputScopeNameValue.Url), MinHeight = Ui.Target };
                var text = new TextBox { Header = s["editorLinkLabel"], Text = v.Label ?? "", MinHeight = Ui.Target };
                url.TextChanged += (_, _) => { v.Text = url.Text; ctx.Changed(); };
                text.TextChanged += (_, _) => { v.Label = text.Text; ctx.Changed(); };
                return Ui.Column(8, url, text);
            }
            case "selection":
            {
                var panel = new StackPanel { Spacing = 4 };
                foreach (var option in field.Options)
                {
                    var cb = new CheckBox { Content = option.Name, IsChecked = v.List.Contains(option.Name), MinHeight = 32 };
                    cb.Checked += (_, _) => { if (!v.List.Contains(option.Name)) v.List.Add(option.Name); ctx.Changed(); };
                    cb.Unchecked += (_, _) => { v.List.Remove(option.Name); ctx.Changed(); };
                    panel.Children.Add(cb);
                }
                if (field.Options.Count == 0)
                {
                    // the class contract has no options (gap G6): the names as text
                    var box = new TextBox { Text = string.Join("|", v.List), PlaceholderText = "Red|Blue" };
                    box.TextChanged += (_, _) => { v.List = box.Text.Split('|', StringSplitOptions.RemoveEmptyEntries).Select(x => x.Trim()).ToList(); ctx.Changed(); };
                    panel.Children.Add(box);
                }
                return panel;
            }
            case "relation":
            case "relations":
                return RelationEditor(v, ctx, multiple: v.Kind == "relations");
            case "keywords":
            {
                var box = new TextBox { Text = string.Join(", ", v.List), PlaceholderText = "a, b, c", MinHeight = Ui.Target };
                box.TextChanged += (_, _) => { v.List = box.Text.Split(',').Select(k => k.Trim()).Where(k => k.Length > 0).ToList(); ctx.Changed(); };
                return box;
            }
            case "file":
                return FileEditor(field, v, ctx);
            case "country":
            {
                var box = new TextBox { Text = string.Join(",", v.List), PlaceholderText = "NO,DE", CharacterCasing = CharacterCasing.Upper, MinHeight = Ui.Target };
                box.TextChanged += (_, _) => { v.List = box.Text.Split(',').Select(k => k.Trim().ToUpperInvariant()).Where(k => k.Length == 2).ToList(); ctx.Changed(); };
                return box;
            }
            case "author":
                return RowsEditor(v, ctx, new[] { s["winName"], s["winEmail"] }, 2);
            case "matrix":
                return RowsEditor(v, ctx, v.List.Count > 0 ? v.List.ToArray() : new[] { "1", "2" }, Math.Max(1, v.List.Count));
            case "geo":
            {
                var lat = new NumberBox { Header = s["winLatitude"], Value = v.Latitude ?? double.NaN, Minimum = -90, Maximum = 90 };
                var lon = new NumberBox { Header = s["winLongitude"], Value = v.Longitude ?? double.NaN, Minimum = -180, Maximum = 180 };
                var addr = new TextBox { Header = s["winAddress"], Text = v.Text ?? "" };
                lat.ValueChanged += (_, _) => { v.Latitude = double.IsNaN(lat.Value) ? null : lat.Value; ctx.Changed(); };
                lon.ValueChanged += (_, _) => { v.Longitude = double.IsNaN(lon.Value) ? null : lon.Value; ctx.Changed(); };
                addr.TextChanged += (_, _) => { v.Text = addr.Text; ctx.Changed(); };
                return Ui.Column(8, Ui.Row(8, lat, lon), addr);
            }
            case "price":
            {
                var amount = new NumberBox { Header = s["winAmount"], Value = v.Decimal ?? double.NaN };
                var vat = new NumberBox { Header = s["winVatType"], Value = v.Integer ?? double.NaN };
                var incl = new CheckBox { Content = s["winVatIncluded"], IsChecked = v.Flag };
                amount.ValueChanged += (_, _) => { v.Decimal = double.IsNaN(amount.Value) ? null : amount.Value; ctx.Changed(); };
                vat.ValueChanged += (_, _) => { v.Integer = double.IsNaN(vat.Value) ? null : (long)vat.Value; ctx.Changed(); };
                incl.Checked += (_, _) => { v.Flag = true; ctx.Changed(); };
                incl.Unchecked += (_, _) => { v.Flag = false; ctx.Changed(); };
                return Ui.Row(8, amount, vat, incl);
            }
            default:
            {
                // Generic editor (spec 9): the stored value read-only and the website's edit page
                var panel = Ui.Column(6, Ui.Text(string.IsNullOrEmpty(v.Text) ? "–" : v.Text!, "body", "textSecondary", selectable: true), Ui.Text(s["editorGenericField"], "footnote"));
                if (ctx.ContentId is { } id && ctx.Site.Site.WebUrl($"content/edit/{id}") is { } edit)
                    panel.Children.Add(Ui.Link(s["editorEditOnWebsite"], edit));
                return panel;
            }
        }
    }

    static Microsoft.UI.Xaml.Input.InputScope Scope(Microsoft.UI.Xaml.Input.InputScopeNameValue value)
    {
        var scope = new Microsoft.UI.Xaml.Input.InputScope();
        scope.Names.Add(new Microsoft.UI.Xaml.Input.InputScopeName(value));
        return scope;
    }

    /// <summary>ezxmltext: the markup editor with the toolbar of spec 9 and paste that keeps only text.</summary>
    static FrameworkElement RichTextEditor(EditorValue v, Context ctx)
    {
        var s = App.Services.S;
        var box = new TextBox
        {
            Text = v.Text ?? "",
            AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap,
            MinHeight = 200,
            FontFamily = new FontFamily("Cascadia Code, Consolas, Segoe UI"),
            IsSpellCheckEnabled = true,
        };
        box.TextChanged += (_, _) => { v.Text = box.Text.Replace("\r", "\n"); ctx.Changed(); };
        void Apply(string action)
        {
            var (text, start, length) = RichTextMarkup.Apply(box.Text.Replace("\r", "\n"), box.SelectionStart, box.SelectionLength, action);
            box.Text = text;
            box.Focus(FocusState.Programmatic);
            box.Select(Math.Min(start, box.Text.Length), Math.Min(length, Math.Max(0, box.Text.Length - start)));
        }
        var bar = Ui.Row(4,
            Ui.IconButton("bold", s["editorRichBold"], () => Apply("bold")),
            Ui.IconButton("italic", s["editorRichItalic"], () => Apply("italic")),
            Ui.IconButton("heading", s["editorRichHeading"], () => Apply("heading")),
            Ui.IconButton("listBulleted", s["editorRichList"], () => Apply("bullet")),
            Ui.IconButton("listNumbered", s["editorRichNumbered"], () => Apply("numbered")),
            Ui.IconButton("quote", s["editorRichQuote"], () => Apply("quote")),
            Ui.IconButton("link", s["editorRichLink"], () => Apply("link")));
        var bold = new Microsoft.UI.Xaml.Input.KeyboardAccelerator { Key = global::Windows.System.VirtualKey.B, Modifiers = global::Windows.System.VirtualKeyModifiers.Control };
        bold.Invoked += (_, e) => { Apply("bold"); e.Handled = true; };
        var italic = new Microsoft.UI.Xaml.Input.KeyboardAccelerator { Key = global::Windows.System.VirtualKey.I, Modifiers = global::Windows.System.VirtualKeyModifiers.Control };
        italic.Invoked += (_, e) => { Apply("italic"); e.Handled = true; };
        box.KeyboardAccelerators.Add(bold);
        box.KeyboardAccelerators.Add(italic);
        AutomationProperties.SetName(bar, s["winFormatting"]);
        return Ui.Column(6, bar, box, Ui.Text(s["editorRichHelp"], "footnote"));
    }

    static FrameworkElement RelationEditor(EditorValue v, Context ctx, bool multiple)
    {
        var s = App.Services.S;
        var panel = new StackPanel { Spacing = 6 };
        var names = new Dictionary<int, string>();
        void Render()
        {
            panel.Children.Clear();
            for (var i = 0; i < v.Ids.Count; i++)
            {
                var id = v.Ids[i];
                var index = i;
                var row = Ui.Row(4, Ui.Icon("file"), Ui.Text(names.TryGetValue(id, out var n) ? n : $"#{id}", "body"));
                if (multiple && index > 0)
                    row.Children.Add(Ui.IconButton("up", s["winMoveUp"], () => { (v.Ids[index - 1], v.Ids[index]) = (v.Ids[index], v.Ids[index - 1]); ctx.Changed(); Render(); }));
                if (multiple && index < v.Ids.Count - 1)
                    row.Children.Add(Ui.IconButton("down", s["winMoveDown"], () => { (v.Ids[index + 1], v.Ids[index]) = (v.Ids[index], v.Ids[index + 1]); ctx.Changed(); Render(); }));
                row.Children.Add(Ui.IconButton("close", s["actionRemove"], () => { v.Ids.RemoveAt(index); ctx.Changed(); Render(); }));
                panel.Children.Add(row);
            }
            panel.Children.Add(Ui.Button(s["editorPickContent"], "create", async () =>
            {
                if (await Pickers.PickLocationAsync(ctx.Root, ctx.Site, null, contentMode: true) is { } picked)
                {
                    names[picked.ContentId] = picked.Name;
                    if (!multiple) v.Ids.Clear();
                    if (!v.Ids.Contains(picked.ContentId)) v.Ids.Add(picked.ContentId);
                    ctx.Changed();
                    Render();
                }
            }));
        }
        Render();
        // names of what is stored, from the content API (on the UI thread: awaits come back here)
        async void LoadNames()
        {
            foreach (var id in v.Ids.ToList())
            {
                try { names[id] = (await ctx.Site.Api.GetContentAsync(id)).Value.Name; } catch (Exception) { }
            }
            Render();
        }
        LoadNames();
        return panel;
    }

    /// <summary>ezimage / ezbinaryfile / ezmedia: pick a file, preview, alt text (required unless decorative, spec 12), remove.</summary>
    static FrameworkElement FileEditor(ClassField field, EditorValue v, Context ctx)
    {
        var s = App.Services.S;
        var isImage = field.Datatype == "ezimage";
        var panel = new StackPanel { Spacing = 8 };
        var preview = new Image { MaxHeight = 200, HorizontalAlignment = HorizontalAlignment.Left, Stretch = Stretch.Uniform };
        var name = Ui.Text(v.Upload?.FileName ?? (v.Label is { Length: > 0 } stored ? Path.GetFileName(stored) : "–"), "body");
        var alt = new TextBox { Header = s["editorAltText"], Text = v.Text ?? "", Visibility = isImage ? Visibility.Visible : Visibility.Collapsed };
        var decorative = new CheckBox { Content = s["editorDecorative"], Visibility = isImage && !App.Services.Config.Features.RequireAltText ? Visibility.Collapsed : (isImage ? Visibility.Visible : Visibility.Collapsed) };
        alt.TextChanged += (_, _) => { v.Text = alt.Text; ctx.Changed(); };
        decorative.Checked += (_, _) => { alt.IsEnabled = false; v.Text = ""; ctx.Changed(); };
        decorative.Unchecked += (_, _) => { alt.IsEnabled = true; v.Text = alt.Text; ctx.Changed(); };
        if (v.Label is { Length: > 0 } url && isImage) ImageLoader.Load(preview, ctx.Site, url);
        AutomationProperties.SetName(preview, v.Text is { Length: > 0 } a ? a : field.Name);
        panel.Children.Add(preview);
        panel.Children.Add(name);
        panel.Children.Add(Ui.Row(8,
            Ui.Button(isImage ? s["editorPickImage"] : s["editorPickFile"], isImage ? "image" : "file", async () =>
            {
                var files = await Platform.PickFilesAsync(ctx.Window, false, isImage ? Platform.ImageExtensions : Array.Empty<string>());
                if (files.Count == 0) return;
                var file = files[0];
                var dir = Path.Combine(Platform.DataDirectory, "uploads");
                Directory.CreateDirectory(dir);
                var local = Path.Combine(dir, Guid.NewGuid().ToString("N") + Path.GetExtension(file.Name));
                await using (var src = await file.OpenStreamForReadAsync())
                await using (var dst = File.Create(local))
                    await src.CopyToAsync(dst);
                v.Upload = new PendingUpload(file.Name, Platform.MimeType(file.Name), local);
                name.Text = file.Name;
                if (isImage) ImageLoader.LoadFile(preview, local);
                ctx.Changed();
            }),
            Ui.Button(s["editorRemoveFile"], "discard", () =>
            {
                v.Upload = null;
                name.Text = "–";
                preview.Source = null;
                ctx.Changed();
            })));
        panel.Children.Add(alt);
        panel.Children.Add(decorative);
        return panel;
    }

    /// <summary>ezauthor (name, email) and ezmatrix (the columns): rows of cells, add and remove.</summary>
    static FrameworkElement RowsEditor(EditorValue v, Context ctx, string[] headers, int columns)
    {
        var s = App.Services.S;
        var panel = new StackPanel { Spacing = 6 };
        void Render()
        {
            panel.Children.Clear();
            for (var r = 0; r < v.Rows.Count; r++)
            {
                var row = v.Rows[r];
                while (row.Count < columns) row.Add("");
                var line = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
                for (var c = 0; c < columns; c++)
                {
                    var col = c;
                    var box = new TextBox { Text = row[col], PlaceholderText = headers.ElementAtOrDefault(col) ?? "", Width = 200 };
                    AutomationProperties.SetName(box, headers.ElementAtOrDefault(col) ?? $"{col + 1}");
                    box.TextChanged += (_, _) => { row[col] = box.Text; ctx.Changed(); };
                    line.Children.Add(box);
                }
                var index = r;
                line.Children.Add(Ui.IconButton("close", s["actionRemove"], () => { v.Rows.RemoveAt(index); ctx.Changed(); Render(); }));
                panel.Children.Add(line);
            }
            panel.Children.Add(Ui.Button(s["editorAddRow"], "add", () => { v.Rows.Add(Enumerable.Repeat("", columns).ToList()); ctx.Changed(); Render(); }));
        }
        Render();
        return panel;
    }
}

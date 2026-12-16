// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Net;
using Exponential.Windows.Icons;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;

namespace Exponential.Windows.UI;

/// <summary>
/// Building blocks of every screen, so labels, headings, focus, target sizes and token colors are the same
/// everywhere (spec sections 11 and 12). Screens are built in code from these.
/// </summary>
public static class Ui
{
    /// <summary>The in-app text size override, 0.85 to 2.0, on top of the system text scaling (spec S1).</summary>
    public static double TextScale { get; set; } = 1.0;

    /// <summary>Minimum height of interactive targets (spec 12: 48 for "others"; Fluent's 32 is raised).</summary>
    public const double Target = 44;

    /// <summary>Spec 11 type scale on the Fluent ramp: name -> (size, line height, semibold).</summary>
    static readonly Dictionary<string, (double Size, double Line, bool Strong)> TypeRamp = new()
    {
        ["display"] = (34, 41, true),
        ["title1"] = (28, 34, true),
        ["title2"] = (22, 28, true),
        ["title3"] = (20, 25, true),
        ["headline"] = (16, 22, true),
        ["body"] = (14, 20, false),
        ["bodyStrong"] = (14, 20, true),
        ["reading"] = (16, 26, false),
        ["callout"] = (14, 20, false),
        ["subhead"] = (13, 18, false),
        ["footnote"] = (12, 16, false),
        ["caption"] = (12, 16, false),
        ["mono"] = (13, 20, false),
    };

    public static double Size(string style) => (TypeRamp.TryGetValue(style, out var t) ? t.Size : 14) * TextScale;

    public static Brush Brush(string token) => (Brush)Application.Current.Resources["Exp" + char.ToUpperInvariant(token[0]) + token[1..] + "Brush"];

    public static double Space(string token) => App.Services.Tokens.Space.TryGetValue(token, out var v) ? v : 8;

    public static CornerRadius Radius(string token = "md") => new(App.Services.Tokens.Radius.TryGetValue(token, out var v) ? v : 10);

    public static TextBlock Text(string text, string style = "body", string? brush = null, bool wrap = true, bool selectable = false)
    {
        var (size, line, strong) = TypeRamp.TryGetValue(style, out var t) ? t : TypeRamp["body"];
        var tb = new TextBlock
        {
            Text = text,
            FontSize = size * TextScale,
            LineHeight = line * TextScale,
            LineStackingStrategy = LineStackingStrategy.MaxHeight,
            TextWrapping = wrap ? TextWrapping.WrapWholeWords : TextWrapping.NoWrap,
            TextTrimming = wrap ? TextTrimming.None : TextTrimming.CharacterEllipsis,
            IsTextSelectionEnabled = selectable,
            Foreground = Brush(brush ?? (style is "footnote" or "caption" or "subhead" ? "textSecondary" : "textPrimary")),
        };
        if (strong) tb.FontWeight = FontWeights.SemiBold;
        if (style == "mono") tb.FontFamily = new FontFamily("Cascadia Code, Consolas, Courier New");
        return tb;
    }

    /// <summary>A heading, announced as one (spec 12: headings marked).</summary>
    public static TextBlock Heading(string text, int level = 1)
    {
        var tb = Text(text, level switch { 1 => "title1", 2 => "title2", 3 => "title3", _ => "headline" });
        AutomationProperties.SetHeadingLevel(tb, level switch
        {
            1 => AutomationHeadingLevel.Level1,
            2 => AutomationHeadingLevel.Level2,
            3 => AutomationHeadingLevel.Level3,
            4 => AutomationHeadingLevel.Level4,
            5 => AutomationHeadingLevel.Level5,
            _ => AutomationHeadingLevel.Level6,
        });
        return tb;
    }

    /// <summary>A Lucide glyph (spec 11 icons), decorative for assistive technology unless named.</summary>
    public static FontIcon Icon(string semantic, double size = 16, string? name = null, string? brush = null)
    {
        var icon = new FontIcon
        {
            FontFamily = (FontFamily)Application.Current.Resources["LucideFont"],
            Glyph = LucideGlyphs.BySemanticName.TryGetValue(semantic, out var g) ? g : LucideGlyphs.Info,
            FontSize = size,
        };
        if (brush is not null) icon.Foreground = Brush(brush);
        if (name is null) AutomationProperties.SetAccessibilityView(icon, AccessibilityView.Raw);
        else AutomationProperties.SetName(icon, name);
        return icon;
    }

    public static StackPanel Row(double spacing = 8, params UIElement[] children)
    {
        var p = new StackPanel { Orientation = Orientation.Horizontal, Spacing = spacing, VerticalAlignment = VerticalAlignment.Center };
        foreach (var c in children) p.Children.Add(c);
        return p;
    }

    public static StackPanel Column(double spacing = 12, params UIElement[] children)
    {
        var p = new StackPanel { Orientation = Orientation.Vertical, Spacing = spacing };
        foreach (var c in children) p.Children.Add(c);
        return p;
    }

    static UIElement Label(string label, string? icon)
    {
        if (icon is null) return new TextBlock { Text = label, FontSize = 14 * TextScale, TextWrapping = TextWrapping.NoWrap };
        return Row(8, Icon(icon), new TextBlock { Text = label, FontSize = 14 * TextScale, VerticalAlignment = VerticalAlignment.Center });
    }

    public static Button Button(string label, string? icon, Action onClick, bool accent = false, string? automationId = null)
    {
        var b = new Button { Content = Label(label, icon), MinHeight = Target, Padding = new Thickness(14, 6, 14, 6) };
        if (accent) b.Style = (Style)Application.Current.Resources["AccentButtonStyle"];
        AutomationProperties.SetName(b, label);
        if (automationId is not null) AutomationProperties.SetAutomationId(b, automationId);
        b.Click += (_, _) => onClick();
        return b;
    }

    /// <summary>An icon-only button with its name for screen readers and a tooltip.</summary>
    public static Button IconButton(string icon, string label, Action onClick, string? automationId = null)
    {
        var b = new Button { Content = Icon(icon, 16), MinWidth = Target, MinHeight = Target, Padding = new Thickness(8) };
        AutomationProperties.SetName(b, label);
        ToolTipService.SetToolTip(b, label);
        if (automationId is not null) AutomationProperties.SetAutomationId(b, automationId);
        b.Click += (_, _) => onClick();
        return b;
    }

    public static AppBarButton BarButton(string icon, string label, Action onClick, string? automationId = null)
    {
        var b = new AppBarButton { Icon = Icon(icon), Label = label };
        AutomationProperties.SetName(b, label);
        ToolTipService.SetToolTip(b, label);
        if (automationId is not null) AutomationProperties.SetAutomationId(b, automationId);
        b.Click += (_, _) => onClick();
        return b;
    }

    public static HyperlinkButton Link(string label, Uri url)
    {
        var l = new HyperlinkButton { Content = label, NavigateUri = url, Padding = new Thickness(0, 4, 0, 4), MinHeight = 32 };
        AutomationProperties.SetName(l, label);
        ToolTipService.SetToolTip(l, App.Services.S["aboutOpenLink"]);
        return l;
    }

    /// <summary>A raised surface; clickable cards are buttons, so they take focus and announce as buttons.</summary>
    public static FrameworkElement Card(UIElement content, Action? onClick = null, string? name = null)
    {
        if (onClick is null)
        {
            return new Border
            {
                Child = content,
                Padding = new Thickness(16),
                CornerRadius = Radius("md"),
                Background = Brush("surfaceRaised"),
                BorderBrush = Brush("border"),
                BorderThickness = new Thickness(1),
            };
        }
        var b = new Button
        {
            Content = content,
            Padding = new Thickness(16),
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Stretch,
            VerticalContentAlignment = VerticalAlignment.Stretch,
            CornerRadius = Radius("md"),
            MinHeight = 48,
        };
        if (name is not null) AutomationProperties.SetName(b, name);
        b.Click += (_, _) => onClick();
        return b;
    }

    public static FrameworkElement Loading(string? text = null)
    {
        var ring = new ProgressRing { IsActive = true, Width = 32, Height = 32 };
        AutomationProperties.SetName(ring, text ?? App.Services.S["winLoading"]);
        var p = Column(12, ring);
        p.HorizontalAlignment = HorizontalAlignment.Center;
        p.Margin = new Thickness(0, 48, 0, 48);
        if (text is not null) p.Children.Add(Text(text, "subhead"));
        return p;
    }

    public static FrameworkElement Empty(string text, string icon = "info")
    {
        var p = Column(12, Icon(icon, 32, brush: "textSecondary"), Text(text, "body", "textSecondary"));
        p.HorizontalAlignment = HorizontalAlignment.Center;
        p.Margin = new Thickness(24, 48, 24, 48);
        foreach (var c in p.Children.OfType<FrameworkElement>()) c.HorizontalAlignment = HorizontalAlignment.Center;
        return p;
    }

    /// <summary>The message of an error (spec 15), in the user's language.</summary>
    public static string Message(Exception error)
    {
        var e = AppException.From(error);
        var s = App.Services.S;
        return e.Kind switch
        {
            AppErrorKind.RateLimited => s.Get("errorRateLimited", ("seconds", e.RetryAfterSeconds ?? 30)),
            AppErrorKind.Server => s.Get("errorServer", ("id", e.RequestId ?? "–")),
            AppErrorKind.BadInput when !string.IsNullOrEmpty(e.Detail) => e.Detail!,
            AppErrorKind.Conflict when !string.IsNullOrEmpty(e.Detail) => s["errorConflict"],
            _ => s[e.MessageKey],
        };
    }

    public static InfoBar Error(Exception error, Action? retry = null)
    {
        var e = AppException.From(error);
        var bar = new InfoBar
        {
            Severity = InfoBarSeverity.Error,
            IsOpen = true,
            IsClosable = false,
            Message = Message(error),
        };
        AutomationProperties.SetLiveSetting(bar, AutomationLiveSetting.Assertive);
        if (retry is not null && (e.IsRetryable || e.Kind is AppErrorKind.InvalidResponse or AppErrorKind.Unauthorized))
            bar.ActionButton = new Button { Content = App.Services.S["actionRetry"], Command = new RelayCommand(retry) };
        else if (e.RequestId is { } id)
            bar.ActionButton = new Button { Content = App.Services.S["winCopyRequestId"], Command = new RelayCommand(() => Services.Platform.CopyText(id)) };
        return bar;
    }

    /// <summary>A screen whose feature set is off explains which setting switches it on (spec section 15).</summary>
    public static InfoBar FeatureOff(string set)
    {
        var s = App.Services.S;
        return new InfoBar
        {
            Severity = InfoBarSeverity.Informational,
            IsOpen = true,
            IsClosable = false,
            Title = s["featureOffTitle"],
            Message = s.Get("featureOffBody", ("setting", $"EnabledSetList[]={set}")),
        };
    }

    public static InfoBar Banner(string message, InfoBarSeverity severity = InfoBarSeverity.Warning)
        => new() { Severity = severity, IsOpen = true, IsClosable = false, Message = message };

    /// <summary>The age stamp of a cached answer older than 5 minutes (spec section 8).</summary>
    public static string Ago(DateTimeOffset at)
    {
        var age = DateTimeOffset.UtcNow - at;
        var s = App.Services.S;
        var text = age.TotalMinutes < 60 ? s.Get("winMinutesAgo", ("n", (int)age.TotalMinutes))
            : age.TotalHours < 24 ? s.Get("winHoursAgo", ("n", (int)age.TotalHours))
            : at.ToLocalTime().ToString("g", s.Culture);
        return s.Get("updatedAgo", ("time", text));
    }

    public static string Date(DateTimeOffset? d) => d is { } v ? v.ToLocalTime().ToString("d", App.Services.S.Culture) : "";

    public static string When(DateTimeOffset? d) => d is { } v ? v.ToLocalTime().ToString("g", App.Services.S.Culture) : "";

    public static string Bytes(long bytes)
    {
        var c = App.Services.S.Culture;
        return bytes switch
        {
            < 1024 => $"{bytes} B",
            < 1024 * 1024 => (bytes / 1024.0).ToString("0", c) + " KB",
            < 1024L * 1024 * 1024 => (bytes / 1024.0 / 1024).ToString("0.0", c) + " MB",
            _ => (bytes / 1024.0 / 1024 / 1024).ToString("0.00", c) + " GB",
        };
    }

    /// <summary>Tells screen readers about something that happened (toasts, upload progress; spec 12 live regions).</summary>
    public static void Announce(UIElement anchor, string text)
    {
        var peer = FrameworkElementAutomationPeer.FromElement(anchor) ?? FrameworkElementAutomationPeer.CreatePeerForElement(anchor);
        peer?.RaiseNotificationEvent(AutomationNotificationKind.Other, AutomationNotificationProcessing.ImportantMostRecent, text, "exp-announce");
    }

    /// <summary>A confirmation dialog; true when confirmed.</summary>
    public static async Task<bool> ConfirmAsync(XamlRoot root, string title, string body, string confirm, bool destructive = false)
    {
        var d = new ContentDialog
        {
            XamlRoot = root,
            Title = title,
            Content = Text(body),
            PrimaryButtonText = confirm,
            CloseButtonText = App.Services.S["actionCancel"],
            DefaultButton = destructive ? ContentDialogButton.Close : ContentDialogButton.Primary,
        };
        return await d.ShowAsync() == ContentDialogResult.Primary;
    }

    /// <summary>A dialog asking for one line of text; null when cancelled.</summary>
    public static async Task<string?> PromptAsync(XamlRoot root, string title, string label, string confirm, string initial = "", bool multiline = false)
    {
        var box = new TextBox { Header = label, Text = initial, AcceptsReturn = multiline, TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap, MinHeight = multiline ? 96 : Target };
        var d = new ContentDialog
        {
            XamlRoot = root,
            Title = title,
            Content = box,
            PrimaryButtonText = confirm,
            CloseButtonText = App.Services.S["actionCancel"],
            DefaultButton = ContentDialogButton.Primary,
        };
        return await d.ShowAsync() == ContentDialogResult.Primary ? box.Text : null;
    }

    /// <summary>A labelled pair for detail lists (A4 profile, A6 system).</summary>
    public static FrameworkElement Pair(string label, string value)
    {
        var g = new Grid { ColumnSpacing = 16 };
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(200) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var l = Text(label, "subhead");
        var v = Text(value, "body", selectable: true);
        Grid.SetColumn(v, 1);
        g.Children.Add(l);
        g.Children.Add(v);
        AutomationProperties.SetName(v, $"{label}: {value}");
        return g;
    }
}

/// <summary>A minimal ICommand for InfoBar action buttons.</summary>
public sealed class RelayCommand(Action run) : System.Windows.Input.ICommand
{
#pragma warning disable CS0067
    public event EventHandler? CanExecuteChanged;
#pragma warning restore CS0067
    public bool CanExecute(object? parameter) => true;
    public void Execute(object? parameter) => run();
}

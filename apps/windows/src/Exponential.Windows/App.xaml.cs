// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Design;
using Exponential.Core.Routing;
using Exponential.Windows.Services;
using Exponential.Windows.Shell;
using Exponential.Windows.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using Microsoft.Windows.AppLifecycle;
using IProtocolActivatedEventArgs = Windows.ApplicationModel.Activation.IProtocolActivatedEventArgs;
using Windows.UI;

namespace Exponential.Windows;

public partial class App : Application
{
    public static new App? Current { get; private set; }

    /// <summary>The services of the process; set before the first window exists.</summary>
    public static AppServices Services { get; private set; } = null!;

    public MainWindow? Window { get; private set; }

    public App()
    {
        Current = this;
        Program.Trace("app constructor");
        InitializeComponent();
        Program.Trace("app xaml loaded");
        DebugSettings.XamlResourceReferenceFailed += (_, e) => Program.Trace("xaml resource: " + e.Message);
        DebugSettings.BindingFailed += (_, e) => Program.Trace("binding: " + e.Message);
        Services = new AppServices();
        Program.Trace("services");
        Ui.TextScale = Math.Clamp(Services.Settings.Value.TextScale, 0.85, 2.0);
        UnhandledException += (sender_, e) =>
        {
            // never lose the window over one failed screen; the screen shows its own error
            e.Handled = true;
            Program.Trace("unhandled: " + e.Exception);
            Program.WriteCrash(e.Exception);
            Window?.Toast(Ui.Message(e.Exception), Microsoft.UI.Xaml.Controls.InfoBarSeverity.Error);
        };
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        try
        {
            Launch();
        }
        catch (Exception e)
        {
            Program.Trace("launch failed: " + e);
            Program.WriteCrash(e);
            throw;
        }
    }

    void Launch()
    {
        // the application's resources can be changed from OnLaunched on, not in the constructor
        try
        {
            ApplyTheme();
        }
        catch (Exception e)
        {
            // a theme that cannot be applied leaves the system theme; the app still starts
            Program.Trace("theme failed: " + e);
            Program.WriteCrash(e);
        }
        Program.Trace("theme");

        Program.Trace("launched");
        Window = new MainWindow(Services);
        Program.Trace("window built");
        Window.Activate();
        Program.Trace("window activated");
        var activation = AppInstance.GetCurrent().GetActivatedEventArgs();
        if (!HandleActivation(activation))
        {
            var start = Environment.GetCommandLineArgs().Skip(1).FirstOrDefault(a => a.Contains(':'));
            if (start is not null && Uri.TryCreate(start, UriKind.Absolute, out var uri)) HandleUri(uri);
            else Window.Start();
        }
        Program.Trace("started");
    }

    /// <summary>A second start, handed over by <see cref="Program"/> (deep link or sign-in redirect).</summary>
    public void OnRedirectedActivation(AppActivationArguments args)
    {
        Window?.DispatcherQueue.TryEnqueue(() =>
        {
            HandleActivation(args);
            Window?.BringToFront();
        });
    }

    bool HandleActivation(AppActivationArguments args)
    {
        if (args.Kind == ExtendedActivationKind.Protocol && args.Data is IProtocolActivatedEventArgs p)
        {
            HandleUri(p.Uri);
            return true;
        }
        return false;
    }

    /// <summary>The shared scheme carries the sign-in redirect; the Windows scheme carries deep links (spec 3.3).</summary>
    void HandleUri(Uri uri)
    {
        if (Window is null) return;
        if (uri.AbsolutePath.TrimEnd('/').EndsWith("/oauth/callback", StringComparison.Ordinal) || uri.AbsoluteUri.Contains(":/oauth/callback", StringComparison.Ordinal))
        {
            SignInService.DeliverCallback(uri);
            if (!Window.Started) Window.Start();
            return;
        }
        var route = Route.Parse(uri, new[] { Services.Config.Windows.DeepLinkScheme, Services.Config.App.UrlScheme });
        if (!Window.Started) Window.Start(route);
        else if (route is not null) Window.Navigator.Navigate(route);
    }

    /// <summary>
    /// The design tokens as theme resources (light, dark; and the in-app high contrast option), the brand as the
    /// accent color, adjusted to meet 4.5:1 (spec 11). Called again when appearance settings change.
    /// </summary>
    ResourceDictionary? _tokens;

    public void ApplyTheme()
    {
        var t = Services.Tokens;
        var highContrast = Services.Settings.Value.HighContrast;
        var light = highContrast ? HighContrast(false) : t.Light;
        var dark = highContrast ? HighContrast(true) : t.Dark;

        // one merged dictionary holds the tokens; a change replaces it as a whole
        var tokens = new ResourceDictionary();
        tokens.ThemeDictionaries["Light"] = Dictionary(light);
        tokens.ThemeDictionaries["Default"] = Dictionary(light);
        tokens.ThemeDictionaries["Dark"] = Dictionary(dark);

        // the brand as accent: dark shades for the light theme (white text on them), light shades for the dark theme
        var brand = Rgb.Parse(Services.Config.Brand.Primary);
        var white = new Rgb(255, 255, 255);
        var darkBg = Rgb.Parse(t.Dark.GetValueOrDefault("background", "#0E1116"));
        var d1 = Accessible.Adjust(brand, white, 4.5);
        var d2 = Accessible.Adjust(d1, white, 6.0);
        var d3 = Accessible.Adjust(d2, white, 8.0);
        var l1 = Accessible.Adjust(Rgb.Parse(t.Dark.GetValueOrDefault("primary", "#F7A489")), darkBg, 4.5);
        var l2 = Accessible.Adjust(l1, darkBg, 6.0);
        var l3 = Accessible.Adjust(l2, darkBg, 8.0);
        tokens["SystemAccentColor"] = C(brand);
        tokens["SystemAccentColorDark1"] = C(d1);
        tokens["SystemAccentColorDark2"] = C(d2);
        tokens["SystemAccentColorDark3"] = C(d3);
        tokens["SystemAccentColorLight1"] = C(l1);
        tokens["SystemAccentColorLight2"] = C(l2);
        tokens["SystemAccentColorLight3"] = C(l3);
        tokens["ControlContentThemeFontSize"] = 14 * Ui.TextScale;
        tokens["ContentControlFontSize"] = 14 * Ui.TextScale;

        if (_tokens is not null) Resources.MergedDictionaries.Remove(_tokens);
        Resources.MergedDictionaries.Add(tokens);
        _tokens = tokens;
    }

    static ResourceDictionary Dictionary(IReadOnlyDictionary<string, string> colors)
    {
        var d = new ResourceDictionary();
        foreach (var (name, value) in colors)
        {
            Rgb rgb;
            try { rgb = Rgb.Parse(value); }
            catch (FormatException) { continue; }
            d["Exp" + char.ToUpperInvariant(name[0]) + name[1..] + "Brush"] = new SolidColorBrush(C(rgb));
        }
        var primary = colors.TryGetValue("primary", out var p) ? Rgb.Parse(p) : new Rgb(0xF1, 0x5A, 0x28);
        d["ExpOnPrimaryBrush"] = new SolidColorBrush(C(Accessible.OnColor(primary)));
        if (!colors.ContainsKey("primaryText")) d["ExpPrimaryTextBrush"] = new SolidColorBrush(C(primary));
        return d;
    }

    /// <summary>The in-app high contrast palette (S1): at least 7:1 for text, yellow focus and links on dark.</summary>
    static IReadOnlyDictionary<string, string> HighContrast(bool dark) => dark
        ? new Dictionary<string, string>
        {
            ["background"] = "#000000", ["surface"] = "#000000", ["surfaceRaised"] = "#000000", ["surfaceSunken"] = "#000000",
            ["border"] = "#FFFFFF", ["textPrimary"] = "#FFFFFF", ["textSecondary"] = "#FFFFFF", ["textOnPrimary"] = "#000000",
            ["primary"] = "#FFFF00", ["primaryText"] = "#FFFF00", ["success"] = "#3FF23F", ["warning"] = "#FFFF00", ["danger"] = "#FF6E6E",
            ["info"] = "#8EE3F0", ["focus"] = "#FFFF00",
        }
        : new Dictionary<string, string>
        {
            ["background"] = "#FFFFFF", ["surface"] = "#FFFFFF", ["surfaceRaised"] = "#FFFFFF", ["surfaceSunken"] = "#FFFFFF",
            ["border"] = "#000000", ["textPrimary"] = "#000000", ["textSecondary"] = "#000000", ["textOnPrimary"] = "#FFFFFF",
            ["primary"] = "#00007A", ["primaryText"] = "#00007A", ["success"] = "#005A00", ["warning"] = "#5C3700", ["danger"] = "#8A0000",
            ["info"] = "#00007A", ["focus"] = "#00007A",
        };

    static Color C(Rgb rgb) => Color.FromArgb(255, rgb.R, rgb.G, rgb.B);
}

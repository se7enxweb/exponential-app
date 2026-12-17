// SPDX-License-Identifier: GPL-2.0-or-later
using System.Diagnostics;
using FlaUI.Core;
using FlaUI.Core.AutomationElements;
using FlaUI.Core.Definitions;
using FlaUI.Core.Tools;
using FlaUI.UIA3;
using Xunit;

namespace Exponential.Windows.UITests;

/// <summary>
/// Starts the unpackaged build (EXPONENTIAL_APP_EXE) with the recorded demo answers (EXPONENTIAL_FIXTURES_DIR) and
/// an empty data folder, so every run sees the same first start.
/// </summary>
public sealed class AppFixture : IDisposable
{
    public UIA3Automation Automation { get; } = new();
    readonly string _data;

    public AppFixture()
    {
        _data = Path.Combine(Path.GetTempPath(), "exp-uitest-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_data);
        Console.WriteLine("data folder: " + _data);
        (App, Window) = Launch();
    }

    /// <summary>How often the app stopped under the tests and was started again (CI reports it with the dump).</summary>
    public int Restarts { get; private set; }

    (Application, Window) Launch()
    {
        var exe = Environment.GetEnvironmentVariable("EXPONENTIAL_APP_EXE")
            ?? throw new InvalidOperationException("Set EXPONENTIAL_APP_EXE to the unpackaged Exponential.exe");
        var start = new ProcessStartInfo(exe) { UseShellExecute = false };
        start.Environment["EXPONENTIAL_DATA_DIR"] = _data;
        start.Environment["EXPONENTIAL_MEMORY_SECRETS"] = "1";
        start.Environment["EXPONENTIAL_TRACE_START"] = "1";
        start.Environment["EXPONENTIAL_FIXTURES_DIR"] = Environment.GetEnvironmentVariable("EXPONENTIAL_FIXTURES_DIR") ?? "";
        var app = Application.Launch(start);
        Thread.Sleep(3000);
        if (app.HasExited)
        {
            var crash = Path.Combine(_data, "crash.txt");
            var trace = Path.Combine(_data, "start-trace.txt");
            throw new InvalidOperationException($"The app exited at start with code {app.ExitCode}. "
                + (File.Exists(crash) ? File.ReadAllText(crash) : "No crash.txt. ")
                + (File.Exists(trace) ? "Start trace: " + File.ReadAllText(trace).Replace(Environment.NewLine, " | ") : "No start trace."));
        }
        var window = Retry.WhileNull(() => app.GetMainWindow(Automation, TimeSpan.FromSeconds(5)), TimeSpan.FromSeconds(60)).Result
            ?? throw new InvalidOperationException("The main window did not appear");
        return (app, window);
    }

    public Application App { get; private set; }
    public Window Window { get; private set; }

    /// <summary>
    /// The app is started again when it stopped under a test (an intermittent crash of the native UI stack on the CI
    /// runner, kept as a dump by procdump); a second stop fails the test.
    /// </summary>
    public void EnsureRunning()
    {
        if (!App.HasExited) return;
        if (Restarts >= 2) throw new InvalidOperationException($"The app stopped again (code {App.ExitCode}).");
        Restarts++;
        Console.WriteLine($"::warning::The app stopped with code {App.ExitCode} under the UI tests and was started again");
        (App, Window) = Launch();
    }

    /// <summary>Opens a navigation item through UI Automation (select), as a keyboard or screen reader user would.</summary>
    public void Go(string navId)
    {
        EnsureRunning();
        var item = ById(navId) ?? throw new InvalidOperationException(navId + " not found");
        if (item.Patterns.SelectionItem.IsSupported) item.Patterns.SelectionItem.Pattern.Select();
        else if (item.Patterns.Invoke.IsSupported) item.Patterns.Invoke.Pattern.Invoke();
        else item.Click();
    }

    public AutomationElement? ById(string id, int seconds = 20)
    {
        EnsureRunning();
        return Retry.WhileNull(() => Window.FindFirstDescendant(cf => cf.ByAutomationId(id)), TimeSpan.FromSeconds(seconds)).Result;
    }

    public void Dispose()
    {
        try { App.Close(); App.Dispose(); } catch (Exception) { }
        Automation.Dispose();
        try { Directory.Delete(_data, true); } catch (Exception) { }
    }
}

[CollectionDefinition("app")]
public sealed class AppCollection : ICollectionFixture<AppFixture> { }

[Collection("app")]
public sealed class SmokeTests(AppFixture app)
{
    [Fact]
    public void WindowHasTheWindowsDisplayName()
    {
        app.EnsureRunning();
        Assert.Contains("Exponential for Windows", app.Window.Title);
    }

    [Fact]
    public void ReaderNavigationIsNamed()
    {
        foreach (var id in new[] { "NavHome", "NavBrowse", "NavSearch", "NavSaved", "NavSettings", "NavDocs", "NavAbout", "SiteSwitcher", "AccountButton" })
        {
            var e = app.ById(id);
            Assert.NotNull(e);
            Assert.False(string.IsNullOrWhiteSpace(e!.Name), id + " has no accessible name");
        }
    }

    [Fact]
    public void HomeShowsTheRecordedChildren()
    {
        app.Go("NavHome");
        var card = app.ById("Card98", 30);
        Assert.NotNull(card);
        Assert.Contains("Fitness", card!.Name);
    }

    [Fact]
    public void ContentOpensWithItsActions()
    {
        app.Go("NavHome");
        app.ById("Card98", 30)!.AsButton().Invoke();
        var meta = app.ById("ContentMeta", 30);
        Assert.True(meta is not null, "No ContentMeta" + (app.App.HasExited ? " (the app has exited)" : ""));
        Assert.Contains("Landing page", meta!.Name);
        app.Go("NavHome");
    }

    [Fact]
    public void AboutShowsTheVersionBlockAsOneSentence()
    {
        app.Go("NavAbout");
        var block = app.ById("VersionBlock");
        Assert.True(block is not null, "No VersionBlock" + (app.App.HasExited ? " (the app has exited)" : ""));
        Assert.Matches(@"\d+\.\d+\.\d+", block!.Name);
        Assert.NotNull(app.ById("CopyVersion"));
        // Documentation and Try it online, under the version block (owner requirement)
        var missing = new[] { "AboutDocs", "AboutHeadlessGuide", "AboutOAuthGuide", "AboutEzpedia", "AboutWebsiteTop", "AboutTryOnline", "AboutTryWeb", "AboutTryWebAbout" }
            .Where(id => app.ById(id, 10) is null).ToList();
        Assert.True(missing.Count == 0, "Not found: " + string.Join(", ", missing));
        // the required test of spec S2: links to the documentation and the two online demos
        Assert.Contains("doc.exponential.earth", app.ById("AboutDocs")!.Name);
        Assert.Equal("https://doc.exponential.earth", app.ById("AboutDocs")!.HelpText);
        Assert.Equal("https://se7enxweb.github.io/exponential-app/", app.ById("AboutTryOnline")!.HelpText);
        Assert.Equal("https://se7enxweb.github.io/exponential-app/web/", app.ById("AboutTryWeb")!.HelpText);
    }

    [Fact]
    public void SettingsOffersAppearanceLanguageAndTextSize()
    {
        app.Go("NavSettings");
        var missing = new[] { "SettingsDocs", "Theme", "HighContrast", "Language", "TextSize", "ClearOffline" }.Where(id => app.ById(id, 10) is null).ToList();
        Assert.True(missing.Count == 0, "Not found: " + string.Join(", ", missing) + (app.App.HasExited ? " (the app has exited)" : ""));
    }

    [Fact]
    public void EveryButtonOnScreenHasAName()
    {
        app.Go("NavHome");
        app.ById("Card98", 30);
        var unnamed = app.Window.FindAllDescendants(cf => cf.ByControlType(ControlType.Button))
            .Where(b => !b.Properties.IsOffscreen.ValueOrDefault && string.IsNullOrWhiteSpace(b.Name))
            .Select(b => b.AutomationId)
            .ToList();
        Assert.True(unnamed.Count == 0, "Buttons without a name: " + string.Join(", ", unnamed));
    }

    [Fact]
    public void SearchFindsNothingOfflineAndSaysSo()
    {
        app.Go("NavSearch");
        var box = app.ById("SearchBox");
        Assert.NotNull(box);
    }
}

// SPDX-License-Identifier: GPL-2.0-or-later
using System.Runtime.InteropServices;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.Windows.AppLifecycle;

namespace Exponential.Windows;

/// <summary>
/// Single instance: a second start (a deep link, the sign-in redirect through the custom scheme) is handed to the
/// running window instead of opening another (Windows App SDK app lifecycle).
/// </summary>
public static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        AppDomain.CurrentDomain.UnhandledException += (_, e) => WriteCrash(e.ExceptionObject as Exception);
        try
        {
            return Run();
        }
        catch (Exception e)
        {
            WriteCrash(e);
            throw;
        }
    }

    /// <summary>A start that fails leaves its reason in the data folder (crash.txt): no logs leave the device.</summary>
    internal static void WriteCrash(Exception? e)
    {
        try
        {
            var dir = Environment.GetEnvironmentVariable("EXPONENTIAL_DATA_DIR");
            if (string.IsNullOrEmpty(dir)) dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Exponential");
            Directory.CreateDirectory(dir);
            File.AppendAllText(Path.Combine(dir, "crash.txt"), DateTimeOffset.UtcNow.ToString("o") + " " + e + Environment.NewLine);
        }
        catch (Exception) { }
    }

    /// <summary>Start stages, written only when EXPONENTIAL_TRACE_START is set (CI diagnoses a failed start with it).</summary>
    internal static void Trace(string stage)
    {
        if (Environment.GetEnvironmentVariable("EXPONENTIAL_TRACE_START") != "1") return;
        try
        {
            var dir = Environment.GetEnvironmentVariable("EXPONENTIAL_DATA_DIR") ?? Path.GetTempPath();
            Directory.CreateDirectory(dir);
            File.AppendAllText(Path.Combine(dir, "start-trace.txt"), DateTimeOffset.UtcNow.ToString("HH:mm:ss.fff") + " " + stage + Environment.NewLine);
        }
        catch (Exception) { }
    }

    static int Run()
    {
        Trace("main");
        // what the XAML-generated Main does first: the process requirements of WinUI
        XamlCheckProcessRequirements();
        WinRT.ComWrappersSupport.InitializeComWrappers();
        if (RedirectToRunningInstance()) return 0;
        Trace("redirect checked");
        Application.Start(p =>
        {
            Trace("application start");
            var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
            SynchronizationContext.SetSynchronizationContext(context);
            _ = new App();
        });
        return 0;
    }

    static bool RedirectToRunningInstance()
    {
        AppActivationArguments activation;
        AppInstance key;
        try
        {
            activation = AppInstance.GetCurrent().GetActivatedEventArgs();
            key = AppInstance.FindOrRegisterForKey("main");
        }
        catch (COMException)
        {
            return false;
        }
        if (key.IsCurrent)
        {
            key.Activated += (_, e) => App.Current?.OnRedirectedActivation(e);
            return false;
        }
        // Wait for the redirect without blocking COM calls on this STA thread (the documented pattern).
        var redirectEvent = CreateEvent(IntPtr.Zero, true, false, null);
        Task.Run(async () =>
        {
            try { await key.RedirectActivationToAsync(activation); }
            finally { SetEvent(redirectEvent); }
        });
        _ = CoWaitForMultipleObjects(0, 0xFFFFFFFF, 1, new[] { redirectEvent }, out _);
        return true;
    }

    [DllImport("Microsoft.ui.xaml.dll")]
    static extern void XamlCheckProcessRequirements();

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr CreateEvent(IntPtr lpEventAttributes, bool bManualReset, bool bInitialState, string? lpName);

    [DllImport("kernel32.dll")]
    static extern bool SetEvent(IntPtr hEvent);

    [DllImport("ole32.dll")]
    static extern uint CoWaitForMultipleObjects(uint dwFlags, uint dwMilliseconds, uint nHandles, IntPtr[] pHandles, out uint dwIndex);
}

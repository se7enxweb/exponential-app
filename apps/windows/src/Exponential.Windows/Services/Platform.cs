// SPDX-License-Identifier: GPL-2.0-or-later
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using Exponential.Core.Auth;
using Microsoft.UI.Xaml;
using Windows.ApplicationModel.DataTransfer;
using Windows.Networking.Connectivity;
using Windows.Security.Credentials;
using Windows.Storage;
using Windows.Storage.Pickers;

namespace Exponential.Windows.Services;

/// <summary>What differs between the packaged (MSIX) and the unpackaged (UI tests, zip) app, and Windows helpers.</summary>
public static class Platform
{
    static bool? _packaged;

    public static bool IsPackaged
    {
        get
        {
            if (_packaged is { } p) return p;
            try { _packaged = global::Windows.ApplicationModel.Package.Current is not null; }
            catch (InvalidOperationException) { _packaged = false; }
            catch (COMException) { _packaged = false; }
            return _packaged.Value;
        }
    }

    /// <summary>The app's own data folder: the package's LocalState, or %LOCALAPPDATA%\Exponential unpackaged.</summary>
    public static string DataDirectory
    {
        get
        {
            var test = Environment.GetEnvironmentVariable("EXPONENTIAL_DATA_DIR");
            if (!string.IsNullOrEmpty(test)) return test;
            if (IsPackaged) return ApplicationData.Current.LocalFolder.Path;
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Exponential");
        }
    }

    public static string AppDirectory => AppContext.BaseDirectory;

    public static IntPtr WindowHandle(Window window) => WinRT.Interop.WindowNative.GetWindowHandle(window);

    /// <summary>The system browser (spec section 6: never an embedded web view) or the app registered for a URL.</summary>
    public static async Task<bool> OpenAsync(Uri uri)
    {
        try { return await global::Windows.System.Launcher.LaunchUriAsync(uri); }
        catch (Exception) { return false; }
    }

    public static void CopyText(string text)
    {
        var package = new DataPackage();
        package.SetText(text);
        Clipboard.SetContent(package);
        Clipboard.Flush();
    }

    /// <summary>The Windows share sheet for a link (spec R3 Share: the site's own public URL).</summary>
    public static bool ShareLink(Window window, string title, Uri url)
    {
        try
        {
            var hwnd = WindowHandle(window);
            var manager = DataTransferManagerInterop.GetForWindow(hwnd);
            void Handler(DataTransferManager sender, DataRequestedEventArgs args)
            {
                args.Request.Data.Properties.Title = title;
                args.Request.Data.SetWebLink(url);
                args.Request.Data.SetText(url.AbsoluteUri);
                sender.DataRequested -= Handler;
            }
            manager.DataRequested += Handler;
            DataTransferManagerInterop.ShowShareUIForWindow(hwnd);
            return true;
        }
        catch (Exception)
        {
            return false;
        }
    }

    public static async Task<IReadOnlyList<StorageFile>> PickFilesAsync(Window window, bool multiple, params string[] extensions)
    {
        var picker = new FileOpenPicker { ViewMode = PickerViewMode.Thumbnail, SuggestedStartLocation = PickerLocationId.PicturesLibrary };
        foreach (var e in extensions.Length == 0 ? new[] { "*" } : extensions) picker.FileTypeFilter.Add(e);
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WindowHandle(window));
        if (multiple) return (await picker.PickMultipleFilesAsync())?.ToList() ?? new List<StorageFile>();
        var one = await picker.PickSingleFileAsync();
        return one is null ? Array.Empty<StorageFile>() : new[] { one };
    }

    public static readonly string[] ImageExtensions = { ".jpg", ".jpeg", ".png", ".gif", ".webp", ".bmp", ".tif", ".tiff", ".heic" };

    /// <summary>A metered connection (data saver: no images there, spec S1).</summary>
    public static bool IsMetered
    {
        get
        {
            try
            {
                var cost = NetworkInformation.GetInternetConnectionProfile()?.GetConnectionCost();
                return cost is not null && (cost.NetworkCostType is NetworkCostType.Fixed or NetworkCostType.Variable || cost.Roaming);
            }
            catch (Exception) { return false; }
        }
    }

    public static bool IsOnWifi
    {
        get
        {
            try { return NetworkInformation.GetInternetConnectionProfile()?.IsWlanConnectionProfile ?? false; }
            catch (Exception) { return false; }
        }
    }

    public static string MimeType(string fileName) => Path.GetExtension(fileName).ToLowerInvariant() switch
    {
        ".jpg" or ".jpeg" => "image/jpeg",
        ".png" => "image/png",
        ".gif" => "image/gif",
        ".webp" => "image/webp",
        ".bmp" => "image/bmp",
        ".tif" or ".tiff" => "image/tiff",
        ".heic" => "image/heic",
        ".pdf" => "application/pdf",
        ".mp4" => "video/mp4",
        ".mp3" => "audio/mpeg",
        ".zip" => "application/zip",
        ".txt" => "text/plain",
        _ => "application/octet-stream",
    };
}

/// <summary>Tokens and API keys in the Windows Credential Locker (spec section 6, "Storage"); never a file or a log.</summary>
public sealed class CredentialLockerStore(string resource) : ISecretStore
{
    readonly PasswordVault _vault = new();

    public Credential? Read(string siteId)
    {
        try
        {
            var c = _vault.Retrieve(resource, siteId);
            c.RetrievePassword();
            return Credential.Deserialize(c.Password);
        }
        catch (Exception)
        {
            return null; // not found: the vault throws
        }
    }

    public void Write(string siteId, Credential credential)
    {
        Remove(siteId);
        _vault.Add(new PasswordCredential(resource, siteId, credential.Serialize()));
    }

    public void Remove(string siteId)
    {
        try { _vault.Remove(_vault.Retrieve(resource, siteId)); }
        catch (Exception) { }
    }
}

/// <summary>
/// The fixed loopback redirect of spec G2 (e): listens on 127.0.0.1:{port} for one
/// <c>GET /oauth/callback?...</c>, answers a small page and hands the URL over. A plain socket, so it needs no URL
/// reservation and works in the packaged (full trust) and unpackaged app.
/// </summary>
public sealed class LoopbackListener(int port, string pageTitle, string pageBody)
{
    public async Task<Uri> WaitForCallbackAsync(CancellationToken ct)
    {
        var listener = new TcpListener(IPAddress.Loopback, port);
        listener.Start();
        try
        {
            while (true)
            {
                using var client = await listener.AcceptTcpClientAsync(ct);
                using var stream = client.GetStream();
                var buffer = new byte[8192];
                var read = await stream.ReadAsync(buffer, ct);
                var request = Encoding.ASCII.GetString(buffer, 0, read);
                var line = request.Split("\r\n", 2)[0].Split(' ');
                if (line.Length < 2 || line[0] != "GET" || !line[1].StartsWith("/oauth/callback", StringComparison.Ordinal))
                {
                    await Respond(stream, "404 Not Found", "", ct);
                    continue;
                }
                var html = $"<!DOCTYPE html><html lang=\"en\"><meta charset=\"utf-8\"><title>{WebUtility.HtmlEncode(pageTitle)}</title>"
                    + "<body style=\"font-family:'Segoe UI',system-ui,sans-serif;margin:3rem;max-width:36rem\">"
                    + $"<h1>{WebUtility.HtmlEncode(pageTitle)}</h1><p>{WebUtility.HtmlEncode(pageBody)}</p></body></html>";
                await Respond(stream, "200 OK", html, ct);
                return new Uri($"http://127.0.0.1:{port}{line[1]}");
            }
        }
        finally
        {
            listener.Stop();
        }
    }

    static async Task Respond(NetworkStream stream, string status, string html, CancellationToken ct)
    {
        var body = Encoding.UTF8.GetBytes(html);
        var head = Encoding.ASCII.GetBytes($"HTTP/1.1 {status}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {body.Length}\r\n"
            + "Cache-Control: no-store\r\nConnection: close\r\n\r\n");
        await stream.WriteAsync(head, ct);
        await stream.WriteAsync(body, ct);
    }
}

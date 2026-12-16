// SPDX-License-Identifier: GPL-2.0-or-later
using Exponential.Core.Net;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Storage.Streams;

namespace Exponential.Windows.Services;

/// <summary>
/// Images through the site's image cache (spec section 8: images cached separately, default 150 MB within the limit),
/// so what was seen is there offline; data saver skips them on metered connections.
/// </summary>
public static class ImageLoader
{
    public static bool ImagesAllowed => !(App.Services.Settings.Value.DataSaver && Platform.IsMetered);

    public static async Task<byte[]?> BytesAsync(SiteContext site, string url, bool pin = false, CancellationToken ct = default)
    {
        var absolute = site.Site.WebUrl(url)?.AbsoluteUri;
        if (absolute is null) return null;
        var key = ResponseCache.Key(absolute, null);
        if (site.ImageCache.Lookup(key) is { } cached)
        {
            if (pin) site.ImageCache.SetPinned(key, true);
            return cached.Data;
        }
        if (!ImagesAllowed) return null;
        try
        {
            using var response = await App.Services.HttpClient.GetAsync(absolute, ct);
            if (!response.IsSuccessStatusCode) return null;
            var data = await response.Content.ReadAsByteArrayAsync(ct);
            site.ImageCache.Store(key, data, response.Headers.ETag?.ToString(), false);
            if (pin) site.ImageCache.SetPinned(key, true);
            return data;
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// <summary>Loads an image into an Image control; the control keeps its alt text as accessible name.</summary>
    public static async void Load(Image target, SiteContext site, string url)
    {
        var data = await BytesAsync(site, url);
        await SetAsync(target, data);
    }

    /// <summary>A picked file before upload (E3, E4 preview).</summary>
    public static async void LoadFile(Image target, string path)
    {
        byte[]? data = null;
        try { data = await File.ReadAllBytesAsync(path); } catch (Exception) { }
        await SetAsync(target, data);
    }

    static async Task SetAsync(Image target, byte[]? data)
    {
        if (data is null) { target.Visibility = Microsoft.UI.Xaml.Visibility.Collapsed; return; }
        target.Visibility = Microsoft.UI.Xaml.Visibility.Visible;
        Program.Trace("image " + data.Length);
        try
        {
            var bitmap = new BitmapImage();
            using var stream = new InMemoryRandomAccessStream();
            using (var writer = new DataWriter(stream.GetOutputStreamAt(0)))
            {
                writer.WriteBytes(data);
                await writer.StoreAsync();
                await writer.FlushAsync();
                writer.DetachStream();
            }
            stream.Seek(0);
            await bitmap.SetSourceAsync(stream);
            target.Source = bitmap;
        }
        catch (Exception)
        {
            target.Visibility = Microsoft.UI.Xaml.Visibility.Collapsed;
        }
    }
}

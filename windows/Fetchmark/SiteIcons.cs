using System.Net.Http;
using System.Text;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using Fetchmark.Core;

namespace Fetchmark;

/// <summary>The icons of the sites links come from, loaded from the sites themselves and kept for a month.
/// No site's logo is part of Fetchmark. The rules are in shared/icons.md.</summary>
public sealed class SiteIcons(SitesSpec sites)
{
    static readonly TimeSpan KeepFor = TimeSpan.FromDays(30);
    const int LargestPage = 1_500_000, LargestIcon = 1_000_000;

    readonly Dictionary<string, ImageSource> images = [];
    readonly HashSet<string> asked = [];

    /// <summary>An icon has arrived.</summary>
    public event Action? Changed;

    /// <summary>The site's main address: one of the popular sites', or the link's own host.</summary>
    string? HostOf(string url)
    {
        if (sites.SiteOf(url) is { } site) return site.Hosts[0];
        if (!Uri.TryCreate(url, UriKind.Absolute, out var u) || u.Host.Length == 0) return null;
        var host = u.Host.ToLowerInvariant();
        return host.StartsWith("www.", StringComparison.Ordinal) ? host[4..] : host;
    }

    /// <summary>True for the sites in the popular list, whose icon can be loaded as soon as a link is looked up.</summary>
    public bool IsPopular(string url) => sites.SiteOf(url) != null;

    /// <summary>The icon, when it's already here. Looking never goes online.</summary>
    public ImageSource? For(string url) => HostOf(url) is { } host ? images.GetValueOrDefault(host) : null;
    public ImageSource? For(Site site) => images.GetValueOrDefault(site.Hosts[0]);

    /// <summary>Reads the icons kept from earlier.</summary>
    public void Restore()
    {
        try
        {
            if (!Directory.Exists(AppPaths.Icons)) return;
            foreach (var file in Directory.GetFiles(AppPaths.Icons))
                if (Decode(File.ReadAllBytes(file)) is { } image) images[Path.GetFileName(file)] = image;
        }
        catch (Exception) { /* they can be loaded again */ }
    }

    /// <summary>Loads the icon of a link's site if there is none, or it's old. Quietly does nothing when that fails.
    /// The request can't go through the proxy in Settings, so with a proxy set it isn't made.</summary>
    public async void Load(string url, string proxy)
    {
        try
        {
            if (proxy.Length > 0 || HostOf(url) is not { } host || !asked.Add(host)) return;
            var file = Path.Combine(AppPaths.Icons, host);
            if (images.ContainsKey(host) && File.Exists(file) && DateTime.UtcNow - File.GetLastWriteTimeUtc(file) < KeepFor) return;
            if (await Fetch(host) is not { } data || Decode(data) is not { } image) return;
            images[host] = image;
            Changed?.Invoke();
            AppPaths.Ensure(AppPaths.Icons);
            await File.WriteAllBytesAsync(file, data);
        }
        catch (Exception) { /* the plain symbol stays */ }
    }

    static readonly HttpClient Http = new(new HttpClientHandler { UseCookies = false }) { Timeout = TimeSpan.FromSeconds(20) };

    static async Task<byte[]?> Fetch(string host)
    {
        var places = new List<Uri>();
        try
        {
            var (page, from) = await Get(new Uri($"https://{host}/"), LargestPage, "</head>"u8.ToArray());
            if (PageIcon.Find(Encoding.UTF8.GetString(page)) is { } href && Uri.TryCreate(from, href, out var icon) && icon.Scheme == "https") places.Add(icon);
        }
        catch (Exception) { /* try /favicon.ico */ }
        places.Add(new Uri($"https://{host}/favicon.ico"));
        foreach (var place in places)
        {
            try
            {
                var (data, _) = await Get(place, LargestIcon);
                if (Decode(data) != null) return data;
            }
            catch (Exception) { /* the next one */ }
        }
        return null;
    }

    /// <summary>Reads up to `limit` bytes, or as far as `stopAt`: a page's icons are named in its head, so the rest isn't needed.</summary>
    static async Task<(byte[] Data, Uri From)> Get(Uri url, int limit, byte[]? stopAt = null)
    {
        using var response = await Http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead);
        response.EnsureSuccessStatusCode();
        await using var stream = await response.Content.ReadAsStreamAsync();
        var data = new MemoryStream();
        var buffer = new byte[16 * 1024];
        while (data.Length < limit)
        {
            var n = await stream.ReadAsync(buffer);
            if (n == 0) break;
            var before = (int)data.Length;
            data.Write(buffer, 0, n);
            if (stopAt != null && data.GetBuffer().AsSpan(Math.Max(0, before - stopAt.Length), n + Math.Min(before, stopAt.Length)).IndexOf(stopAt) >= 0) break;
        }
        return (data.ToArray(), response.RequestMessage?.RequestUri ?? url);
    }

    /// <summary>The largest picture in the file (an .ico holds several), or null when it isn't one.</summary>
    static ImageSource? Decode(byte[] data)
    {
        try
        {
            var frame = BitmapDecoder.Create(new MemoryStream(data), BitmapCreateOptions.None, BitmapCacheOption.OnLoad)
                .Frames.OrderByDescending(f => f.PixelWidth).First();
            frame.Freeze();
            return frame;
        }
        catch (Exception) { return null; }
    }
}

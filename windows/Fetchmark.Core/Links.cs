using System.Text.RegularExpressions;

namespace Fetchmark.Core;

/// <summary>Rules for the link box. The same cases are in shared/tests/url-cases.json.</summary>
public static class Links
{
    /// <summary>The link to use, or null when it isn't an http or https link.
    /// A link without a scheme ("youtube.com/watch?v=…") gets https:// in front.</summary>
    public static string? Normalize(string? input)
    {
        var s = (input ?? "").Trim();
        if (s.Length == 0 || s.Length > 2048 || s.Any(char.IsWhiteSpace)) return null;
        var scheme = Regex.Match(s, "^([A-Za-z][A-Za-z0-9+.-]*):");
        if (scheme.Success)
        {
            if (!Regex.IsMatch(scheme.Groups[1].Value, "^https?$", RegexOptions.IgnoreCase)) return null;
        }
        else
        {
            if (!Regex.IsMatch(s, "^[A-Za-z0-9]") || !Regex.IsMatch(s, @"^[^/]+\.[A-Za-z]{2,}")) return null;
            s = "https://" + s;
        }
        var prefix = Regex.Match(s, "^https?://", RegexOptions.IgnoreCase);
        if (!prefix.Success) return null;
        var rest = s[prefix.Length..];
        var host = rest.Split('/', '?', '#')[0];
        if (host.Length == 0 || !Regex.IsMatch(host, @"^[A-Za-z0-9.-]+(:\d+)?$") || !host.Contains('.')) return null;
        return s;
    }

    /// <summary>True when the link points at one video, even if it also names a playlist
    /// (watch?v=…&amp;list=…), so yt-dlp gets --no-playlist.</summary>
    public static bool WantsSingleVideo(string url)
    {
        if (!Uri.TryCreate(url, UriKind.Absolute, out var u)) return false;
        var host = u.Host.ToLowerInvariant();
        if ((host == "youtu.be" || host.EndsWith(".youtu.be")) && u.AbsolutePath.Length > 1) return true;
        var query = u.Query.TrimStart('?');
        if (query.Split('&').Any(p => p == "v" || p.StartsWith("v="))) return true;
        return u.AbsolutePath.StartsWith("/shorts/") || u.AbsolutePath.StartsWith("/live/");
    }
}

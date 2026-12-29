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

    /// <summary>A link's host (lower case, no port), path and query parts. No regular expressions: it runs for every video in the history.</summary>
    internal static (string Host, string Path, string[] Query)? Split(string url)
    {
        var colon = url.IndexOf("://", StringComparison.Ordinal);
        if (colon < 0 || url[..colon].ToLowerInvariant() is not ("http" or "https")) return null;
        var rest = url[(colon + 3)..].Split('#')[0];
        var q = rest.IndexOf('?');
        var main = q < 0 ? rest : rest[..q];
        var query = q < 0 ? [] : rest[(q + 1)..].Split('&', StringSplitOptions.RemoveEmptyEntries);
        var slash = main.IndexOf('/');
        var host = (slash < 0 ? main : main[..slash]).ToLowerInvariant();
        var port = host.LastIndexOf(':');
        if (port >= 0 && host[(port + 1)..].All(char.IsAsciiDigit)) host = host[..port];
        return (host, slash < 0 ? "" : main[slash..], query);
    }

    /// <summary>Bits of a link that only say where it was shared from.</summary>
    static readonly HashSet<string> Tracking = ["si", "feature", "fbclid", "gclid", "igsh", "igshid", "ref", "ref_src"];

    /// <summary>One key per video, however its link is written: youtu.be/x, /shorts/x and watch?v=x&amp;t=30 are the same.
    /// The same cases are in shared/tests/duplicate-cases.json.</summary>
    public static string VideoKey(string url)
    {
        if (Split(url) is not { } u) return url;
        var prefix = new[] { "www.", "m.", "mobile.", "music." }.FirstOrDefault(p => u.Host.StartsWith(p, StringComparison.Ordinal)) ?? "";
        var host = u.Host[prefix.Length..];
        var parts = u.Path.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (host == "youtu.be" && parts.Length > 0) return "youtube:" + parts[0];
        if (host is "youtube.com" or "youtube-nocookie.com")
        {
            if (u.Query.FirstOrDefault(p => p.StartsWith("v=", StringComparison.Ordinal)) is { Length: > 2 } v) return "youtube:" + v[2..];
            if (parts.Length > 1 && (parts[0] is "shorts" or "live" or "embed" or "v")) return "youtube:" + parts[1];
        }
        var query = u.Query.Where(p =>
        {
            var name = p.Split('=')[0].ToLowerInvariant();
            return !name.StartsWith("utm_", StringComparison.Ordinal) && !Tracking.Contains(name);
        }).ToArray();
        return host + (parts.Length == 0 ? "" : "/" + string.Join("/", parts)) + (query.Length == 0 ? "" : "?" + string.Join("&", query));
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

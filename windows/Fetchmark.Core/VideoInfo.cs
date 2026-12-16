using System.Text.Json;
using System.Text.RegularExpressions;

namespace Fetchmark.Core;

public sealed record PlaylistEntry(string Id, string Title, string Url, double? Duration);

/// <summary>One quality the site really offers, named the way video sites do (1080p, 720p), with its best frame rate.</summary>
public sealed record QualityLevel(int Height, int? Fps)
{
    /// <summary>The usual names, tallest first.</summary>
    public static readonly int[] Tiers = [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144];

    /// <summary>Names a format by its size. Sites call a 1920×800 film and a 1080×1920 short "1080p" too,
    /// so either the short side or the long side can reach a tier.</summary>
    public static int? Tier(double? width, double height)
    {
        var shortSide = width is double w ? Math.Min(w, height) : height;
        var longSide = width is double w2 ? Math.Max(w2, height) : height * 16 / 9;
        foreach (var t in Tiers)
            if (shortSide >= t * 0.95 || longSide >= t * 16.0 / 9 * 0.95) return t;
        return null;
    }

    /// <summary>YouTube names its formats itself, like "1080p60" or "720p".</summary>
    public static (int Height, int? Fps)? FromNote(string? note)
    {
        if (note == null) return null;
        var m = Regex.Match(note, @"^(\d{3,4})p(\d{2,3})?");
        if (!m.Success) return null;
        return (int.Parse(m.Groups[1].Value), m.Groups[2].Success ? int.Parse(m.Groups[2].Value) : null);
    }
}

/// <summary>What `yt-dlp --dump-single-json --flat-playlist` says about a link.
/// The same cases are in shared/tests/info-cases.json.</summary>
public sealed record VideoInfo(bool IsPlaylist, string Id, string Title, string? Channel, double? Duration,
                               string? Thumbnail, string? Url, List<string> SubtitleLanguages, int? MaxHeight,
                               List<PlaylistEntry> Entries)
{
    /// <summary>The qualities on offer, tallest first. Empty when yt-dlp listed no formats.</summary>
    public List<QualityLevel> Qualities { get; init; } = [];
    /// <summary>The best audio bitrate on offer, in kbps.</summary>
    public int? AudioKbps { get; init; }
    /// <summary>The tallest quality by its usual name, like 2160 for 4K.</summary>
    public int? BestTier => Qualities.Count > 0 ? Qualities[0].Height : MaxHeight is int m ? QualityLevel.Tier(null, m) : null;

    public static VideoInfo Parse(string json)
    {
        using var doc = JsonDocument.Parse(json);
        if (doc.RootElement.ValueKind != JsonValueKind.Object) throw new InvalidDataException("yt-dlp didn't return video info.");
        return Parse(doc.RootElement);
    }

    public static VideoInfo Parse(JsonElement j)
    {
        static string? Str(JsonElement o, string key) =>
            o.ValueKind == JsonValueKind.Object && o.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.String
            && v.GetString() is { Length: > 0 } s ? s : null;
        static double? Num(JsonElement o, string key) =>
            o.ValueKind == JsonValueKind.Object && o.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetDouble() : null;

        var thumb = Str(j, "thumbnail");
        if (thumb == null && j.TryGetProperty("thumbnails", out var list) && list.ValueKind == JsonValueKind.Array)
        {
            JsonElement? best = null;
            foreach (var t in list.EnumerateArray())
            {
                if (Str(t, "url") == null) continue;
                if (best == null || (Num(t, "preference") ?? 0) >= (Num(best.Value, "preference") ?? 0)) best = t;
            }
            if (best != null) thumb = Str(best.Value, "url");
        }
        var isPlaylist = Str(j, "_type") == "playlist";
        var langs = new HashSet<string>();
        foreach (var key in new[] { "subtitles", "automatic_captions" })
            if (j.TryGetProperty(key, out var d) && d.ValueKind == JsonValueKind.Object)
                foreach (var p in d.EnumerateObject()) langs.Add(p.Name);
        langs.Remove("live_chat");

        var entries = new List<PlaylistEntry>();
        if (isPlaylist && j.TryGetProperty("entries", out var es) && es.ValueKind == JsonValueKind.Array)
        {
            foreach (var e in es.EnumerateArray())
            {
                if (e.ValueKind != JsonValueKind.Object) continue;
                var id = Str(e, "id") ?? "";
                var url = Str(e, "url");
                if (url == null || !Regex.IsMatch(url, "^https?://", RegexOptions.IgnoreCase))
                    url = id.Length == 0 ? null : "https://www.youtube.com/watch?v=" + id;
                if (url == null) continue;
                entries.Add(new PlaylistEntry(id, Str(e, "title") ?? id, url, Num(e, "duration")));
            }
        }
        int? maxHeight = null;
        var fpsByTier = new Dictionary<int, int>();
        var tiers = new HashSet<int>();
        double? audioKbps = null;
        if (j.TryGetProperty("formats", out var formats) && formats.ValueKind == JsonValueKind.Array)
        {
            foreach (var f in formats.EnumerateArray())
            {
                if (f.ValueKind != JsonValueKind.Object) continue;
                if (Str(f, "vcodec") == "none")
                {
                    if (Str(f, "acodec") is { } a && a != "none" && Num(f, "abr") is double abr) audioKbps = Math.Max(audioKbps ?? 0, abr);
                    continue;
                }
                if (Num(f, "height") is not double h) continue;
                maxHeight = Math.Max(maxHeight ?? 0, (int)h);
                var named = QualityLevel.FromNote(Str(f, "format_note"));
                var tier = named?.Height ?? QualityLevel.Tier(Num(f, "width"), h);
                if (tier is not int t) continue;
                tiers.Add(t);
                var fps = named?.Fps ?? (Num(f, "fps") is double fp ? (int)Math.Round(fp, MidpointRounding.AwayFromZero) : null);
                if (fps is int n && n > 0) fpsByTier[t] = Math.Max(fpsByTier.GetValueOrDefault(t), n);
            }
        }
        return new VideoInfo(
            isPlaylist,
            Str(j, "id") ?? "",
            Str(j, "title") ?? Str(j, "id") ?? "",
            Str(j, "channel") ?? Str(j, "uploader"),
            Num(j, "duration"),
            thumb,
            Str(j, "webpage_url") ?? Str(j, "original_url"),
            langs.OrderBy(l => l, StringComparer.Ordinal).ToList(),
            maxHeight,
            entries)
        {
            Qualities = tiers.OrderByDescending(t => t).Select(t => new QualityLevel(t, fpsByTier.TryGetValue(t, out var f) ? f : null)).ToList(),
            AudioKbps = audioKbps is double k ? (int)Math.Round(k, MidpointRounding.AwayFromZero) : null,
        };
    }
}

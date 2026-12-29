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

/// <summary>One file the site offers, with what decides whether yt-dlp picks it.</summary>
/// <param name="Vcodec">"none" when the file has no picture; null when the site didn't say.</param>
/// <param name="Acodec">"none" when the file has no sound; null when the site didn't say.</param>
public sealed record SiteFormat(string? Vcodec, string? Acodec, double? Width = null, double? Height = null, double? Fps = null, double? Bitrate = null,
                                string? Ext = null, double? Preference = null, double? Bytes = null)
{
    internal bool HasVideo => Vcodec != "none";
    internal bool HasAudio => Acodec != "none";

    /// <summary>The size the site gives, or bitrate × length.</summary>
    internal double? Size(double? duration) => Bytes ?? (Bitrate is > 0 && duration is > 0 ? Bitrate * 125 * duration : null);
}

/// <summary>Works out what a preset would download, the way yt-dlp chooses, to show its size beforehand.
/// yt-dlp lists formats worst to best, so among equals the last one wins; a video preset's -S puts
/// resolution, frame rate and H.264 first. The same cases are in shared/tests/info-cases.json.</summary>
static class SizeEstimator
{
    static readonly string[] Vcodecs = ["^av0?1", @"^vp0?9\.0?2", "^vp0?9", "^([hx]265|he?vc?)", "^([hx]264|avc)", "^vp0?8", "^(mp4v|h263)", "^theora"];
    static readonly string[] Acodecs = ["^[af]lac", "^(wav|aiff)", "^opus", "^(vorbis|ogg)", "^aac", "^mp?4a?", "^mp3", "^ac-?4", "^e-?a?c-?3", "^ac-?3", "^dts"];
    const int H264 = 4, M4a = 5;   // where they are in the lists above

    /// <summary>yt-dlp's rank for a codec with "no better than" a limit: the limit is best, then older ones, then newer ones.</summary>
    static double Rank(string[] list, string? value, int limit)
    {
        var total = list.Length + 3;   // yt-dlp's lists end with: unknown, missing, none
        int rank;
        if (value == null) rank = 2;
        else if (value.StartsWith("none", StringComparison.OrdinalIgnoreCase)) rank = 1;
        else
        {
            var i = Array.FindIndex(list, p => Regex.IsMatch(value.ToLowerInvariant(), p));
            rank = i < 0 ? 3 : total - i;
        }
        return rank <= total - limit ? rank : -rank;
    }

    static SiteFormat? Pick(IEnumerable<SiteFormat> formats, int? height)
    {
        double[] Key(SiteFormat f)
        {
            var res = new[] { f.Width ?? 0, f.Height ?? 0 }.Where(n => n > 0).DefaultIfEmpty(0).Min();
            return [f.Preference ?? -1, height is not int h || res <= h ? res : -res, f.Fps ?? -1, Rank(Vcodecs, f.Vcodec, H264), Rank(Acodecs, f.Acodec, M4a)];
        }
        SiteFormat? best = null;
        double[] bestKey = [];
        foreach (var f in formats)
        {
            var k = Key(f);
            var i = best == null ? -1 : Enumerable.Range(0, k.Length).Where(n => k[n] != bestKey[n]).DefaultIfEmpty(-1).First();
            if (i >= 0 && k[i] < bestKey[i]) continue;   // equal: the later one
            best = f;
            bestKey = k;
        }
        return best;
    }

    static SiteFormat[]? Chosen(Preset preset, List<SiteFormat> formats)
    {
        List<SiteFormat> video = formats.Where(f => f.HasVideo).ToList(), audio = formats.Where(f => !f.HasVideo && f.HasAudio).ToList();
        if (preset.IsAudio)
        {
            // Only audio that is saved as it is has a size to show; a conversion's size isn't known beforehand.
            var one = preset.Id switch
            {
                "audio-m4a" => audio.LastOrDefault(f => f.Ext == "m4a"),
                "audio-opus" => audio.LastOrDefault(f => f.Acodec == "opus"),
                _ => null,
            };
            return one == null ? null : [one];
        }
        var whole = video.Where(f => f.HasAudio).ToList();
        SiteFormat? a = null, v;
        if (preset.Id == "video-compat")
        {
            static SiteFormat? Avc(List<SiteFormat> list) => list.LastOrDefault(f => f.Vcodec?.StartsWith("avc1", StringComparison.Ordinal) == true);
            if (audio.Count == 0) v = Avc(whole) ?? whole.LastOrDefault() ?? video.LastOrDefault();
            else
            {
                v = Avc(video) ?? video.LastOrDefault();
                a = (Avc(video) == null ? null : audio.LastOrDefault(f => f.Ext == "m4a")) ?? audio.LastOrDefault();
            }
        }
        else
        {
            a = Pick(audio, preset.Height);
            v = Pick(a != null || whole.Count == 0 ? video : whole, preset.Height);
        }
        if (v == null) return null;
        // A file that already has sound isn't joined with another.
        return a != null && !v.HasAudio ? [v, a] : [v];
    }

    public static double? Size(Preset preset, List<SiteFormat> formats, double? duration)
    {
        if (Chosen(preset, formats) is not { } files) return null;
        var sum = 0.0;
        foreach (var f in files)
        {
            if (f.Size(duration) is not double size) return null;
            sum += size;
        }
        return Math.Round(sum, MidpointRounding.AwayFromZero);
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
    /// <summary>Every file on offer, worst to best, as yt-dlp lists them.</summary>
    public List<SiteFormat> Formats { get; init; } = [];

    /// <summary>About how many bytes a preset would download, or null when the site doesn't say.
    /// With a start and end, it is that part's share of the whole.</summary>
    public double? SizeOf(Preset preset, string start = "", string end = "")
    {
        if (IsPlaylist || SizeEstimator.Size(preset, Formats, Duration) is not double whole) return null;
        if (!ArgumentBuilder.GetSection(start, end).IsRange) return whole;
        if (Duration is not double duration || duration <= 0) return null;
        var from = Math.Min(ArgumentBuilder.ParseTime(start) ?? 0, duration);
        var to = Math.Min(ArgumentBuilder.ParseTime(end) ?? duration, duration);
        return whole * Math.Max(0, to - from) / duration;
    }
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
        var offered = new List<SiteFormat>();
        if (j.TryGetProperty("formats", out var formats) && formats.ValueKind == JsonValueKind.Array)
        {
            foreach (var f in formats.EnumerateArray())
            {
                if (f.ValueKind != JsonValueKind.Object) continue;
                offered.Add(new SiteFormat(Str(f, "vcodec"), Str(f, "acodec"), Num(f, "width"), Num(f, "height"), Num(f, "fps"), Num(f, "tbr"), Str(f, "ext"),
                    Num(f, "preference"), Num(f, "filesize") is > 0 and double exact ? exact : Num(f, "filesize_approx") is > 0 and double about ? about : null));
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
            Formats = isPlaylist ? [] : offered,
            AudioKbps = audioKbps is double k ? (int)Math.Round(k, MidpointRounding.AwayFromZero) : null,
        };
    }
}

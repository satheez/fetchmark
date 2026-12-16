using System.Text.Json;
using System.Text.RegularExpressions;

namespace Fetchmark.Core;

public sealed record PlaylistEntry(string Id, string Title, string Url, double? Duration);

/// <summary>What `yt-dlp --dump-single-json --flat-playlist` says about a link.
/// The same cases are in shared/tests/info-cases.json.</summary>
public sealed record VideoInfo(bool IsPlaylist, string Id, string Title, string? Channel, double? Duration,
                               string? Thumbnail, string? Url, List<string> SubtitleLanguages, int? MaxHeight,
                               List<PlaylistEntry> Entries)
{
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
        if (j.TryGetProperty("formats", out var formats) && formats.ValueKind == JsonValueKind.Array)
        {
            foreach (var f in formats.EnumerateArray())
            {
                if (Num(f, "height") is not double h || Str(f, "vcodec") == "none") continue;
                maxHeight = Math.Max(maxHeight ?? 0, (int)h);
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
            entries);
    }
}

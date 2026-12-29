using System.Text.RegularExpressions;

namespace Fetchmark.Core;

/// <summary>What to download, where, and how.</summary>
public sealed record DownloadRequest(string Url, string PresetId, string Folder, string Template)
{
    public string Container { get; init; } = "mp4";
    public string Subtitles { get; init; } = "off";
    public string SubtitleLanguages { get; init; } = "en";
    public bool AutoSubtitles { get; init; } = true;
    public string SectionStart { get; init; } = "";
    public string SectionEnd { get; init; } = "";
    public string SponsorBlock { get; init; } = "off";
    public bool EmbedExtras { get; init; }
    public string CookiesBrowser { get; init; } = "";
    public string SpeedLimit { get; init; } = "";
    public string Proxy { get; init; } = "";
    public bool NoPlaylist { get; init; } = true;
    /// <summary>Added to the file's name for a second copy, like " (720p)". Empty for most downloads.</summary>
    public string Suffix { get; init; } = "";

    /// <summary>A part of a video is fetched in one go by FFmpeg, which can't carry on where it stopped.</summary>
    [System.Text.Json.Serialization.JsonIgnore]
    public bool CanResume => !ArgumentBuilder.GetSection(SectionStart, SectionEnd).IsRange;
}

/// <summary>The part of a video to keep: Whole, Invalid, or a "*start-end" range for --download-sections.</summary>
public sealed record Section(string Kind, string? Spec = null)
{
    public static readonly Section Whole = new("whole");
    public static readonly Section Invalid = new("invalid");
    public bool IsRange => Kind == "range";
}

/// <summary>Builds yt-dlp's options as a list (never one shell string, so a link can't add commands).
/// The same cases are in shared/tests/argument-cases.json.</summary>
public sealed class ArgumentBuilder(PresetFile presets, ProgressSpec progress)
{
    public string SafeTemplate(string? template)
    {
        var t = (template ?? "").Trim();
        return t.Length == 0 || t.Contains("..") ? progress.DefaultTemplate : t;
    }

    /// <summary>Puts an ending before the file type: "%(title)s.%(ext)s" → "%(title)s (2).%(ext)s".</summary>
    public string WithSuffix(string? template, string suffix)
    {
        var t = SafeTemplate(template);
        var at = t.LastIndexOf(".%(ext)s", StringComparison.Ordinal);
        return at < 0 ? t + suffix : t[..at] + suffix + t[at..];
    }

    /// <summary>"90", "1:30" or "1:02:45" → seconds. Empty → null. Anything else → -1.</summary>
    public static int? ParseTime(string? text)
    {
        var s = (text ?? "").Trim();
        if (s.Length == 0) return null;
        Match m;
        if ((m = Regex.Match(s, @"^(\d{1,6})$")).Success) return int.Parse(m.Groups[1].Value);
        if ((m = Regex.Match(s, @"^(\d{1,4}):([0-5]\d)$")).Success) return int.Parse(m.Groups[1].Value) * 60 + int.Parse(m.Groups[2].Value);
        if ((m = Regex.Match(s, @"^(\d{1,3}):([0-5]\d):([0-5]\d)$")).Success)
            return int.Parse(m.Groups[1].Value) * 3600 + int.Parse(m.Groups[2].Value) * 60 + int.Parse(m.Groups[3].Value);
        return -1;
    }

    public static Section GetSection(string? start, string? end)
    {
        int? a = ParseTime(start), b = ParseTime(end);
        if (a == -1 || b == -1) return Section.Invalid;
        if (a == null && b == null) return Section.Whole;
        var from = a ?? 0;
        if (b is int bb && bb <= from) return Section.Invalid;
        if (from == 0 && b == null) return Section.Whole;
        return new Section("range", $"*{from}-{(b?.ToString() ?? "inf")}");
    }

    public static string CleanLanguages(string? text)
    {
        var output = new List<string>();
        foreach (var raw in (text ?? "").Split(','))
        {
            var t = raw.Trim();
            if (Regex.IsMatch(t, @"^[A-Za-z0-9][A-Za-z0-9_-]{0,19}$") && !output.Contains(t)) output.Add(t);
        }
        return output.Count == 0 ? "en" : string.Join(",", output);
    }

    public static string? CleanSpeed(string? text)
    {
        var t = (text ?? "").Trim().ToUpperInvariant();
        return Regex.IsMatch(t, @"^[1-9]\d{0,5}(\.\d{1,2})?[KMG]?$") ? t : null;
    }

    public static string? CleanProxy(string? text)
    {
        var t = (text ?? "").Trim();
        return Regex.IsMatch(t, @"^(https?|socks4a?|socks5h?)://\S+$", RegexOptions.IgnoreCase) ? t : null;
    }

    public string? CleanBrowser(string? text)
    {
        var t = (text ?? "").Trim().ToLowerInvariant();
        return presets.Options.CookieBrowsers.Contains(t) ? t : null;
    }

    public List<string> Download(DownloadRequest r, string ffmpeg, string? deno)
    {
        var preset = presets.Find(r.PresetId);
        var a = new List<string>
        {
            // --print would silence yt-dlp, and with it the lines that say it is joining or converting.
            // Five progress lines a second are plenty; a fast connection would otherwise bring thousands.
            "--ignore-config", "--newline", "--no-quiet", "--progress", "--progress-delta", "0.2", "--no-simulate", "--no-mtime", "--encoding", "utf-8",
            "--progress-template", progress.ProgressTemplate,
            "--print", progress.DonePrint,
            "--ffmpeg-location", ffmpeg,
        };
        if (deno != null) a.AddRange(["--js-runtimes", "deno:" + deno]);
        if (CleanBrowser(r.CookiesBrowser) is string b) a.AddRange(["--cookies-from-browser", b]);
        if (CleanProxy(r.Proxy) is string p) a.AddRange(["--proxy", p]);
        if (CleanSpeed(r.SpeedLimit) is string sp) a.AddRange(["-r", sp]);
        if (r.NoPlaylist) a.Add("--no-playlist");
        a.AddRange(["-P", r.Folder, "-o", WithSuffix(r.Template, r.Suffix), "-f", preset.Format]);
        a.AddRange(preset.Args);
        if (!preset.IsAudio)
        {
            // A site may offer one file that needs no merging, so MKV is also asked for by remuxing (it holds any codec).
            var container = presets.Containers.Contains(r.Container) ? r.Container : presets.Containers[0];
            a.AddRange(["--merge-output-format", container]);
            if (container == "mkv") a.AddRange(["--remux-video", "mkv"]);
        }
        var subs = new List<string> { "--write-subs" };
        if (r.AutoSubtitles) subs.Add("--write-auto-subs");
        subs.AddRange(["--sub-langs", CleanLanguages(r.SubtitleLanguages)]);
        if (r.Subtitles == "embed" && !preset.IsAudio) { a.AddRange(subs); a.Add("--embed-subs"); }
        else if (r.Subtitles == "srt") { a.AddRange(subs); a.AddRange(["--convert-subs", "srt"]); }
        if (r.EmbedExtras)
        {
            a.AddRange(["--embed-metadata", "--embed-chapters"]);
            if (preset.CanEmbedThumbnail) a.Add("--embed-thumbnail");
        }
        if (r.SponsorBlock == "mark") a.AddRange(["--sponsorblock-mark", "all"]);
        if (r.SponsorBlock == "remove") a.AddRange(["--sponsorblock-remove", "default"]);
        var section = GetSection(r.SectionStart, r.SectionEnd);
        if (section.IsRange) a.AddRange(["--download-sections", section.Spec!, "--force-keyframes-at-cuts"]);
        a.AddRange(["--", r.Url]);
        return a;
    }

    public List<string> Info(string url, string? deno, bool noPlaylist, string? cookiesBrowser = null, string? proxy = null)
    {
        var a = new List<string> { "--ignore-config", "--no-warnings", "--encoding", "utf-8", "--dump-single-json", "--flat-playlist",
            // Only sites yt-dlp has its own extractor for: any other link fails at once, before going online.
            "--use-extractors", "default,-generic" };
        if (deno != null) a.AddRange(["--js-runtimes", "deno:" + deno]);
        if (CleanBrowser(cookiesBrowser) is string b) a.AddRange(["--cookies-from-browser", b]);
        if (CleanProxy(proxy) is string p) a.AddRange(["--proxy", p]);
        if (noPlaylist) a.Add("--no-playlist");
        a.AddRange(["--", url]);
        return a;
    }
}

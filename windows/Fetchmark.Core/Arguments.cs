namespace Fetchmark.Core;

/// <summary>What to download and where.</summary>
public sealed record DownloadRequest(string Url, string PresetId, string Folder, string Template,
                                     string Subtitles, string SubtitleLanguage, bool NoPlaylist);

/// <summary>Builds yt-dlp's options as a list (never one shell string, so a link can't add commands).
/// The same cases are in shared/tests/argument-cases.json.</summary>
public sealed class ArgumentBuilder(PresetFile presets, ProgressSpec progress)
{
    public string SafeTemplate(string? template)
    {
        var t = (template ?? "").Trim();
        return t.Length == 0 || t.Contains("..") ? progress.DefaultTemplate : t;
    }

    public List<string> Download(DownloadRequest r, string ffmpeg, string? deno)
    {
        var preset = presets.Find(r.PresetId);
        var a = new List<string>
        {
            "--ignore-config", "--newline", "--progress", "--no-simulate", "--no-mtime", "--encoding", "utf-8",
            "--progress-template", progress.ProgressTemplate,
            "--print", progress.DonePrint,
            "--ffmpeg-location", ffmpeg,
        };
        if (deno != null) a.AddRange(["--js-runtimes", "deno:" + deno]);
        if (r.NoPlaylist) a.Add("--no-playlist");
        a.AddRange(["-P", r.Folder, "-o", SafeTemplate(r.Template), "-f", preset.Format]);
        a.AddRange(preset.Args);
        if (r.Subtitles == "embed" && !preset.IsAudio)
            a.AddRange(["--write-subs", "--write-auto-subs", "--sub-langs", r.SubtitleLanguage, "--embed-subs"]);
        else if (r.Subtitles == "srt")
            a.AddRange(["--write-subs", "--write-auto-subs", "--sub-langs", r.SubtitleLanguage, "--convert-subs", "srt"]);
        a.AddRange(["--", r.Url]);
        return a;
    }

    public List<string> Info(string url, string? deno, bool noPlaylist)
    {
        var a = new List<string> { "--ignore-config", "--no-warnings", "--encoding", "utf-8", "--dump-single-json", "--flat-playlist" };
        if (deno != null) a.AddRange(["--js-runtimes", "deno:" + deno]);
        if (noPlaylist) a.Add("--no-playlist");
        a.AddRange(["--", url]);
        return a;
    }
}

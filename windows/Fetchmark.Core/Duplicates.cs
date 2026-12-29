using System.Text.RegularExpressions;

namespace Fetchmark.Core;

/// <summary>What a download saves: the quality, the file type and the part of the video, written as "1080|mp4|*60-150".
/// It is kept in the history, so the app can tell when the same thing is asked for again.
/// The same cases are in shared/tests/duplicate-cases.json.</summary>
/// <param name="Height">The height when it's known. Null for audio, for "best for any player", and when the site listed no qualities.</param>
/// <param name="Container">"mp4", "mkv", or empty for audio.</param>
/// <param name="Part">The part to keep, as in --download-sections. Empty for the whole video.</param>
public sealed record DownloadVersion(int? Height, string Container, string Part)
{
    /// <summary>`best` is the tallest quality the site has, which is what "Best available" saves.</summary>
    public static DownloadVersion Of(Preset preset, int? best, string container, string start = "", string end = "") => new(
        preset.IsAudio || preset.Id == "video-compat" ? null : preset.Height ?? best,
        preset.IsAudio ? "" : container == "mkv" ? "mkv" : "mp4",
        ArgumentBuilder.GetSection(start, end) is { IsRange: true } s ? s.Spec! : "");

    public static DownloadVersion? Read(string text)
    {
        var bits = text.Split('|');
        return bits.Length != 3 ? null : new DownloadVersion(int.TryParse(bits[0], out var h) ? h : null, bits[1], bits[2]);
    }

    public string Text => $"{Height}|{Container}|{Part}";

    /// <summary>A short name for a file's ending: "720p", "4K" or "MP3".</summary>
    public string Tag(Preset preset)
    {
        if (preset.IsAudio) return preset.Id.Replace("audio-", "").ToUpperInvariant();
        return Height is not int h ? "" : h >= 4320 ? "8K" : h >= 2160 ? "4K" : h + "p";
    }

    /// <summary>True when both are the same quality, type and part. Without a height on both sides, the presets have to match.</summary>
    public bool IsSame(DownloadVersion other, string preset, string otherPreset)
    {
        if (Container != other.Container || Part != other.Part) return false;
        return Height is int a && other.Height is int b ? a == b : preset == otherPreset;
    }
}

public static class FileNames
{
    /// <summary>An ending no file in the folder has yet: " (720p)" if there's a tag, then " (2)", " (3)" and so on.</summary>
    public static string FreeSuffix(IEnumerable<string> names, string stem, string tag)
    {
        var taken = names.ToList();
        // The file may be a copy itself: beside "Clip (2)", the next one is "Clip (3)".
        string[] stems = [stem, Regex.Replace(stem, @" \((\d+p?|[48]K|[A-Z0-9]{3,4})\)$", "")];
        bool Free(string suffix) => !taken.Any(n => stems.Any(s => n.StartsWith(s + suffix + ".", StringComparison.OrdinalIgnoreCase)));
        if (tag.Length > 0 && Free($" ({tag})")) return $" ({tag})";
        var i = 2;
        while (!Free($" ({i})")) i++;
        return $" ({i})";
    }

    /// <summary>The same, looking in the folder where `path` is.</summary>
    public static string FreeSuffixBeside(string path, string tag)
    {
        IEnumerable<string> names = [];
        try { names = Directory.GetFileSystemEntries(Path.GetDirectoryName(path) ?? "").Select(p => Path.GetFileName(p)!).ToList(); }
        catch (Exception) { /* the folder is gone, so every name is free */ }
        return FreeSuffix(names, Path.GetFileNameWithoutExtension(path), tag);
    }

    /// <summary>Puts a finished download in an older file's place, with any subtitle files that came with it.
    /// Nothing happens to the old file before the new one is complete. Returns where the new file is.</summary>
    public static string Replace(string old, string with)
    {
        if (string.Equals(old, with, StringComparison.OrdinalIgnoreCase)) return with;
        string folder = Path.GetDirectoryName(old)!, newFolder = Path.GetDirectoryName(with)!;
        string stem = Path.GetFileNameWithoutExtension(old), newStem = Path.GetFileNameWithoutExtension(with), type = Path.GetExtension(with);
        // The new file may be of another type (an .mp4 for a .webm). Never touch a file of that name the user wasn't asked about.
        if (!string.Equals(type, Path.GetExtension(old), StringComparison.OrdinalIgnoreCase) && File.Exists(Path.Combine(folder, stem + type)))
            stem += FreeSuffixBeside(old, "");
        Directory.CreateDirectory(folder);
        var target = Path.Combine(folder, stem + type);
        if (File.Exists(old)) File.Delete(old);
        File.Move(with, target);
        foreach (var side in Directory.GetFiles(newFolder).Where(f => Path.GetFileName(f).StartsWith(newStem + ".", StringComparison.Ordinal)))
        {
            try { File.Move(side, Path.Combine(folder, stem + Path.GetFileName(side)[newStem.Length..]), overwrite: true); }
            catch (Exception) { /* it stays under its own name */ }
        }
        return target;
    }
}

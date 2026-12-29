using System.Globalization;
using System.Text.RegularExpressions;

namespace Fetchmark.Core;

public sealed record ProgressUpdate(string Status, double? Downloaded, double? Total, double? Speed, double? Eta, double? Fraction);

public abstract record ProgressEvent
{
    public sealed record Progress(ProgressUpdate Update) : ProgressEvent;
    public sealed record Processing : ProgressEvent;
    /// <summary>yt-dlp found this file already there, so it didn't download it.</summary>
    public sealed record Exists(string Path) : ProgressEvent;
    public sealed record Done(string Path) : ProgressEvent;
}

/// <summary>Reads the lines yt-dlp prints with our progress template (see shared/progress.md).</summary>
public sealed class ProgressParser(ProgressSpec spec)
{
    public ProgressEvent? Parse(string raw)
    {
        var line = raw.Trim();
        if (line.StartsWith(spec.DonePrefix, StringComparison.Ordinal))
        {
            var path = line[spec.DonePrefix.Length..];
            return path.Length == 0 ? null : new ProgressEvent.Done(path);
        }
        if (line.StartsWith(spec.ProgressPrefix, StringComparison.Ordinal))
        {
            var parts = line.Split('|');
            if (parts.Length < 7) return null;
            var downloaded = Number(parts[2]);
            var total = Number(parts[3]) ?? Number(parts[4]);
            double? fraction = downloaded is { } d && total is { } t && t > 0 ? Math.Min(1, d / t) : null;
            return new ProgressEvent.Progress(new ProgressUpdate(parts[1], downloaded, total, Number(parts[5]), Number(parts[6]), fraction));
        }
        if (line.StartsWith(spec.ExistsPrefix, StringComparison.Ordinal) && line.EndsWith(spec.ExistsSuffix, StringComparison.Ordinal))
        {
            var length = line.Length - spec.ExistsPrefix.Length - spec.ExistsSuffix.Length;
            return length > 0 ? new ProgressEvent.Exists(line.Substring(spec.ExistsPrefix.Length, length)) : null;
        }
        if (line.StartsWith('['))
        {
            var end = line.IndexOf(']');
            if (end > 0 && spec.Postprocessors.Contains(line[1..end])) return new ProgressEvent.Processing();
        }
        return null;
    }

    static double? Number(string s) =>
        Regex.IsMatch(s, @"^-?\d+(\.\d+)?$") ? double.Parse(s, CultureInfo.InvariantCulture) : null;

    /// <summary>The whole download's progress, counting finished parts (video, then audio).</summary>
    public static double? Overall(int finishedParts, double? current, int expectedParts)
    {
        if (expectedParts <= 0) return null;
        if (finishedParts == 0 && current == null) return null;
        if (expectedParts == 1 || finishedParts >= expectedParts) return Math.Min(1, finishedParts + (current ?? 0));
        // The picture is nearly all of a video, and it comes first.
        return finishedParts == 0 ? 0.95 * (current ?? 0) : 0.95 + 0.05 * (current ?? 0);
    }
}

/// <summary>Turns yt-dlp's error text into one of shared/errors.json's friendly messages.</summary>
public sealed class ErrorClassifier(ErrorRules rules)
{
    public (string Kind, string Message) Classify(string text)
    {
        var t = text.ToLowerInvariant();
        foreach (var r in rules.Rules)
            if (r.Phrases.Any(p => t.Contains(p, StringComparison.Ordinal))) return (r.Kind, r.Message);
        return (rules.Fallback.Kind, rules.Fallback.Message);
    }

    /// <summary>The most useful line of yt-dlp's error output: the last "ERROR:" line, without the prefix.</summary>
    public static string Detail(string stderr)
    {
        var lines = stderr.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0).ToList();
        var e = lines.LastOrDefault(l => l.StartsWith("ERROR:", StringComparison.Ordinal));
        if (e != null) return e["ERROR:".Length..].Trim();
        return lines.LastOrDefault() ?? "";
    }
}

using System.Text.Json;
using System.Text.Json.Serialization;

namespace Fetchmark.Core;

public sealed record Preset(string Id, string Kind, string Label, string Format, List<string> Args,
                            string? Help = null, int? Height = null, bool? Thumbnail = null)
{
    [JsonIgnore] public bool IsAudio => Kind == "audio";
    /// <summary>False when the file type can't hold a cover picture.</summary>
    [JsonIgnore] public bool CanEmbedThumbnail => Thumbnail ?? true;
    /// <summary>Hides 4K for a 1080p video, and so on. Unknown heights show everything.</summary>
    public bool Fits(int? maxHeight) => Height is not int h || maxHeight is not int m || h <= m;
    /// <summary>Shows a fixed quality only when the video has it, so a 1080p video lists no 4K or 1440p.
    /// With no list of formats (playlists, some sites), it goes by the tallest height, or shows everything.</summary>
    public bool IsAvailable(VideoInfo? info)
    {
        if (Height is not int h) return true;
        if (info is { Qualities.Count: > 0 }) return info.Qualities.Any(q => q.Height == h);
        return Fits(info?.MaxHeight);
    }
    /// <summary>Video downloads come as two files (video, then audio) that FFmpeg joins.</summary>
    [JsonIgnore] public int ExpectedParts => IsAudio ? 1 : 2;
}

public sealed record PresetOptions(List<string> Subtitles, List<string> SponsorBlock, List<string> CookieBrowsers, List<string> SpeedLimits);

public sealed record PresetFile(int Version, string Default, List<string> Containers, List<Preset> Presets, PresetOptions Options)
{
    [JsonIgnore] public List<Preset> Video => Presets.Where(p => !p.IsAudio).ToList();
    [JsonIgnore] public List<Preset> Audio => Presets.Where(p => p.IsAudio).ToList();

    public Preset Find(string id) =>
        Presets.FirstOrDefault(p => p.Id == id) ?? Presets.FirstOrDefault(p => p.Id == Default) ?? Presets[0];
}

/// <summary>One popular site and the addresses it uses, the main one first.</summary>
public sealed record Site(string Name, List<string> Hosts);

public sealed record SitesSpec(string ListUrl, List<Site> Popular)
{
    /// <summary>The popular site a link belongs to: one of its addresses, or a subdomain of one.</summary>
    public Site? SiteOf(string url)
    {
        if (Links.Split(url) is not { } link) return null;
        return Popular.FirstOrDefault(s => s.Hosts.Any(h => link.Host == h || link.Host.EndsWith("." + h, StringComparison.Ordinal)));
    }
}

public sealed record ProgressSpec(string ProgressPrefix, string DonePrefix, string ExistsPrefix, string ExistsSuffix, string ProgressTemplate, string DonePrint,
                                  List<string> Postprocessors, string DefaultTemplate);

public sealed record ErrorRule(string Kind, string Message, List<string> Phrases);
public sealed record ErrorFallback(string Kind, string Message);
public sealed record ErrorRules(List<ErrorRule> Rules, ErrorFallback Fallback);

public sealed record EngineSource(string Url, string Sums, string Asset, bool Archive, string Executable, List<string>? AlsoExtract);
public sealed record EngineSpec(int Version, Dictionary<string, Dictionary<string, EngineSource>> Components);

/// <summary>The files in shared/ that both apps read.</summary>
public sealed class SharedFiles
{
    public static readonly JsonSerializerOptions Json = new() { PropertyNameCaseInsensitive = true };

    public required string Directory { get; init; }
    public required PresetFile Presets { get; init; }
    public required ProgressSpec Progress { get; init; }
    public required ErrorRules Errors { get; init; }
    public required EngineSpec Engine { get; init; }
    public required SitesSpec Sites { get; init; }
    public required Dictionary<string, Dictionary<string, string>> Strings { get; init; }

    public static SharedFiles Load(string dir)
    {
        T Read<T>(string name) =>
            JsonSerializer.Deserialize<T>(File.ReadAllText(Path.Combine(dir, name)), Json)
            ?? throw new InvalidDataException($"{name} is empty");
        var strings = new Dictionary<string, Dictionary<string, string>>();
        foreach (var file in System.IO.Directory.GetFiles(Path.Combine(dir, "strings"), "*.json"))
        {
            strings[Path.GetFileNameWithoutExtension(file)] =
                JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(file)) ?? new();
        }
        return new SharedFiles
        {
            Directory = dir,
            Presets = Read<PresetFile>("presets.json"),
            Progress = Read<ProgressSpec>("progress.json"),
            Errors = Read<ErrorRules>("errors.json"),
            Engine = Read<EngineSpec>("engine.json"),
            Sites = Read<SitesSpec>("sites.json"),
            Strings = strings,
        };
    }

    /// <summary>The shared folder next to the app, or the repository's while developing.</summary>
    public static string? Locate(string start)
    {
        var dir = new DirectoryInfo(start);
        while (dir != null)
        {
            var candidate = Path.Combine(dir.FullName, "shared");
            if (File.Exists(Path.Combine(candidate, "presets.json"))) return candidate;
            dir = dir.Parent;
        }
        return null;
    }
}

/// <summary>Looks up UI text in shared/strings/&lt;lang&gt;.json and fills in {placeholders}.</summary>
public sealed class Strings(Dictionary<string, Dictionary<string, string>> table, string language)
{
    public string Language { get; } = table.ContainsKey(language) ? language : "en";

    public string T(string key, params (string Name, string Value)[] values)
    {
        string? s = null;
        if (table.TryGetValue(Language, out var lang)) lang.TryGetValue(key, out s);
        if (s == null && table.TryGetValue("en", out var en)) en.TryGetValue(key, out s);
        s ??= key;
        foreach (var (name, value) in values) s = s.Replace("{" + name + "}", value);
        return s;
    }
}

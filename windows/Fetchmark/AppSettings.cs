using System.Globalization;
using System.Text.Json;

namespace Fetchmark;

/// <summary>The choices on the Settings page, kept in settings.json in Fetchmark's folder.</summary>
public sealed class AppSettings
{
    public string SaveFolder { get; set; } = AppPaths.DefaultSaveFolder;
    public string DefaultPreset { get; set; } = "video-best";
    public string Template { get; set; } = "%(title)s.%(ext)s";
    public string Subtitles { get; set; } = "off";          // off, embed or srt
    public string SubtitleLanguages { get; set; } = "en";
    public bool AutoSubtitles { get; set; } = true;
    public string Container { get; set; } = "mp4";          // mp4 or mkv
    public bool EmbedExtras { get; set; } = true;           // cover picture, chapters and details
    public string SponsorBlock { get; set; } = "off";       // off, mark or remove
    public string CookiesBrowser { get; set; } = "";        // empty: don't use a browser's sign-in
    public string SpeedLimit { get; set; } = "";
    public string Proxy { get; set; } = "";
    public string Theme { get; set; } = "system";           // system, light or dark
    public string Language { get; set; } = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ta" ? "ta" : "en";
    public bool AcceptedNotice { get; set; }

    static readonly JsonSerializerOptions Options = new() { WriteIndented = true };

    public static AppSettings Load()
    {
        try
        {
            if (File.Exists(AppPaths.Settings))
                return JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(AppPaths.Settings)) ?? new();
        }
        catch (Exception) { /* a damaged file: start again with the defaults */ }
        return new();
    }

    public void Save()
    {
        try
        {
            AppPaths.Ensure(AppPaths.Home);
            File.WriteAllText(AppPaths.Settings, JsonSerializer.Serialize(this, Options));
        }
        catch (Exception) { /* settings are a convenience; never stop the app over them */ }
    }
}

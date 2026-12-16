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
    public string SubtitleLanguage { get; set; } = "en";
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

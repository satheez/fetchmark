namespace Fetchmark;

/// <summary>Where Fetchmark keeps its files. FETCHMARK_HOME moves everything (used by the tests and screenshots).</summary>
public static class AppPaths
{
    public static string Home
    {
        get
        {
            var custom = Environment.GetEnvironmentVariable("FETCHMARK_HOME");
            return string.IsNullOrEmpty(custom)
                ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Fetchmark")
                : custom;
        }
    }

    public static string Engine => Path.Combine(Home, "engine");
    public static string History => Path.Combine(Home, "history.sqlite");
    public static string Settings => Path.Combine(Home, "settings.json");

    public static string DefaultSaveFolder =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyVideos), "Fetchmark");

    public static string Ensure(string dir)
    {
        Directory.CreateDirectory(dir);
        return dir;
    }
}

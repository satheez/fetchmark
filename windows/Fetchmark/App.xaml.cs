using System.Windows;
using Fetchmark.Core;

namespace Fetchmark;

public partial class App : Application
{
    public static MainViewModel? Model { get; private set; }

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        var args = e.Args;
        var sharedDir = SharedFiles.Locate(AppContext.BaseDirectory);
        if (sharedDir == null)
        {
            MessageBox.Show("Fetchmark's shared files are missing. Please download Fetchmark again.", "Fetchmark");
            Shutdown(1);
            return;
        }
        var shared = SharedFiles.Load(sharedDir);

        if (args.Length >= 2 && args[0] == "--self-test")
        {
            Shutdown(await SelfTest.Run(shared, args[1]));
            return;
        }

        var shotsDir = args.Length >= 2 && args[0] == "--screenshots" ? args[1] : null;
        if (shotsDir != null)
        {
            // Pictures for the README, made with sample content in a throwaway folder.
            Environment.SetEnvironmentVariable("FETCHMARK_HOME", System.IO.Path.Combine(shotsDir, "home"));
        }

        var settings = AppSettings.Load();
        ApplyTheme(settings.Theme);
        Model = new MainViewModel(shared, settings);
        var window = new MainWindow { DataContext = Model };
        window.Closed += (_, _) => Shutdown();
        window.Show();

        if (shotsDir != null)
        {
            Shutdown(await Screenshots.Run(Model, window, shotsDir));
            return;
        }

        await Model.Engine.Refresh();
        if (Model.Settings.AcceptedNotice && !Model.Engine.IsReady) await Model.Engine.Install();
    }

    public static void ApplyTheme(string theme)
    {
        Current.ThemeMode = theme switch
        {
            "light" => ThemeMode.Light,
            "dark" => ThemeMode.Dark,
            _ => ThemeMode.System,
        };
    }
}

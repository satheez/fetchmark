using System.Text;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Fetchmark.Core;

namespace Fetchmark;

/// <summary>`Fetchmark.exe --screenshots &lt;folder&gt;`: shows each page with sample content, saves a PNG of the window,
/// then quits. The GitHub build runs this to make the README pictures.</summary>
public static class Screenshots
{
    public static async Task<int> Run(MainViewModel model, MainWindow window, string folder)
    {
        AppPaths.Ensure(folder);
        var log = new StringBuilder();
        void Note(string s) { log.AppendLine(s); File.WriteAllText(Path.Combine(folder, "screenshots.log"), log.ToString()); }
        try
        {
            window.Width = 1000;
            window.Height = 660;
            model.Language = "en";
            model.Theme = "light";
            model.Engine.ShowAsReady("2026.12.01");
            model.NoticeChecked = true;
            model.AcceptNoticeCommand.Execute(null);
            AddSamples(model);

            var shots = new (int Page, string Language, string Theme, string File)[]
            {
                (0, "en", "light", "windows-download.png"),
                (1, "en", "light", "windows-downloads.png"),
                (2, "en", "light", "windows-history.png"),
                (3, "en", "light", "windows-settings.png"),
                (1, "en", "dark", "windows-downloads-dark.png"),
                (0, "ta", "light", "windows-download-tamil.png"),
            };
            foreach (var (page, language, theme, file) in shots)
            {
                model.Language = language;
                model.Theme = theme;
                model.Page = page;
                await Settle(window);
                Save(window, Path.Combine(folder, file), theme == "dark");
                Note("✓ " + file);
            }
            return 0;
        }
        catch (Exception e)
        {
            Note("✗ " + e);
            return 1;
        }
    }

    static async Task Settle(Window window)
    {
        window.UpdateLayout();
        await Task.Delay(700);
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
    }

    static void Save(MainWindow window, string file, bool dark)
    {
        var root = (FrameworkElement)window.Content;
        var dpi = VisualTreeHelper.GetDpi(window);
        int w = (int)Math.Ceiling(root.ActualWidth * dpi.DpiScaleX), h = (int)Math.Ceiling(root.ActualHeight * dpi.DpiScaleY);
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            var size = new Rect(0, 0, root.ActualWidth, root.ActualHeight);
            dc.DrawRectangle(new SolidColorBrush(dark ? Color.FromRgb(0x20, 0x20, 0x20) : Color.FromRgb(0xF3, 0xF3, 0xF3)), null, size);
            dc.DrawRectangle(new VisualBrush(root) { Stretch = Stretch.None, AlignmentX = AlignmentX.Left, AlignmentY = AlignmentY.Top }, null, size);
        }
        var bitmap = new RenderTargetBitmap(w, h, 96 * dpi.DpiScaleX, 96 * dpi.DpiScaleY, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        var png = new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(bitmap));
        using var stream = File.Create(file);
        png.Save(stream);
    }

    static void AddSamples(MainViewModel model)
    {
        var presets = model.Shared.Presets;
        model.Url = "https://www.youtube.com/watch?v=jNQXAC9IVRw";
        model.Info = new VideoInfo(false, "jNQXAC9IVRw", "Me at the zoo", "jawed", 19, null,
                                   "https://www.youtube.com/watch?v=jNQXAC9IVRw", ["en"], []);

        var done = new DownloadItem("https://youtu.be/a", "Tamil cooking: filter coffee at home", presets.Find("video-1080"), true)
            { State = DownloadState.Done, Fraction = 1 };
        var failed = new DownloadItem("https://youtu.be/b", "Members-only live stream", presets.Find("video-best"), true)
            { State = DownloadState.Failed, Error = model.L["error.private"], ErrorKind = "private" };
        var audio = new DownloadItem("https://youtu.be/c", "Evening raga, live in Chennai", presets.Find("audio-mp3"), true)
            { State = DownloadState.Downloading, Fraction = 0.38 };
        var video = new DownloadItem("https://youtu.be/d", "A walk through Jaffna market", presets.Find("video-best"), true)
            { State = DownloadState.Downloading, Fraction = 0.72 };
        foreach (var i in new[] { done, failed, audio, video })
        {
            model.Queue.Describe(i);
            model.Queue.Items.Insert(0, i);
        }
        audio.Detail = "2.4 MB/s · " + model.L.T("downloads.timeLeft", ("time", "0:41"));
        video.Detail = "5.1 MB/s · " + model.L.T("downloads.timeLeft", ("time", "1:12"));

        foreach (var (title, preset) in new[]
                 {
                     ("Photosynthesis explained in 10 minutes", "video-720"),
                     ("Bharathiyar poems, read aloud", "audio-m4a"),
                     ("How to make kothu roti", "video-best"),
                 })
        {
            var item = new DownloadItem("https://youtu.be/x", title, presets.Find(preset), true) { Path = "" };
            model.AddToHistory(item, "done");
        }
        model.RaiseCounts();
    }
}

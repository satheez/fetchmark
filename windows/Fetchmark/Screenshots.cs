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
            window.Width = 1180;
            window.Height = 820;
            model.Language = "en";
            model.Theme = "light";
            model.Engine.ShowAsReady("2026.12.01");
            model.NoticeChecked = true;
            model.AcceptNoticeCommand.Execute(null);
            AddSamples(model);

            // The welcome page first, before a link is pasted
            model.Page = 0;
            await Settle(window);
            Save(window, Path.Combine(folder, "windows-home.png"), false);
            Note("✓ windows-home.png");

            // Info on its way in
            model.ShowFetching(DemoVideo.Url!);
            await Settle(window);
            Save(window, Path.Combine(folder, "windows-fetching.png"), false);
            Note("✓ windows-fetching.png");
            model.IsFetching = false;

            model.Url = DemoVideo.Url!;
            model.Info = DemoVideo;
            await Settle(window, 3000);   // the thumbnail comes from the web

            // The quality list, open: only the qualities this video has, with their frame rates
            try
            {
                if (FindVisible<System.Windows.Controls.ComboBox>(window, "QualityBox") is { } box)
                {
                    box.IsDropDownOpen = true;
                    await Settle(window);
                    var popup = box.Template.FindName("PART_Popup", box) as System.Windows.Controls.Primitives.Popup;
                    Save(window, Path.Combine(folder, "windows-quality-list.png"), false, popup?.Child as FrameworkElement);
                    box.IsDropDownOpen = false;
                    Note("✓ windows-quality-list.png");
                }
                else Note("✗ windows-quality-list.png: no quality box");
            }
            catch (Exception e) { Note("✗ windows-quality-list.png: " + e.Message); }

            var shots = new (int Page, string Language, string Theme, string File)[]
            {
                (0, "en", "light", "windows-download.png"),
                (0, "en", "dark", "windows-download-dark.png"),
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

    static T? FindVisible<T>(DependencyObject parent, string name) where T : FrameworkElement
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            if (child is T t && t.Name == name && t.IsVisible) return t;
            if (FindVisible<T>(child, name) is { } found) return found;
        }
        return null;
    }

    static async Task Settle(Window window, int wait = 700)
    {
        window.UpdateLayout();
        await Task.Delay(wait);
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
    }

    static void Save(MainWindow window, string file, bool dark, FrameworkElement? popup = null)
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
            // A dropdown list is a window of its own, so it is drawn on top where it sits on screen.
            if (popup is { ActualWidth: > 0 })
            {
                var at = popup.PointToScreen(new Point(0, 0)) - root.PointToScreen(new Point(0, 0));
                var where = new Rect(at.X / dpi.DpiScaleX, at.Y / dpi.DpiScaleY, popup.ActualWidth, popup.ActualHeight);
                dc.DrawRectangle(new VisualBrush(popup) { Stretch = Stretch.None, AlignmentX = AlignmentX.Left, AlignmentY = AlignmentY.Top }, null, where);
            }
        }
        var bitmap = new RenderTargetBitmap(w, h, 96 * dpi.DpiScaleX, 96 * dpi.DpiScaleY, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        var png = new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(bitmap));
        using var stream = File.Create(file);
        png.Save(stream);
    }

    /// <summary>Like Big Buck Bunny on YouTube: no 1440p, so the list skips it.</summary>
    static readonly VideoInfo DemoVideo = new(false, "aqz-KE-bpKQ", "Big Buck Bunny (open movie, CC BY 3.0)", "Blender Foundation", 635,
                                              "https://i.ytimg.com/vi/aqz-KE-bpKQ/maxresdefault.jpg",
                                              "https://www.youtube.com/watch?v=aqz-KE-bpKQ", ["de", "en", "fr", "ta"], 2160, [])
    {
        Qualities = [new(2160, 60), new(1080, 60), new(720, 60), new(480, 30), new(360, 30)],
        AudioKbps = 160,
    };

    static DownloadItem Sample(MainViewModel model, string url, string title, string preset, Func<DownloadRequest, DownloadRequest>? change = null,
                               double? duration = null, double? size = null)
    {
        var p = model.Shared.Presets.Find(preset);
        var request = new DownloadRequest(url, p.Id, "", "");
        return new DownloadItem(title, p, change == null ? request : change(request), duration) { Size = size };
    }

    static void AddSamples(MainViewModel model)
    {
        var done = Sample(model, "https://youtu.be/a", "Tamil cooking: filter coffee at home", "video-1080",
                          r => r with { Subtitles = "embed", SubtitleLanguages = "en,ta" }, 1830, 412_000_000);
        done.State = DownloadState.Done; done.Fraction = 1;
        var failed = Sample(model, "https://youtu.be/b", "Members-only live stream", "video-best", duration: 3605);
        failed.State = DownloadState.Failed; failed.Error = model.L["error.private"]; failed.ErrorKind = "private";
        var audio = Sample(model, "https://youtu.be/c", "Evening raga, live in Chennai", "audio-mp3", duration: 2712, size: 43_400_000);
        audio.State = DownloadState.Downloading; audio.Fraction = 0.38;
        var video = Sample(model, "https://youtu.be/d", "A walk through Jaffna market", "video-2160",
                           r => r with { Container = "mkv", SectionStart = "1:00", SectionEnd = "2:30" }, 1265, 96_500_000);
        video.State = DownloadState.Downloading; video.Fraction = 0.72;
        foreach (var i in new[] { done, failed, audio, video })
        {
            model.Queue.Describe(i);
            model.Queue.Items.Insert(0, i);
        }
        audio.Detail = "2.4 MB/s · " + model.L.T("downloads.timeLeft", ("time", "0:41"));
        video.Detail = "5.1 MB/s · " + model.L.T("downloads.timeLeft", ("time", "1:12"));

        var waiting = Sample(model, "https://youtu.be/e", "Creative Commons nature film", "video-720", duration: 948);
        model.Queue.Describe(waiting);
        model.Queue.Items.Insert(0, waiting);

        foreach (var (title, preset, days) in new[]
                 {
                     ("Lecture notes podcast", "audio-mp3", 3),
                     ("How to make kothu roti", "video-best", 2),
                     ("Photosynthesis explained in 10 minutes", "video-720", 1),
                     ("Bharathiyar poems, read aloud", "audio-m4a", 0),
                 })
        {
            var item = Sample(model, "https://youtu.be/x", title, preset);
            model.AddToHistory(item, "done", DateTimeOffset.Now.AddDays(-days));
        }
        model.RaiseCounts();
    }
}

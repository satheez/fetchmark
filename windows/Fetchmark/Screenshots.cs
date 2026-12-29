using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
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
            window.IsHitTestVisible = false;   // wherever the pointer is, nothing looks hovered
            model.Language = "en";
            model.Engine.ShowAsReady("2026.12.01");
            model.NoticeChecked = true;
            model.AcceptNoticeCommand.Execute(null);
            AddSamples(model);

            // The welcome page first, before a link is pasted
            model.Page = 0;
            await Settle(window);
            Save(window, Path.Combine(folder, "windows-home.png"));
            Note("✓ windows-home.png");

            // Info on its way in
            model.ShowFetching(DemoVideo.Url!);
            await Settle(window);
            Save(window, Path.Combine(folder, "windows-fetching.png"));
            Note("✓ windows-fetching.png");
            model.ShowVideo(DemoVideo);
            await Settle(window, 3000);   // the thumbnail comes from the web
            CheckChoices(window, "a new video");
            model.IsAudioKind = true;
            await Settle(window);
            CheckChoices(window, "audio");
            model.IsVideoKind = true;
            await Settle(window);
            CheckChoices(window, "video again");

            foreach (var (page, language, file) in new[]
                     {
                         (0, "en", "windows-download.png"),
                         (1, "en", "windows-downloads.png"),
                         (2, "en", "windows-history.png"),
                         (3, "en", "windows-settings.png"),
                         (0, "ta", "windows-download-tamil.png"),
                     })
            {
                model.Language = language;
                model.Page = page;
                await Settle(window);
                Save(window, Path.Combine(folder, file));
                Note("✓ " + file);
                CheckChoices(window, file);
            }
            return 0;
        }
        catch (Exception e)
        {
            Note("✗ " + e);
            return 1;
        }
    }

    static async Task Settle(Window window, int wait = 700)
    {
        window.UpdateLayout();
        await Task.Delay(wait);
        await window.Dispatcher.InvokeAsync(() => { }, DispatcherPriority.ApplicationIdle);
    }

    /// <summary>Every list and drop-down in view must show its choice, also after its labels were rebuilt,
    /// and the Download button must be on.</summary>
    static void CheckChoices(MainWindow window, string when)
    {
        void Look(DependencyObject parent)
        {
            for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
            {
                var child = VisualTreeHelper.GetChild(parent, i);
                if (child is UIElement { IsVisible: false }) continue;
                if (child is Selector { HasItems: true } list && Pick.GetId(list) is { } id && (list.SelectedItem as IChoice)?.Id != id)
                    throw new InvalidOperationException($"Nothing is chosen in a list ({when}): it should be \"{id}\"");
                if (child is Button { IsEnabled: false } button && button.Command == App.Model?.DownloadCommand)
                    throw new InvalidOperationException($"The Download button is off ({when})");
                Look(child);
            }
        }
        Look(window);
    }

    static void Save(MainWindow window, string file)
    {
        var root = (FrameworkElement)window.Content;
        var dpi = VisualTreeHelper.GetDpi(window);
        int w = (int)Math.Ceiling(root.ActualWidth * dpi.DpiScaleX), h = (int)Math.Ceiling(root.ActualHeight * dpi.DpiScaleY);
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
            dc.DrawRectangle(new VisualBrush(root) { Stretch = Stretch.None, AlignmentX = AlignmentX.Left, AlignmentY = AlignmentY.Top }, null,
                             new Rect(0, 0, root.ActualWidth, root.ActualHeight));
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
        // With sizes, so the pictures show them
        Formats =
        [
            new("avc1", "none", Height: 360, Fps: 30, Ext: "mp4", Bytes: 24_000_000), new("avc1", "none", Height: 480, Fps: 30, Ext: "mp4", Bytes: 51_000_000),
            new("avc1", "none", Height: 720, Fps: 60, Ext: "mp4", Bytes: 122_000_000), new("avc1", "none", Height: 1080, Fps: 60, Ext: "mp4", Bytes: 235_000_000),
            new("vp9", "none", Height: 2160, Fps: 60, Ext: "mp4", Bytes: 1_190_000_000),
            new("none", "opus", Ext: "webm", Bytes: 10_700_000), new("none", "mp4a.40.2", Ext: "m4a", Bytes: 10_300_000),
        ],
        AudioKbps = 160,
    };

    static void AddSamples(MainViewModel model)
    {
        void Add(string title, string preset, double length, double size, DownloadState state, double? fraction = null, string detail = "")
        {
            var p = model.Shared.Presets.Find(preset);
            var item = new DownloadItem(title, p, new DownloadRequest("https://www.youtube.com/watch?v=sample", p.Id, "", ""), length)
            {
                Size = size, Fraction = fraction, Downloaded = fraction * size, Started = fraction != null, State = state,
            };
            if (state == DownloadState.Failed) { item.ErrorKind = "network"; item.Error = model.L["error.network"]; }
            item.Detail = detail;
            model.Queue.Describe(item);
            model.Queue.Items.Add(item);
        }
        Add("Introduction to linear algebra, lecture 1", "video-1080", 3125, 412_000_000, DownloadState.Downloading, 0.62,
            "4.2 MB/s · " + model.L.T("downloads.timeLeft", ("time", "0:41")));
        Add("A walk through Jaffna market", "video-2160", 1265, 1_200_000_000, DownloadState.Paused, 0.38);
        Add("Evening raga, live in Chennai", "audio-m4a", 2712, 43_400_000, DownloadState.Failed, 0.71);
        Add("Creative Commons nature film", "video-720", 948, 186_000_000, DownloadState.Queued);
        Add("Tamil grammar lesson 3", "audio-m4a", 1830, 28_700_000, DownloadState.Done, 1);

        foreach (var (title, preset, days) in new[]
                 {
                     ("Lecture notes podcast", "audio-mp3", 3),
                     ("How to make kothu roti", "video-best", 2),
                     ("Photosynthesis explained in 10 minutes", "video-720", 1),
                     ("Bharathiyar poems, read aloud", "audio-m4a", 0),
                 })
        {
            var p = model.Shared.Presets.Find(preset);
            model.AddToHistory(new DownloadItem(title, p, new DownloadRequest("https://www.youtube.com/watch?v=sample", p.Id, "", "")), "done", DateTimeOffset.Now.AddDays(-days));
        }
        model.RaiseCounts();
    }
}

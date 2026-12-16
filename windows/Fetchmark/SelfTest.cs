using System.Text;
using Fetchmark.Core;

namespace Fetchmark;

/// <summary>`Fetchmark.exe --self-test &lt;folder&gt;`: sets up the engine in a fresh folder, checks each part runs,
/// then (if YouTube lets this computer in) reads a short public video's info and downloads its audio.
/// Writes self-test.log into the folder. Exits 0 when the engine is set up and works.</summary>
public static class SelfTest
{
    static readonly StringBuilder Log = new();
    static string folder = "";

    static void Note(string s)
    {
        Console.WriteLine(s);
        Log.AppendLine(s);
        try { File.WriteAllText(Path.Combine(folder, "self-test.log"), Log.ToString()); } catch (Exception) { }
    }

    public static async Task<int> Run(SharedFiles files, string dir)
    {
        folder = AppPaths.Ensure(Path.GetFullPath(dir));
        try { return await RunChecks(files); }
        catch (Exception e) { Note("✗ " + e); return 1; }
    }

    static async Task<int> RunChecks(SharedFiles files)
    {
        Note("Shared files: " + files.Directory);
        var loc = new Loc(files.Strings, "en");
        var engine = new EngineManager(files.Engine, Path.Combine(folder, "engine"), () => loc);
        await engine.Install();
        if (!engine.IsReady) { Note("✗ " + engine.Message); return 1; }
        Note("✓ engine installed in " + engine.Folder);

        var ok = true;
        foreach (var (name, args) in new (string, string[])[]
                 {
                     ("yt-dlp.exe", ["--version"]), ("ffmpeg.exe", ["-hide_banner", "-version"]),
                     ("ffprobe.exe", ["-hide_banner", "-version"]), ("deno.exe", ["--version"]),
                 })
        {
            var exe = Path.Combine(engine.Folder, name);
            if (!File.Exists(exe)) { Note($"✗ {name} missing"); ok = false; continue; }
            try
            {
                var r = await ProcessRunner.Run(exe, args);
                Note((r.Status == 0 ? "✓ " : "✗ ") + name + ": " + r.Output.Split('\n')[0].Trim());
                if (r.Status != 0) { ok = false; Note(r.Error); }
            }
            catch (Exception e) { Note($"✗ {name} didn't start: {e.Message}"); ok = false; }
        }
        if (!ok) return 1;

        // Parts of videos and some sites are fetched by ffmpeg itself, so it has to open https links.
        var protocols = await ProcessRunner.Run(Path.Combine(engine.Folder, "ffmpeg.exe"), ["-hide_banner", "-protocols"]);
        var https = protocols.Output.Split('\n').Any(l => l.Trim() == "https");
        Note((https ? "✓" : "✗") + " ffmpeg https support");
        if (!https) return 1;

        // YouTube often blocks data-centre computers, so these steps report but don't fail the test,
        // unless FETCHMARK_SELFTEST_STRICT=1.
        var strict = Environment.GetEnvironmentVariable("FETCHMARK_SELFTEST_STRICT") == "1";
        const string url = "https://www.youtube.com/watch?v=jNQXAC9IVRw";
        var builder = new ArgumentBuilder(files.Presets, files.Progress);
        var parser = new ProgressParser(files.Progress);
        var classifier = new ErrorClassifier(files.Errors);

        // A YouTube video as audio, and a part of an archive.org film as MKV, with the extras added.
        var checks = new[]
        {
            new DownloadRequest(url, "audio-m4a", "", files.Progress.DefaultTemplate) { EmbedExtras = true },
            new DownloadRequest("https://archive.org/details/BigBuckBunny_124", "video-360", "", "%(title).60s [%(id)s].%(ext)s")
            {
                Container = "mkv", SectionStart = "0:20", SectionEnd = "0:30", EmbedExtras = true,
            },
        };
        var failures = 0;
        foreach (var check in checks)
        {
            if (!await RunCheck(check)) failures++;
        }
        return strict && failures > 0 ? 1 : 0;

        async Task<bool> RunCheck(DownloadRequest check)
        {
            var info = await ProcessRunner.Run(engine.YtDlp, builder.Info(check.Url, engine.DenoPath, true), engine.Folder);
            if (info.Status != 0)
            {
                Note($"! info {check.Url}: yt-dlp stopped ({classifier.Classify(info.Error).Kind}): {ErrorClassifier.Detail(info.Error)}");
                return false;
            }
            var video = VideoInfo.Parse(info.Output);
            Note($"✓ info: {video.Title} ({Formatting.Duration(video.Duration)}), up to {video.MaxHeight?.ToString() ?? "?"}p, " +
                 $"subtitles: {string.Join(", ", video.SubtitleLanguages.Take(5))}");

            var saveTo = AppPaths.Ensure(Path.Combine(folder, "downloads"));
            var request = check with { Folder = saveTo };
            string? done = null;
            var lines = 0;
            var runner = new ProcessRunner(engine.YtDlp, builder.Download(request, engine.Folder, engine.DenoPath), engine.Folder)
            {
                OnOutputLine = line =>
                {
                    switch (parser.Parse(line))
                    {
                        case ProgressEvent.Done d: done = d.Path; break;
                        case ProgressEvent.Progress: Interlocked.Increment(ref lines); break;
                    }
                },
            };
            var status = await runner.Start();
            if (status != 0)
            {
                Note($"! download {request.PresetId}: yt-dlp stopped ({classifier.Classify(runner.Error).Kind}): {ErrorClassifier.Detail(runner.Error)}");
                Note(string.Join("\n", runner.Error.Split('\n').TakeLast(25)));
                return false;
            }
            if (done == null || !File.Exists(done)) { Note("✗ download finished but no file was reported"); return false; }
            Note($"✓ download {request.PresetId}: {Path.GetFileName(done)}, {new FileInfo(done).Length} bytes, {lines} progress lines");
            return true;
        }
    }
}

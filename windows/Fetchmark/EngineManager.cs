using System.IO.Compression;
using System.Net.Http;
using Fetchmark.Core;

namespace Fetchmark;

public enum EngineStatus { Missing, Working, Ready, Failed }

/// <summary>Downloads yt-dlp, FFmpeg and Deno from their publishers into Fetchmark's folder, and checks each file
/// against the SHA-256 the publisher lists before using it.</summary>
public sealed class EngineManager(EngineSpec spec, string folder, Func<Loc> loc) : Observable
{
    const string Platform = "windows-x64";
    static readonly string[] Components = ["yt-dlp", "ffmpeg", "deno"];
    static readonly HttpClient Http = CreateClient();

    EngineStatus status;
    string message = "";
    double? progress;
    string? ytdlpVersion;

    public string Folder => folder;
    public string YtDlp => Path.Combine(folder, "yt-dlp.exe");
    public string FFmpeg => Path.Combine(folder, "ffmpeg.exe");
    public string Deno => Path.Combine(folder, "deno.exe");
    public string? DenoPath => File.Exists(Deno) ? Deno : null;

    public EngineStatus Status { get => status; private set { if (Set(ref status, value)) { Raise(nameof(IsReady)); Raise(nameof(IsWorking)); } } }
    public string Message { get => message; private set => Set(ref message, value); }
    public double? Progress { get => progress; private set => Set(ref progress, value); }
    public string? YtDlpVersion { get => ytdlpVersion; set => Set(ref ytdlpVersion, value); }
    public bool IsReady => Status == EngineStatus.Ready;
    public bool IsWorking => Status == EngineStatus.Working;

    static HttpClient CreateClient()
    {
        var c = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        c.DefaultRequestHeaders.UserAgent.ParseAdd("Fetchmark/1.0");
        return c;
    }

    /// <summary>For the README pictures: shows the engine as set up without touching the network.</summary>
    public void ShowAsReady(string version)
    {
        YtDlpVersion = version;
        Message = loc().T("settings.updated", ("version", version));
        Status = EngineStatus.Ready;
    }

    /// <summary>Checks what's already installed, without downloading anything.</summary>
    public async Task Refresh()
    {
        if (!File.Exists(YtDlp) || !File.Exists(FFmpeg)) { Status = EngineStatus.Missing; return; }
        YtDlpVersion = await Version();
        Status = EngineStatus.Ready;
        Message = loc().T("engine.ready");
    }

    /// <summary>Downloads whatever is missing, or everything when updating.</summary>
    public async Task Install(bool update = false)
    {
        if (Status == EngineStatus.Working) return;
        Status = EngineStatus.Working;
        try
        {
            AppPaths.Ensure(folder);
            foreach (var name in Components)
            {
                var source = spec.Components[name][Platform];
                var target = Path.Combine(folder, source.Executable);
                if (File.Exists(target) && !update) continue;
                await InstallOne(name, source);
            }
            YtDlpVersion = await Version();
            Progress = null;
            Message = loc().T("engine.ready");
            Status = EngineStatus.Ready;
        }
        catch (Exception e)
        {
            Progress = null;
            Message = loc().T("engine.failed", ("reason", e.Message));
            // A failed update leaves the old, working engine in place.
            Status = update && File.Exists(YtDlp) && File.Exists(FFmpeg) ? EngineStatus.Ready : EngineStatus.Failed;
        }
    }

    async Task InstallOne(string name, EngineSource source)
    {
        Message = loc().T("engine.downloading", ("name", name));
        Progress = 0;
        var sums = await Http.GetStringAsync(source.Sums);
        var expected = Checksums.Find(sums, source.Asset)
            ?? throw new InvalidOperationException($"{name}: no checksum for {source.Asset} in \"{Shorten(sums)}\"");

        var work = AppPaths.Ensure(Path.Combine(Path.GetTempPath(), "Fetchmark-" + Guid.NewGuid().ToString("N")));
        try
        {
            var file = Path.Combine(work, source.Asset);
            await Download(source.Url, file);
            Message = loc().T("engine.verifying", ("name", name));
            if (!string.Equals(Checksums.Sha256(file), expected, StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException(loc().T("engine.checksum", ("name", name)));

            var wanted = new List<string> { source.Executable };
            if (source.AlsoExtract != null) wanted.AddRange(source.AlsoExtract);
            if (source.Archive)
            {
                var unpacked = Path.Combine(work, "unpacked");
                ZipFile.ExtractToDirectory(file, unpacked);
                foreach (var exe in wanted)
                {
                    var found = Directory.EnumerateFiles(unpacked, exe, SearchOption.AllDirectories).FirstOrDefault()
                        ?? throw new InvalidOperationException($"{exe} isn't in {source.Asset}");
                    Place(found, exe);
                }
            }
            else
            {
                Place(file, source.Executable);
            }
        }
        finally
        {
            try { Directory.Delete(work, true); } catch (Exception) { /* temporary files */ }
        }
    }

    static string Shorten(string text)
    {
        var flat = string.Join(" / ", text.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0));
        return flat.Length > 160 ? flat[..160] + "…" : flat;
    }

    void Place(string from, string name)
    {
        var target = Path.Combine(folder, name);
        var temp = target + ".new";
        File.Copy(from, temp, true);
        File.Move(temp, target, true);
    }

    async Task Download(string url, string file)
    {
        using var response = await Http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead);
        response.EnsureSuccessStatusCode();
        var total = response.Content.Headers.ContentLength;
        await using var input = await response.Content.ReadAsStreamAsync();
        await using var output = File.Create(file);
        var buffer = new byte[1 << 16];
        long done = 0;
        int n;
        while ((n = await input.ReadAsync(buffer)) > 0)
        {
            await output.WriteAsync(buffer.AsMemory(0, n));
            done += n;
            if (total > 0) Progress = (double)done / total.Value;
        }
    }

    async Task<string?> Version()
    {
        try
        {
            var r = await ProcessRunner.Run(YtDlp, ["--version"]);
            return r.Status == 0 ? r.Output.Trim() : null;
        }
        catch (Exception) { return null; }
    }
}

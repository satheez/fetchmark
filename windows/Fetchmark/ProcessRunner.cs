using System.Diagnostics;
using System.Text;

namespace Fetchmark;

/// <summary>Runs a program with a list of arguments (never through a shell) and reports its output line by line.</summary>
public sealed class ProcessRunner
{
    readonly Process process;
    readonly StringBuilder output = new(), error = new();
    readonly TaskCompletionSource<int> exited = new(TaskCreationOptions.RunContinuationsAsynchronously);

    public Action<string>? OnOutputLine { get; init; }
    public Action<string>? OnErrorLine { get; init; }
    /// <summary>True once Cancel was called: the program was stopped on purpose.</summary>
    public bool Cancelled { get; private set; }
    public string Output { get { lock (output) return output.ToString(); } }
    public string Error { get { lock (error) return error.ToString(); } }

    public ProcessRunner(string exe, IEnumerable<string> args, string? extraPath = null)
    {
        var info = new ProcessStartInfo(exe)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var a in args) info.ArgumentList.Add(a);
        info.Environment["PYTHONIOENCODING"] = "utf-8";
        info.Environment["PYTHONUTF8"] = "1";
        if (extraPath != null) info.Environment["PATH"] = extraPath + Path.PathSeparator + info.Environment["PATH"];
        process = new Process { StartInfo = info, EnableRaisingEvents = true };
    }

    public Task<int> Start()
    {
        process.OutputDataReceived += (_, e) =>
        {
            if (e.Data == null) return;
            lock (output) output.AppendLine(e.Data);
            OnOutputLine?.Invoke(e.Data);
        };
        process.ErrorDataReceived += (_, e) =>
        {
            if (e.Data == null) return;
            lock (error) error.AppendLine(e.Data);
            OnErrorLine?.Invoke(e.Data);
        };
        process.Exited += async (_, _) =>
        {
            // Let the last lines arrive before reporting the exit.
            await Task.Run(() => process.WaitForExit());
            exited.TrySetResult(process.ExitCode);
        };
        process.Start();
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();
        return exited.Task;
    }

    /// <summary>Stops the program and the ones it started. What yt-dlp has so far stays in its .part files, so the same download can carry on later.</summary>
    public void Cancel()
    {
        Cancelled = true;
        try { if (!process.HasExited) process.Kill(entireProcessTree: true); }
        catch (Exception) { /* it already stopped */ }
    }

    public static async Task<(int Status, string Output, string Error)> Run(string exe, IEnumerable<string> args, string? extraPath = null)
    {
        var r = new ProcessRunner(exe, args, extraPath);
        var status = await r.Start();
        return (status, r.Output, r.Error);
    }
}

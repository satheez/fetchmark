using System.Collections.ObjectModel;
using System.Windows;
using Fetchmark.Core;

namespace Fetchmark;

public enum DownloadState { Queued, Starting, Downloading, Processing, Done, Failed, Cancelled }

public sealed class DownloadItem : Observable
{
    DownloadState state = DownloadState.Queued;
    double? fraction;
    string detail = "", error = "", path = "", errorKind = "", stateText = "", summary = "";
    string title;

    public DownloadItem(string title, Preset preset, DownloadRequest request, double? duration = null)
    {
        this.title = title;
        Preset = preset;
        Request = request;
        Duration = duration;
    }

    double? size;
    /// <summary>The video's length in seconds, when the site said.</summary>
    public double? Duration { get; }
    /// <summary>The file's size in bytes: an estimate while it downloads, the real size once done.</summary>
    public double? Size { get => size; set => Set(ref size, value); }
    public double FinishedBytes { get; set; }

    /// <summary>The choices made for this download. The folder and network settings are added when it starts.</summary>
    public DownloadRequest Request { get; }
    public string Url => Request.Url;
    public Preset Preset { get; }
    public bool NoPlaylist => Request.NoPlaylist;
    /// <summary>A part of a video comes as one file; a whole video as separate picture and sound.</summary>
    public int ExpectedParts => ArgumentBuilder.GetSection(Request.SectionStart, Request.SectionEnd).IsRange ? 1 : Preset.ExpectedParts;
    public string StateText { get => stateText; set => Set(ref stateText, value); }
    public string Summary { get => summary; set => Set(ref summary, value); }
    public bool IsAudio => Preset.IsAudio;
    public string Title { get => title; set => Set(ref title, value); }
    public int FinishedParts { get; set; }
    public ProcessRunner? Runner { get; set; }

    public DownloadState State
    {
        get => state;
        set
        {
            if (!Set(ref state, value)) return;
            Raise(nameof(IsActive)); Raise(nameof(IsDone)); Raise(nameof(IsFailed)); Raise(nameof(CanRetry)); Raise(nameof(IsIndeterminate)); Raise(nameof(ShowsProgress));
            Raise(nameof(PercentText)); Raise(nameof(IsQueued)); Raise(nameof(IsRunning)); Raise(nameof(CanRemove));
        }
    }

    public double? Fraction { get => fraction; set { if (Set(ref fraction, value)) { Raise(nameof(Percent)); Raise(nameof(PercentText)); Raise(nameof(IsIndeterminate)); } } }
    public double Percent => (fraction ?? 0) * 100;
    public string PercentText => State == DownloadState.Downloading && fraction is double f ? $"{(int)(f * 100)}%" : "";
    public string Detail { get => detail; set => Set(ref detail, value); }
    public string Error { get => error; set { if (Set(ref error, value)) Raise(nameof(HasError)); } }
    public string ErrorKind { get => errorKind; set { if (Set(ref errorKind, value)) Raise(nameof(NeedsEngineUpdate)); } }
    public string Path { get => path; set => Set(ref path, value); }

    public bool IsQueued => State == DownloadState.Queued;
    public bool IsRunning => State is DownloadState.Starting or DownloadState.Downloading or DownloadState.Processing;
    public bool CanRemove => !IsActive;
    public bool IsActive => State is DownloadState.Queued or DownloadState.Starting or DownloadState.Downloading or DownloadState.Processing;
    public bool IsDone => State == DownloadState.Done;
    public bool IsFailed => State is DownloadState.Failed or DownloadState.Cancelled;
    public bool CanRetry => State is DownloadState.Failed or DownloadState.Cancelled;
    public bool HasError => Error.Length > 0;
    public bool NeedsEngineUpdate => ErrorKind == "engineOutdated" && State == DownloadState.Failed;
    public bool ShowsProgress => IsActive;
    public bool IsIndeterminate => State is DownloadState.Starting or DownloadState.Processing || (State == DownloadState.Downloading && fraction == null);
}

/// <summary>Runs downloads, up to three at a time, and records each finished one in History.</summary>
public sealed class DownloadQueue(MainViewModel app)
{
    const int MaxParallel = 3;

    public ObservableCollection<DownloadItem> Items { get; } = [];

    public int ActiveCount => Items.Count(i => i.IsActive);

    public DownloadItem Add(string title, Preset preset, DownloadRequest request, double? duration = null)
    {
        var item = new DownloadItem(title, preset, request, duration);
        Items.Insert(0, item);
        Describe(item);
        Pump();
        return item;
    }

    public void Cancel(DownloadItem item)
    {
        if (!item.IsActive) return;
        var wasRunning = item.Runner != null;
        item.State = DownloadState.Cancelled;
        item.Runner?.Cancel();
        Describe(item);
        if (!wasRunning) Pump();
    }

    /// <summary>Takes one download off the list, stopping it first if it is still going. A downloaded file stays where it is.</summary>
    public void Remove(DownloadItem item)
    {
        if (item.IsActive) Cancel(item);
        Items.Remove(item);
        Pump();
    }

    public void Retry(DownloadItem item)
    {
        if (!item.CanRetry) return;
        item.Error = ""; item.ErrorKind = ""; item.Fraction = null; item.FinishedParts = 0; item.FinishedBytes = 0; item.Size = null;
        item.State = DownloadState.Queued;
        Describe(item);
        Pump();
    }

    public void ClearFinished()
    {
        foreach (var i in Items.Where(i => !i.IsActive).ToList()) Items.Remove(i);
        app.RaiseCounts();
    }

    void Pump()
    {
        app.RaiseCounts();
        var running = Items.Count(i => i.State is DownloadState.Starting or DownloadState.Downloading or DownloadState.Processing);
        foreach (var item in Items.Reverse().Where(i => i.State == DownloadState.Queued).ToList())
        {
            if (running >= MaxParallel) break;
            running++;
            _ = Run(item);
        }
    }

    async Task Run(DownloadItem item)
    {
        var engine = app.Engine;
        if (!engine.IsReady)
        {
            Fail(item, "engineMissing", app.L["error.engineMissing"], "");
            Pump();
            return;
        }
        item.State = DownloadState.Starting;
        Describe(item);
        var folder = app.Settings.SaveFolder;
        try { AppPaths.Ensure(folder); }
        catch (Exception e) { Fail(item, "unknown", app.L.T("error.unknown", ("detail", e.Message)), ""); Pump(); return; }

        var request = item.Request with
        {
            Folder = folder,
            Template = app.Settings.Template,
            CookiesBrowser = app.Settings.CookiesBrowser,
            SpeedLimit = app.Settings.SpeedLimit,
            Proxy = app.Settings.Proxy,
        };
        var args = app.Arguments.Download(request, engine.Folder, engine.DenoPath);
        var ui = Application.Current.Dispatcher;
        var runner = new ProcessRunner(engine.YtDlp, args, engine.Folder)
        {
            OnOutputLine = line => ui.InvokeAsync(() => OnLine(item, line)),
        };
        item.Runner = runner;
        int status;
        try { status = await runner.Start(); }
        catch (Exception e) { item.Runner = null; Fail(item, "unknown", app.L.T("error.unknown", ("detail", e.Message)), ""); Pump(); return; }
        await ui.InvokeAsync(() => { });   // let the last progress lines land first
        item.Runner = null;

        if (item.State == DownloadState.Cancelled)
        {
            app.AddToHistory(item, "cancelled");
        }
        else if (status == 0)
        {
            item.State = DownloadState.Done;
            item.Fraction = 1;
            try { if (item.Path.Length > 0 && File.Exists(item.Path)) item.Size = new FileInfo(item.Path).Length; }
            catch (Exception) { /* keep the estimate */ }
            Describe(item);
            app.AddToHistory(item, "done");
        }
        else
        {
            var (kind, message) = app.FriendlyError(runner.Error);
            Fail(item, kind, message, runner.Error);
        }
        Pump();
    }

    void OnLine(DownloadItem item, string line)
    {
        if (item.State == DownloadState.Cancelled) return;
        switch (app.Parser.Parse(line))
        {
            case ProgressEvent.Done done:
                item.Path = done.Path;
                break;
            case ProgressEvent.Processing:
                item.State = DownloadState.Processing;
                Describe(item);
                break;
            case ProgressEvent.Progress { Update: var u }:
                if (u.Status == "finished")
                {
                    item.FinishedParts++;
                    item.FinishedBytes += u.Total ?? u.Downloaded ?? 0;
                    if (item.FinishedBytes > 0) { item.Size = item.FinishedBytes; Describe(item); }
                    item.Fraction = ProgressParser.Overall(item.FinishedParts, null, item.ExpectedParts) ?? item.Fraction;
                    break;
                }
                if (item.State != DownloadState.Downloading)
                {
                    item.State = DownloadState.Downloading;
                    Describe(item);
                }
                item.Fraction = ProgressParser.Overall(item.FinishedParts, u.Fraction, item.ExpectedParts);
                if (u.Total is double total && item.Size != item.FinishedBytes + total) { item.Size = item.FinishedBytes + total; Describe(item); }
                var parts = new List<string>();
                if (u.Speed is { } s) parts.Add(Formatting.Speed(s));
                if (u.Eta is { } eta) parts.Add(app.L.T("downloads.timeLeft", ("time", Formatting.Duration(eta))));
                item.Detail = string.Join(" · ", parts);
                app.RaiseProgress();
                break;
        }
    }

    void Fail(DownloadItem item, string kind, string message, string stderr)
    {
        item.State = DownloadState.Failed;
        item.ErrorKind = kind;
        item.Error = message;
        Describe(item);
        if (kind != "engineMissing") app.AddToHistory(item, "failed");
    }

    public void Describe(DownloadItem item)
    {
        item.StateText = StateLabel(item.State);
        item.Summary = app.SummaryOf(item);
        if (item.State != DownloadState.Downloading) item.Detail = "";
        app.RaiseCounts();
    }

    string StateLabel(DownloadState state) => state switch
    {
        DownloadState.Queued => app.L["downloads.queued"],
        DownloadState.Starting => app.L["downloads.starting"],
        DownloadState.Downloading => app.L["downloads.downloading"],
        DownloadState.Processing => app.L["downloads.processing"],
        DownloadState.Done => app.L["downloads.done"],
        DownloadState.Failed => app.L["downloads.failed"],
        _ => app.L["downloads.cancelled"],
    };
}

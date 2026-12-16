using System.Collections.ObjectModel;
using System.Windows;
using Fetchmark.Core;

namespace Fetchmark;

public enum DownloadState { Queued, Starting, Downloading, Processing, Done, Failed, Cancelled }

public sealed class DownloadItem : Observable
{
    DownloadState state = DownloadState.Queued;
    double? fraction;
    string detail = "", error = "", path = "", errorKind = "";
    string title;

    public DownloadItem(string url, string title, Preset preset, bool noPlaylist)
    {
        Url = url;
        this.title = title;
        Preset = preset;
        NoPlaylist = noPlaylist;
    }

    public string Url { get; }
    public Preset Preset { get; }
    public bool NoPlaylist { get; }
    public string Title { get => title; set => Set(ref title, value); }
    public int FinishedParts { get; set; }
    public ProcessRunner? Runner { get; set; }

    public DownloadState State
    {
        get => state;
        set
        {
            if (!Set(ref state, value)) return;
            Raise(nameof(IsActive)); Raise(nameof(IsDone)); Raise(nameof(CanRetry)); Raise(nameof(IsIndeterminate)); Raise(nameof(ShowsProgress));
        }
    }

    public double? Fraction { get => fraction; set { if (Set(ref fraction, value)) { Raise(nameof(Percent)); Raise(nameof(IsIndeterminate)); } } }
    public double Percent => (fraction ?? 0) * 100;
    public string Detail { get => detail; set => Set(ref detail, value); }
    public string Error { get => error; set { if (Set(ref error, value)) Raise(nameof(HasError)); } }
    public string ErrorKind { get => errorKind; set { if (Set(ref errorKind, value)) Raise(nameof(NeedsEngineUpdate)); } }
    public string Path { get => path; set => Set(ref path, value); }

    public bool IsActive => State is DownloadState.Queued or DownloadState.Starting or DownloadState.Downloading or DownloadState.Processing;
    public bool IsDone => State == DownloadState.Done;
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

    public DownloadItem Add(string url, string title, Preset preset, bool noPlaylist)
    {
        var item = new DownloadItem(url, title, preset, noPlaylist);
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

    public void Retry(DownloadItem item)
    {
        if (!item.CanRetry) return;
        item.Error = ""; item.ErrorKind = ""; item.Fraction = null; item.FinishedParts = 0;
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

        var request = new DownloadRequest(item.Url, item.Preset.Id, folder, app.Settings.Template,
                                          app.Settings.Subtitles, app.Settings.SubtitleLanguage, item.NoPlaylist);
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
                    item.Fraction = ProgressParser.Overall(item.FinishedParts, null, item.Preset.ExpectedParts) ?? item.Fraction;
                    break;
                }
                item.State = DownloadState.Downloading;
                item.Fraction = ProgressParser.Overall(item.FinishedParts, u.Fraction, item.Preset.ExpectedParts);
                var parts = new List<string>();
                if (u.Speed is { } s) parts.Add(Formatting.Speed(s));
                if (u.Eta is { } eta) parts.Add(app.L.T("downloads.timeLeft", ("time", Formatting.Duration(eta))));
                item.Detail = parts.Count > 0 ? string.Join(" · ", parts) : app.L["downloads.downloading"];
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

    public void Describe(DownloadItem item) => item.Detail = item.State switch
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

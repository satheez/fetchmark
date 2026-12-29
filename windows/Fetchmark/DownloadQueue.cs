using System.Collections.ObjectModel;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using Fetchmark.Core;

namespace Fetchmark;

public enum DownloadState
{
    Queued, Starting, Downloading, Processing, Paused, Done, Failed, Cancelled,
    /// <summary>The folder already had a file with this name, so nothing was downloaded. The user picks what to do.</summary>
    Exists,
}

public sealed class DownloadItem : Observable
{
    DownloadState state = DownloadState.Queued;
    double? fraction;
    string detail = "", note = "", error = "", path = "", errorKind = "", stateText = "", summary = "";
    string title;
    ImageSource? icon;

    public DownloadItem(string title, Preset preset, DownloadRequest request, double? duration = null, int? best = null)
    {
        this.title = title;
        Preset = preset;
        Request = request;
        Duration = duration;
        Best = best;
        VideoKey = Links.VideoKey(request.Url);
    }

    double? size;
    /// <summary>The video's length in seconds, when the site said.</summary>
    public double? Duration { get; }
    /// <summary>The tallest quality the site had, when it was known.</summary>
    public int? Best { get; }
    /// <summary>The same for every link to this video.</summary>
    public string VideoKey { get; }
    /// <summary>The file's size in bytes: an estimate while it downloads, the real size once done.</summary>
    public double? Size { get => size; set => Set(ref size, value); }
    public double FinishedBytes { get; set; }
    /// <summary>The bytes it has so far.</summary>
    public double? Downloaded { get; set; }

    /// <summary>The choices made for this download. The sign-in, proxy and speed limit are added when it starts.</summary>
    public DownloadRequest Request { get; set; }
    public string Url => Request.Url;
    public Preset Preset { get; }
    public bool NoPlaylist => Request.NoPlaylist;
    /// <summary>A part of a video comes as one file; a whole video as separate picture and sound.</summary>
    public int ExpectedParts => ArgumentBuilder.GetSection(Request.SectionStart, Request.SectionEnd).IsRange ? 1 : Preset.ExpectedParts;
    /// <summary>What it saves, to tell when the same thing is asked for again.</summary>
    public DownloadVersion Version => DownloadVersion.Of(Preset, Best, Request.Container, Request.SectionStart, Request.SectionEnd);
    public string StateText { get => stateText; set => Set(ref stateText, value); }
    public string Summary { get => summary; set => Set(ref summary, value); }
    public bool IsAudio => Preset.IsAudio;
    public string Title { get => title; set => Set(ref title, value); }
    /// <summary>The icon of the site it comes from, when it's here.</summary>
    public ImageSource? Icon { get => icon; set { if (Set(ref icon, value)) Raise(nameof(HasIcon)); } }
    public bool HasIcon => Icon != null;
    public int FinishedParts { get; set; }
    public ProcessRunner? Runner { get; set; }
    /// <summary>True once some of it has been downloaded, so there is something to carry on from.</summary>
    public bool Started { get; set; }
    /// <summary>Fetchmark closed before it finished.</summary>
    public bool Interrupted { get; set; }
    /// <summary>The file yt-dlp said was already there.</summary>
    public string? AlreadyThere { get; set; }
    /// <summary>The file this one takes the place of once it's complete, when the user chose Replace.</summary>
    public string? Replaces { get; set; }

    /// <summary>Everything a row shows depends on it.</summary>
    public DownloadState State { get => state; set { if (Set(ref state, value)) Raise(""); } }

    public double? Fraction { get => fraction; set { if (Set(ref fraction, value)) { Raise(nameof(Percent)); Raise(nameof(IsIndeterminate)); Raise(nameof(ShowsProgress)); } } }
    public double Percent => (fraction ?? 0) * 100;
    /// <summary>"62%", when it's known.</summary>
    public string PercentText => fraction is double f ? $"{(int)(f * 100)}%" : "";
    /// <summary>Speed and time left, beside the sizes.</summary>
    public string Detail { get => detail; set => Set(ref detail, value); }
    /// <summary>What there is to know or decide, on a line of its own.</summary>
    public string Note { get => note; set => Set(ref note, value); }
    public string Error { get => error; set { if (Set(ref error, value)) Raise(nameof(HasError)); } }
    public string ErrorKind { get => errorKind; set { if (Set(ref errorKind, value)) { Raise(nameof(NeedsEngineUpdate)); Raise(nameof(IsInterrupted)); Raise(nameof(IsProblem)); Raise(nameof(IsStopped)); } } }
    public string Path { get => path; set => Set(ref path, value); }

    public bool IsQueued => State == DownloadState.Queued;
    public bool IsRunning => State is DownloadState.Starting or DownloadState.Downloading or DownloadState.Processing;
    public bool IsActive => IsQueued || IsRunning;
    public bool IsPaused => State == DownloadState.Paused;
    public bool IsExisting => State == DownloadState.Exists;
    public bool IsDone => State == DownloadState.Done;
    /// <summary>Stopped by something other than the user, with nothing lost: the connection dropped, or Fetchmark closed.</summary>
    public bool IsInterrupted => (IsPaused && Interrupted) || (State == DownloadState.Failed && ErrorKind == "network" && ShowsResume);
    public bool IsFailed => State is DownloadState.Failed or DownloadState.Cancelled;
    /// <summary>It went wrong in a way that carrying on may not fix, so it's red.</summary>
    public bool IsProblem => State == DownloadState.Failed && !IsInterrupted;
    /// <summary>It has stopped for now, so it's slate instead of burgundy.</summary>
    public bool IsStopped => IsPaused || IsInterrupted || IsExisting;
    /// <summary>Kept between launches: everything that still has something to do.</summary>
    public bool IsUnfinished => IsActive || State is DownloadState.Paused or DownloadState.Failed;
    /// <summary>Joining and converting can't be paused, and a part of a video would start again from the beginning.</summary>
    public bool CanPause => IsQueued || (State is DownloadState.Starting or DownloadState.Downloading && Request.CanResume);
    public bool CanResume => State is DownloadState.Paused or DownloadState.Failed or DownloadState.Cancelled;
    /// <summary>"Resume" when it carries on from where it stopped, "Retry" when it starts again.</summary>
    public bool ShowsResume => CanResume && (IsPaused || (Started && Request.CanResume));
    public bool ShowsRetry => CanResume && !ShowsResume;
    public bool CanCancel => IsActive || IsPaused;
    public bool CanRemove => !CanCancel;
    public bool HasError => Error.Length > 0;
    public bool NeedsEngineUpdate => ErrorKind == "engineOutdated" && State == DownloadState.Failed;
    public bool ShowsProgress => IsRunning || (fraction != null && (IsQueued || IsPaused || State == DownloadState.Failed));
    public bool IsIndeterminate => State is DownloadState.Starting or DownloadState.Processing || (State == DownloadState.Downloading && fraction == null);
}

/// <summary>What to do about a file that is already there: replace it, or keep both.</summary>
public sealed record Copy(string Path, bool Replaces);

/// <summary>The same video in the same quality, somewhere already: unfinished in the list, or saved earlier.</summary>
public sealed record Duplicate(DownloadItem? InQueue, HistoryEntry? Saved);

/// <summary>Runs downloads, up to three at a time, and records each finished one in History.</summary>
public sealed class DownloadQueue(MainViewModel app, QueueStore store)
{
    const int MaxParallel = 3;
    DateTime lastSave;
    bool willSave;

    public ObservableCollection<DownloadItem> Items { get; } = [];

    public int ActiveCount => Items.Count(i => i.IsActive);

    public DownloadItem Add(string title, Preset preset, DownloadRequest request, double? duration = null, int? best = null, Copy? copy = null)
    {
        var item = new DownloadItem(title, preset, request, duration, best) { Icon = app.Icons.For(request.Url) };
        if (copy == null) KeepApart(item);
        else if (copy.Replaces) ReplaceWith(item, copy.Path);
        else item.Request = item.Request with { Suffix = FileNames.FreeSuffixBeside(copy.Path, "") };
        Items.Insert(0, item);
        Describe(item);
        Changed();
        return item;
    }

    // Duplicates

    /// <summary>The same video in the same quality, unfinished in the list or finished and still in its folder.
    /// `saved` is the history by video; pass it when checking many videos at once.</summary>
    public Duplicate? FindDuplicate(DownloadRequest request, int? best, Dictionary<string, List<HistoryEntry>>? saved = null)
    {
        var preset = app.Shared.Presets.Find(request.PresetId);
        var version = DownloadVersion.Of(preset, best, request.Container, request.SectionStart, request.SectionEnd);
        var key = Links.VideoKey(request.Url);
        if (Items.FirstOrDefault(i => i.VideoKey == key && i.IsUnfinished && i.Version.IsSame(version, i.Preset.Id, preset.Id)) is { } item)
            return new Duplicate(item, null);
        saved ??= app.FinishedByVideo();
        var row = saved.GetValueOrDefault(key)?.FirstOrDefault(e =>
            e.SavedVersion(app.Shared.Presets).IsSame(version, e.Format, preset.Id) && File.Exists(e.Path));
        return row == null ? null : new Duplicate(null, row);
    }

    /// <summary>Two qualities of one video would write to the same file name, so the second gets its quality in the name.</summary>
    void KeepApart(DownloadItem item)
    {
        var others = Items.Where(i => i.VideoKey == item.VideoKey && i.IsUnfinished && i.IsAudio == item.IsAudio).ToList();
        if (others.Count == 0) return;
        item.Request = item.Request with { Suffix = FileNames.FreeSuffix(others.Select(o => "x" + o.Request.Suffix + ".x"), "x", item.Version.Tag(item.Preset)) };
    }

    /// <summary>The new file gets a name of its own and takes the old one's place when it's complete.</summary>
    static void ReplaceWith(DownloadItem item, string path)
    {
        item.Replaces = path;
        item.Request = item.Request with { Suffix = FileNames.FreeSuffixBeside(path, "") };
    }

    /// <summary>Replace, for a download that found a file with its name.</summary>
    public void ReplaceExisting(DownloadItem item)
    {
        if (!item.IsExisting) return;
        ReplaceWith(item, item.Path);
        StartAgain(item);
    }

    /// <summary>Keep both, for a download that found a file with its name.</summary>
    public void KeepBoth(DownloadItem item)
    {
        if (!item.IsExisting) return;
        item.Request = item.Request with { Suffix = FileNames.FreeSuffixBeside(item.Path, "") };
        StartAgain(item);
    }

    // Pause, resume, cancel

    /// <summary>Stops a download and keeps what it has so far.</summary>
    public void Pause(DownloadItem item)
    {
        if (!item.CanPause) return;
        Stop(item, DownloadState.Paused);
        Changed();
    }

    /// <summary>Carries on where a paused, failed or cancelled download stopped. yt-dlp finds the part files by their names.</summary>
    public void Resume(DownloadItem item)
    {
        if (item.CanResume) StartAgain(item);
    }

    public bool CanPauseAny => Items.Any(i => i.CanPause);
    public bool CanResumeAny => Items.Any(ResumesWithAll);

    /// <summary>Paused ones, and those the network stopped. Others failed for a reason that trying again won't change.</summary>
    static bool ResumesWithAll(DownloadItem item) => item.IsPaused || (item.State == DownloadState.Failed && item.ErrorKind == "network");

    public void PauseAll()
    {
        foreach (var item in Items.Where(i => i.CanPause).ToList()) Stop(item, DownloadState.Paused);
        Changed();
    }

    public void ResumeAll()
    {
        foreach (var item in Items.Where(ResumesWithAll).ToList()) Prepare(item);
        Changed();
    }

    public void Cancel(DownloadItem item)
    {
        if (!item.CanCancel) return;
        var wasRunning = item.Runner != null;
        Stop(item, DownloadState.Cancelled);
        if (wasRunning) app.AddToHistory(item, "cancelled");
        Changed();
    }

    /// <summary>Takes one download off the list, stopping it first if it is still going. A downloaded file stays where it is.</summary>
    public void Remove(DownloadItem item)
    {
        Cancel(item);
        Items.Remove(item);
        Changed();
    }

    public void ClearFinished()
    {
        foreach (var i in Items.Where(i => i.IsDone || i.IsFailed || i.IsExisting).ToList()) Items.Remove(i);
        Changed();
    }

    /// <summary>The new state shows at once; the program itself may take a moment to stop.</summary>
    void Stop(DownloadItem item, DownloadState state)
    {
        item.State = state;
        item.Runner?.Cancel();
        Describe(item);
    }

    void StartAgain(DownloadItem item)
    {
        Prepare(item);
        Changed();
    }

    /// <summary>Back to waiting. How far it got stays on show until yt-dlp reports where it carries on.</summary>
    void Prepare(DownloadItem item)
    {
        item.Error = ""; item.ErrorKind = ""; item.Path = ""; item.AlreadyThere = null; item.Interrupted = false;
        item.FinishedParts = 0; item.FinishedBytes = 0;
        if (!item.Started || !item.Request.CanResume) { item.Fraction = null; item.Downloaded = null; }
        item.State = DownloadState.Queued;
        Describe(item);
    }

    // Between launches

    /// <summary>Puts back the downloads that weren't finished last time, paused.</summary>
    public void Restore()
    {
        foreach (var saved in store.Load())
        {
            var item = new DownloadItem(saved.Title, app.Shared.Presets.Find(saved.Request.PresetId), saved.Request, saved.Duration, saved.Best)
            {
                Fraction = saved.Fraction, Size = saved.Size, Downloaded = saved.Downloaded, Started = saved.Started, Replaces = saved.Replaces, Interrupted = saved.Started,
                Error = saved.Error ?? "", ErrorKind = saved.ErrorKind ?? "",
                State = saved.Error == null ? DownloadState.Paused : DownloadState.Failed,
                Icon = app.Icons.For(saved.Request.Url),
            };
            Items.Add(item);
            Describe(item);
        }
    }

    /// <summary>Fetchmark is closing: note how far each download got, and stop them.</summary>
    public void ShutDown()
    {
        Save();
        foreach (var item in Items) item.Runner?.Cancel();
    }

    /// <summary>Once, a moment after the last of several changes, so adding a long playlist writes the list once.</summary>
    async void SaveSoon()
    {
        if (willSave) return;
        willSave = true;
        await Task.Delay(200);
        if (willSave) Save();
    }

    void Save()
    {
        willSave = false;
        lastSave = DateTime.Now;
        store.Save(Items.Where(i => i.IsUnfinished).Select(i =>
        {
            var failed = i.State == DownloadState.Failed;
            return new SavedDownload(i.Request, i.Title, i.Duration, i.Best, i.Fraction, i.Size, i.Downloaded, i.Started, i.Replaces, failed ? i.Error : null, failed ? i.ErrorKind : null);
        }));
    }

    // Running

    /// <summary>After any change: start what can start, and keep the list on disk up to date.</summary>
    void Changed()
    {
        // A download that was paused and resumed at once waits for its old program to end.
        while (Items.Count(i => i.IsRunning) < MaxParallel && Items.LastOrDefault(i => i.IsQueued && i.Runner == null) is { } next)
            _ = Run(next);
        app.RaiseCounts();
        CommandManager.InvalidateRequerySuggested();   // Pause all and Resume all
        SaveSoon();
    }

    async Task Run(DownloadItem item)
    {
        var engine = app.Engine;
        if (!engine.IsReady)
        {
            Fail(item, "engineMissing", app.L["error.engineMissing"]);
            return;
        }
        item.State = DownloadState.Starting;
        Describe(item);
        ProcessRunner runner;
        int status;
        try
        {
            AppPaths.Ensure(item.Request.Folder);
            // From Settings as they are now, so choosing a browser there and pressing Retry works. The folder and file name stay
            // as they were when it was added, or a resumed download wouldn't find its part files.
            var request = item.Request with
            {
                CookiesBrowser = app.Settings.CookiesBrowser,
                SpeedLimit = app.Settings.SpeedLimit,
                Proxy = app.Settings.Proxy,
            };
            var args = app.Arguments.Download(request, engine.Folder, engine.DenoPath);
            var ui = Application.Current.Dispatcher;
            ProcessRunner? mine = null;
            runner = mine = new ProcessRunner(engine.YtDlp, args, engine.Folder)
            {
                OnOutputLine = line => ui.InvokeAsync(() => { if (mine is { Cancelled: false }) OnLine(item, line); }),
            };
            item.Runner = runner;
            status = await runner.Start();
            await ui.InvokeAsync(() => { });   // let the last progress lines land first
        }
        catch (Exception e)
        {
            item.Runner = null;
            Fail(item, "unknown", app.L.T("error.unknown", ("detail", e.Message)));
            Changed();
            return;
        }
        item.Runner = null;
        if (!runner.Cancelled) Finish(item, status, runner.Error);   // paused, cancelled or removed: its state is already set
        Changed();
    }

    void Finish(DownloadItem item, int status, string stderr)
    {
        if (status != 0)
        {
            var (kind, message) = app.FriendlyError(stderr);
            Fail(item, kind, message);
            return;
        }
        if (item.Path.Length > 0 && item.Path == item.AlreadyThere && !item.Started)
        {
            FoundExisting(item);
            return;
        }
        if (item.Replaces is { } old && item.Path.Length > 0)
        {
            try { item.Path = FileNames.Replace(old, item.Path); }
            catch (Exception) { /* the old file is in use: the new one stays under its own name */ }
            item.Replaces = null;
        }
        item.Fraction = 1;
        try { if (item.Path.Length > 0 && File.Exists(item.Path)) item.Size = new FileInfo(item.Path).Length; }
        catch (Exception) { /* keep the estimate */ }
        item.State = DownloadState.Done;
        Describe(item);
        app.AddToHistory(item, "done");
    }

    /// <summary>yt-dlp downloads nothing when the folder has a file with the same name. If that file is known to be something else
    /// (another quality, or another video with the same title), this one is saved beside it; otherwise the user decides.</summary>
    void FoundExisting(DownloadItem item)
    {
        if (item.Request.Suffix.Length == 0 && app.FinishedAt(item.Path) is { } prior)
        {
            var sameVideo = Links.VideoKey(prior.Url) == item.VideoKey;
            var sameVersion = prior.SavedVersion(app.Shared.Presets).IsSame(item.Version, prior.Format, item.Preset.Id);
            if (!(sameVideo && sameVersion))
            {
                item.Request = item.Request with { Suffix = FileNames.FreeSuffixBeside(item.Path, sameVideo ? item.Version.Tag(item.Preset) : "") };
                Prepare(item);
                return;
            }
        }
        item.Fraction = null;
        item.State = DownloadState.Exists;
        Describe(item);
    }

    void OnLine(DownloadItem item, string line)
    {
        switch (app.Parser.Parse(line))
        {
            case ProgressEvent.Done done:
                item.Path = done.Path;
                break;
            case ProgressEvent.Exists exists:
                item.AlreadyThere = exists.Path;
                break;
            case ProgressEvent.Processing:
                item.State = DownloadState.Processing;
                Describe(item);
                break;
            case ProgressEvent.Progress { Update: var u }:
                // yt-dlp also says "finished", with no byte count, for a file that was already there.
                if (u.Downloaded != null) item.Started = true;
                if (u.Status == "finished")
                {
                    item.FinishedParts++;
                    item.FinishedBytes += u.Total ?? u.Downloaded ?? 0;
                    if (item.FinishedBytes > 0) item.Size = item.Downloaded = item.FinishedBytes;
                    item.Fraction = ProgressParser.Overall(item.FinishedParts, null, item.ExpectedParts) ?? item.Fraction;
                    DescribeProgress(item);
                    break;
                }
                if (item.State != DownloadState.Downloading)
                {
                    item.State = DownloadState.Downloading;
                    Describe(item);
                }
                item.Fraction = ProgressParser.Overall(item.FinishedParts, u.Fraction, item.ExpectedParts);
                if (u.Total is double total) item.Size = item.FinishedBytes + total;
                if (u.Downloaded is double have) item.Downloaded = item.FinishedBytes + have;
                var parts = new List<string>();
                if (u.Speed is { } s) parts.Add(Formatting.Speed(s));
                if (u.Eta is { } eta) parts.Add(app.L.T("downloads.timeLeft", ("time", Formatting.Duration(eta))));
                item.Detail = string.Join(" · ", parts);
                DescribeProgress(item);
                app.RaiseProgress();
                if (DateTime.Now - lastSave > TimeSpan.FromSeconds(5)) SaveSoon();
                break;
        }
    }

    void Fail(DownloadItem item, string kind, string message)
    {
        item.ErrorKind = kind;
        item.Error = message;
        item.State = DownloadState.Failed;
        Describe(item);
        if (kind != "engineMissing") app.AddToHistory(item, "failed");
    }

    public void Describe(DownloadItem item)
    {
        if (item.State != DownloadState.Downloading) item.Detail = "";
        item.Note = item.IsPaused && item.Interrupted ? app.L["downloads.interrupted"]
            : item.IsExisting ? app.L.T("downloads.existsText", ("file", Path.GetFileName(item.Path))) : "";
        DescribeProgress(item);
        app.RaiseCounts();
    }

    /// <summary>The words that change as it moves.</summary>
    void DescribeProgress(DownloadItem item)
    {
        item.StateText = StateLabel(item);
        item.Summary = app.SummaryOf(item) + (item.Detail.Length > 0 ? " · " + item.Detail : "");
    }

    /// <summary>"62%", "Paused at 38%", "Interrupted at 71%", or just the state.</summary>
    string StateLabel(DownloadItem item) => item.State switch
    {
        DownloadState.Downloading when item.PercentText.Length > 0 => item.PercentText,
        DownloadState.Paused or DownloadState.Failed when item.IsInterrupted && item.PercentText.Length > 0 => app.L.T("downloads.interruptedAt", ("percent", item.PercentText)),
        DownloadState.Paused when item.PercentText.Length > 0 => app.L.T("downloads.pausedAt", ("percent", item.PercentText)),
        DownloadState.Queued => app.L["downloads.queued"],
        DownloadState.Starting => app.L["downloads.starting"],
        DownloadState.Downloading => app.L["downloads.downloading"],
        DownloadState.Processing => app.L["downloads.processing"],
        DownloadState.Paused => app.L["downloads.paused"],
        DownloadState.Exists => app.L["downloads.exists"],
        DownloadState.Done => app.L["downloads.done"],
        DownloadState.Failed => app.L["downloads.failed"],
        _ => app.L["downloads.cancelled"],
    };
}

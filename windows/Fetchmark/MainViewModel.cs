using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Windows;
using Fetchmark.Core;

namespace Fetchmark;

public sealed record Choice(string Id, string Label);

public sealed class PlaylistRow(PlaylistEntry entry) : Observable
{
    bool selected = true;
    public PlaylistEntry Entry { get; } = entry;
    public string Title => Entry.Title;
    public string Length => Formatting.Duration(Entry.Duration);
    public bool Selected { get => selected; set => Set(ref selected, value); }
}

public sealed class HistoryRow(HistoryEntry entry, Loc loc, Preset preset)
{
    public HistoryEntry Entry { get; } = entry;
    public string Title => Entry.Title;
    public string Subtitle => $"{loc[preset.Label]} · {Entry.Date.LocalDateTime:g}" + (Entry.Status == "done" ? "" : " · " + loc["downloads." + Entry.Status]);
    public bool FileExists => Entry.Status == "done" && File.Exists(Entry.Path);
}

/// <summary>Everything the window shows. One instance, made by App.</summary>
public sealed class MainViewModel : Observable
{
    public SharedFiles Shared { get; }
    public AppSettings Settings { get; }
    public Loc L { get; }
    public EngineManager Engine { get; }
    public DownloadQueue Queue { get; }
    public ArgumentBuilder Arguments { get; }
    public ProgressParser Parser { get; }
    readonly ErrorClassifier classifier;
    HistoryStore? history;

    public MainViewModel(SharedFiles shared, AppSettings settings)
    {
        Shared = shared;
        Settings = settings;
        L = new Loc(shared.Strings, settings.Language);
        Engine = new EngineManager(shared.Engine, AppPaths.Engine, () => L);
        Arguments = new ArgumentBuilder(shared.Presets, shared.Progress);
        Parser = new ProgressParser(shared.Progress);
        classifier = new ErrorClassifier(shared.Errors);
        Queue = new DownloadQueue(this);
        try { history = new HistoryStore(System.IO.Path.Combine(AppPaths.Ensure(AppPaths.Home), "history.sqlite")); }
        catch (Exception) { history = null; }
        selectedPreset = shared.Presets.Find(settings.DefaultPreset).Id;

        FetchCommand = new Command(() => _ = FetchInfo(), _ => !IsFetching);
        PasteCommand = new Command(Paste);
        DownloadCommand = new Command(DownloadVideo, _ => Info != null && !Info.IsPlaylist);
        OpenPlaylistCommand = new Command(() => ShowPlaylist = true);
        ClosePlaylistCommand = new Command(() => ShowPlaylist = false);
        SelectAllCommand = new Command(() => { foreach (var r in PlaylistRows) r.Selected = true; });
        SelectNoneCommand = new Command(() => { foreach (var r in PlaylistRows) r.Selected = false; });
        DownloadPlaylistCommand = new Command(DownloadPlaylist);
        CancelCommand = new Command(p => { if (p is DownloadItem i) Queue.Cancel(i); });
        RetryCommand = new Command(p => { if (p is DownloadItem i) Queue.Retry(i); });
        ClearFinishedCommand = new Command(Queue.ClearFinished);
        OpenCommand = new Command(p => OpenFile(PathOf(p)));
        RevealCommand = new Command(p => Reveal(PathOf(p)));
        RedownloadCommand = new Command(p => { if (p is HistoryRow r) Redownload(r.Entry); });
        CopyLinkCommand = new Command(p => { if (p is HistoryRow r) Clipboard.SetText(r.Entry.Url); });
        ClearHistoryCommand = new Command(ClearHistory);
        UpdateEngineCommand = new Command(() => _ = Engine.Install(update: true), _ => !Engine.IsWorking);
        SetupEngineCommand = new Command(() => _ = Engine.Install(), _ => !Engine.IsWorking);
        AcceptNoticeCommand = new Command(AcceptNotice, _ => NoticeChecked);
        ChooseFolderCommand = new Command(ChooseFolder);
        NavigateCommand = new Command(p => { if (p is string s && int.TryParse(s, out var n)) Page = n; });
        Queue.Items.CollectionChanged += (_, _) => RaiseCounts();
        RefreshHistory();
    }

    // Commands
    public Command FetchCommand { get; }
    public Command PasteCommand { get; }
    public Command DownloadCommand { get; }
    public Command OpenPlaylistCommand { get; }
    public Command ClosePlaylistCommand { get; }
    public Command SelectAllCommand { get; }
    public Command SelectNoneCommand { get; }
    public Command DownloadPlaylistCommand { get; }
    public Command CancelCommand { get; }
    public Command RetryCommand { get; }
    public Command ClearFinishedCommand { get; }
    public Command OpenCommand { get; }
    public Command RevealCommand { get; }
    public Command RedownloadCommand { get; }
    public Command CopyLinkCommand { get; }
    public Command ClearHistoryCommand { get; }
    public Command UpdateEngineCommand { get; }
    public Command SetupEngineCommand { get; }
    public Command AcceptNoticeCommand { get; }
    public Command ChooseFolderCommand { get; }
    public Command NavigateCommand { get; }

    // Navigation: 0 Download, 1 Downloads, 2 History, 3 Settings
    int page;
    public int Page { get => page; set => Set(ref page, value); }

    public string Version => typeof(MainViewModel).Assembly.GetName().Version is { } v ? $"{v.Major}.{v.Minor}.{v.Build}" : "";
    public string VersionText => L.T("settings.version", ("version", Version));

    // The notice shown once, before first use
    bool noticeChecked;
    public bool ShowNotice => !Settings.AcceptedNotice;
    public bool NoticeChecked { get => noticeChecked; set => Set(ref noticeChecked, value); }

    void AcceptNotice()
    {
        Settings.AcceptedNotice = true;
        Settings.Save();
        Raise(nameof(ShowNotice));
        if (!Engine.IsReady) _ = Engine.Install();
    }

    // Download page
    string url = "";
    string message = "";
    bool isFetching, isError, showPlaylist;
    VideoInfo? info;
    string selectedPreset;
    string? thumbnail;

    public string Url { get => url; set => Set(ref url, value); }
    public string Message { get => message; set { if (Set(ref message, value)) Raise(nameof(HasMessage)); } }
    public bool HasMessage => Message.Length > 0;
    public bool IsError { get => isError; set => Set(ref isError, value); }
    public bool IsFetching { get => isFetching; set => Set(ref isFetching, value); }
    public VideoInfo? Info
    {
        get => info;
        set
        {
            if (!Set(ref info, value)) return;
            Raise(nameof(HasVideo)); Raise(nameof(HasPlaylist)); Raise(nameof(InfoDetails)); Raise(nameof(PlaylistText));
            Thumbnail = value?.Thumbnail;
        }
    }
    public string? Thumbnail { get => thumbnail; set { if (Set(ref thumbnail, value)) Raise(nameof(HasThumbnail)); } }
    public bool HasThumbnail => !string.IsNullOrEmpty(Thumbnail);
    public bool HasVideo => Info is { IsPlaylist: false };
    public bool HasPlaylist => Info is { IsPlaylist: true };
    public string InfoDetails => Info == null ? "" :
        string.Join(" · ", new[] { Info.Channel, Formatting.Duration(Info.Duration) }.Where(s => !string.IsNullOrEmpty(s)));
    public string PlaylistText => Info == null ? "" : L.T("home.playlistFound", ("count", Info.Entries.Count.ToString()));
    public bool ShowPlaylist { get => showPlaylist; set => Set(ref showPlaylist, value); }
    public ObservableCollection<PlaylistRow> PlaylistRows { get; } = [];

    public List<Choice> Presets => Shared.Presets.Presets.Select(p => new Choice(p.Id, L[p.Label])).ToList();
    public string SelectedPreset { get => selectedPreset; set => Set(ref selectedPreset, value); }

    async Task FetchInfo()
    {
        Info = null;
        var link = Links.Normalize(Url);
        if (link == null) { Show(L["home.invalidUrl"], true); return; }
        Url = link;
        if (!Engine.IsReady) { Show(L["error.engineMissing"], true); return; }
        Show(L["home.fetching"], false);
        IsFetching = true;
        try
        {
            var r = await ProcessRunner.Run(Engine.YtDlp, Arguments.Info(link, Engine.DenoPath, Links.WantsSingleVideo(link)), Engine.Folder);
            if (r.Status != 0 || string.IsNullOrWhiteSpace(r.Output)) { Show(FriendlyError(r.Error).Message, true); return; }
            var parsed = VideoInfo.Parse(r.Output);
            Info = parsed;
            PlaylistRows.Clear();
            foreach (var e in parsed.Entries) PlaylistRows.Add(new PlaylistRow(e));
            Show("", false);
        }
        catch (Exception e) { Show(L.T("error.unknown", ("detail", e.Message)), true); }
        finally { IsFetching = false; }
    }

    void Show(string text, bool error) { Message = text; IsError = error; }

    void Paste()
    {
        if (!Clipboard.ContainsText()) return;
        Url = Clipboard.GetText().Trim();
        _ = FetchInfo();
    }

    /// <summary>When the window comes forward with an empty link box and a YouTube link on the clipboard, use it.</summary>
    public void CheckClipboard()
    {
        if (Url.Length > 0 || ShowNotice) return;
        try
        {
            if (!Clipboard.ContainsText()) return;
            var text = Clipboard.GetText().Trim();
            if (Links.Normalize(text) is { } link && (link.Contains("youtube.com/") || link.Contains("youtu.be/")))
            {
                Url = link;
                Show(L["home.clipboardFound"], false);
            }
        }
        catch (Exception) { /* another app holds the clipboard */ }
    }

    void DownloadVideo()
    {
        if (Info == null) return;
        var preset = Shared.Presets.Find(SelectedPreset);
        Queue.Add(Info.Url ?? Url, Info.Title, preset, noPlaylist: true);
        Show(L["home.added"], false);
    }

    void DownloadPlaylist()
    {
        var preset = Shared.Presets.Find(SelectedPreset);
        foreach (var row in PlaylistRows.Where(r => r.Selected))
            Queue.Add(row.Entry.Url, row.Entry.Title, preset, noPlaylist: true);
        ShowPlaylist = false;
        Show(L["home.added"], false);
        Page = 1;
    }

    // Downloads page
    public int ActiveCount => Queue.ActiveCount;
    public bool HasDownloads => Queue.Items.Count > 0;
    public void RaiseCounts() { Raise(nameof(ActiveCount)); Raise(nameof(HasDownloads)); Raise(nameof(ActiveBadge)); }
    public string ActiveBadge => ActiveCount > 0 ? ActiveCount.ToString() : "";

    public (string Kind, string Message) FriendlyError(string stderr)
    {
        var (kind, key) = classifier.Classify(stderr);
        var detail = ErrorClassifier.Detail(stderr);
        return (kind, L.T(key, ("detail", detail.Length == 0 ? "yt-dlp stopped." : detail)));
    }

    // History page
    string historySearch = "";
    public string HistorySearch { get => historySearch; set { if (Set(ref historySearch, value)) RefreshHistory(); } }
    public ObservableCollection<HistoryRow> History { get; } = [];
    public bool HasHistory => History.Count > 0;

    public void AddToHistory(DownloadItem item, string status)
    {
        try { history?.Add(new HistoryEntry(0, item.Title, item.Url, item.Preset.Id, item.Path, DateTimeOffset.Now, status)); }
        catch (Exception) { /* history is a convenience */ }
        RefreshHistory();
    }

    public void RefreshHistory()
    {
        History.Clear();
        foreach (var e in history?.Search(HistorySearch) ?? []) History.Add(new HistoryRow(e, L, Shared.Presets.Find(e.Format)));
        Raise(nameof(HasHistory));
    }

    void ClearHistory()
    {
        if (MessageBox.Show(L["history.clear"] + "?", L["app.name"], MessageBoxButton.OKCancel, MessageBoxImage.Question) != MessageBoxResult.OK) return;
        try { history?.Clear(); } catch (Exception) { }
        RefreshHistory();
    }

    void Redownload(HistoryEntry e)
    {
        Queue.Add(e.Url, e.Title, Shared.Presets.Find(e.Format), noPlaylist: Links.WantsSingleVideo(e.Url));
        Page = 1;
    }

    static string? PathOf(object? p) => p switch
    {
        DownloadItem d => d.Path,
        HistoryRow h => h.Entry.Path,
        _ => null,
    };

    void OpenFile(string? path)
    {
        if (string.IsNullOrEmpty(path) || !File.Exists(path)) { MessageBox.Show(L["history.missing"], L["app.name"]); return; }
        Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });
    }

    void Reveal(string? path)
    {
        if (string.IsNullOrEmpty(path) || !File.Exists(path)) { MessageBox.Show(L["history.missing"], L["app.name"]); return; }
        var info = new ProcessStartInfo("explorer.exe");
        info.ArgumentList.Add("/select," + path);
        Process.Start(info);
    }

    // Settings page
    public string SaveFolder { get => Settings.SaveFolder; set { Settings.SaveFolder = value; Settings.Save(); Raise(); } }
    public string DefaultPreset
    {
        get => Settings.DefaultPreset;
        set { Settings.DefaultPreset = value; Settings.Save(); Raise(); SelectedPreset = value; }
    }
    public string Template { get => Settings.Template; set { Settings.Template = value; Settings.Save(); Raise(); } }
    public string Subtitles { get => Settings.Subtitles; set { Settings.Subtitles = value; Settings.Save(); Raise(); } }
    public string SubtitleLanguage { get => Settings.SubtitleLanguage; set { Settings.SubtitleLanguage = value.Trim(); Settings.Save(); Raise(); } }
    public string Theme { get => Settings.Theme; set { Settings.Theme = value; Settings.Save(); Raise(); App.ApplyTheme(value); } }
    public string Language
    {
        get => Settings.Language;
        set
        {
            Settings.Language = value; Settings.Save();
            L.SetLanguage(value);
            Raise(); Raise(nameof(Presets)); Raise(nameof(SubtitleChoices)); Raise(nameof(ThemeChoices)); Raise(nameof(VersionText)); Raise(nameof(PlaylistText));
            foreach (var i in Queue.Items) Queue.Describe(i);
            RefreshHistory();
        }
    }

    public List<Choice> SubtitleChoices => [new("off", L["settings.subtitlesOff"]), new("embed", L["settings.subtitlesEmbed"]), new("srt", L["settings.subtitlesSrt"])];
    public List<Choice> ThemeChoices => [new("system", L["settings.themeSystem"]), new("light", L["settings.themeLight"]), new("dark", L["settings.themeDark"])];
    public List<Choice> LanguageChoices => [new("en", "English"), new("ta", "தமிழ்")];

    void ChooseFolder()
    {
        var dialog = new Microsoft.Win32.OpenFolderDialog { InitialDirectory = Directory.Exists(SaveFolder) ? SaveFolder : null };
        if (dialog.ShowDialog() == true) SaveFolder = dialog.FolderName;
    }
}

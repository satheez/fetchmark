using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Windows;
using Fetchmark.Core;

namespace Fetchmark;

public sealed record Choice(string Id, string Label);
public sealed record Tile(string Id, string Label, string Help)
{
    public bool HasHelp => Help.Length > 0;
}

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
    public string Subtitle => $"{loc[preset.IsAudio ? "kind.audio" : "kind.video"]} · {loc[preset.Label]} · {Entry.Date.LocalDateTime:g}";
    public string StatusText => loc["downloads." + Entry.Status];
    public bool IsDone => Entry.Status == "done";
    public bool IsAudio => preset.IsAudio;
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
        ResetChoices();

        FetchCommand = new Command(() => _ = FetchInfo(), _ => !IsFetching);
        PasteCommand = new Command(Paste);
        DownloadCommand = new Command(DownloadVideo, _ => HasVideo && !SectionInvalid);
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
        ClearCommand = new Command(() => { Url = ""; Info = null; Show("", false); });
        OpenSitesCommand = new Command(() => OpenLink(Shared.Sites.ListUrl));
        ToggleOptionsCommand = new Command(() => ShowOptions = !ShowOptions);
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
    public Command ClearCommand { get; }
    public Command OpenSitesCommand { get; }
    public Command ToggleOptionsCommand { get; }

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
    bool isFetching, isError, showPlaylist, showOptions;
    VideoInfo? info;
    string selectedPreset = "video-best";
    string? thumbnail;

    public string Url { get => url; set { if (Set(ref url, value)) Raise(nameof(UrlIsEmpty)); } }
    public bool UrlIsEmpty => Url.Length == 0;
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
            Raise(nameof(HasVideo)); Raise(nameof(HasPlaylist)); Raise(nameof(HasNoInfo)); Raise(nameof(InfoDetails)); Raise(nameof(PlaylistText));
            Raise(nameof(DurationText)); Raise(nameof(QualityPill)); Raise(nameof(SubtitlesPill)); Raise(nameof(HasSubtitles));
            Raise(nameof(AvailableSubtitles)); RaiseTiles();
            Thumbnail = value?.Thumbnail;
            KeepPresetInTiles();
        }
    }
    public string? Thumbnail { get => thumbnail; set { if (Set(ref thumbnail, value)) Raise(nameof(HasThumbnail)); } }
    public bool HasThumbnail => !string.IsNullOrEmpty(Thumbnail);
    public bool HasVideo => Info is { IsPlaylist: false };
    public bool HasPlaylist => Info is { IsPlaylist: true };
    public bool HasNoInfo => Info == null;
    public string InfoDetails => Info == null ? "" :
        string.Join(" · ", new[] { Info.Channel, Formatting.Duration(Info.Duration) }.Where(s => !string.IsNullOrEmpty(s)));
    public string DurationText => Info?.Duration is double d ? Formatting.Duration(d) : "";
    public string QualityPill => Info?.MaxHeight is int h ? HeightName(h) : "";
    public bool HasSubtitles => Info is { SubtitleLanguages.Count: > 0 };
    public string SubtitlesPill => Info == null ? "" : $"{L["home.subtitles"]}: {Info.SubtitleLanguages.Count}";
    public string AvailableSubtitles => Info == null ? "" : string.Join(", ", Info.SubtitleLanguages.Select(LanguageName).Take(12))
                                                              + (Info.SubtitleLanguages.Count > 12 ? ", …" : "");
    public string PlaylistText => Info == null ? "" : L.T("home.playlistFound", ("count", Info.Entries.Count.ToString()));
    public bool ShowPlaylist { get => showPlaylist; set => Set(ref showPlaylist, value); }
    public bool ShowOptions { get => showOptions; set => Set(ref showOptions, value); }
    public ObservableCollection<PlaylistRow> PlaylistRows { get; } = [];

    static string HeightName(int h) => h >= 2160 ? "4K" : h + "p";

    static string LanguageName(string code)
    {
        try
        {
            var c = System.Globalization.CultureInfo.GetCultureInfo(code);
            return c.DisplayName == code || c.ThreeLetterISOLanguageName == "ivl" ? code : $"{c.DisplayName} ({code})";
        }
        catch (Exception) { return code; }
    }

    // The welcome shown before a link is pasted
    public List<string> PopularSites => Shared.Sites.Popular;
    public List<Tile> Steps => [new("1", L["home.step1"], ""), new("2", L["home.step2"], ""), new("3", L["home.step3"], "")];

    // What to download: the choices start from Settings and can be changed for each download
    bool isAudioKind;
    string container = "mp4", subtitles = "off", subtitleLanguages = "en", sponsorBlock = "off", sectionStart = "", sectionEnd = "";
    bool autoSubtitles = true, embedExtras = true;

    public bool IsAudioKind
    {
        get => isAudioKind;
        set
        {
            if (!Set(ref isAudioKind, value)) return;
            Raise(nameof(IsVideoKind)); RaiseTiles(); Raise(nameof(QualityTitle));
            var preferred = Shared.Presets.Find(Settings.DefaultPreset);
            SelectedPreset = preferred.IsAudio == value ? preferred.Id : (value ? Shared.Presets.Audio[0].Id : Shared.Presets.Video[0].Id);
            KeepPresetInTiles();
        }
    }
    public bool IsVideoKind { get => !IsAudioKind; set => IsAudioKind = !value; }
    public string QualityTitle => IsAudioKind ? L["home.audioFormat"] : L["home.quality"];

    /// <summary>The qualities that fit this video (no 4K for a 1080p video), or the audio formats.</summary>
    public List<Tile> Tiles => (IsAudioKind ? Shared.Presets.Audio : Shared.Presets.Video)
        .Where(p => p.Fits(Info?.MaxHeight))
        .Select(p => new Tile(p.Id, L[p.Label], p.Help == null ? "" : L[p.Help]))
        .ToList();

    /// <summary>Tiles with a line of help, shown wide, in up to three equal columns.</summary>
    public List<Tile> WideTiles => Tiles.Where(t => t.HasHelp).ToList();
    public int WideColumns => Math.Clamp(WideTiles.Count, 1, 3);
    /// <summary>Plain resolutions, shown as one row of equal small tiles.</summary>
    public List<Tile> CompactTiles => Tiles.Where(t => !t.HasHelp).ToList();
    public int CompactColumns => Math.Max(CompactTiles.Count, 4);
    public bool HasWideTiles => WideTiles.Count > 0;
    public bool HasCompactTiles => CompactTiles.Count > 0;

    public string SelectedPreset { get => selectedPreset; set { if (Set(ref selectedPreset, value ?? selectedPreset)) Raise(nameof(SelectedIsAudio)); } }
    public bool SelectedIsAudio => Shared.Presets.Find(SelectedPreset).IsAudio;

    public string Container { get => container; set => Set(ref container, value); }
    public string ChosenSubtitles { get => subtitles; set => Set(ref subtitles, value); }
    public string ChosenLanguages { get => subtitleLanguages; set => Set(ref subtitleLanguages, value); }
    public bool ChosenAutoSubtitles { get => autoSubtitles; set => Set(ref autoSubtitles, value); }
    public string ChosenSponsorBlock { get => sponsorBlock; set => Set(ref sponsorBlock, value); }
    public bool ChosenEmbedExtras { get => embedExtras; set => Set(ref embedExtras, value); }
    public string SectionStart { get => sectionStart; set { if (Set(ref sectionStart, value)) Raise(nameof(SectionInvalid)); } }
    public string SectionEnd { get => sectionEnd; set { if (Set(ref sectionEnd, value)) Raise(nameof(SectionInvalid)); } }
    public bool SectionInvalid => ArgumentBuilder.GetSection(SectionStart, SectionEnd) == Section.Invalid;
    public string SaveToText => L.T("home.saveTo", ("folder", Settings.SaveFolder));

    void RaiseTiles()
    {
        Raise(nameof(Tiles)); Raise(nameof(WideTiles)); Raise(nameof(WideColumns));
        Raise(nameof(CompactTiles)); Raise(nameof(CompactColumns));
        Raise(nameof(HasWideTiles)); Raise(nameof(HasCompactTiles));
    }

    void KeepPresetInTiles()
    {
        var tiles = Tiles;
        if (tiles.Count > 0 && !tiles.Any(t => t.Id == SelectedPreset)) SelectedPreset = tiles[0].Id;
    }

    /// <summary>Puts the download choices back to the ones in Settings.</summary>
    void ResetChoices()
    {
        var preset = Shared.Presets.Find(Settings.DefaultPreset);
        isAudioKind = preset.IsAudio;
        selectedPreset = preset.Id;
        container = Shared.Presets.Containers.Contains(Settings.Container) ? Settings.Container : Shared.Presets.Containers[0];
        subtitles = Settings.Subtitles;
        subtitleLanguages = Settings.SubtitleLanguages;
        autoSubtitles = Settings.AutoSubtitles;
        sponsorBlock = Settings.SponsorBlock;
        embedExtras = Settings.EmbedExtras;
        sectionStart = sectionEnd = "";
        Raise("");
    }

    DownloadRequest Request(string link, string presetId, bool noPlaylist, bool withSection) =>
        new(link, presetId, Settings.SaveFolder, Settings.Template)
        {
            Container = Container,
            Subtitles = ChosenSubtitles,
            SubtitleLanguages = ArgumentBuilder.CleanLanguages(ChosenLanguages),
            AutoSubtitles = ChosenAutoSubtitles,
            SectionStart = withSection ? SectionStart : "",
            SectionEnd = withSection ? SectionEnd : "",
            SponsorBlock = ChosenSponsorBlock,
            EmbedExtras = ChosenEmbedExtras,
            NoPlaylist = noPlaylist,
        };

    /// <summary>"Video · 1080p · MKV · Subtitles en,ta · 1:00–2:30", shown on each download.</summary>
    public string SummaryOf(DownloadItem item)
    {
        var r = item.Request;
        var bits = new List<string> { L[item.Preset.IsAudio ? "kind.audio" : "kind.video"] + " · " + L[item.Preset.Label] };
        if (!item.Preset.IsAudio && r.Container != "mp4") bits.Add(r.Container.ToUpperInvariant());
        if (r.Subtitles != "off") bits.Add(L["home.subtitles"] + " " + r.SubtitleLanguages);
        if (ArgumentBuilder.GetSection(r.SectionStart, r.SectionEnd).IsRange)
            bits.Add((r.SectionStart.Length == 0 ? "0:00" : r.SectionStart) + "–" + (r.SectionEnd.Length == 0 ? "…" : r.SectionEnd));
        return string.Join(" · ", bits);
    }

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
            var args = Arguments.Info(link, Engine.DenoPath, Links.WantsSingleVideo(link), Settings.CookiesBrowser, Settings.Proxy);
            var r = await ProcessRunner.Run(Engine.YtDlp, args, Engine.Folder);
            if (r.Status != 0 || string.IsNullOrWhiteSpace(r.Output)) { Show(FriendlyError(r.Error).Message, true); return; }
            var parsed = VideoInfo.Parse(r.Output);
            SectionStart = SectionEnd = "";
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

    /// <summary>When the window comes forward with an empty link box and a link on the clipboard, use it.</summary>
    public void CheckClipboard()
    {
        if (Url.Length > 0 || ShowNotice) return;
        try
        {
            if (!Clipboard.ContainsText()) return;
            if (Links.Normalize(Clipboard.GetText().Trim()) is { } link)
            {
                Url = link;
                Show(L["home.clipboardFound"], false);
            }
        }
        catch (Exception) { /* another app holds the clipboard */ }
    }

    void DownloadVideo()
    {
        if (Info == null || SectionInvalid) return;
        var preset = Shared.Presets.Find(SelectedPreset);
        Queue.Add(Info.Title, preset, Request(Info.Url ?? Url, preset.Id, noPlaylist: true, withSection: true));
        Show(L["home.added"], false);
    }

    void DownloadPlaylist()
    {
        var preset = Shared.Presets.Find(SelectedPreset);
        foreach (var row in PlaylistRows.Where(r => r.Selected))
            Queue.Add(row.Entry.Title, preset, Request(row.Entry.Url, preset.Id, noPlaylist: true, withSection: false));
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
        var preset = Shared.Presets.Find(e.Format);
        Queue.Add(e.Title, preset, Request(e.Url, preset.Id, Links.WantsSingleVideo(e.Url), withSection: false));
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

    void OpenLink(string link) => Process.Start(new ProcessStartInfo(link) { UseShellExecute = true });

    void Reveal(string? path)
    {
        if (string.IsNullOrEmpty(path) || !File.Exists(path)) { MessageBox.Show(L["history.missing"], L["app.name"]); return; }
        var info = new ProcessStartInfo("explorer.exe");
        info.ArgumentList.Add("/select," + path);
        Process.Start(info);
    }

    // Settings page
    public string SaveFolder
    {
        get => Settings.SaveFolder;
        set { Settings.SaveFolder = value; Settings.Save(); Raise(); Raise(nameof(SaveToText)); }
    }
    public string DefaultPreset
    {
        get => Settings.DefaultPreset;
        set
        {
            Settings.DefaultPreset = value; Settings.Save(); Raise();
            var p = Shared.Presets.Find(value);
            IsAudioKind = p.IsAudio;
            SelectedPreset = p.Id;
        }
    }
    public string Template { get => Settings.Template; set { Settings.Template = value; Settings.Save(); Raise(); } }
    public string Subtitles { get => Settings.Subtitles; set { Settings.Subtitles = value; Settings.Save(); Raise(); ChosenSubtitles = value; } }
    public string SubtitleLanguages
    {
        get => Settings.SubtitleLanguages;
        set { Settings.SubtitleLanguages = ArgumentBuilder.CleanLanguages(value); Settings.Save(); Raise(); ChosenLanguages = Settings.SubtitleLanguages; }
    }
    public bool AutoSubtitles { get => Settings.AutoSubtitles; set { Settings.AutoSubtitles = value; Settings.Save(); Raise(); ChosenAutoSubtitles = value; } }
    public string DefaultContainer { get => Settings.Container; set { Settings.Container = value; Settings.Save(); Raise(); Container = value; } }
    public string SponsorBlock { get => Settings.SponsorBlock; set { Settings.SponsorBlock = value; Settings.Save(); Raise(); ChosenSponsorBlock = value; } }
    public bool EmbedExtras { get => Settings.EmbedExtras; set { Settings.EmbedExtras = value; Settings.Save(); Raise(); ChosenEmbedExtras = value; } }
    public string CookiesBrowser { get => Settings.CookiesBrowser; set { Settings.CookiesBrowser = value ?? ""; Settings.Save(); Raise(); } }
    public string SpeedLimit { get => Settings.SpeedLimit; set { Settings.SpeedLimit = value ?? ""; Settings.Save(); Raise(); } }
    public string Proxy
    {
        get => Settings.Proxy;
        set { Settings.Proxy = (value ?? "").Trim(); Settings.Save(); Raise(); Raise(nameof(ProxyInvalid)); }
    }
    public bool ProxyInvalid => Settings.Proxy.Length > 0 && ArgumentBuilder.CleanProxy(Settings.Proxy) == null;
    public string Theme { get => Settings.Theme; set { Settings.Theme = value; Settings.Save(); Raise(); App.ApplyTheme(value); } }
    public string Language
    {
        get => Settings.Language;
        set
        {
            Settings.Language = value; Settings.Save();
            L.SetLanguage(value);
            Raise("");   // every label changes
            foreach (var i in Queue.Items) Queue.Describe(i);
            RefreshHistory();
        }
    }

    public List<Choice> Presets => Shared.Presets.Presets
        .Select(p => new Choice(p.Id, L[p.IsAudio ? "kind.audio" : "kind.video"] + " · " + L[p.Label])).ToList();
    public List<Choice> SubtitleChoices => [new("off", L["settings.subtitlesOff"]), new("embed", L["settings.subtitlesEmbed"]), new("srt", L["settings.subtitlesSrt"])];
    public List<Choice> ContainerChoices => Shared.Presets.Containers.Select(c => new Choice(c, L["container." + c])).ToList();
    public List<Choice> SponsorChoices => Shared.Presets.Options.SponsorBlock.Select(c => new Choice(c, L["sponsor." + c])).ToList();
    public List<Choice> SpeedChoices => Shared.Presets.Options.SpeedLimits.Select(c => new Choice(c, SpeedName(c))).ToList();
    /// <summary>The browsers whose sign-in yt-dlp can read on Windows. Safari is Mac only.</summary>
    public List<Choice> CookieChoices =>
        new[] { "", "firefox", "chrome", "edge", "brave", "opera", "vivaldi", "chromium" }
            .Where(b => b.Length == 0 || Shared.Presets.Options.CookieBrowsers.Contains(b))
            .Select(b => new Choice(b, b.Length == 0 ? L["settings.cookiesNone"] : BrowserName(b))).ToList();
    public List<Choice> ThemeChoices => [new("system", L["settings.themeSystem"]), new("light", L["settings.themeLight"]), new("dark", L["settings.themeDark"])];
    public List<Choice> LanguageChoices => [new("en", "English"), new("ta", "தமிழ்")];

    string SpeedName(string limit)
    {
        if (limit.Length == 0) return L["settings.speedNone"];
        var unit = limit[^1] switch { 'K' => "KB/s", 'M' => "MB/s", 'G' => "GB/s", _ => "B/s" };
        return limit.TrimEnd('K', 'M', 'G') + " " + unit;
    }

    static string BrowserName(string id) => id switch
    {
        "chrome" => "Google Chrome",
        "edge" => "Microsoft Edge",
        _ => char.ToUpperInvariant(id[0]) + id[1..],
    };

    void ChooseFolder()
    {
        var dialog = new Microsoft.Win32.OpenFolderDialog { InitialDirectory = Directory.Exists(SaveFolder) ? SaveFolder : null };
        if (dialog.ShowDialog() == true) SaveFolder = dialog.FolderName;
    }
}

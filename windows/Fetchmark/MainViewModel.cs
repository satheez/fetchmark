using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Input;
using Fetchmark.Core;

namespace Fetchmark;

public sealed record Choice(string Id, string Label);
/// <summary>One line in the quality list: "1080p", with "Full HD · 60 fps" under it.</summary>
public sealed record QualityChoice(string Id, string Title, string Note, string Glyph)
{
    public bool HasNote => Note.Length > 0;
}

/// <summary>A subtitle language the video has, ticked when it should be downloaded.</summary>
public sealed class LanguageRow(string code, string name, Action changed) : Observable
{
    bool selected;
    public string Code { get; } = code;
    public string Name { get; } = name;
    public bool Selected { get => selected; set { if (Set(ref selected, value)) changed(); } }
    public void SetQuietly(bool value) { selected = value; Raise(nameof(Selected)); }
}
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
    public string Subtitle
    {
        get
        {
            var bits = new List<string> { Entry.Date.LocalDateTime.ToString("t", Culture), loc[preset.IsAudio ? "kind.audio" : "kind.video"], loc[preset.Label] };
            if (Entry.Status == "done" && !FileExists) bits.Add(loc["history.missing"]);
            return string.Join(" · ", bits);
        }
    }
    /// <summary>"Today", "Yesterday" or the date, used to group the list by day.</summary>
    public string Day
    {
        get
        {
            var day = Entry.Date.LocalDateTime.Date;
            if (day == DateTime.Today) return loc["history.today"];
            if (day == DateTime.Today.AddDays(-1)) return loc["history.yesterday"];
            return day.ToString("D", Culture);
        }
    }
    System.Globalization.CultureInfo Culture => loc.Language == "ta" ? System.Globalization.CultureInfo.GetCultureInfo("ta-IN") : System.Globalization.CultureInfo.CurrentCulture;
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

        FetchCommand = new Command(() => _ = FetchInfo(), _ => !UrlIsEmpty && !IsPaused);
        PasteCommand = new Command(Paste, _ => !IsPaused);
        DownloadCommand = new Command(DownloadVideo, _ => HasVideo && !SectionInvalid);
        OpenPlaylistCommand = new Command(() => ShowPlaylist = true);
        ClosePlaylistCommand = new Command(() => ShowPlaylist = false);
        SelectAllCommand = new Command(() => { foreach (var r in PlaylistRows) r.Selected = true; });
        SelectNoneCommand = new Command(() => { foreach (var r in PlaylistRows) r.Selected = false; });
        DownloadPlaylistCommand = new Command(DownloadPlaylist);
        CancelCommand = new Command(p => { if (p is DownloadItem i) Queue.Cancel(i); });
        RetryCommand = new Command(p => { if (p is DownloadItem i) Queue.Retry(i); });
        RemoveCommand = new Command(p => { if (p is DownloadItem i) Queue.Remove(i); });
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
        ClearCommand = new Command(() => { StopFetch(); Url = ""; Info = null; Show("", false); });
        OpenSitesCommand = new Command(() => OpenLink(Shared.Sites.ListUrl));
        ToggleOptionsCommand = new Command(() => ShowOptions = !ShowOptions);
        Queue.Items.CollectionChanged += (_, _) => RaiseCounts();
        pauseTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        pauseTimer.Tick += (_, _) => TickPause();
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
    public Command RemoveCommand { get; }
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

    public string Url { get => url; set { if (Set(ref url, value)) { Raise(nameof(UrlIsEmpty)); CommandManager.InvalidateRequerySuggested(); } } }
    public bool UrlIsEmpty => Url.Length == 0;
    public string Message { get => message; set { if (Set(ref message, value)) Raise(nameof(HasMessage)); } }
    public bool HasMessage => Message.Length > 0;
    public bool IsError { get => isError; set => Set(ref isError, value); }
    public bool IsFetching
    {
        get => isFetching;
        set { if (Set(ref isFetching, value)) { Raise(nameof(ShowWelcome)); Raise(nameof(FetchingHost)); } }
    }
    /// <summary>The welcome (sites and steps) shows when nothing is loaded or loading.</summary>
    public bool ShowWelcome => Info == null && !IsFetching;
    /// <summary>"youtube.com", shown on the left of the animation while info comes in.</summary>
    public string FetchingHost => Uri.TryCreate(fetchingUrl, UriKind.Absolute, out var u) ? (u.Host.StartsWith("www.") ? u.Host[4..] : u.Host) : "";
    public VideoInfo? Info
    {
        get => info;
        set
        {
            if (!Set(ref info, value)) return;
            Raise(nameof(HasVideo)); Raise(nameof(HasPlaylist)); Raise(nameof(HasNoInfo)); Raise(nameof(ShowWelcome)); Raise(nameof(InfoDetails)); Raise(nameof(PlaylistText));
            Raise(nameof(DurationText)); Raise(nameof(QualityPill)); Raise(nameof(SubtitlesPill)); Raise(nameof(HasSubtitles));
            Raise(nameof(AvailableSubtitles)); RaiseTiles();
            FillLanguages();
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
    public string QualityPill => Info is { Qualities.Count: > 0 } ? QualityName(Info.Qualities[0]) : Info?.MaxHeight is int h ? HeightName(h) : "";
    public bool HasSubtitles => Info is { SubtitleLanguages.Count: > 0 };
    public string SubtitlesPill => Info == null ? "" : Info.SubtitleLanguages.Count.ToString();
    public string AvailableSubtitles => Info == null ? "" : string.Join(", ", Info.SubtitleLanguages.Select(LanguageName).Take(12))
                                                              + (Info.SubtitleLanguages.Count > 12 ? ", …" : "");
    public string PlaylistText => Info == null ? "" : L.T("home.playlistFound", ("count", Info.Entries.Count.ToString()));
    public bool ShowPlaylist { get => showPlaylist; set => Set(ref showPlaylist, value); }
    public bool ShowOptions { get => showOptions; set => Set(ref showOptions, value); }
    public ObservableCollection<PlaylistRow> PlaylistRows { get; } = [];

    static string HeightName(int h) => h >= 4320 ? "8K" : h >= 2160 ? "4K" : h + "p";

    /// <summary>"4K · 60 fps", "1080p", and so on.</summary>
    string QualityName(QualityLevel q) => q.Fps is int fps ? HeightName(q.Height) + " · " + L.T("home.fps", ("fps", fps.ToString())) : HeightName(q.Height);

    static string SizeName(int h) => h switch
    {
        >= 2160 => "quality.uhd",
        >= 1440 => "quality.qhd",
        >= 1080 => "quality.fhd",
        >= 720 => "quality.hd",
        >= 480 => "quality.sd",
        _ => "quality.small",
    };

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

    /// <summary>Only the qualities the video really has (no 4K for a 1080p video), or the audio formats.</summary>
    public List<QualityChoice> QualityItems => (IsAudioKind ? Shared.Presets.Audio : Shared.Presets.Video)
        .Where(p => p.IsAvailable(Info))
        .Select(p => new QualityChoice(p.Id, L[p.Label], NoteFor(p), GlyphFor(p)))
        .ToList();

    string NoteFor(Preset p)
    {
        if (p.Height is int h)
        {
            var parts = new List<string> { L[SizeName(h)] };
            if (Info?.Qualities.FirstOrDefault(q => q.Height == h)?.Fps is int fps) parts.Add(L.T("home.fps", ("fps", fps.ToString())));
            return string.Join(" · ", parts);
        }
        if (p.Id == "video-best" && Info is { Qualities.Count: > 0 }) return L.T("home.upTo", ("quality", QualityName(Info.Qualities[0])));
        return p.Help == null ? "" : L[p.Help];
    }

    static string GlyphFor(Preset p) => p.IsAudio ? "\uE8D6" : p.Id switch
    {
        "video-best" => "\uE734",
        "video-compat" => "\uE73E",
        _ => "\uE714",
    };

    /// <summary>The line under the quality and format: what the choice gives, and the site's best sound for audio.</summary>
    public string HelpText
    {
        get
        {
            var p = Shared.Presets.Find(SelectedPreset);
            var text = p.Help != null ? L[p.Help] : L["home.resolutionHelp"];
            if (p.IsAudio && Info?.AudioKbps is int kbps) text += " · " + L.T("home.sourceAudio", ("kbps", kbps.ToString()));
            return text;
        }
    }

    public string SelectedPreset
    {
        get => selectedPreset;
        set { if (Set(ref selectedPreset, value ?? selectedPreset)) { Raise(nameof(SelectedIsAudio)); Raise(nameof(HelpText)); } }
    }
    public bool SelectedIsAudio => Shared.Presets.Find(SelectedPreset).IsAudio;

    public string Container { get => container; set => Set(ref container, value ?? container); }
    public string ChosenSubtitles { get => subtitles; set { if (Set(ref subtitles, value ?? subtitles)) Raise(nameof(SubtitlesOn)); } }
    public bool SubtitlesOn => ChosenSubtitles != "off";
    public string ChosenLanguages { get => subtitleLanguages; set { if (Set(ref subtitleLanguages, value)) Raise(nameof(LanguagesText)); } }

    /// <summary>The video's subtitle languages, to tick in the language list.</summary>
    public ObservableCollection<LanguageRow> LanguageRows { get; } = [];
    bool showLanguages;
    public bool ShowLanguages { get => showLanguages; set => Set(ref showLanguages, value); }
    public string LanguagesText
    {
        get
        {
            var codes = ArgumentBuilder.CleanLanguages(ChosenLanguages).Split(',', StringSplitOptions.RemoveEmptyEntries);
            if (codes.Length == 0) return "—";
            var names = codes.Take(2).Select(ShortLanguageName);
            return string.Join(", ", names) + (codes.Length > 2 ? $" +{codes.Length - 2}" : "");
        }
    }

    static string ShortLanguageName(string code)
    {
        try
        {
            var c = System.Globalization.CultureInfo.GetCultureInfo(code);
            return c.ThreeLetterISOLanguageName == "ivl" ? code : c.DisplayName;
        }
        catch (Exception) { return code; }
    }

    /// <summary>Lists the video's subtitle languages and ticks the chosen ones, or English, or the first.</summary>
    void FillLanguages()
    {
        LanguageRows.Clear();
        var available = Info?.SubtitleLanguages ?? [];
        if (available.Count == 0) return;
        var wanted = ArgumentBuilder.CleanLanguages(ChosenLanguages).Split(',', StringSplitOptions.RemoveEmptyEntries).Where(available.Contains).ToList();
        if (wanted.Count == 0) wanted.Add(available.Contains("en") ? "en" : available[0]);
        foreach (var code in available)
        {
            var row = new LanguageRow(code, LanguageName(code), LanguagesChanged);
            row.SetQuietly(wanted.Contains(code));
            LanguageRows.Add(row);
        }
        ChosenLanguages = string.Join(",", wanted);
    }

    void LanguagesChanged() => ChosenLanguages = string.Join(",", LanguageRows.Where(r => r.Selected).Select(r => r.Code));
    public bool ChosenAutoSubtitles { get => autoSubtitles; set => Set(ref autoSubtitles, value); }
    public string ChosenSponsorBlock { get => sponsorBlock; set => Set(ref sponsorBlock, value ?? sponsorBlock); }
    public bool ChosenEmbedExtras { get => embedExtras; set => Set(ref embedExtras, value); }
    public string SectionStart { get => sectionStart; set { if (Set(ref sectionStart, value)) Raise(nameof(SectionInvalid)); } }
    public string SectionEnd { get => sectionEnd; set { if (Set(ref sectionEnd, value)) Raise(nameof(SectionInvalid)); } }
    public bool SectionInvalid => ArgumentBuilder.GetSection(SectionStart, SectionEnd) == Section.Invalid;
    public string SaveToText => L.T("home.saveTo", ("folder", Settings.SaveFolder));

    void RaiseTiles() { Raise(nameof(QualityItems)); Raise(nameof(HelpText)); }

    void KeepPresetInTiles()
    {
        var items = QualityItems;
        if (items.Count > 0 && !items.Any(t => t.Id == SelectedPreset)) SelectedPreset = items[0].Id;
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

    /// <summary>"Video · 1080p · 10:35 · 245 MB · MKV · Subtitles en,ta · 1:00–2:30", shown on each download.</summary>
    public string SummaryOf(DownloadItem item)
    {
        var r = item.Request;
        var bits = new List<string> { L[item.Preset.IsAudio ? "kind.audio" : "kind.video"] + " · " + L[item.Preset.Label] };
        if (Formatting.Duration(item.Duration) is { Length: > 0 } length) bits.Add(length);
        if (Formatting.Bytes(item.Size) is { Length: > 0 } size) bits.Add((item.IsDone ? "" : "~") + size);
        if (!item.Preset.IsAudio && r.Container != "mp4") bits.Add(r.Container.ToUpperInvariant());
        if (r.Subtitles != "off") bits.Add(L["home.subtitles"] + " " + r.SubtitleLanguages);
        if (ArgumentBuilder.GetSection(r.SectionStart, r.SectionEnd).IsRange)
            bits.Add((r.SectionStart.Length == 0 ? "0:00" : r.SectionStart) + "–" + (r.SectionEnd.Length == 0 ? "…" : r.SectionEnd));
        return string.Join(" · ", bits);
    }

    // Looking up links. A new link stops the lookup that's running, and the old answer is dropped without a word.
    const int MaxLookups = 60;
    static readonly TimeSpan LookupWindow = TimeSpan.FromSeconds(60);
    readonly List<DateTime> lookups = [];
    readonly System.Windows.Threading.DispatcherTimer pauseTimer;
    DateTime? pausedUntil;
    int generation;
    ProcessRunner? infoRunner;
    string fetchingUrl = "", infoUrl = "";
    /// <summary>The link last looked up or downloaded, so the clipboard doesn't put it straight back.</summary>
    string? lastUsedUrl;

    /// <summary>Too many links were looked up in a minute; Paste and Get info wait until the minute is up.</summary>
    public bool IsPaused => pausedUntil is DateTime u && u > DateTime.Now;
    public string PauseText => pausedUntil is DateTime u ? Formatting.Duration(Math.Max(0, Math.Ceiling((u - DateTime.Now).TotalSeconds))) : "";
    public string PasteTip => IsPaused ? L["home.tooMany"] : L["home.paste"];

    async Task FetchInfo()
    {
        var link = Links.Normalize(Url);
        if (link == null)
        {
            StopFetch();
            Info = null;
            Show(L["home.invalidUrl"], true);
            return;
        }
        if (IsFetching && link == fetchingUrl) return;
        if (!AllowLookup()) return;
        StopFetch();
        Info = null;
        Url = link;
        fetchingUrl = link;
        lastUsedUrl = link;
        if (!Engine.IsReady) { Show(L["error.engineMissing"], true); return; }
        Show("", false);
        var mine = ++generation;
        IsFetching = true;
        try
        {
            var args = Arguments.Info(link, Engine.DenoPath, Links.WantsSingleVideo(link), Settings.CookiesBrowser, Settings.Proxy);
            var runner = new ProcessRunner(Engine.YtDlp, args, Engine.Folder);
            infoRunner = runner;
            var status = await runner.Start();
            if (mine != generation) return;
            if (status != 0 || string.IsNullOrWhiteSpace(runner.Output)) { Show(FriendlyError(runner.Error).Message, true); return; }
            var parsed = VideoInfo.Parse(runner.Output);
            ResetChoices();
            infoUrl = link;
            Info = parsed;
            PlaylistRows.Clear();
            foreach (var e in parsed.Entries) PlaylistRows.Add(new PlaylistRow(e));
            Show("", false);
        }
        catch (Exception e)
        {
            if (mine == generation) Show(L.T("error.unknown", ("detail", e.Message)), true);
        }
        finally
        {
            if (mine == generation) { IsFetching = false; infoRunner = null; }
        }
    }

    /// <summary>For the screenshots: shows the animation for a link without running yt-dlp.</summary>
    public void ShowFetching(string link)
    {
        Info = null;
        Url = link;
        fetchingUrl = link;
        IsFetching = true;
    }

    /// <summary>Stops the running lookup quietly.</summary>
    void StopFetch()
    {
        if (!IsFetching) return;
        generation++;
        infoRunner?.Cancel();
        infoRunner = null;
        IsFetching = false;
    }

    bool AllowLookup()
    {
        var now = DateTime.Now;
        if (IsPaused) { Show(L["home.tooMany"], true); return false; }
        lookups.RemoveAll(t => now - t > LookupWindow);
        if (lookups.Count >= MaxLookups)
        {
            pausedUntil = now + LookupWindow;
            lookups.Clear();
            Show(L["home.tooMany"], true);
            RaisePause();
            pauseTimer.Start();
            return false;
        }
        lookups.Add(now);
        return true;
    }

    void TickPause()
    {
        if (!IsPaused)
        {
            pauseTimer.Stop();
            pausedUntil = null;
            if (Message == L["home.tooMany"]) Show("", false);
        }
        RaisePause();
    }

    void RaisePause()
    {
        Raise(nameof(IsPaused)); Raise(nameof(PauseText)); Raise(nameof(PasteTip));
        CommandManager.InvalidateRequerySuggested();
    }

    void Show(string text, bool error) { Message = text; IsError = error; }

    /// <summary>Pastes the clipboard and looks it up. The same link that's already loading or shown is left alone;
    /// any other link stops the lookup that's running and starts a new one.</summary>
    void Paste()
    {
        string text;
        try
        {
            if (!Clipboard.ContainsText()) return;
            text = Clipboard.GetText().Trim();
        }
        catch (Exception) { return; }   // another app holds the clipboard
        if (Links.Normalize(text) is { } link)
        {
            if (IsFetching && link == fetchingUrl) return;
            if (!IsFetching && Info != null && link == infoUrl) { Url = link; return; }
        }
        Url = text;
        _ = FetchInfo();
    }

    /// <summary>When the window comes forward with an empty link box and a link on the clipboard, use it,
    /// unless it's the link that was just used.</summary>
    public void CheckClipboard()
    {
        if (Url.Length > 0 || ShowNotice || Info != null || IsFetching) return;
        try
        {
            if (!Clipboard.ContainsText()) return;
            if (Links.Normalize(Clipboard.GetText().Trim()) is { } link && link != lastUsedUrl)
            {
                Url = link;
                Show(L["home.clipboardFound"], false);
            }
        }
        catch (Exception) { /* another app holds the clipboard */ }
    }

    /// <summary>After Download: the box empties and the page is ready for the next link.</summary>
    void Done()
    {
        if (infoUrl.Length > 0) lastUsedUrl = infoUrl;
        Info = null;
        infoUrl = "";
        Url = "";
        ResetChoices();
        Show(L["home.added"], false);
    }

    void DownloadVideo()
    {
        if (Info == null || SectionInvalid) return;
        var preset = Shared.Presets.Find(SelectedPreset);
        Queue.Add(Info.Title, preset, Request(Info.Url ?? Url, preset.Id, noPlaylist: true, withSection: true), Info.Duration);
        Done();
    }

    void DownloadPlaylist()
    {
        var preset = Shared.Presets.Find(SelectedPreset);
        foreach (var row in PlaylistRows.Where(r => r.Selected))
            Queue.Add(row.Entry.Title, preset, Request(row.Entry.Url, preset.Id, noPlaylist: true, withSection: false), row.Entry.Duration);
        ShowPlaylist = false;
        Done();
        Page = 1;
    }

    // Downloads page
    public int ActiveCount => Queue.ActiveCount;
    public bool HasDownloads => Queue.Items.Count > 0;
    public void RaiseCounts()
    {
        Raise(nameof(ActiveCount)); Raise(nameof(HasDownloads)); Raise(nameof(ActiveBadge));
        Raise(nameof(RunningCount)); Raise(nameof(WaitingCount)); Raise(nameof(DoneCount)); Raise(nameof(HasRunning)); Raise(nameof(RunningText));
        RaiseProgress();
    }
    public void RaiseProgress() => Raise(nameof(OverallPercent));
    public int RunningCount => Queue.Items.Count(i => i.IsRunning);
    public int WaitingCount => Queue.Items.Count(i => i.IsQueued);
    public int DoneCount => Queue.Items.Count(i => i.IsDone);
    public bool HasRunning => ActiveCount > 0;
    /// <summary>"Downloading · 2", on the small card at the bottom of the sidebar.</summary>
    public string RunningText => L["downloads.downloading"].TrimEnd('…', '.') + " · " + ActiveCount;
    /// <summary>How far the running downloads are, together.</summary>
    public double OverallPercent
    {
        get
        {
            var running = Queue.Items.Where(i => i.IsActive).ToList();
            return running.Count == 0 ? 0 : running.Average(i => i.Percent);
        }
    }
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

    public void AddToHistory(DownloadItem item, string status, DateTimeOffset? when = null)
    {
        try { history?.Add(new HistoryEntry(0, item.Title, item.Url, item.Preset.Id, item.Path, when ?? DateTimeOffset.Now, status)); }
        catch (Exception) { /* history is a convenience */ }
        RefreshHistory();
    }

    public void RefreshHistory()
    {
        History.Clear();
        foreach (var e in history?.Search(HistorySearch) ?? []) History.Add(new HistoryRow(e, L, Shared.Presets.Find(e.Format)));
        Raise(nameof(History));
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
            if (value == null) return;
            Settings.DefaultPreset = value; Settings.Save(); Raise();
            var p = Shared.Presets.Find(value);
            IsAudioKind = p.IsAudio;
            SelectedPreset = p.Id;
        }
    }
    public string Template { get => Settings.Template; set { Settings.Template = value; Settings.Save(); Raise(); } }
    public string Subtitles { get => Settings.Subtitles; set { if (value == null) return; Settings.Subtitles = value; Settings.Save(); Raise(); ChosenSubtitles = value; } }
    public string SubtitleLanguages
    {
        get => Settings.SubtitleLanguages;
        set { Settings.SubtitleLanguages = ArgumentBuilder.CleanLanguages(value); Settings.Save(); Raise(); ChosenLanguages = Settings.SubtitleLanguages; }
    }
    public bool AutoSubtitles { get => Settings.AutoSubtitles; set { Settings.AutoSubtitles = value; Settings.Save(); Raise(); ChosenAutoSubtitles = value; } }
    public string DefaultContainer { get => Settings.Container; set { if (value == null) return; Settings.Container = value; Settings.Save(); Raise(); Container = value; } }
    public string SponsorBlock { get => Settings.SponsorBlock; set { if (value == null) return; Settings.SponsorBlock = value; Settings.Save(); Raise(); ChosenSponsorBlock = value; } }
    public bool EmbedExtras { get => Settings.EmbedExtras; set { Settings.EmbedExtras = value; Settings.Save(); Raise(); ChosenEmbedExtras = value; } }
    public string CookiesBrowser { get => Settings.CookiesBrowser; set { Settings.CookiesBrowser = value ?? ""; Settings.Save(); Raise(); } }
    public string SpeedLimit { get => Settings.SpeedLimit; set { Settings.SpeedLimit = value ?? ""; Settings.Save(); Raise(); } }
    public string Proxy
    {
        get => Settings.Proxy;
        set { Settings.Proxy = (value ?? "").Trim(); Settings.Save(); Raise(); Raise(nameof(ProxyInvalid)); }
    }
    public bool ProxyInvalid => Settings.Proxy.Length > 0 && ArgumentBuilder.CleanProxy(Settings.Proxy) == null;
    public string Theme { get => Settings.Theme; set { if (value == null) return; Settings.Theme = value; Settings.Save(); Raise(); App.ApplyTheme(value); } }
    public string Language
    {
        get => Settings.Language;
        set
        {
            if (value == null) return;
            Settings.Language = value; Settings.Save();
            L.SetLanguage(value);
            Raise("");   // every label changes
            // The lists above are rebuilt with new labels; pick the chosen values again once they are in place
            System.Windows.Application.Current?.Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.Background, () =>
            {
                foreach (var name in new[] { nameof(SelectedPreset), nameof(Container), nameof(ChosenSubtitles), nameof(ChosenSponsorBlock),
                    nameof(DefaultPreset), nameof(DefaultContainer), nameof(Subtitles), nameof(SponsorBlock), nameof(CookiesBrowser),
                    nameof(SpeedLimit), nameof(Theme), nameof(Language) }) Raise(name);
            });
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

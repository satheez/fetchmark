using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Input;
using Fetchmark.Core;

namespace Fetchmark;

/// <summary>One entry in a list. <paramref name="Brief"/> is what the closed list shows when that's shorter, like "MP4".</summary>
public sealed record Choice(string Id, string Label, string? Brief = null)
{
    public string Short => Brief ?? Label;
}

/// <summary>One line in the quality list: "1080p", "Full HD, 60 fps" and "~245 MB".</summary>
public sealed class QualityChoice(string id, string title, string note, double titleWidth, string size = "") : Observable
{
    string size = size;
    public string Id { get; } = id;
    public string Title { get; } = title;
    public string Note { get; } = note;
    public double TitleWidth { get; } = titleWidth;
    /// <summary>Changes with the part of the video that's chosen.</summary>
    public string Size { get => size; set => Set(ref size, value); }
    public override string ToString() => Title;   // what a screen reader says
}

/// <summary>A popular site on the welcome page, with its icon once you've used the site.</summary>
public sealed record SiteChip(string Name, System.Windows.Media.ImageSource? Icon)
{
    public bool HasIcon => Icon != null;
}

/// <summary>A video waiting to be added, and the copy of it that's already here, if any.</summary>
public sealed record Wanted(DownloadRequest Request, string Title, double? Duration, int? Best, Duplicate? Duplicate);

/// <summary>What to ask before downloading something that's already here.</summary>
public sealed record DuplicateQuestion(string Title, string Text, List<Wanted> Wanted, bool IsQueued = false, bool IsList = false)
{
    public bool IsSaved => !IsQueued && !IsList;
    public bool CanReplace => !IsQueued;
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
public sealed record Step(string Number, string Text);

public sealed class PlaylistRow(PlaylistEntry entry) : Observable
{
    bool selected = true;
    public PlaylistEntry Entry { get; } = entry;
    public string Title => Entry.Title;
    public string Length => Formatting.Duration(Entry.Duration);
    public bool Selected { get => selected; set => Set(ref selected, value); }
}

public sealed class HistoryRow(HistoryEntry entry, Loc loc, Preset preset, System.Windows.Media.ImageSource? icon)
{
    public HistoryEntry Entry { get; } = entry;
    public string Title => Entry.Title;
    public string Subtitle
    {
        get
        {
            var bits = new List<string> { Entry.Date.LocalDateTime.ToString("t", Culture), loc[preset.IsAudio ? "kind.audio" : "kind.video"], loc[preset.Label] };
            if (Entry.Status != "done") bits.Add(loc["downloads.failed"]);
            else if (!FileExists) bits.Add(loc["history.missing"]);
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
    public bool IsAudio => preset.IsAudio;
    public System.Windows.Media.ImageSource? Icon => icon;
    public bool HasIcon => Icon != null;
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
    public SiteIcons Icons { get; }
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
        Icons = new SiteIcons(shared.Sites);
        Queue = new DownloadQueue(this, new QueueStore(AppPaths.Queue));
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
        PauseCommand = new Command(p => { if (p is DownloadItem i) Queue.Pause(i); });
        ResumeCommand = new Command(p => { if (p is DownloadItem i) Queue.Resume(i); });
        PauseAllCommand = new Command(Queue.PauseAll, _ => Queue.CanPauseAny);
        ResumeAllCommand = new Command(Queue.ResumeAll, _ => Queue.CanResumeAny);
        ReplaceExistingCommand = new Command(p => { if (p is DownloadItem i) Queue.ReplaceExisting(i); });
        KeepBothCommand = new Command(p => { if (p is DownloadItem i) Queue.KeepBoth(i); });
        AnswerCommand = new Command(p => Answer(p as string ?? ""));
        RemoveCommand = new Command(p => { if (p is DownloadItem i) Queue.Remove(i); });
        ClearFinishedCommand = new Command(Queue.ClearFinished, _ => Queue.Items.Any(i => i.CanRemove));
        WholeVideoCommand = new Command(() => { SectionStart = ""; SectionEnd = ""; });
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
        Queue.Items.CollectionChanged += (_, _) => RaiseCounts();
        pauseTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        pauseTimer.Tick += (_, _) => TickPause();
        RefreshHistory();
        Icons.Restore();
        Icons.Changed += IconsChanged;
        Queue.Restore();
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
    public Command PauseCommand { get; }
    public Command ResumeCommand { get; }
    public Command PauseAllCommand { get; }
    public Command ResumeAllCommand { get; }
    public Command ReplaceExistingCommand { get; }
    public Command KeepBothCommand { get; }
    /// <summary>The buttons of the question about a duplicate: replace, keep, skip, show or cancel.</summary>
    public Command AnswerCommand { get; }
    public Command RemoveCommand { get; }
    public Command ClearFinishedCommand { get; }
    public Command WholeVideoCommand { get; }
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
    string selectedPreset = "video-best";
    string? thumbnail;

    public string Url { get => url; set { if (Set(ref url, value)) { Raise(nameof(UrlIsEmpty)); Raise(nameof(NeedsFetch)); Raise(nameof(LinkIcon)); Raise(nameof(HasLinkIcon)); CommandManager.InvalidateRequerySuggested(); } } }
    public bool UrlIsEmpty => Url.Length == 0;
    /// <summary>There is a link in the box, and it isn't the one that's already shown.</summary>
    public bool NeedsFetch => !UrlIsEmpty && !(Info != null && !IsFetching && Url.Trim() == infoUrl);
    /// <summary>The icon of the site the link points to, when it's here.</summary>
    public System.Windows.Media.ImageSource? LinkIcon => Icons.For(Url);
    public bool HasLinkIcon => LinkIcon != null;

    void IconsChanged()
    {
        Raise(nameof(LinkIcon)); Raise(nameof(HasLinkIcon)); Raise(nameof(PopularSites));
        foreach (var i in Queue.Items) i.Icon = Icons.For(i.Url);
        RefreshHistory();
    }

    public string Message { get => message; set { if (Set(ref message, value)) Raise(nameof(HasMessage)); } }
    public bool HasMessage => Message.Length > 0;
    public bool IsError { get => isError; set => Set(ref isError, value); }
    public bool IsFetching
    {
        get => isFetching;
        set { if (Set(ref isFetching, value)) { Raise(nameof(ShowWelcome)); Raise(nameof(NeedsFetch)); Raise(nameof(FetchingHost)); } }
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
            Raise(nameof(HasVideo)); Raise(nameof(HasPlaylist)); Raise(nameof(HasInfo)); Raise(nameof(ShowWelcome)); Raise(nameof(NeedsFetch));
            Raise(nameof(Facts)); Raise(nameof(HasFacts)); Raise(nameof(DurationText)); Raise(nameof(HasSubtitles)); Raise(nameof(CanHaveSubtitles));
            Raise(nameof(SubtitlesText)); Raise(nameof(SectionText)); Raise(nameof(AvailableSubtitles)); RaiseTiles();
            FillLanguages();
            Thumbnail = value?.Thumbnail;
            KeepPresetInTiles();
        }
    }
    public string? Thumbnail { get => thumbnail; set { if (Set(ref thumbnail, value)) Raise(nameof(HasThumbnail)); } }
    public bool HasThumbnail => !string.IsNullOrEmpty(Thumbnail);
    public bool HasVideo => Info is { IsPlaylist: false };
    public bool HasPlaylist => Info is { IsPlaylist: true };
    public bool HasInfo => Info != null;
    /// <summary>"Blender Foundation · 4 subtitle languages", under the title.</summary>
    public string Facts
    {
        get
        {
            if (Info == null) return "";
            var bits = new List<string>();
            if (!string.IsNullOrEmpty(Info.Channel)) bits.Add(Info.Channel);
            if (Info.IsPlaylist) bits.Add(L.T("home.playlistFound", ("count", Info.Entries.Count.ToString())));
            if (Info.SubtitleLanguages.Count == 1) bits.Add(L["home.oneSubtitle"]);
            else if (Info.SubtitleLanguages.Count > 1) bits.Add(L.T("home.manySubtitles", ("count", Info.SubtitleLanguages.Count.ToString())));
            return string.Join(" · ", bits);
        }
    }
    public bool HasFacts => Facts.Length > 0;
    public string DurationText => Info?.Duration is double d ? Formatting.Duration(d) : "";
    public bool HasSubtitles => Info is { SubtitleLanguages.Count: > 0 };
    /// <summary>A playlist's videos may have subtitles; it isn't known until each one is downloaded.</summary>
    public bool CanHaveSubtitles => HasSubtitles || HasPlaylist;
    public string AvailableSubtitles => Info == null ? "" : string.Join(", ", Info.SubtitleLanguages.Select(LanguageName).Take(12))
                                                              + (Info.SubtitleLanguages.Count > 12 ? ", …" : "");
    public bool ShowPlaylist { get => showPlaylist; set => Set(ref showPlaylist, value); }
    public ObservableCollection<PlaylistRow> PlaylistRows { get; } = [];

    static string HeightName(int h) => h >= 4320 ? "8K" : h >= 2160 ? "4K" : h + "p";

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
    public List<SiteChip> PopularSites => Shared.Sites.Popular.Select(s => new SiteChip(s.Name, Icons.For(s))).ToList();
    public List<Step> Steps => [new("1", L["home.step1"]), new("2", L["home.step2"]), new("3", L["home.step3"])];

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
    public List<QualityChoice> QualityItems { get; private set; } = [];

    void FillQualities() => QualityItems = (IsAudioKind ? Shared.Presets.Audio : Shared.Presets.Video)
        .Where(p => p.IsAvailable(Info))
        .Select(p => new QualityChoice(p.Id, L[p.Label], NoteFor(p), TitleWidth, SizeFor(p)))
        .ToList();

    /// <summary>Audio formats have short names; "Best for any player" needs a wider column, and Tamil a wider one still.</summary>
    double TitleWidth => IsAudioKind ? 56 : L.Language == "ta" ? 168 : 132;

    /// <summary>"~245 MB": about what a quality, or the chosen part of it, will take.</summary>
    string SizeFor(Preset p) => Info?.SizeOf(p, SectionStart, SectionEnd) is double b ? "~" + Formatting.Bytes(b) : "";
    public string ChosenSize => SizeFor(Shared.Presets.Find(SelectedPreset));

    /// <summary>"Download 1080p, ~245 MB", on the button.</summary>
    public string DownloadTitle
    {
        get
        {
            var p = Shared.Presets.Find(SelectedPreset);
            var bits = new List<string>();
            if (p.IsAudio || p.Height != null) bits.Add(L[p.Label]);
            else if (p.Id == "video-best" && Info?.BestTier is int top) bits.Add(HeightName(top));
            if (ChosenSize.Length > 0) bits.Add(ChosenSize);
            return bits.Count == 0 ? L["home.download"] : L.T("home.downloadWhat", ("what", string.Join(", ", bits)));
        }
    }

    string NoteFor(Preset p)
    {
        if (p.Height is int h)
        {
            var parts = new List<string> { L[SizeName(h)] };
            if (Info?.Qualities.FirstOrDefault(q => q.Height == h)?.Fps is int fps) parts.Add(L.T("home.fps", ("fps", fps.ToString())));
            return string.Join(", ", parts);
        }
        if (p.Id == "video-best" && Info is { Qualities.Count: > 0 }) return L.T("home.upTo", ("quality", HeightName(Info.Qualities[0].Height)));
        return p.Help == null ? "" : L[p.Help];
    }

    /// <summary>The site's best sound, under the audio formats.</summary>
    public string SourceText => IsAudioKind && Info?.AudioKbps is int kbps ? L.T("home.sourceAudio", ("kbps", kbps.ToString())) : "";

    public string SelectedPreset
    {
        get => selectedPreset;
        set { if (Set(ref selectedPreset, value ?? selectedPreset)) { Raise(nameof(SelectedIsAudio)); Raise(nameof(ChosenSize)); Raise(nameof(DownloadTitle)); } }
    }
    public bool SelectedIsAudio => Shared.Presets.Find(SelectedPreset).IsAudio;

    public string Container { get => container; set => Set(ref container, value ?? container); }
    public string ChosenSubtitles { get => subtitles; set { if (Set(ref subtitles, value ?? subtitles)) { Raise(nameof(SubtitlesOn)); Raise(nameof(SubtitlesText)); } } }
    public bool SubtitlesOn => ChosenSubtitles != "off";
    public string ChosenLanguages { get => subtitleLanguages; set { if (Set(ref subtitleLanguages, value)) Raise(nameof(SubtitlesText)); } }
    /// <summary>"Off", "None", or the chosen languages.</summary>
    public string SubtitlesText => !CanHaveSubtitles ? L["home.none"] : SubtitlesOn ? LanguagesText : L["settings.subtitlesOff"];

    /// <summary>The video's subtitle languages, to tick in the language list.</summary>
    public ObservableCollection<LanguageRow> LanguageRows { get; } = [];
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
    public bool ChosenEmbedExtras { get => embedExtras; set { if (Set(ref embedExtras, value)) Raise(nameof(ChosenExtras)); } }
    /// <summary>The same choice as a list: "add" or "skip".</summary>
    public string ChosenExtras { get => embedExtras ? "add" : "skip"; set { if (value != null) ChosenEmbedExtras = value == "add"; } }
    public string SectionStart { get => sectionStart; set { if (Set(ref sectionStart, value)) SectionChanged(); } }
    public string SectionEnd { get => sectionEnd; set { if (Set(ref sectionEnd, value)) SectionChanged(); } }
    public bool HasSection => SectionStart.Trim().Length > 0 || SectionEnd.Trim().Length > 0;
    /// <summary>"Whole video", or "1:30–4:00".</summary>
    public string SectionText => !HasSection ? L["home.wholeVideo"]
        : (SectionStart.Trim() is { Length: > 0 } s ? s : "0:00") + "–" + (SectionEnd.Trim() is { Length: > 0 } e ? e : DurationText is { Length: > 0 } d ? d : "…");

    void SectionChanged()
    {
        Raise(nameof(SectionInvalid)); Raise(nameof(HasSection)); Raise(nameof(SectionText)); Raise(nameof(ChosenSize)); Raise(nameof(DownloadTitle));
        foreach (var q in QualityItems) q.Size = SizeFor(Shared.Presets.Find(q.Id));
    }
    public bool SectionInvalid => ArgumentBuilder.GetSection(SectionStart, SectionEnd) == Section.Invalid;
    public string SaveToText => L.T("home.saveTo", ("folder", Settings.SaveFolder));

    void RaiseTiles() { FillQualities(); Raise(nameof(QualityItems)); Raise(nameof(SelectedPreset)); Raise(nameof(SourceText)); Raise(nameof(ChosenSize)); Raise(nameof(DownloadTitle)); }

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
        FillQualities();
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

    /// <summary>"1080p · MKV · Subtitles en,ta · 255 of 412 MB", or "M4A · 30:30 · 28.7 MB" once it isn't moving.</summary>
    public string SummaryOf(DownloadItem item)
    {
        var r = item.Request;
        var bits = new List<string> { L[item.Preset.Label] };
        if (!item.Preset.IsAudio && r.Container != "mp4") bits.Add(r.Container.ToUpperInvariant());
        if (r.Subtitles != "off") bits.Add(L["home.subtitles"] + " " + r.SubtitleLanguages);
        if (ArgumentBuilder.GetSection(r.SectionStart, r.SectionEnd).IsRange)
            bits.Add((r.SectionStart.Length == 0 ? "0:00" : r.SectionStart) + "–" + (r.SectionEnd.Length == 0 ? "…" : r.SectionEnd));
        if (item.State is DownloadState.Downloading or DownloadState.Paused or DownloadState.Failed && item.Downloaded is double have and > 0)
        {
            if (item.Size is double total && total >= have)
            {
                var (done, all) = Formatting.Pair(have, total);
                bits.Add(L.T("downloads.sizeOf", ("done", done), ("total", all)));
            }
            else bits.Add(Formatting.Bytes(have));
        }
        else
        {
            if (Formatting.Duration(item.Duration) is { Length: > 0 } length) bits.Add(length);
            if (Formatting.Bytes(item.Size) is { Length: > 0 } size) bits.Add((item.IsDone ? "" : "~") + size);
        }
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
        // Other sites' icons wait until yt-dlp has accepted the link.
        if (Icons.IsPopular(link)) Icons.Load(link, Settings.Proxy);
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
            Raise(nameof(NeedsFetch));
            PlaylistRows.Clear();
            foreach (var e in parsed.Entries) PlaylistRows.Add(new PlaylistRow(e));
            Show("", false);
            Icons.Load(link, Settings.Proxy);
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

    /// <summary>For the screenshots: shows a video without running yt-dlp.</summary>
    public void ShowVideo(VideoInfo video)
    {
        IsFetching = false;
        infoUrl = Url = video.Url ?? "";
        Info = video;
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
        var request = Request(Info.Url ?? Url, SelectedPreset, noPlaylist: true, withSection: true);
        AskOrAdd([new Wanted(request, Info.Title, Info.Duration, Info.BestTier, Queue.FindDuplicate(request, Info.BestTier))], isList: false);
    }

    // Asking first about what's already here
    DuplicateQuestion? question;
    public DuplicateQuestion? Question { get => question; set { if (Set(ref question, value)) Raise(nameof(HasQuestion)); } }
    public bool HasQuestion => Question != null;

    /// <summary>Adds the videos, or asks first when some are already saved in this quality or still in Downloads.</summary>
    void AskOrAdd(List<Wanted> wanted, bool isList)
    {
        var here = wanted.Where(w => w.Duplicate != null).ToList();
        if (here.Count == 0) { AddWanted(wanted, ""); return; }
        if (isList)
            Question = new(L["duplicate.listTitle"], L.T("duplicate.listText", ("count", here.Count.ToString()), ("total", wanted.Count.ToString())), wanted, IsList: true);
        else if (here[0].Duplicate!.Saved is { } saved)
            Question = new(L["duplicate.title"], L.T("duplicate.text", ("file", System.IO.Path.GetFileName(saved.Path)), ("date", saved.Date.LocalDateTime.ToString("D", Culture))), wanted);
        else
            Question = new(L["duplicate.queuedTitle"], L["duplicate.queuedText"], wanted, IsQueued: true);
    }

    System.Globalization.CultureInfo Culture => L.Language == "ta" ? System.Globalization.CultureInfo.GetCultureInfo("ta-IN") : System.Globalization.CultureInfo.CurrentCulture;

    void Answer(string answer)
    {
        if (Question is not { } asked) return;
        Question = null;
        if (answer == "show") Page = 1;
        else if (answer is "replace" or "keep" or "skip") AddWanted(asked.Wanted, answer);
    }

    /// <summary>A video that's still in Downloads is never added twice.</summary>
    void AddWanted(List<Wanted> wanted, string answer)
    {
        foreach (var w in wanted)
        {
            Copy? copy = null;
            if (w.Duplicate != null)
            {
                if (w.Duplicate.Saved is not { } saved || answer is not ("replace" or "keep")) continue;
                copy = new Copy(saved.Path, answer == "replace");
            }
            Queue.Add(w.Title, Shared.Presets.Find(w.Request.PresetId), w.Request, w.Duration, w.Best, copy);
        }
        if (Page == 0) Done();   // not when it came from History
        if (Page != 0 || wanted.Count > 1) Page = 1;
    }

    void DownloadPlaylist()
    {
        ShowPlaylist = false;
        var saved = FinishedByVideo();
        var wanted = PlaylistRows.Where(r => r.Selected).Select(r =>
        {
            var request = Request(r.Entry.Url, SelectedPreset, noPlaylist: true, withSection: false);
            return new Wanted(request, r.Entry.Title, r.Entry.Duration, null, Queue.FindDuplicate(request, null, saved));
        }).ToList();
        if (wanted.Count > 0) AskOrAdd(wanted, isList: true);
    }

    // Downloads page
    public int ActiveCount => Queue.ActiveCount;
    public bool HasDownloads => Queue.Items.Count > 0;
    public void RaiseCounts()
    {
        Raise(nameof(ActiveCount)); Raise(nameof(HasDownloads)); Raise(nameof(ActiveBadge));
        Raise(nameof(HasRunning)); Raise(nameof(RunningText));
        Raise(nameof(PausedCount)); Raise(nameof(HasOnlyPaused)); Raise(nameof(PausedText));
        RaiseProgress();
    }
    public void RaiseProgress() => Raise(nameof(OverallPercent));
    public int PausedCount => Queue.Items.Count(i => i.IsPaused);
    /// <summary>Nothing is running, but some downloads can be carried on.</summary>
    public bool HasOnlyPaused => ActiveCount == 0 && PausedCount > 0;
    public string PausedText => L["downloads.paused"] + " · " + PausedCount;
    public bool HasRunning => RunningCount > 0;
    int RunningCount => Queue.Items.Count(i => i.IsRunning);
    /// <summary>"Downloading · 2", on the small card at the bottom of the sidebar.</summary>
    public string RunningText => L["downloads.downloading"].TrimEnd('…', '.') + " · " + RunningCount;
    /// <summary>How far the running downloads are, together.</summary>
    public double OverallPercent
    {
        get
        {
            var running = Queue.Items.Where(i => i.IsRunning).ToList();
            return running.Count == 0 ? 0 : running.Average(i => i.Percent);
        }
    }
    /// <summary>Everything that is running, waiting, or can be carried on.</summary>
    public string ActiveBadge => Queue.Items.Count(i => i.IsActive || i.IsPaused || i.IsInterrupted) is > 0 and var open ? open.ToString() : "";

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
    /// <summary>There is something to search or clear.</summary>
    public bool CanSearchHistory => HasHistory || HistorySearch.Length > 0;
    public string NoHistoryText => L[HistorySearch.Length > 0 ? "history.noMatch" : "history.empty"];

    public void AddToHistory(DownloadItem item, string status, DateTimeOffset? when = null)
    {
        try { history?.Add(new HistoryEntry(0, item.Title, item.Url, item.Preset.Id, item.Path, when ?? DateTimeOffset.Now, status, item.Version.Text)); }
        catch (Exception) { /* history is a convenience */ }
        RefreshHistory();
    }

    /// <summary>Finished downloads by video, to spot one that's already here.</summary>
    public Dictionary<string, List<HistoryEntry>> FinishedByVideo()
    {
        try { return history?.FinishedByVideo() ?? []; }
        catch (Exception) { return []; }
    }

    /// <summary>What the history says about the file at this path.</summary>
    public HistoryEntry? FinishedAt(string path)
    {
        try { return history?.FinishedAt(path); }
        catch (Exception) { return null; }
    }

    public void RefreshHistory()
    {
        History.Clear();
        foreach (var e in history?.Search(HistorySearch) ?? []) History.Add(new HistoryRow(e, L, Shared.Presets.Find(e.Format), Icons.For(e.Url)));
        Raise(nameof(History)); Raise(nameof(HasHistory)); Raise(nameof(CanSearchHistory)); Raise(nameof(NoHistoryText));
    }

    void ClearHistory()
    {
        if (MessageBox.Show(L["history.clear"] + "?", L["app.name"], MessageBoxButton.OKCancel, MessageBoxImage.Question) != MessageBoxResult.OK) return;
        try { history?.Clear(); } catch (Exception) { }
        RefreshHistory();
    }

    void Redownload(HistoryEntry e)
    {
        var request = Request(e.Url, Shared.Presets.Find(e.Format).Id, Links.WantsSingleVideo(e.Url), withSection: false);
        // The height it was saved in, so "Best available" is compared with the same thing.
        var best = e.SavedVersion(Shared.Presets).Height;
        var duplicate = Queue.FindDuplicate(request, best);
        if (duplicate == null) { Queue.Add(e.Title, Shared.Presets.Find(e.Format), request); Page = 1; }
        else AskOrAdd([new Wanted(request, e.Title, null, best, duplicate)], isList: false);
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
    public string Language
    {
        get => Settings.Language;
        set
        {
            if (value == null) return;
            Settings.Language = value; Settings.Save();
            L.SetLanguage(value);
            FillQualities();
            Raise("");   // every label changes
            // The lists above are rebuilt with new labels; pick the chosen values again once they are in place
            System.Windows.Application.Current?.Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.Background, () =>
            {
                foreach (var name in new[] { nameof(SelectedPreset), nameof(Container), nameof(ChosenSubtitles), nameof(ChosenSponsorBlock), nameof(ChosenExtras),
                    nameof(DefaultPreset), nameof(DefaultContainer), nameof(Subtitles), nameof(SponsorBlock), nameof(CookiesBrowser),
                    nameof(SpeedLimit), nameof(Language) }) Raise(name);
            });
            Question = null;   // it is in the old language
            foreach (var i in Queue.Items) Queue.Describe(i);
            RefreshHistory();
        }
    }

    public List<Choice> Presets => Shared.Presets.Presets
        .Select(p => new Choice(p.Id, L[p.IsAudio ? "kind.audio" : "kind.video"] + " · " + L[p.Label])).ToList();
    public List<Choice> SubtitleChoices => [new("off", L["settings.subtitlesOff"]), new("embed", L["settings.subtitlesEmbed"]), new("srt", L["settings.subtitlesSrt"])];
    public List<Choice> ContainerChoices => Shared.Presets.Containers.Select(c => new Choice(c, L["container." + c], c.ToUpperInvariant())).ToList();
    public List<Choice> SponsorChoices => Shared.Presets.Options.SponsorBlock.Select(c => new Choice(c, L["sponsor." + c])).ToList();
    public List<Choice> SpeedChoices => Shared.Presets.Options.SpeedLimits.Select(c => new Choice(c, SpeedName(c))).ToList();
    /// <summary>The browsers whose sign-in yt-dlp can read on Windows. Safari is Mac only.</summary>
    public List<Choice> CookieChoices =>
        new[] { "", "firefox", "chrome", "edge", "brave", "opera", "vivaldi", "chromium" }
            .Where(b => b.Length == 0 || Shared.Presets.Options.CookieBrowsers.Contains(b))
            .Select(b => new Choice(b, b.Length == 0 ? L["settings.cookiesNone"] : BrowserName(b))).ToList();
    public List<Choice> ExtrasChoices => [new("add", L["home.extrasAdd"]), new("skip", L["home.extrasSkip"])];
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

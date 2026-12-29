using System.Runtime.CompilerServices;
using System.Text.Json;
using Fetchmark.Core;
using Xunit;

namespace Fetchmark.Tests;

/// <summary>Runs the cases in shared/tests. The Mac tests run the same files, so both apps behave alike.</summary>
public class SharedCasesTests
{
    static string SharedDir([CallerFilePath] string here = "") =>
        Path.GetFullPath(Path.Combine(Path.GetDirectoryName(here)!, "..", "..", "shared"));

    readonly SharedFiles files = SharedFiles.Load(SharedDir());

    static JsonElement Cases(string name) =>
        JsonDocument.Parse(File.ReadAllText(Path.Combine(SharedDir(), "tests", name))).RootElement;

    static double? D(JsonElement o, string key) =>
        o.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.Number ? v.GetDouble() : null;
    static string? S(JsonElement o, string key) =>
        o.TryGetProperty(key, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
    static List<string> L(JsonElement o, string key) => o.GetProperty(key).EnumerateArray().Select(e => e.GetString()!).ToList();

    [Fact]
    public void ProgressLines()
    {
        var parser = new ProgressParser(files.Progress);
        foreach (var c in Cases("progress-cases.json").GetProperty("cases").EnumerateArray())
        {
            var line = c.GetProperty("line").GetString()!;
            var got = parser.Parse(line);
            var expect = c.GetProperty("expect");
            if (expect.ValueKind == JsonValueKind.Null) { Assert.True(got == null, $"{line} should be ignored"); continue; }
            switch (expect.GetProperty("type").GetString())
            {
                case "done": Assert.Equal(new ProgressEvent.Done(S(expect, "path")!), got); break;
                case "exists": Assert.Equal(new ProgressEvent.Exists(S(expect, "path")!), got); break;
                case "processing": Assert.IsType<ProgressEvent.Processing>(got); break;
                default:
                    var want = new ProgressUpdate(S(expect, "status")!, D(expect, "downloaded"), D(expect, "total"),
                                                  D(expect, "speed"), D(expect, "eta"), D(expect, "fraction"));
                    Assert.Equal(new ProgressEvent.Progress(want), got);
                    break;
            }
        }
    }

    [Fact]
    public void Errors()
    {
        var classifier = new ErrorClassifier(files.Errors);
        foreach (var c in Cases("error-cases.json").GetProperty("cases").EnumerateArray())
            Assert.Equal(S(c, "kind"), classifier.Classify(S(c, "text")!).Kind);
    }

    [Fact]
    public void LinksMatch()
    {
        foreach (var c in Cases("url-cases.json").GetProperty("cases").EnumerateArray())
        {
            var input = S(c, "input")!;
            var got = Links.Normalize(input);
            Assert.Equal(S(c, "normalized"), got);
            if (got != null && c.TryGetProperty("noPlaylist", out var single) && single.ValueKind is JsonValueKind.True or JsonValueKind.False)
                Assert.True(single.GetBoolean() == Links.WantsSingleVideo(got), got);
        }
    }

    [Fact]
    public void ChecksumFiles()
    {
        foreach (var c in Cases("checksum-cases.json").GetProperty("cases").EnumerateArray())
            Assert.Equal(S(c, "expect"), Checksums.Find(S(c, "sums")!, S(c, "asset")!));
    }

    [Fact]
    public void Arguments()
    {
        var builder = new ArgumentBuilder(files.Presets, files.Progress);
        var all = Cases("argument-cases.json");
        foreach (var c in all.GetProperty("download").EnumerateArray())
        {
            var i = c.GetProperty("input");
            var r = new DownloadRequest(S(i, "url")!, S(i, "preset")!, S(i, "folder")!, S(i, "template")!)
            {
                Container = S(i, "container")!,
                Subtitles = S(i, "subtitles")!,
                SubtitleLanguages = S(i, "subtitleLanguages")!,
                AutoSubtitles = i.GetProperty("autoSubtitles").GetBoolean(),
                SectionStart = S(i, "sectionStart")!,
                SectionEnd = S(i, "sectionEnd")!,
                SponsorBlock = S(i, "sponsorBlock")!,
                EmbedExtras = i.GetProperty("embedExtras").GetBoolean(),
                CookiesBrowser = S(i, "cookiesBrowser")!,
                SpeedLimit = S(i, "speedLimit")!,
                Proxy = S(i, "proxy")!,
                NoPlaylist = i.GetProperty("noPlaylist").GetBoolean(),
            };
            Assert.Equal(L(c, "expect"), builder.Download(r, S(i, "ffmpeg")!, S(i, "deno")));
        }
        foreach (var c in all.GetProperty("info").EnumerateArray())
        {
            var i = c.GetProperty("input");
            Assert.Equal(L(c, "expect"), builder.Info(S(i, "url")!, S(i, "deno"), i.GetProperty("noPlaylist").GetBoolean(),
                                                      S(i, "cookiesBrowser"), S(i, "proxy")));
        }
        foreach (var c in all.GetProperty("sections").EnumerateArray())
        {
            var got = ArgumentBuilder.GetSection(S(c, "start"), S(c, "end"));
            var want = S(c, "expect") switch { null => Section.Whole, "invalid" => Section.Invalid, var spec => new Section("range", spec) };
            Assert.Equal(want, got);
        }
        foreach (var c in all.GetProperty("subtitleLanguages").EnumerateArray())
            Assert.Equal(S(c, "expect"), ArgumentBuilder.CleanLanguages(S(c, "input")));
        foreach (var c in all.GetProperty("speedLimits").EnumerateArray())
            Assert.Equal(S(c, "expect"), ArgumentBuilder.CleanSpeed(S(c, "input")));
        foreach (var c in all.GetProperty("proxies").EnumerateArray())
            Assert.Equal(S(c, "expect"), ArgumentBuilder.CleanProxy(S(c, "input")));
    }

    [Fact]
    public void VideoInfoCases()
    {
        foreach (var c in Cases("info-cases.json").GetProperty("cases").EnumerateArray())
        {
            var got = VideoInfo.Parse(c.GetProperty("json"));
            var e = c.GetProperty("expect");
            Assert.Equal(e.GetProperty("isPlaylist").GetBoolean(), got.IsPlaylist);
            Assert.Equal(S(e, "id"), got.Id);
            Assert.Equal(S(e, "title"), got.Title);
            Assert.Equal(S(e, "channel"), got.Channel);
            Assert.Equal(D(e, "duration"), got.Duration);
            Assert.Equal(S(e, "thumbnail"), got.Thumbnail);
            Assert.Equal(S(e, "url"), got.Url);
            Assert.Equal(L(e, "subtitleLanguages"), got.SubtitleLanguages);
            Assert.Equal(e.GetProperty("maxHeight").ValueKind == JsonValueKind.Number ? e.GetProperty("maxHeight").GetInt32() : null, got.MaxHeight);
            var entries = e.GetProperty("entries").EnumerateArray()
                .Select(x => new PlaylistEntry(S(x, "id")!, S(x, "title")!, S(x, "url")!, D(x, "duration"))).ToList();
            Assert.Equal(entries, got.Entries);
            if (e.TryGetProperty("qualities", out var q))
            {
                var want = q.EnumerateArray().Select(x => new QualityLevel(x.GetProperty("height").GetInt32(),
                    x.GetProperty("fps").ValueKind == JsonValueKind.Number ? x.GetProperty("fps").GetInt32() : null)).ToList();
                Assert.Equal(want, got.Qualities);
            }
            if (e.TryGetProperty("sizes", out var sizes))
            {
                foreach (var p in files.Presets.Presets)
                {
                    var size = p.IsAvailable(got) ? got.SizeOf(p) : null;
                    Assert.True(size == D(sizes, p.Id), $"{S(c, "name")}: {p.Id} → {size}");
                }
            }
            if (e.TryGetProperty("audioKbps", out var k))
                Assert.Equal(k.ValueKind == JsonValueKind.Number ? k.GetInt32() : null, got.AudioKbps);
        }
    }

    [Fact]
    public void Duplicates()
    {
        var all = Cases("duplicate-cases.json");
        foreach (var c in all.GetProperty("sites").EnumerateArray()) Assert.Equal(S(c, "site"), files.Sites.SiteOf(S(c, "url")!)?.Name);
        foreach (var c in all.GetProperty("videoKeys").EnumerateArray()) Assert.Equal(S(c, "key"), Links.VideoKey(S(c, "url")!));
        foreach (var c in all.GetProperty("versions").EnumerateArray())
        {
            var preset = files.Presets.Find(S(c, "preset")!);
            var v = DownloadVersion.Of(preset, (int?)D(c, "height"), S(c, "container")!, S(c, "start")!, S(c, "end")!);
            Assert.Equal(S(c, "version"), v.Text);
            Assert.Equal(v, DownloadVersion.Read(v.Text));
            Assert.Equal(S(c, "tag"), v.Tag(preset));
        }
        foreach (var c in all.GetProperty("same").EnumerateArray())
        {
            JsonElement saved = c.GetProperty("saved"), wanted = c.GetProperty("wanted");
            var row = new HistoryEntry(0, "", "", S(saved, "preset")!, S(saved, "path")!, DateTimeOffset.Now, "done", S(saved, "version")!);
            var same = row.SavedVersion(files.Presets).IsSame(DownloadVersion.Read(S(wanted, "version")!)!, row.Format, S(wanted, "preset")!);
            Assert.True(same == c.GetProperty("same").GetBoolean(), S(c, "name"));
        }
        foreach (var c in all.GetProperty("suffixes").EnumerateArray()) Assert.Equal(S(c, "suffix"), FileNames.FreeSuffix(L(c, "names"), S(c, "stem")!, S(c, "tag")!));
        var builder = new ArgumentBuilder(files.Presets, files.Progress);
        foreach (var c in all.GetProperty("templates").EnumerateArray()) Assert.Equal(S(c, "expect"), builder.WithSuffix(S(c, "template"), S(c, "suffix")!));
    }

    [Fact]
    public void PageIcons()
    {
        foreach (var c in Cases("icon-cases.json").GetProperty("cases").EnumerateArray()) Assert.Equal(S(c, "icon"), PageIcon.Find(S(c, "html")!));
    }

    [Fact]
    public void StringsMatch()
    {
        var en = files.Strings["en"];
        var ta = files.Strings["ta"];
        Assert.Equal(en.Keys.OrderBy(k => k), ta.Keys.OrderBy(k => k));
        foreach (var p in files.Presets.Presets)
        {
            Assert.True(en.ContainsKey(p.Label), p.Label);
            if (p.Help != null) Assert.True(en.ContainsKey(p.Help), p.Help);
        }
        Assert.Equal("Download 3", new Strings(files.Strings, "en").T("playlist.download", ("count", "3")));
        Assert.NotEqual("nav.download", new Strings(files.Strings, "ta").T("nav.download"));
        Assert.Equal("en", new Strings(files.Strings, "xx").Language);
    }

    [Fact]
    public void EngineHasWindows()
    {
        foreach (var name in new[] { "yt-dlp", "ffmpeg", "deno" })
            Assert.True(files.Engine.Components[name].ContainsKey("windows-x64"), name);
    }
}

public class CoreTests
{
    [Fact]
    public void OverallProgress()
    {
        Assert.Null(ProgressParser.Overall(0, null, 2));
        Assert.Equal(0.475, ProgressParser.Overall(0, 0.5, 2)!.Value, 4);
        Assert.Equal(0.975, ProgressParser.Overall(1, 0.5, 2)!.Value, 4);
        Assert.Equal(0.5, ProgressParser.Overall(0, 0.5, 1));
        Assert.Equal(1.0, ProgressParser.Overall(3, 1, 2));
    }

    [Fact]
    public void Duration()
    {
        Assert.Equal("0:19", Formatting.Duration(19));
        Assert.Equal("12:05", Formatting.Duration(725));
        Assert.Equal("1:02:03", Formatting.Duration(3723));
        Assert.Equal("", Formatting.Duration(null));
        Assert.Equal(["900 bytes", "29 MB", "245 MB", "1.2 GB"], new double[] { 900, 28_700_000, 245_300_000, 1_200_000_000 }.Select(b => Formatting.Bytes(b)));
        Assert.Equal(("255", "412 MB"), Formatting.Pair(255_000_000, 412_000_000));
        Assert.Equal(("456 MB", "1.2 GB"), Formatting.Pair(456_000_000, 1_200_000_000));
    }

    [Fact]
    public void ErrorDetail()
    {
        Assert.Equal("[youtube] a: Video unavailable", ErrorClassifier.Detail("WARNING: x\nERROR: [youtube] a: Video unavailable\n"));
        Assert.Equal("boom", ErrorClassifier.Detail("Traceback\nboom\n"));
    }

    [Fact]
    public void Sha256()
    {
        var path = Path.Combine(Path.GetTempPath(), "fetchmark-sha-" + Guid.NewGuid());
        File.WriteAllText(path, "abc");
        try { Assert.Equal("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", Checksums.Sha256(path)); }
        finally { File.Delete(path); }
    }

    [Fact]
    public void SizeOfAPart()
    {
        var info = new VideoInfo(false, "", "", null, 200, null, null, [], 720, []) { Qualities = [new(720, 30)], Formats = [new("h264", "aac", Height: 720, Bytes: 1000)] };
        var p = new Preset("video-720", "video", "", "", [], Height: 720);
        Assert.Equal(1000, info.SizeOf(p));
        Assert.Equal(250, info.SizeOf(p, "0:50", "1:40"));
        Assert.Equal(250, info.SizeOf(p, "2:30"));
        Assert.Equal(1000, info.SizeOf(p, "", "10:00"));
    }

    [Fact]
    public void Queue()
    {
        var file = Path.Combine(Path.GetTempPath(), $"fetchmark-queue-{Guid.NewGuid()}.json");
        try
        {
            var store = new QueueStore(file);
            Assert.Empty(store.Load());
            var request = new DownloadRequest("https://youtu.be/x", "video-1080", "/tmp", "%(title)s.%(ext)s")
                { Suffix = " (2)", Proxy = "http://user:secret@example.com", CookiesBrowser = "firefox" };
            store.Save([new SavedDownload(request, "தமிழ்", Best: 2160, Fraction: 0.4, Started: true, Replaces: "/tmp/a.mp4")]);
            Assert.DoesNotContain("secret", File.ReadAllText(file));
            var back = Assert.Single(store.Load());
            Assert.Equal("தமிழ்", back.Title);
            Assert.Equal(request with { Proxy = "", CookiesBrowser = "" }, back.Request);
            Assert.Equal(0.4, back.Fraction);
            File.WriteAllText(file, "not json");
            Assert.Empty(store.Load());
            store.Save([]);
            Assert.False(File.Exists(file));
        }
        finally { File.Delete(file); }
    }

    [Fact]
    public void Replace()
    {
        var dir = Directory.CreateTempSubdirectory("fetchmark-replace-").FullName;
        try
        {
            string Put(string name, string text) { var p = Path.Combine(dir, name); File.WriteAllText(p, text); return p; }
            string? Text(string name) => File.Exists(Path.Combine(dir, name)) ? File.ReadAllText(Path.Combine(dir, name)) : null;

            // The same type, with subtitles beside it.
            var old = Put("Clip 1.5.mp4", "old"); Put("Clip 1.5.en.srt", "old subs"); Put("Clip 1.5 extra.mp4", "other");
            var fresh = Put("Clip 1.5 (2).mp4", "new"); Put("Clip 1.5 (2).en.srt", "new subs");
            Assert.Equal(old, FileNames.Replace(old, fresh));
            Assert.Equal("new", Text("Clip 1.5.mp4"));
            Assert.Equal("new subs", Text("Clip 1.5.en.srt"));
            Assert.Equal("other", Text("Clip 1.5 extra.mp4"));
            Assert.Equal(3, Directory.GetFiles(dir).Length);

            // Another type, where a file the user wasn't asked about already has that name.
            var webm = Put("A.webm", "old"); Put("A.mp4", "not asked about");
            var end = FileNames.Replace(webm, Put("A (2).mp4", "new"));
            Assert.Equal("not asked about", Text("A.mp4"));
            Assert.Null(Text("A.webm"));
            Assert.Equal("new", File.ReadAllText(end));

            // The old file is already gone.
            Assert.Equal(Path.Combine(dir, "B.mp4"), FileNames.Replace(Path.Combine(dir, "B.mp4"), Put("B (2).mp4", "new")));
        }
        finally { Directory.Delete(dir, true); }
    }

    [Fact]
    public void HistoryKnowsWhatWasSaved()
    {
        var path = Path.Combine(Path.GetTempPath(), $"fetchmark-saved-{Guid.NewGuid()}.sqlite");
        try
        {
            // A history file from 0.1.0, without the version column, opens and gains it.
            using (var db = new Microsoft.Data.Sqlite.SqliteConnection($"Data Source={path};Pooling=False"))
            {
                db.Open();
                using var cmd = db.CreateCommand();
                cmd.CommandText = """
                    CREATE TABLE downloads (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, url TEXT NOT NULL, format TEXT NOT NULL,
                        path TEXT NOT NULL, date REAL NOT NULL, status TEXT NOT NULL);
                    INSERT INTO downloads (title, url, format, path, date, status) VALUES ('Old', 'https://youtu.be/x?si=1', 'video-720', '/tmp/old.mp4', 100, 'done');
                    """;
                cmd.ExecuteNonQuery();
            }
            new HistoryStore(path).Dispose();
            using var store = new HistoryStore(path);
            store.Add(new HistoryEntry(0, "New", "https://www.youtube.com/watch?v=x", "video-best", "/tmp/new.mp4", DateTimeOffset.FromUnixTimeSeconds(200), "done", "1080|mp4|"));
            store.Add(new HistoryEntry(0, "Failed", "https://youtu.be/x", "video-best", "", DateTimeOffset.Now, "failed"));
            Assert.Equal(["New", "Old"], store.FinishedByVideo()["youtube:x"].Select(e => e.Title));
            Assert.Equal(["1080|mp4|", ""], store.FinishedByVideo()["youtube:x"].Select(e => e.Version));
            Assert.Equal("Old", store.FinishedAt("/tmp/old.mp4")?.Title);
            Assert.Null(store.FinishedAt("/tmp/none.mp4"));
        }
        finally { File.Delete(path); }
    }

    [Fact]
    public void History()
    {
        var path = Path.Combine(Path.GetTempPath(), $"fetchmark-history-{Guid.NewGuid()}.sqlite");
        try
        {
            using (var store = new HistoryStore(path))
            {
                var old = store.Add(new HistoryEntry(0, "Me at the zoo", "https://youtu.be/jNQXAC9IVRw", "video-best", "C:\\zoo.mp4",
                                                     DateTimeOffset.FromUnixTimeSeconds(100), "done"));
                store.Add(new HistoryEntry(0, "தமிழ் பாடம் 100%", "https://youtu.be/x", "audio-mp3", "C:\\x.mp3",
                                           DateTimeOffset.FromUnixTimeSeconds(200), "done"));
                Assert.Equal(["தமிழ் பாடம் 100%", "Me at the zoo"], store.Search("").Select(e => e.Title));
                Assert.Equal(["Me at the zoo"], store.Search("zoo").Select(e => e.Title));
                Assert.Single(store.Search("தமிழ்"));
                Assert.Single(store.Search("100%"));
                Assert.Single(store.Search("0%"));
                Assert.Empty(store.Search("_"));
                store.Delete(old);
                Assert.Single(store.Search(""));
                store.Clear();
                Assert.Empty(store.Search(""));
            }
        }
        finally { File.Delete(path); }
    }
}

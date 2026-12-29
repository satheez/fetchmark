using System.Text.Json;

namespace Fetchmark.Core;

/// <summary>A download that isn't finished, as it is kept between launches.</summary>
/// <param name="Best">The tallest quality the site had, when it was known.</param>
/// <param name="Fraction">How far it got, 0…1.</param>
/// <param name="Downloaded">The bytes it has so far.</param>
/// <param name="Started">True once some of it has been downloaded.</param>
/// <param name="Replaces">The file this download takes the place of, when the user chose Replace.</param>
/// <param name="Error">Why it stopped, when it failed.</param>
public sealed record SavedDownload(DownloadRequest Request, string Title, double? Duration = null, int? Best = null, double? Fraction = null,
                                   double? Size = null, double? Downloaded = null, bool Started = false, string? Replaces = null, string? Error = null,
                                   string? ErrorKind = null);

/// <summary>Keeps the unfinished downloads in a small file, so they are still there after Fetchmark or the computer stops.
/// The sign-in browser, proxy and speed limit aren't written: they come from Settings when a download starts.</summary>
public sealed class QueueStore(string file)
{
    public List<SavedDownload> Load()
    {
        try
        {
            if (!File.Exists(file)) return [];
            var items = JsonSerializer.Deserialize<List<SavedDownload>>(File.ReadAllText(file)) ?? [];
            return items.Where(i => i is { Request: not null, Title: not null }).ToList();
        }
        catch (Exception) { return []; }   // a damaged file: start with an empty list
    }

    public void Save(IEnumerable<SavedDownload> items)
    {
        try
        {
            var clean = items.Select(i => i with { Request = i.Request with { CookiesBrowser = "", Proxy = "", SpeedLimit = "" } }).ToList();
            if (clean.Count == 0) { File.Delete(file); return; }
            // Written beside the old one first, so a crash can't leave half a file.
            File.WriteAllText(file + ".new", JsonSerializer.Serialize(clean));
            File.Move(file + ".new", file, overwrite: true);
        }
        catch (Exception) { /* the downloads go on without it */ }
    }
}

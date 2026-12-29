using Microsoft.Data.Sqlite;

namespace Fetchmark.Core;

public sealed record HistoryEntry(long Id, string Title, string Url, string Format, string Path, DateTimeOffset Date, string Status, string Version = "")
{
    /// <summary>What was saved. For downloads made before versions were recorded, it goes by the preset and the file's type.</summary>
    public DownloadVersion SavedVersion(PresetFile presets) => DownloadVersion.Read(Version)
        ?? DownloadVersion.Of(presets.Find(Format), null, Path.EndsWith(".mkv", StringComparison.OrdinalIgnoreCase) ? "mkv" : "mp4");
}

/// <summary>Past downloads, in a small SQLite file in the app's folder.</summary>
public sealed class HistoryStore : IDisposable
{
    readonly SqliteConnection db;

    public HistoryStore(string path)
    {
        db = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString());
        db.Open();
        Exec("""
            CREATE TABLE IF NOT EXISTS downloads (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL, url TEXT NOT NULL, format TEXT NOT NULL,
                path TEXT NOT NULL, date REAL NOT NULL, status TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS downloads_date ON downloads(date);
            """);
        // Added after 0.1.0.
        if (!HasColumn("version")) Exec("ALTER TABLE downloads ADD COLUMN version TEXT NOT NULL DEFAULT ''");
    }

    bool HasColumn(string name)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = "SELECT COUNT(*) FROM pragma_table_info('downloads') WHERE name = $n";
        cmd.Parameters.AddWithValue("$n", name);
        return (long)cmd.ExecuteScalar()! > 0;
    }

    public long Add(HistoryEntry e)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = "INSERT INTO downloads (title, url, format, path, date, status, version) VALUES ($t, $u, $f, $p, $d, $s, $v); SELECT last_insert_rowid();";
        cmd.Parameters.AddWithValue("$t", e.Title);
        cmd.Parameters.AddWithValue("$u", e.Url);
        cmd.Parameters.AddWithValue("$f", e.Format);
        cmd.Parameters.AddWithValue("$p", e.Path);
        cmd.Parameters.AddWithValue("$d", e.Date.ToUnixTimeMilliseconds() / 1000.0);
        cmd.Parameters.AddWithValue("$s", e.Status);
        cmd.Parameters.AddWithValue("$v", e.Version);
        return (long)cmd.ExecuteScalar()!;
    }

    /// <summary>Newest first. An empty search returns everything (up to the limit).</summary>
    public List<HistoryEntry> Search(string text, int limit = 1000)
    {
        var q = (text ?? "").Trim();
        using var cmd = db.CreateCommand();
        if (q.Length == 0)
        {
            cmd.CommandText = Columns + "ORDER BY date DESC, id DESC LIMIT $n";
        }
        else
        {
            cmd.CommandText = Columns + "WHERE title LIKE $q ESCAPE '\\' OR url LIKE $q ESCAPE '\\' ORDER BY date DESC, id DESC LIMIT $n";
            var escaped = q.Replace("\\", "\\\\").Replace("%", "\\%").Replace("_", "\\_");
            cmd.Parameters.AddWithValue("$q", "%" + escaped + "%");
        }
        cmd.Parameters.AddWithValue("$n", limit);
        return Read(cmd);
    }

    /// <summary>Finished downloads, newest first, grouped by video (see Links.VideoKey).</summary>
    public Dictionary<string, List<HistoryEntry>> FinishedByVideo(int limit = 10_000)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = Columns + "WHERE status = 'done' AND path <> '' ORDER BY date DESC, id DESC LIMIT $n";
        cmd.Parameters.AddWithValue("$n", limit);
        return Read(cmd).GroupBy(e => Links.VideoKey(e.Url)).ToDictionary(g => g.Key, g => g.ToList());
    }

    /// <summary>The last finished download that was saved at this path.</summary>
    public HistoryEntry? FinishedAt(string path)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = Columns + "WHERE status = 'done' AND path = $p ORDER BY date DESC, id DESC LIMIT 1";
        cmd.Parameters.AddWithValue("$p", path);
        return Read(cmd).FirstOrDefault();
    }

    const string Columns = "SELECT id, title, url, format, path, date, status, version FROM downloads ";

    static List<HistoryEntry> Read(SqliteCommand cmd)
    {
        var rows = new List<HistoryEntry>();
        using var r = cmd.ExecuteReader();
        while (r.Read())
        {
            rows.Add(new HistoryEntry(r.GetInt64(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4),
                DateTimeOffset.FromUnixTimeMilliseconds((long)(r.GetDouble(5) * 1000)), r.GetString(6), r.GetString(7)));
        }
        return rows;
    }

    public void Delete(long id)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = "DELETE FROM downloads WHERE id = $id";
        cmd.Parameters.AddWithValue("$id", id);
        cmd.ExecuteNonQuery();
    }

    public void Clear() => Exec("DELETE FROM downloads");

    void Exec(string sql)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = sql;
        cmd.ExecuteNonQuery();
    }

    public void Dispose() => db.Dispose();
}

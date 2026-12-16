using Microsoft.Data.Sqlite;

namespace Fetchmark.Core;

public sealed record HistoryEntry(long Id, string Title, string Url, string Format, string Path, DateTimeOffset Date, string Status);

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
    }

    public long Add(HistoryEntry e)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = "INSERT INTO downloads (title, url, format, path, date, status) VALUES ($t, $u, $f, $p, $d, $s); SELECT last_insert_rowid();";
        cmd.Parameters.AddWithValue("$t", e.Title);
        cmd.Parameters.AddWithValue("$u", e.Url);
        cmd.Parameters.AddWithValue("$f", e.Format);
        cmd.Parameters.AddWithValue("$p", e.Path);
        cmd.Parameters.AddWithValue("$d", e.Date.ToUnixTimeMilliseconds() / 1000.0);
        cmd.Parameters.AddWithValue("$s", e.Status);
        return (long)cmd.ExecuteScalar()!;
    }

    /// <summary>Newest first. An empty search returns everything (up to the limit).</summary>
    public List<HistoryEntry> Search(string text, int limit = 1000)
    {
        var q = (text ?? "").Trim();
        using var cmd = db.CreateCommand();
        if (q.Length == 0)
        {
            cmd.CommandText = "SELECT id, title, url, format, path, date, status FROM downloads ORDER BY date DESC, id DESC LIMIT $n";
        }
        else
        {
            cmd.CommandText = "SELECT id, title, url, format, path, date, status FROM downloads WHERE title LIKE $q ESCAPE '\\' OR url LIKE $q ESCAPE '\\' ORDER BY date DESC, id DESC LIMIT $n";
            var escaped = q.Replace("\\", "\\\\").Replace("%", "\\%").Replace("_", "\\_");
            cmd.Parameters.AddWithValue("$q", "%" + escaped + "%");
        }
        cmd.Parameters.AddWithValue("$n", limit);
        var rows = new List<HistoryEntry>();
        using var r = cmd.ExecuteReader();
        while (r.Read())
        {
            rows.Add(new HistoryEntry(r.GetInt64(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4),
                DateTimeOffset.FromUnixTimeMilliseconds((long)(r.GetDouble(5) * 1000)), r.GetString(6)));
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

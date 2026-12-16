using System.Security.Cryptography;

namespace Fetchmark.Core;

/// <summary>Finds a file's SHA-256 in a checksum file (the "SHA2-256SUMS", "checksums.sha256" or ".sha256" files
/// that yt-dlp, FFmpeg and Deno publish). The same cases are in shared/tests/checksum-cases.json.</summary>
public static class Checksums
{
    public static string? Find(string text, string asset)
    {
        var lines = text.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0);
        var found = new List<(string Hash, int Count)>();
        var named = false;
        foreach (var line in lines)
        {
            var tokens = line.Split([' ', '\t'], StringSplitOptions.RemoveEmptyEntries);
            if (tokens.Any(t => BaseName(t) == asset)) named = true;
            var hash = tokens.FirstOrDefault(IsHash);
            if (hash == null) continue;
            found.Add((hash, tokens.Length));
            if (tokens.Any(t => t != hash && BaseName(t) == asset)) return hash.ToLowerInvariant();
        }
        // One hash in the file, alone on its line or with the file named elsewhere (PowerShell's list format).
        return found.Count == 1 && (found[0].Count == 1 || named) ? found[0].Hash.ToLowerInvariant() : null;
    }

    public static string Sha256(string file)
    {
        using var stream = File.OpenRead(file);
        return Convert.ToHexStringLower(SHA256.HashData(stream));
    }

    static bool IsHash(string s) => s.Length == 64 && s.All(Uri.IsHexDigit);

    static string BaseName(string token)
    {
        var t = token.StartsWith('*') ? token[1..] : token;
        return t.Split('/', '\\').Last();
    }
}

using System.Text.RegularExpressions;

namespace Fetchmark.Core;

/// <summary>Finds the icon a site's page names for itself. The rules are in shared/icons.md,
/// and the cases in shared/tests/icon-cases.json.</summary>
public static class PageIcon
{
    public static string? Find(string html)
    {
        string? best = null;
        var bestSize = 0;
        foreach (Match m in Regex.Matches(html, @"<link\b[^>]*>", RegexOptions.IgnoreCase))
        {
            var rel = (Attribute("rel", m.Value) ?? "").ToLowerInvariant().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
            var touch = rel.Contains("apple-touch-icon") || rel.Contains("apple-touch-icon-precomposed");
            var href = Attribute("href", m.Value)?.Replace("&amp;", "&");
            if (string.IsNullOrEmpty(href) || !(touch || rel.Contains("icon"))) continue;
            if (Attribute("type", m.Value)?.Contains("svg", StringComparison.OrdinalIgnoreCase) == true || Regex.IsMatch(href, @"\.svg(\?|$)", RegexOptions.IgnoreCase)) continue;
            if (Regex.IsMatch(href, "^[a-z][a-z0-9+.-]*:", RegexOptions.IgnoreCase) && !href.StartsWith("https:", StringComparison.OrdinalIgnoreCase)) continue;
            var sizes = Regex.Matches(Attribute("sizes", m.Value) ?? "", @"(\d+)x\d+", RegexOptions.IgnoreCase).Select(s => int.TryParse(s.Groups[1].Value, out var n) ? n : 0).ToList();
            var size = sizes.Count > 0 ? sizes.Max() : touch ? 180 : 16;
            if (best != null && !(bestSize < 64 ? size > bestSize : size >= 64 && size < bestSize)) continue;
            best = href;
            bestSize = size;
        }
        return best;
    }

    static string? Attribute(string name, string tag)
    {
        var m = Regex.Match(tag, @"\s" + name + @"\s*=\s*(?:""([^""]*)""|'([^']*)'|([^\s>]+))", RegexOptions.IgnoreCase);
        return m.Success ? m.Groups.Cast<Group>().Skip(1).First(g => g.Success).Value : null;
    }
}

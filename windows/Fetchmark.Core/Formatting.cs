using System.Globalization;

namespace Fetchmark.Core;

public static class Formatting
{
    /// <summary>0:19, 12:05, 1:02:03</summary>
    public static string Duration(double? seconds)
    {
        if (seconds is not { } s || !double.IsFinite(s) || s < 0) return "";
        var total = (int)Math.Round(s, MidpointRounding.AwayFromZero);
        int h = total / 3600, m = total % 3600 / 60, sec = total % 60;
        return h > 0 ? $"{h}:{m:00}:{sec:00}" : $"{m}:{sec:00}";
    }

    public static string Bytes(double? value)
    {
        if (value is not { } v || !double.IsFinite(v) || v < 0) return "";
        string[] units = ["bytes", "KB", "MB", "GB", "TB"];
        var i = 0;
        while (v >= 1000 && i < units.Length - 1) { v /= 1000; i++; }
        return i == 0 ? $"{v:0} {units[0]}" : v.ToString(v < 10 ? "0.0" : "0", CultureInfo.CurrentCulture) + " " + units[i];
    }

    /// <summary>The two halves of "255 of 412 MB": the first drops its unit when both have the same one.</summary>
    public static (string Done, string Total) Pair(double done, double total)
    {
        string first = Bytes(done), second = Bytes(total);
        var space = first.LastIndexOf(' ');
        return space > 0 && second.EndsWith(first[space..], StringComparison.Ordinal) ? (first[..space], second) : (first, second);
    }

    public static string Speed(double? bytesPerSecond)
    {
        var b = Bytes(bytesPerSecond);
        return b.Length == 0 ? "" : b + "/s";
    }
}

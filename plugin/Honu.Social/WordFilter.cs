using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;

namespace Honu.Social;

/// <summary>
/// Stops slurs and calls to self-harm before a review is saved. Ordinary
/// swearing is left alone: people swear about films.
/// </summary>
public static class WordFilter
{
    // Whole words, so names and places that only contain one are fine.
    // Not "retard": it's French for late.
    // shortcut: English only; add words here when a server needs others.
    private static readonly HashSet<string> _words = new(StringComparer.Ordinal)
    {
        "chink", "coon", "dyke", "fag", "faggot", "gook", "kike", "kys", "nigga", "nigger", "paki", "raghead",
        "retarded", "shemale", "spic", "tranny", "wetback",
    };

    private static readonly string[] _phrases = { "kill yourself", "hang yourself" };

    /// <summary>Whether <paramref name="text"/> has something nobody should have to read.</summary>
    /// <param name="text">A review's words.</param>
    /// <returns>Whether to refuse it.</returns>
    public static bool Refuses(string? text)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            return false;
        }

        // Accents off, and the usual digits for letters read as letters.
        var plain = new StringBuilder();
        foreach (var c in text.Normalize(NormalizationForm.FormKD).ToLowerInvariant())
        {
            if (CharUnicodeInfo.GetUnicodeCategory(c) is not (UnicodeCategory.NonSpacingMark or UnicodeCategory.Format))
            {
                plain.Append(c switch { '0' => 'o', '1' => 'i', '3' => 'e', '4' or '@' => 'a', '5' or '$' => 's', _ => char.IsLetter(c) ? c : ' ' });
            }
        }

        var words = plain.ToString().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        var line = $" {string.Join(' ', words)} ";
        return words.Any(w => _words.Contains(w) || (w.EndsWith('s') && _words.Contains(w[..^1])))
            || _phrases.Any(p => line.Contains($" {p} ", StringComparison.Ordinal));
    }
}

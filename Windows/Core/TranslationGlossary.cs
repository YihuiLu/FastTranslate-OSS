using System;
using System.Collections.Generic;
using System.Linq;

namespace FastTranslate.Windows;

// Match in either direction. Never attach the whole glossary to a request.
// 按翻译方向匹配，只发送命中的术语。
public sealed class TranslationGlossary
{
    private readonly (string English, string Chinese)[] entries;
    private TranslationGlossary((string, string)[] entries) => this.entries = entries;
    public int Count => entries.Length;
    public string Text => string.Join(Environment.NewLine, entries.Select(term => $"{term.English} = {term.Chinese}"));

    public static TranslationGlossary Parse(string lines)
    {
        var entries = new List<(string English, string Chinese)>();
        var english = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var chinese = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        int number = 0;
        foreach (var line in lines.ReplaceLineEndings("\n").Split('\n'))
        {
            number++;
            if (string.IsNullOrWhiteSpace(line)) continue;
            if (entries.Count >= 30) throw new TranslationException("术语表最多支持 30 对，请精简后保存。");
            var values = line.Split(['=', '＝'], StringSplitOptions.TrimEntries);
            if (values.Length != 2 || values.Any(v => v.Length is 0 or > 64 || v.Any(char.IsControl)
                || v.Contains('⟦') || v.Contains('⟧')))
                throw new TranslationException($"第 {number} 行请按「英文 = 中文」填写，每项 1 至 64 个字符。");
            if (!english.Add(values[0]) || !chinese.Add(values[1]))
                throw new TranslationException($"第 {number} 行与已有术语重复，请确认两个方向的译法唯一。");
            entries.Add((values[0], values[1]));
        }
        return new(entries.ToArray());
    }

    internal IEnumerable<(string Source, string Target)> Match(string body, TranslationDirection direction)
    {
        foreach (var term in entries)
        {
            var (source, target) = direction == TranslationDirection.ToEnglish
                ? (term.Chinese, term.English) : (term.English, term.Chinese);
            if (ContainsTerm(body, source)) yield return (source, target);
        }
    }

    private static bool ContainsTerm(string body, string term)
    {
        static bool Word(char c) => char.IsAsciiLetterOrDigit(c) || c == '_';
        for (int i = 0; (i = body.IndexOf(term, i, StringComparison.OrdinalIgnoreCase)) >= 0; i++)
        {
            int end = i + term.Length;
            if (i > 0 && Word(body[i - 1]) && Word(term[0])) continue;
            if (end < body.Length && Word(body[end]) && Word(term[^1])) continue;
            return true;
        }
        return false;
    }
}

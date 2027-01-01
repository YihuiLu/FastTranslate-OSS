using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace FastTranslate.Windows;

internal sealed class TranslationText
{
    // Mirror the Mac allowlist so ordinary bracketed text is still translated.
    // 与 Mac 的表情名称保持一致，普通方括号中的文字仍参与翻译。
    private static readonly HashSet<string> Labels = new("""
        微笑 撇嘴 色 发呆 得意 流泪 害羞 闭嘴 睡 大哭 尴尬 发怒 调皮 呲牙 龇牙 惊讶
        难过 囧 抓狂 吐 偷笑 愉快 可爱 白眼 傲慢 困 惊恐 流汗 憨笑 悠闲 大兵 奋斗
        咒骂 疑问 嘘 晕 衰 骷髅 敲打 再见 擦汗 抠鼻 鼓掌 糗大了 坏笑 左哼哼 右哼哼
        哼 哈欠 鄙视 委屈 快哭了 快哭 阴险 亲亲 可怜 菜刀 西瓜 啤酒 篮球 乒乓 咖啡
        饭 猪头 玫瑰 凋谢 嘴唇 爱心 心碎 蛋糕 闪电 炸弹 刀 足球 瓢虫 便便 月亮 太阳
        礼物 拥抱 强 弱 握手 胜利 抱拳 勾引 拳头 差劲 爱你 NO OK 合十
        捂脸 奸笑 机智 皱眉 耶 嘿哈 吃瓜 加油 汗 天啊 Emm 社会社会 旺柴
        好的 哇 打脸 翻白眼 666 让我看看 叹气 苦涩 裂开 破涕为笑 笑脸 生病
        脸红 恐惧 失望 无语 笑哭 破涕為笑
        福 红包 發 发抖 跳跳 转圈 磕头 回头 跳绳 右太极 左太极 激动 乱舞
        献吻 左推 右推 庆祝 烟花 爆竹
        """.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries), StringComparer.Ordinal);

    private static IEnumerable<(int Start, int End)> Emoji(string text)
    {
        for (int i = 0; i < text.Length;)
        {
            if (text[i] == '[')
            {
                int close = text.IndexOf(']', i, Math.Min(10, text.Length - i));
                if (close > i && Labels.Contains(text[(i + 1)..close]))
                {
                    yield return (i, close + 1);
                    i = close + 1;
                    continue;
                }
            }
            // Treat flags, families, modifiers and keycaps as whole text elements.
            // 旗帜、家庭、肤色修饰和键帽均按完整字素处理。
            int size = StringInfo.GetNextTextElementLength(text, i);
            if (IsEmoji(text.AsSpan(i, size))) yield return (i, i + size);
            i += size;
        }
    }

    private static bool IsEmoji(ReadOnlySpan<char> element)
    {
        if (element.Contains('\uFE0E')) return false;
        if (element.Contains('\uFE0F') || element.Contains('\u20E3')) return true;
        Rune.DecodeFromUtf16(element, out var first, out _);
        return first.Value is >= 0x1F000 and <= 0x1FAFF or >= 0x2600 and <= 0x27BF
            or 0x231A or 0x231B or 0x23F0 or 0x23F3 or 0x2B50 or 0x2B55;
    }

    private readonly string original;
    private readonly List<(int Start, string Text)> parts = [];
    private readonly string prefix = "⟦E";
    internal bool NeedsNetwork => parts.Count != 0;
    internal string[] Markers { get; }
    internal string Body { get; }

    internal TranslationText(string text)
    {
        original = text;
        int cursor = 0;
        foreach (var (start, end) in Emoji(text).Append((text.Length, text.Length)))
        {
            var fragment = text.AsSpan(cursor, start - cursor);
            var trimmed = fragment.Trim().ToString();
            if (trimmed.Length != 0 && trimmed.EnumerateRunes().Any(Rune.IsLetter))
                parts.Add((start - fragment.TrimStart().Length, trimmed));
            cursor = end;
        }

        while (text.Contains(prefix, StringComparison.Ordinal)) prefix += "X";
        Markers = new string[Math.Max(0, parts.Count - 1)];
        var body = new StringBuilder();
        for (int i = 0; i < parts.Count; i++)
        {
            if (i > 0)
            {
                Markers[i - 1] = $"{prefix}{i}⟧";
                body.Append('\n').Append(Markers[i - 1]).Append('\n');
            }
            body.Append(parts[i].Text);
        }
        Body = body.ToString();
    }

    internal TranslationDirection Direction()
    {
        string text = string.Join(" ", parts.Select(p => p.Text));
        text = Regex.Replace(text, @"(?:https?://|www\.)[^\s\u3400-\u9FFF]+|[a-z0-9.+_-]*@[a-z0-9._-]+",
                             " ", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant | RegexOptions.NonBacktracking);
        int han = text.EnumerateRunes().Count(c => c.Value is >= 0x3400 and <= 0x9FFF
            or >= 0xF900 and <= 0xFAFF or >= 0x20000 and <= 0x323AF);
        int words = Regex.Matches(text, @"[a-zA-Z0-9]+(?:[._'-][a-zA-Z0-9]+)*")
            .Count(m => m.Value.Any(char.IsAsciiLetter));
        return han > 0 && (words <= 1 || han >= words) ? TranslationDirection.ToEnglish : TranslationDirection.ToChinese;
    }

    private static string StripEmoji(string text)
    {
        StringBuilder? clean = null;
        int cursor = 0;
        foreach (var (start, end) in Emoji(text))
        {
            clean ??= new StringBuilder();
            clean.Append(text, cursor, start - cursor);
            cursor = end;
        }
        return clean == null ? text : clean.Append(text, cursor, text.Length - cursor).ToString();
    }

    internal string Restore(string response)
    {
        static TranslationException Mismatch() => new("表情位置或译文不完整，请分段翻译。");
        var result = new StringBuilder();
        int originalPosition = 0, cursor = 0;
        for (int i = 0; i < parts.Count; i++)
        {
            int stop = i < Markers.Length ? response.IndexOf(Markers[i], cursor, StringComparison.Ordinal) : response.Length;
            if (stop < 0) throw Mismatch();
            string translated = response[cursor..stop];
            if (translated.Contains(prefix, StringComparison.Ordinal)) throw Mismatch();
            translated = StripEmoji(translated).Trim();
            if (translated.Length == 0) throw Mismatch();
            var part = parts[i];
            result.Append(original, originalPosition, part.Start - originalPosition).Append(translated);
            originalPosition = part.Start + part.Text.Length;
            if (i < Markers.Length) cursor = stop + Markers[i].Length;
        }
        return result.Append(original, originalPosition, original.Length - originalPosition).ToString();
    }
}

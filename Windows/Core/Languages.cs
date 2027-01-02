using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;

namespace FastTranslate.Windows;

public sealed record Language(string Code, string Name, string Zh, string Asr, string Tier)
{
    public string Grade => Tier switch { "core" => "核心", "extended" => "扩展", _ => "实验" };
    public string Label => $"{Zh} · {Grade}";
    public bool Voice => !string.IsNullOrEmpty(Asr);
    public static IReadOnlyList<Language> All { get; } = ReadCatalog();
    public static IReadOnlyList<Language> Speech { get; } = All.Where(l => l.Voice).ToArray();
    private static readonly Dictionary<string, Language> Index = All.ToDictionary(l => l.Code);

    private static IReadOnlyList<Language> ReadCatalog()
    {
        using var stream = typeof(Language).Assembly.GetManifestResourceStream("FastTranslate.Languages.json")!;
        return Array.AsReadOnly(JsonSerializer.Deserialize<Language[]>(stream,
            new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.CamelCase })!);
    }

    public static Language? FromCode(string? code) => code != null ? Index.GetValueOrDefault(code) : null;

    public static Language? Recognized(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return null;
        string key = value.Trim().ToLowerInvariant().Split('-', '_')[0];
        return key switch
        {
            "mandarin" => FromCode("zh"),
            _ => Speech.FirstOrDefault(l => l.Asr == key) ?? FromCode(key) ??
                All.FirstOrDefault(l => string.Equals(l.Name, value, StringComparison.OrdinalIgnoreCase))
        };
    }
}

public sealed record LanguageRoute(Language? Source, Language Target)
{
    public string Label => (Source?.Zh ?? "自动识别") + " → " + Target.Zh;
    internal bool ChineseCode => Target.Code == "zh" && (Source == null || Source.Code == "en");
    internal bool EnglishChinese => ChineseCode || (Target.Code == "en" && (Source == null || Source.Code == "zh"));

    public static LanguageRoute Default(string text, TranslationDirection direction)
    {
        if (direction == TranslationDirection.Auto) direction = TranslationService.ResolveDirection(text);
        return new(null, Language.FromCode(direction == TranslationDirection.ToEnglish ? "en" : "zh")!);
    }
}

public enum InterpretationMode { Pair, OneWay, Multilingual }

public sealed record Interpretation(InterpretationMode Mode, Language First, Language Second)
{
    public string? FixedAsr => Mode == InterpretationMode.OneWay ? First.Asr : null;
    public string Label => Mode switch
    {
        InterpretationMode.Pair => $"{First.Zh} ↔ {Second.Zh}",
        InterpretationMode.Multilingual => $"自动识别 → {Second.Zh}",
        _ => $"{First.Zh} → {Second.Zh}"
    };

    public LanguageRoute? Resolve(string text, string? recognition)
    {
        var observed = Language.Recognized(recognition);
        if (Mode == InterpretationMode.OneWay) return new(First, Second);
        if (Mode == InterpretationMode.Multilingual) return new(observed, Second);
        if (observed != null)
        {
            if (observed == First) return new(First, Second);
            if (observed == Second) return new(Second, First);
            if (observed.Code == "yue" && (First.Code == "zh" || Second.Code == "zh"))
                return new(observed, First.Code == "zh" ? Second : First);
            if (observed.Code == "zh" && (First.Code == "yue" || Second.Code == "yue"))
                return First.Code == "yue" ? new(First, Second) : new(Second, First);
            return null;
        }
        if (!string.IsNullOrWhiteSpace(recognition) && !string.Equals(recognition, "auto", StringComparison.OrdinalIgnoreCase))
            return null;

        // Missing ASR metadata must not silently turn a third language into English.
        // 缺少识别端语种时，不能把第三种语言默认为英语。
        if ((First.Code, Second.Code) is ("zh", "en") or ("en", "zh"))
        {
            var target = LanguageRoute.Default(text, TranslationDirection.Auto).Target;
            return new(target == First ? Second : First, target);
        }
        bool first = HasScript(First.Code, text), second = HasScript(Second.Code, text);
        return first == second ? null : first ? new(First, Second) : new(Second, First);
    }

    private static bool HasScript(string code, string text) => code switch
    {
        "zh" or "yue" => text.Any(c => c is >= '\u3400' and <= '\u9fff') &&
            !text.Any(c => c is >= '\u3040' and <= '\u30ff'),
        "ja" => text.Any(c => c is >= '\u3040' and <= '\u30ff'),
        "ko" => text.Any(c => c is >= '\uac00' and <= '\ud7af'),
        "ru" or "uk" => text.Any(c => c is >= '\u0400' and <= '\u04ff'),
        "hi" => text.Any(c => c is >= '\u0900' and <= '\u097f'),
        "ar" => text.Any(c => c is >= '\u0600' and <= '\u06ff'),
        "th" => text.Any(c => c is >= '\u0e00' and <= '\u0e7f'),
        "en" or "de" or "fr" or "it" or "es" or "da" or "fi" or "tr" or "pt" or "id" or "is" or
            "vi" or "ms" or "pl" or "cs" or "sv" or "nb" or "tl" => text.Any(char.IsAsciiLetter),
        _ => false
    };
}

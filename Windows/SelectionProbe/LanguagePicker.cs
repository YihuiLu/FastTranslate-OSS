using Catalog = FastTranslate.Windows.Language;
using System.Windows.Controls;

namespace FastTranslate.Windows;

internal static class LanguagePicker
{
    private sealed record Choice(string Code, string Label)
    {
        public override string ToString() => Label;
    }

    internal static void Fill(ComboBox box, bool speech, string? automatic = null)
    {
        box.Items.Clear();
        box.SelectedValuePath = nameof(Choice.Code);
        box.DisplayMemberPath = nameof(Choice.Label);
        box.MaxDropDownHeight = 320;
        box.IsTextSearchEnabled = true;
        if (automatic != null) box.Items.Add(new Choice("", automatic));
        foreach (var language in speech ? Catalog.Speech : Catalog.All)
            box.Items.Add(new Choice(language.Code, language.Label));
        box.SelectedIndex = 0;
    }

    internal static Language? Value(ComboBox box) => Catalog.FromCode(box.SelectedValue as string);

    internal static void Swap(ComboBox from, ComboBox to)
    {
        var code = from.SelectedValue;
        from.SelectedValue = to.SelectedValue;
        to.SelectedValue = code;
    }
}

internal sealed partial class Probe
{
    private bool pairing;

    private void InitializeTextLanguages(ResidentSettings settings)
    {
        pairing = true;
        LanguagePicker.Fill(View.TextSource, false, "自动识别原文");
        LanguagePicker.Fill(View.Direction, false, "自动（中英互译）");
        View.TextSource.SelectedValue = settings.TextFrom;
        if (settings.TextTo.Length > 0) View.Direction.SelectedValue = settings.TextTo;
        else View.Direction.SelectedIndex = settings.Direction;
        pairing = false;
        View.TextSource.SelectionChanged += (_, _) => LanguagesChanged(true);
        View.Direction.SelectionChanged += (_, _) => LanguagesChanged(false);
        LanguagesChanged(false, initializing: true);
    }

    private void LanguagesChanged(bool sourceChanged, bool initializing = false)
    {
        if (pairing) return;
        pairing = true;
        try
        {
            var source = LanguagePicker.Value(View.TextSource);
            var target = LanguagePicker.Value(View.Direction);
            if (source != null && (target == null || source == target))
            {
                if (!sourceChanged) View.TextSource.SelectedIndex = 0;
                else View.Direction.SelectedValue = source.Code == "zh" ? "en" : "zh";
            }
        }
        finally { pairing = false; }
        View.Reverse.IsEnabled = LanguagePicker.Value(View.TextSource) != null ||
            LanguagePicker.Value(View.Direction)?.Code is null or "zh" or "en";
        if (initializing) return;
        CancelPreview();
        ResetTranslation();
        SavePreferences();
    }

    private void ReverseLanguages()
    {
        if (LanguagePicker.Value(View.TextSource) is null)
        {
            // Only the legacy pair can be reversed without guessing a detected foreign language.
            // 未指定原文时，只有原先的中英模式能无歧义地反转。
            var code = TextRoute(View.SourceText.Text).Target.Code;
            if (code is "zh" or "en") View.Direction.SelectedValue = code == "zh" ? "en" : "zh";
            return;
        }
        pairing = true;
        try { LanguagePicker.Swap(View.TextSource, View.Direction); }
        finally { pairing = false; }
        LanguagesChanged(false);
    }

    private LanguageRoute TextRoute(string text) =>
        LanguagePicker.Value(View.Direction) is { } to
            ? new(LanguagePicker.Value(View.TextSource), to)
            : LanguageRoute.Default(text, TranslationDirection.Auto);
}

internal partial class CaptionSurface
{
    private bool editingPair;
    private Interpretation Languages => new((InterpretationMode)Target.SelectedIndex,
        LanguagePicker.Value(FirstLanguage)!, LanguagePicker.Value(SecondLanguage)!);

    private void InitializeCaptionLanguages(ResidentSettings saved)
    {
        LanguagePicker.Fill(FirstLanguage, true);
        LanguagePicker.Fill(SecondLanguage, saved.CaptionDirection == 0);
        Target.SelectedIndex = saved.CaptionDirection;
        FirstLanguage.SelectedValue = saved.CaptionFrom.Length > 0
            ? saved.CaptionFrom : saved.CaptionDirection == 1 ? "en" : "zh";
        if (Catalog.FromCode(saved.CaptionTo) is { } target && (saved.CaptionDirection != 0 || target.Voice))
            SecondLanguage.SelectedValue = target.Code;
        else SecondLanguage.SelectedValue = saved.CaptionDirection == 1 ? "zh" : "en";
        if (saved.CaptionTo.Length == 0 && saved.CaptionDirection == 2)
            Target.SelectedIndex = (int)InterpretationMode.OneWay;
        Target.SelectionChanged += (_, _) => PairChanged(false);
        FirstLanguage.SelectionChanged += (_, _) => PairChanged(true);
        SecondLanguage.SelectionChanged += (_, _) => PairChanged(false);
        ReversePair.Click += (_, _) =>
        {
            editingPair = true;
            try { LanguagePicker.Swap(FirstLanguage, SecondLanguage); }
            finally { editingPair = false; }
            PairChanged(false);
        };
        PairChanged(false);
    }

    private void PairChanged(bool firstChanged)
    {
        if (editingPair) return;
        editingPair = true;
        try
        {
            bool multi = Languages.Mode == InterpretationMode.Multilingual;
            bool pair = Languages.Mode == InterpretationMode.Pair;
            if (SecondLanguage.Items.Count != (pair ? Catalog.Speech.Count : Catalog.All.Count))
            {
                var previous = Languages.Second;
                LanguagePicker.Fill(SecondLanguage, pair);
                if (!pair || previous.Voice) SecondLanguage.SelectedValue = previous.Code;
            }
            if (!multi && Languages.First == Languages.Second)
                (firstChanged ? SecondLanguage : FirstLanguage).SelectedValue = Languages.First.Code == "zh" ? "en" : "zh";
            FirstLanguage.Visibility = multi ? System.Windows.Visibility.Collapsed : System.Windows.Visibility.Visible;
            DetectedSource.Visibility = multi ? System.Windows.Visibility.Visible : System.Windows.Visibility.Collapsed;
            ReversePair.IsEnabled = !multi && Languages.Second.Voice;
            ReversePair.Content = Languages.Mode == InterpretationMode.Pair ? "⇄" : "→";
        }
        finally { editingPair = false; }
        RefreshLanguageHint();
        SavePreferences();
    }

    private void RefreshLanguageHint()
    {
        var pair = Languages;
        bool dialects = pair.Mode == InterpretationMode.Pair &&
            (pair.First.Code, pair.Second.Code) is ("zh", "yue") or ("yue", "zh");
        LanguageHint.Text = Local && dialects
            ? "本地 Whisper 无法可靠区分普通话和粤语。建议使用单向翻译或切换到线上识别。"
            : pair.Mode == InterpretationMode.Pair
                ? "双方轮流说话，自动切换翻译方向。支持 26 种语言，另列粤语。"
                : pair.Mode == InterpretationMode.OneWay
                    ? "固定发言语言，可译为 92 种文字。实验语种请核对原文。"
                    : "自动识别每段发言，统一译为选定的语言。可选 92 种文字。";
        LanguageHint.SetResourceReference(ForegroundProperty, Local && dialects ? "Warning" : "Muted");
    }
}

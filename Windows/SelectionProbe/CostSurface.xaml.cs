using System;
using System.Diagnostics;
using System.Globalization;
using System.Windows.Controls;

namespace FastTranslate.Windows;

internal partial class CostSurface : UserControl
{
    internal CostSurface()
    {
        InitializeComponent();
        Minutes.ValueChanged += (_, _) => SetDuration((int)Minutes.Value);
        Inputs.TextChanged += (_, _) => Refresh();
        Outputs.TextChanged += (_, _) => Refresh();
        Plan.SelectionChanged += (_, _) => Refresh();
        foreach (var button in new[] { Short, Half, Hour, Double, Long })
            button.Click += (_, _) => SetDuration(int.Parse((string)button.Content, CultureInfo.InvariantCulture));
        Reset.Click += (_, _) => { Plan.SelectedIndex = 0; SetDuration(60); };
        SpeechPrice.Click += (_, _) => Open("qwen3-asr-flash-realtime");
        TextPrice.Click += (_, _) => Open(Plan.SelectedIndex == 1 ? "qwen-mt-plus" : "qwen-mt-flash");
        Refresh();
    }

    private void Open(string slug)
    {
        try
        {
            Process.Start(new ProcessStartInfo("https://help.aliyun.com/zh/model-studio/" + slug) { UseShellExecute = true });
            PriceNote.Text = "";
        }
        catch (Exception) { PriceNote.Text = "无法打开浏览器，请查看百炼官网。"; }
    }

    private void SetDuration(int minutes)
    {
        if (Minutes.Value != minutes) { Minutes.Value = minutes; return; }
        Inputs.Text = Outputs.Text = (minutes * 200).ToString(CultureInfo.InvariantCulture);
        Refresh();
    }

    private void Refresh()
    {
        int minutes = (int)Minutes.Value;
        Duration.Text = $"{minutes} 分钟";
        var model = Plan.SelectedIndex == 1 ? TranslationModel.Plus : TranslationModel.Flash;
        static bool Count(string input, out int count) =>
            int.TryParse(input.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out count) && count <= 100_000_000;
        SpeechRate.Text = $"{minutes * 60} 秒 × ¥0.00033 / 秒";
        TextRate.Text = model == TranslationModel.Flash ? "输入 ¥0.70、输出 ¥1.95 / 百万 Token" : "输入 ¥1.80、输出 ¥5.40 / 百万 Token";
        if (!Count(Inputs.Text, out var input) || !Count(Outputs.Text, out var output))
        {
            Total.Text = "请填写 0 到 1 亿的整数";
            Speech.Text = Translation.Text = "—";
            return;
        }
        var cost = UsageEstimate.Beijing(minutes, input, output, model);
        Total.Text = FormattableString.Invariant($"约 ¥{cost.Total:F2}");
        Speech.Text = FormattableString.Invariant($"¥{cost.Speech:F4}");
        Translation.Text = FormattableString.Invariant($"¥{cost.Translation:F4}");
    }
}

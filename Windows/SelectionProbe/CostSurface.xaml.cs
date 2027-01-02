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
        Recognition.SelectionChanged += (_, _) => Refresh();
        Plan.SelectionChanged += (_, _) => Refresh();
        presets = [(Short, 10), (Half, 30), (Hour, 60), (Double, 120), (Long, 240)];
        foreach (var (button, minutes) in presets)
            button.Click += (_, _) => SetDuration(minutes);
        Reset.Click += (_, _) => { Recognition.SelectedIndex = initialRecognition; Plan.SelectedIndex = initialModel; SetDuration(60); };
        SpeechPrice.Click += (_, _) => Open("qwen3-asr-flash-realtime");
        TextPrice.Click += (_, _) => Open(Plan.SelectedIndex == 1 ? "qwen-mt-plus" : "qwen-mt-flash");
        Refresh();
    }

    private readonly (Button Button, int Minutes)[] presets;
    private int initialRecognition;
    private int initialModel;
    private bool referenceOnly;

    internal void FollowSession(bool local, int model, bool custom, bool transcribeOnly)
    {
        initialRecognition = transcribeOnly ? 2 : local ? 1 : 0;
        OtherModel.Visibility = custom ? System.Windows.Visibility.Visible : System.Windows.Visibility.Collapsed;
        initialModel = custom ? 2 : model == 1 ? 1 : 0;
        referenceOnly = custom;
        Scope.Text = transcribeOnly ? "当前仅在本机转写，无接口费。切换到其他方式可试算双语同传费用。" : custom
            ? "第三方翻译费另计，仅估算识别费。可切换到百炼模型试算，不改变当前设置。"
            : "按当前同传方案预填。可调整识别方式、时长和翻译模型，比较开销。估算不会改变设置或发出请求。";
        Recognition.SelectedIndex = initialRecognition;
        Plan.SelectedIndex = initialModel;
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
        foreach (var (button, value) in presets)
        {
            button.SetResourceReference(ForegroundProperty, value == minutes ? "Accent" : "Ink");
            button.SetResourceReference(BackgroundProperty, value == minutes ? "Hover" : "Track");
        }
        var model = Plan.SelectedIndex == 1 ? TranslationModel.Plus : TranslationModel.Flash;
        static bool Count(string input, out int count) =>
            int.TryParse(input.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out count) && count <= 100_000_000;
        bool only = Recognition.SelectedIndex == 2;
        bool other = Plan.SelectedIndex == 2;
        Plan.IsEnabled = !only;
        Inputs.IsEnabled = Outputs.IsEnabled = TextPrice.IsEnabled = !only && !other;
        if (only)
        {
            Summary.Text = "仅本地转写  ·  无接口费";
            Total.Text = "¥0.00";
            Speech.Text = Translation.Text = "¥0.0000";
            SpeechRate.Text = "声音留在本机";
            TextRate.Text = "不调用文字翻译";
            Comparison.Text = "若会后选择补译，服务商会另行计费。";
            return;
        }
        bool local = Recognition.SelectedIndex == 1;
        Summary.Text = referenceOnly ? "百炼示例  ·  非当前账单" : local ? "混合模式  ·  估算总价" : "全线上  ·  估算总价";
        SpeechRate.Text = local ? "本机处理，无语音接口费" : $"{minutes * 60} 秒 × ¥0.00033 / 秒";
        if (other)
        {
            decimal speech = UsageEstimate.Beijing(minutes, 0, 0, model, local).Speech;
            Summary.Text = "仅语音识别费  ·  译文另计";
            Total.Text = FormattableString.Invariant($"约 ¥{speech:F2}");
            Speech.Text = FormattableString.Invariant($"¥{speech:F4}");
            Translation.Text = "另计";
            TextRate.Text = "请向当前翻译服务商查询单价";
            Comparison.Text = local ? "本机识别免接口费。线上文字翻译仍按量付费。" : "开启本地识别后，语音接口费为零。";
            return;
        }
        TextRate.Text = model == TranslationModel.Flash ? "输入 ¥0.70、输出 ¥1.95 / 百万 Token" : "输入 ¥1.80、输出 ¥5.40 / 百万 Token";
        if (!Count(Inputs.Text, out var input) || !Count(Outputs.Text, out var output))
        {
            Total.Text = "请填写 0 到 1 亿的整数";
            Comparison.Text = "";
            Speech.Text = Translation.Text = "—";
            return;
        }
        var cloud = UsageEstimate.Beijing(minutes, input, output, model);
        var mixed = UsageEstimate.Beijing(minutes, input, output, model, localRecognition: true);
        var cost = local ? mixed : cloud;
        Comparison.Text = local ? FormattableString.Invariant($"相同用量，全线上约 ¥{cloud.Total:F2}")
            : FormattableString.Invariant($"改用本地识别，约 ¥{mixed.Total:F2}");
        Total.Text = FormattableString.Invariant($"约 ¥{cost.Total:F2}");
        Speech.Text = FormattableString.Invariant($"¥{cost.Speech:F4}");
        Translation.Text = FormattableString.Invariant($"¥{cost.Translation:F4}");
    }
}

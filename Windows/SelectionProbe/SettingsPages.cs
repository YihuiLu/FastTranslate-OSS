using System;
using System.Diagnostics;
using System.Linq;
using System.Text.Json;
using System.Windows.Data;
using System.Windows.Forms;
using UI = System.Windows.Controls;
using Wpf = System.Windows;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    private bool boundCaptionControls;
    private bool syncingTrigger;
    private int sampleIndex;

    private sealed record Trial(string Text, string Reference, TranslationDirection Target);
    private static readonly Lazy<Trial[]> samples = new(() =>
    {
        using var input = typeof(Probe).Assembly.GetManifestResourceStream("FastTranslate.Windows.TranslationCases.json")!;
        using var document = JsonDocument.Parse(input);
        return document.RootElement.GetProperty("text").EnumerateArray()
            .Where(row => row.GetProperty("smoke").GetBoolean())
            .Select(row => new Trial(row.GetProperty("source").GetString()!, row.GetProperty("reference").GetString()!,
                row.GetProperty("target").GetString() == "zh" ? TranslationDirection.ToChinese : TranslationDirection.ToEnglish))
            .ToArray();
    });

    private void InitializeSettingsPages()
    {
        View.SettingsText.Click += (_, _) => ShowTextPage();
        View.EstimateTab.Click += (_, _) => ShowCosts();
        View.ModelsTab.Click += (_, _) => ShowSettings(View.Models);
        View.ProfilesTab.Click += (_, _) => ShowSettings(View.Profiles);
        View.AudioTab.Click += (_, _) => ShowSettings(View.Audio);
        View.AudioSetup.Click += (_, _) => ShowCaptions();
        View.PlanTasks.Click += (_, _) => ShowSettings(View.Providers, View.TasksPane);
        View.PlanSetup.Click += (_, _) => ShowSettings(View.Providers, View.CustomFields);
        View.PlanCaptions.Click += (_, _) =>
        {
            if (View.LocalRecognition.IsChecked == true && !CurrentSpeech.Installed) ShowSettings(View.Models);
            else if (!LocalOnly && (useCustom ? currentAddress == null : !TranslationCredential.IsSaved)) ShowSettings(View.Providers);
            else if (View.LocalRecognition.IsChecked != true && !TranslationCredential.IsSaved) ShowSettings(View.Providers, View.BailianAccount);
            else ShowCaptions();
        };
        View.UseCloud.Click += (_, _) => UseCloudPlan();
        View.UseHybrid.Click += (_, _) => UseHybridPlan();
        View.EnableHybrid.Click += (_, _) => UseHybridPlan();
        View.BailianTab.Click += (_, _) => ChoosePane(View.BailianAccount);
        View.OtherTab.Click += (_, _) => ChoosePane(View.CustomFields);
        View.VoiceTab.Click += (_, _) => ChoosePane(View.VoicePane);
        View.TasksTab.Click += (_, _) => ChoosePane(View.TasksPane);
        View.TestVoiceLink.Click += (_, _) => ChoosePane(View.VoicePane);
        View.VoiceModels.Click += (_, _) => ShowSettings(View.Models);
        View.VoiceBailian.Click += (_, _) => ChoosePane(View.BailianAccount);
        View.TaskVoice.Click += (_, _) => ShowSettings();
        View.SwitchService.Click += (_, _) => ChoosePane(null);
        View.CompareSetup.Click += (_, _) => ShowSettings(View.Providers);
        View.PrevSample.Click += (_, _) => { if (!comparing && sampleIndex > 0) { sampleIndex--; DescribeComparison(); } };
        View.NextSample.Click += (_, _) => { if (!comparing && sampleIndex + 1 < samples.Value.Length) { sampleIndex++; DescribeComparison(); } };
        View.EditTrigger.SelectionChanged += (_, _) =>
        {
            if (syncingTrigger || SelectionPaused || View.EditTrigger.SelectedIndex < 0) return;
            var choices = new[] { View.ManualMode, View.ToolbarMode, View.AutoMode };
            choices[View.EditTrigger.SelectedIndex].IsChecked = true;
            RefreshTrigger();
        };
        View.SourceLink.Click += (_, _) => ProjectLink("");
        View.ReleaseLink.Click += (_, _) => ProjectLink("/releases");
        View.ReportLink.Click += (_, _) => ProjectLink("/issues/new/choose");
    }

    private void RefreshTrigger()
    {
        syncingTrigger = true;
        try
        {
            View.EditTrigger.SelectedIndex = mode;
            View.EditTrigger.IsEnabled = !SelectionPaused;
            View.TriggerSummary.Text = SelectionPaused ? "划词已暂停。在托盘菜单中恢复后可继续调整。" : mode switch
            {
                1 => "选中文字后显示翻译、总结、解释、复制和朗读。点击翻译后在原地显示译文。",
                2 => $"读取选区后自动翻译。原文可能发送至 {Destination}，请避开敏感内容。",
                _ => "拖选时不显示工具条，可使用开启的快捷键或手动输入。"
            };
        }
        finally { syncingTrigger = false; }
    }

    private void ProjectLink(string path)
    {
        try
        {
            Process.Start(new ProcessStartInfo("https://github.com/YihuiLu/FastTranslate-OSS" + path) { UseShellExecute = true });
            View.LinkStatus.Text = "";
        }
        catch (Exception) { View.LinkStatus.Text = "无法打开浏览器，请访问 GitHub 的 FastTranslate-OSS 项目。"; }
    }

    private void ChoosePane(Wpf.FrameworkElement? requested)
    {
        var pane = requested ?? (useCustom ? View.CustomFields : View.BailianAccount);
        bool text = pane == View.CustomFields;
        bool account = pane == View.BailianAccount;
        View.CustomKey.Clear();
        View.KeyPane.Visibility = VisibleIf(text || account);
        View.TasksPane.Visibility = VisibleIf(pane == View.TasksPane);
        View.VoicePane.Visibility = VisibleIf(pane == View.VoicePane);
        if (text || account)
        {
            var index = account ? 0 : useCustom ? activeProvider : 2;
            if (View.Provider.SelectedIndex == index) LoadEditor();
            else View.Provider.SelectedIndex = index;
        }
        if (pane == View.TasksPane) BindCaptionControls();
        foreach (var (button, current) in new[]
        {
            (View.BailianTab, account), (View.OtherTab, text), (View.VoiceTab, pane == View.VoicePane), (View.TasksTab, pane == View.TasksPane)
        })
        {
            HighlightTab(button, current);
            if (current) button.SetResourceReference(UI.Control.BackgroundProperty, "Panel");
        }
        View.SettingsScroll.ScrollToTop();
    }

    // Bind the same caption controls without starting a session or persisting values on navigation.
    // 绑定同传页的真实控件，浏览设置时不开始收音，也不写入偏好。
    private CaptionSurface BindCaptionControls()
    {
        var live = EnsureCaptions();
        if (boundCaptionControls) return live;
        static void Pair(UI.Control left, UI.Control right, Wpf.DependencyProperty property) =>
            left.SetBinding(property, new System.Windows.Data.Binding(property.Name) { Source = right, Mode = BindingMode.TwoWay });
        View.AudioIdle.ItemsSource = live.Idle.Items.Cast<UI.ComboBoxItem>().Select(item => item.Content).ToArray();
        Pair(View.AudioIdle, live.Idle, UI.ComboBox.SelectedIndexProperty);
        Pair(View.SpeechEngine, live.Engine, UI.ComboBox.SelectedIndexProperty);
        Pair(View.AudioDrafts, live.Drafts, UI.CheckBox.IsCheckedProperty);
        Pair(View.AudioSave, live.Archive, UI.CheckBox.IsCheckedProperty);
        Pair(View.OnlyText, live.OfflineOnly, UI.CheckBox.IsCheckedProperty);
        live.OfflineOnly.Checked += (_, _) => ShowServiceState();
        live.OfflineOnly.Unchecked += (_, _) => ShowServiceState();
        live.SpeechModel.SelectionChanged += (_, _) => RefreshModelCard();
        live.DeleteModel.IsVisibleChanged += (_, _) => RefreshModelCard();
        boundCaptionControls = true;
        return live;
    }

    private LocalSpeechModel CurrentSpeech => captions?.SpeechModel.SelectedItem as LocalSpeechModel
        ?? LocalSpeechModel.Models[originalPreferences.SpeechModel];

    private void RefreshModelCard()
    {
        long total = LocalSpeechModel.Models.Where(item => item.Installed).Sum(item => item.Bytes);
        View.DiskUsage.Text = $"已安装 {Math.Ceiling(total / 1048576d)} MiB";
        View.LocalSummary.Text = $"Whisper {CurrentSpeech.Name}   ·   " + (CurrentSpeech.Installed ? "已安装" : "未下载");
        View.EnableHybrid.IsEnabled = CurrentSpeech.Installed && captions?.Running != true && testing == null
            && (View.LocalRecognition.IsChecked != true || LocalOnly);
        View.EnableHybrid.Content = View.LocalRecognition.IsChecked == true && !LocalOnly ? "已选择混合模式" : "启用混合模式";
    }

    private static Wpf.Visibility VisibleIf(bool value) => value ? Wpf.Visibility.Visible : Wpf.Visibility.Collapsed;

    private void UseHybridPlan()
    {
        if (captions?.Running == true || testing != null) return;
        if (LocalOnly && MessageBox.Show(this, $"切换到混合模式后，下一场同传的文字会发给 {Destination} 翻译。是否继续？",
            "启用线上文字翻译", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        var live = BindCaptionControls();
        live.OfflineOnly.IsChecked = false;
        View.LocalRecognition.IsChecked = true;
        if (!CurrentSpeech.Installed) ShowSettings(View.Models);
        else ShowServiceState();
    }

    private void UseCloudPlan()
    {
        if (captions?.Running == true || testing != null) return;
        var warning = useCustom && mode == 2 ? "自动翻译将恢复为工具条模式。" : "";
        if (MessageBox.Show(this, "切换后，下一场同传的音频会发给百炼北京区，文字翻译改用百炼 Qwen-MT Flash。" +
            warning + "是否继续？", "使用百炼云端", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
            MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        var live = BindCaptionControls();
        if (useCustom && mode == 2) View.ToolbarMode.IsChecked = true;
        View.Model.SelectedIndex = live.Engine.SelectedIndex = 0;
        View.LocalRecognition.IsChecked = false;
        ActivateService(0, null);
        if (!TranslationCredential.IsSaved) ShowSettings(View.Providers, View.BailianAccount);
    }

    private void RefreshPlan(bool configured, bool locked)
    {
        bool local = View.LocalRecognition.IsChecked == true;
        bool only = LocalOnly;
        bool flash = (captions?.Engine.SelectedIndex ?? originalPreferences.CaptionModel) != 1;
        bool cloud = !local && !useCustom && flash && Model == TranslationModel.Flash;
        bool hybrid = local && !only;
        bool missing = useCustom ? currentAddress == null : !configured;
        string textModel = useCustom ? currentModel : flash ? "百炼 Qwen-MT Flash" : "百炼 Qwen-MT Plus";
        View.SchemeTitle.Text = only ? "当前方案  ·  仅本地转写" : "当前方案";
        View.PlanSpeech.Text = local ? "Whisper " + CurrentSpeech.Name : "Qwen3-ASR Flash Realtime";
        View.PlanText.Text = only ? "关闭翻译" : textModel.Length == 0 ? "待配置" : textModel;
        View.PlanText.ToolTip = View.PlanText.Text;
        View.SchemeInfo.Text = only ? "只在本机生成原文，音频和文字都不上传。" :
            (local ? "声音留在本机" : "音频发送到百炼北京区") + "，文字发送给 " + Destination + "。";
        View.PlanCaptions.Content = local && !CurrentSpeech.Installed ? "下载本地模型"
            : !only && missing && useCustom ? "配置文本接口" : !only && !configured && (!local || !useCustom) ? "配置百炼密钥" : "打开 AI 同传";
        View.PlanGuide.Text = locked ? "请在同传或测试结束后再切换方案。" : "";
        View.LocalRecognition.IsEnabled = !locked;
        View.OnlyText.IsEnabled = local && !locked;
        View.AudioCard.IsEnabled = !locked;
        View.AudioDrafts.IsEnabled = !only;
        View.SpeechEngine.IsEnabled = !locked && !only;
        View.TextEngine.IsEnabled = !locked;
        View.TextEngine.Visibility = View.SpeechEngine.Visibility = VisibleIf(!useCustom);
        View.TaskText.Text = "文本与划词翻译" + (useCustom ? "   ·   " + currentModel : "");
        View.TaskLive.Text = "同传翻译" + (only ? "   ·   仅本地转写" : useCustom ? "   ·   " + currentModel : "");
        View.TasksHeader.Text = Destination;
        View.TaskSummary.Text = "总结与解释   ·   " + (useCustom ? currentModel : "百炼 Qwen Plus");
        View.TaskRecognition.Text = "语音识别   ·   " + View.PlanSpeech.Text;
        if (View.Models.Visibility == Wpf.Visibility.Visible) RefreshModelCard();
        void Card(UI.Border card, UI.Button button, bool selected, string action)
        {
            card.SetResourceReference(UI.Border.BorderBrushProperty, selected ? "Accent" : "Line");
            button.Content = selected ? "✓  当前使用" : action;
            button.IsEnabled = !locked && !selected;
            button.SetResourceReference(UI.Control.ForegroundProperty, selected ? "Accent" : "Ink");
            button.SetResourceReference(UI.Control.BackgroundProperty, selected ? "Panel" : "Track");
        }
        Card(View.CloudCard, View.UseCloud, cloud, "使用百炼云端");
        Card(View.HybridCard, View.UseHybrid, hybrid, "切换到本地识别");
        View.CustomCard.SetResourceReference(UI.Border.BorderBrushProperty, !cloud && !hybrid && !only ? "Accent" : "Line");
    }
}

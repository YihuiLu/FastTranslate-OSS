using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using System.Windows.Forms;
using UI = System.Windows.Controls;
using Wpf = System.Windows;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    private int activeProvider;
    private CompatibleCredential[] stores = [];
    private CompatibleCredential customFile => stores[activeProvider];
    private CompatibleCredential editor => stores[Math.Max(0, View.Provider.SelectedIndex)];
    private bool comparing;
    private bool useCustom;
    private Uri? currentAddress;
    private string currentModel = "";
    private CancellationTokenSource? testing;
    private int example;
    private readonly CostSurface costs = new();

    private bool LocalOnly => View.LocalRecognition.IsChecked == true &&
        (captions?.OfflineOnly.IsChecked ?? originalPreferences.TranscribeOnly);

    private string Destination => useCustom ? currentAddress?.Authority ?? "未配置的兼容接口" : "百炼（北京）";

    private CompatibleProfile? SelectedProfile()
    {
        if (!useCustom) return null;
        var profile = customFile.Read();
        if (profile.Endpoint != currentAddress || profile.Model != currentModel)
            throw new TranslationException("兼容接口配置已变更，请重新确认。");
        return profile;
    }

    private void InitializeServices(bool resident, string? settingsPath)
    {
        string folder = settingsPath != null ? Path.GetDirectoryName(Path.GetFullPath(settingsPath))!
            : Path.GetDirectoryName(TranslationCredential.StoragePath)!;
        var generic = new CompatibleCredential(Path.Combine(folder, "compatible.dpapi"));
        stores = [generic, generic, new(Path.Combine(folder, "deepseek.dpapi")), new(Path.Combine(folder, "siliconflow.dpapi"))];
        activeProvider = originalPreferences.TextProvider;
        View.LocalRecognition.IsChecked = originalPreferences.LocalRecognition;
        void SwitchPlan(object sender, Wpf.RoutedEventArgs args)
        {
            SavePreferences();
            ShowServiceState();
        }
        View.LocalRecognition.Checked += SwitchPlan;
        View.LocalRecognition.Unchecked += SwitchPlan;
        InitializeSettingsPages();
        View.PlanCost.Click += (_, _) => ShowCosts();
        View.ProvidersTab.Click += (_, _) => ShowSettings(View.Providers);
        View.CompareTab.Click += (_, _) => ShowSettings(View.Compare);
        View.OpenGuide.Click += (_, _) => OpenGuide();
        View.RunCompare.Click += async (_, _) => await CompareModels();
        View.CancelCompare.Click += (_, _) => testing?.Cancel();
        if (settingsPath != null) history = new(Path.Combine(folder, "CaptionRecords"));
        useCustom = originalPreferences.UseCompatible;
        View.Costs.Content = costs;
        View.OpenText.Click += (_, _) => ShowTextPage();
        View.OpenHistory.Click += (_, _) => ShowCaptionHistory();
        View.OpenSettings.Click += (_, _) => ShowSettings();
        View.OpenCost.Click += (_, _) => ShowCosts();
        View.ResumeSession.Click += (_, _) => ShowCaptions();
        View.StopSession.Click += (_, _) => captions?.Stop();
        View.SelectionOptions.Click += (_, _) => ShowSettings(View.SelectionPrefs);
        View.ServicesTab.Click += (_, _) => ShowSettings();
        View.SelectionTab.Click += (_, _) => ShowSettings(View.SelectionPrefs);
        View.AppearanceTab.Click += (_, _) => ShowSettings(View.Appearance);
        View.AboutTab.Click += (_, _) => ShowSettings(View.About);
        View.ShowWelcome.Click += (_, _) => Welcome();
        View.Connect.Click += (_, _) => ShowSettings();
        View.Demo.Click += (_, _) => ShowExample();
        View.Provider.SelectionChanged += (_, _) => LoadEditor();
        View.ManageBailian.Click += (_, _) =>
        {
            if (captions?.Running == true) return;
            Configure();
            ShowServiceState();
            ResetChecks();
            captions?.RefreshProvider();
        };
        View.ApplyService.Click += (_, _) => ApplyService();
        View.RemoveService.Click += (_, _) => RemoveService();
        View.CheckText.Click += async (_, _) => await TestService(false);
        View.CheckSpeech.Click += async (_, _) => await TestService(true);
        View.CheckDevices.Click += (_, _) => CheckDevices();
        View.Reverse.Click += (_, _) =>
        {
            var target = ResolvedDirection();
            View.Direction.SelectedIndex = target == TranslationDirection.ToChinese ? 2 : 1;
        };
        View.SpeakResult.Click += (_, _) =>
        {
            if (!speakText(View.ResultText.Text)) ShowMessage("朗读已停止或系统语音不可用。");
        };
        View.Model.SelectionChanged += (_, _) => { ResetChecks(); ShowServiceState(); };
        View.Address.TextChanged += (_, _) => { View.CustomKey.Clear(); RefreshTextTest(); };
        View.ApiModel.TextChanged += (_, _) => RefreshTextTest();
        View.CustomKey.PasswordChanged += (_, _) => RefreshTextTest();
        LoadProfile();
        ShowServiceState();
        InitializeHistory();
        Navigate(View.Viewport, View.OpenText, "文本翻译");
        if (resident && settingsPath == null && View.SourceText.Text.Length == 0 && !useCustom && !TranslationCredential.IsSaved &&
            (residentPath == null || !File.Exists(residentPath))) Welcome();
    }

    private TranslationDirection ResolvedDirection() => Direction == TranslationDirection.Auto
        ? (string.IsNullOrWhiteSpace(View.SourceText.Text) ? TranslationDirection.ToChinese
            : TranslationService.ResolveDirection(View.SourceText.Text)) : Direction;

    private void LoadProfile()
    {
        currentAddress = null;
        currentModel = "";
        if (!useCustom || !customFile.IsSaved) return;
        try
        {
            var profile = customFile.Read();
            currentAddress = profile.Endpoint;
            currentModel = profile.Model;
        }
        catch (TranslationException e) { View.ServiceStatus.Text = e.Message; }
    }

    private void ResetChecks()
    {
        testing?.Cancel();
        View.TextTest.SetResourceReference(UI.TextBlock.ForegroundProperty, "Muted");
        View.SpeechTest.SetResourceReference(UI.TextBlock.ForegroundProperty, "Muted");
        View.TextTest.Text = View.SpeechTest.Text = "未检测";
    }

    private void LoadEditor()
    {
        View.CustomKey.Clear();
        int index = View.Provider.SelectedIndex;
        View.Address.IsReadOnly = index >= 2;
        View.Address.Text = index switch { 2 => CompatibleProfile.DeepSeek, 3 => CompatibleProfile.SiliconFlow, _ => "" };
        View.ApiModel.Text = index switch { 2 => CompatibleProfile.DeepSeekModel, 3 => CompatibleProfile.SiliconFlowModel, _ => "" };
        ToggleFields();
        if (index <= 0 || !editor.IsSaved) return;
        try
        {
            var saved = editor.Read();
            if (index >= 2 && saved.Endpoint.AbsoluteUri != View.Address.Text)
                throw new TranslationException("已保存的服务地址不符，请重新配置。");
            View.Address.Text = saved.Endpoint.AbsoluteUri;
            View.ApiModel.Text = saved.Model;
        }
        catch (TranslationException e) { View.ServiceStatus.Text = e.Message; }
    }

    private void OpenGuide()
    {
        string url = View.Provider.SelectedIndex switch
        {
            2 => "https://platform.deepseek.com/api_keys",
            3 => "https://cloud.siliconflow.cn/account/ak",
            _ => "https://help.aliyun.com/zh/model-studio/get-api-key"
        };
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch (Exception) { View.ServiceStatus.Text = "无法打开浏览器，请前往服务商官网。"; }
    }

    private void DescribeComparison()
    {
        if (comparing) return;
        var item = samples.Value[sampleIndex];
        View.CompareSource.Text = item.Text;
        View.SampleReference.Text = "参考译文   ·   " + item.Reference;
        View.SampleCount.Text = $"{sampleIndex + 1} / {samples.Value.Length}";
        View.CompareInfo.Text = "点击后仅发送当前例句，分别请求百炼 Flash 和 " +
            (useCustom ? $"{Destination} 的 {currentModel}" : "百炼 Plus") +
            "，可能产生少量费用。需先配置百炼密钥。";
        View.ResultA.Text = "Qwen-MT Flash";
        View.ResultB.Text = useCustom ? currentModel : "Qwen-MT Plus";
        RefreshSampleNavigation();
    }

    private void RefreshSampleNavigation()
    {
        bool canBrowse = !comparing && View.Compare.Visibility == Wpf.Visibility.Visible;
        View.PrevSample.IsEnabled = canBrowse && sampleIndex > 0;
        View.NextSample.IsEnabled = canBrowse && sampleIndex + 1 < samples.Value.Length;
    }

    private async Task CompareModels()
    {
        if (testing != null || captions?.Running == true) return;
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(42));
        comparing = true;
        testing = deadline;
        ShowServiceState();
        string sample = View.CompareSource.Text;
        async Task Run(UI.TextBlock target, string name, TranslationModel model, bool custom)
        {
            target.Text = name + "  ·  正在试译…";
            var timer = Stopwatch.StartNew();
            try
            {
                deadline.Token.ThrowIfCancellationRequested();
                var result = await TranslationService.TranslateAsync(sample, custom ? "" : TranslationCredential.Read(),
                    model, samples.Value[sampleIndex].Target, deadline.Token, custom ? SelectedProfile() : null);
                target.Text = $"{name}  ·  {timer.ElapsedMilliseconds} ms\n{result}";
            }
            catch (OperationCanceledException) { target.Text = name + "  ·  已取消或超时"; }
            catch (TranslationException error) { target.Text = name + "  ·  " + error.Message; }
            catch (Exception) { target.Text = name + "  ·  请求失败，请检查网络。"; }
        }
        try
        {
            await Task.WhenAll(Run(View.ResultA, "Qwen-MT Flash", TranslationModel.Flash, false),
                Run(View.ResultB, useCustom ? currentModel : "Qwen-MT Plus", TranslationModel.Plus, useCustom));
        }
        finally
        {
            comparing = false;
            testing = null;
            if (!IsDisposed && !Disposing) ShowServiceState();
        }
    }

    private void ToggleFields()
    {
        int provider = View.Provider.SelectedIndex;
        bool custom = provider > 0;
        View.CustomFields.Visibility = View.RemoveService.Visibility = View.Provider.Visibility = VisibleIf(custom);
        View.BailianTitle.Visibility = View.BailianAccount.Visibility = VisibleIf(!custom);
        View.ApplyService.Visibility = VisibleIf(custom || useCustom);
        View.ApplyService.Content = custom ? "保存并使用" : "切回百炼";
        View.TestTitle.Text = custom ? "检查连接" : "3   检查连接";
        View.OpenGuide.Visibility = provider == 1 ? Wpf.Visibility.Collapsed : Wpf.Visibility.Visible;
        View.OpenGuide.Content = provider switch { 2 => "获取 DeepSeek 密钥 ↗", 3 => "前往硅基流动 ↗", _ => "百炼密钥获取指南 ↗" };
        View.AddressHint.Text = provider == 1 ? "例如 https://api.example.com/v1/chat/completions" : "官方地址固定。自定义地址请选择兼容 API。";
        View.ServiceHint.Text = custom
            ? "填写该服务的密钥，保存后再检测。划词、总结、解释和同传文字将发给它。线上识别仍需百炼密钥。"
            : "首次使用推荐北京地域。同一把密钥可用于线上识别、翻译和对话，费用由百炼直接收取。";
        View.CustomHint.Text = editor.IsSaved
            ? "地址不变时可留空沿用该地址的专用密钥。更换地址后必须重新填写。"
            : "请填写专用密钥。不会自动使用你的百炼密钥。";
        ShowServiceState();
    }

    private void ShowServiceState()
    {
        bool configured = TranslationCredential.IsSaved;
        bool locked = captions?.Running == true || testing != null;
        RefreshTextTest();
        View.ServiceStatus.Text = "当前文本服务  ·  " + Destination;
        View.KeyStatus.Text = configured ? "已配置百炼密钥  ·  当前 Windows 用户加密保管" : "尚未配置百炼密钥";
        View.ManageBailian.Content = configured ? "管理百炼密钥" : "配置百炼密钥";
        View.ManageBailian.IsEnabled = View.ApplyService.IsEnabled = !locked;
        RefreshPlan(configured, locked);
        RefreshSampleNavigation();
        View.RunCompare.IsEnabled = !locked;
        View.CancelCompare.IsEnabled = comparing;
        View.RemoveService.IsEnabled = !locked && editor.IsSaved;
        View.CheckSpeech.IsEnabled = !locked;
        View.Provider.IsEnabled = View.CustomFields.IsEnabled = !locked;
        View.Model.Visibility = useCustom ? Wpf.Visibility.Collapsed : Wpf.Visibility.Visible;
        View.CustomLabel.Text = useCustom ? $"{Destination}   ·   {currentModel}" : "";
        View.CustomLabel.ToolTip = View.CustomLabel.Text;
        if (captions?.Running == true) View.ServiceStatus.Text += "，请结束同传后调整。";
    }

    private void RefreshTextTest()
    {
        using var pendingKey = useCustom ? View.CustomKey.SecurePassword : null;
        bool active = View.Provider.SelectedIndex == activeProvider &&
            (!useCustom || (currentAddress != null && View.Address.Text.Trim() == currentAddress.AbsoluteUri
                && View.ApiModel.Text.Trim() == currentModel && pendingKey?.Length == 0));
        var model = Model == TranslationModel.Flash ? "Qwen-MT Flash" : "Qwen-MT Plus";
        View.TextService.Text = active ? "文本翻译  ·  " + (useCustom ? currentModel : model) :
            View.Provider.SelectedIndex == 0 ? "切回百炼后可检测" : "保存并使用此配置后可检测";
        View.CheckText.IsEnabled = active && captions?.Running != true && testing == null;
        View.TextTest.Visibility = VisibleIf(active);
    }

    private void CheckDevices()
    {
        try
        {
            using var audio = new NAudio.CoreAudioApi.MMDeviceEnumerator();
            int Count(NAudio.CoreAudioApi.DataFlow flow) =>
                audio.EnumerateAudioEndPoints(flow, NAudio.CoreAudioApi.DeviceState.Active).Count;
            View.AudioTest.Text = $"麦克风 {Count(NAudio.CoreAudioApi.DataFlow.Capture)} 个   ·   播放设备 {Count(NAudio.CoreAudioApi.DataFlow.Render)} 个";
        }
        catch (Exception) { View.AudioTest.Text = "设备检测失败，请检查系统音频。"; }
    }

    private async Task TestService(bool speech)
    {
        if (testing != null || captions?.Running == true || (!speech && !View.CheckText.IsEnabled)) return;
        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(22));
        testing = deadline;
        ShowServiceState();
        var result = speech ? View.SpeechTest : View.TextTest;
        result.SetResourceReference(UI.TextBlock.ForegroundProperty, "Muted");
        result.Text = "正在检测…";
        try
        {
            if (speech)
            {
                await using var connection = new CaptionStream();
                var frames = Channel.CreateBounded<byte[]>(1);
                bool ready = false;
                await connection.RunAsync(TranslationCredential.Read(), frames.Reader, () =>
                {
                    ready = true;
                    frames.Writer.TryComplete();
                }, (_, _) => { }, deadline.Token);
                result.Text = ready ? "连接通过  ·  未收音" : "未收到识别服务确认";
            }
            else
            {
                var profile = SelectedProfile();
                var sample = await TranslationService.TranslateAsync("Battery level 85%.",
                    profile == null ? TranslationCredential.Read() : "", Model, TranslationDirection.ToChinese,
                    deadline.Token, profile);
                result.Text = sample.Contains("85", StringComparison.Ordinal)
                    ? "翻译请求通过  ·  样例数字已保留" : "接口有响应，但样例数字未保留。";
            }
        }
        catch (OperationCanceledException) { result.Text = "检测已取消或超时"; }
        catch (TranslationException e) { result.Text = e.Message; }
        catch (Exception) { result.Text = "检测失败，请检查接口与网络。"; }
        finally
        {
            testing = null;
            if (!IsDisposed && !Disposing)
            {
                result.SetResourceReference(UI.TextBlock.ForegroundProperty, result.Text.Contains("通过") ? "Success" : "Warning");
                ShowServiceState();
            }
        }
    }

    private void ApplyService()
    {
        if (captions?.Running == true || testing != null) return;
        try
        {
            int selected = View.Provider.SelectedIndex;
            bool custom = selected > 0;
            var profile = custom ? editor.Prepare(View.Address.Text, View.ApiModel.Text, View.CustomKey.Password) : null;
            string receiver = profile?.Authority ?? "dashscope.aliyuncs.com";
            if (custom || useCustom)
            {
                string warning = mode == 2 ? "当前已开启自动翻译。切换后将恢复为工具条模式，需重新开启自动翻译。" : "";
                if (MessageBox.Show(this,
                    $"将文本翻译、划词、总结、解释和同传文字发送至 {receiver}，费用由所选服务商收取。语音识别方式保持不变。{warning}确认使用？",
                    "确认文本服务", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                    MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
                if (mode == 2) View.ToolbarMode.IsChecked = true;
            }
            ActivateService(selected, profile);
        }
        catch (TranslationException e) { View.ServiceStatus.Text = e.Message; }
        finally { View.CustomKey.Clear(); }
    }

    private void ActivateService(int selected, CompatibleProfile? profile)
    {
        CancelPreview();
        StopTranslation();
        if (profile != null) editor.Save(profile);
        activeProvider = selected;
        useCustom = selected != 0;
        LoadProfile();
        bool saved = Persist();
        ResetChecks();
        ToggleFields();
        ResetTranslation();
        captions?.RefreshProvider();
        View.ServiceStatus.Text = saved ? "已应用  ·  " + Destination : "已切换，但偏好写入失败。重启后请核对服务。";
        if (!saved) View.PlanGuide.Text = View.ServiceStatus.Text;
    }

    private void RemoveService()
    {
        if (captions?.Running == true || testing != null) return;
        if (activeProvider == View.Provider.SelectedIndex) { View.ServiceStatus.Text = "请先切换到另一服务并保存，再移除该配置。"; return; }
        if (MessageBox.Show(this, "从这台电脑移除兼容接口地址、模型和专用密钥？", "移除兼容接口",
            MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        try
        {
            editor.Remove();
            LoadEditor();
        }
        catch (TranslationException e) { View.ServiceStatus.Text = e.Message; }
    }
}

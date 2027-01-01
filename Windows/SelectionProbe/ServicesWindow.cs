using System;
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
    private CompatibleCredential customFile = null!;
    private bool useCustom;
    private Uri? currentAddress;
    private string currentModel = "";
    private CancellationTokenSource? testing;
    private int example;
    private readonly CostSurface costs = new();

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
        customFile = new(Path.Combine(folder, "compatible.dpapi"));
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
        View.EditTrigger.Click += (_, _) => { ShowTextPage(); View.ToolbarMode.Focus(); };
        View.ServicesTab.Click += (_, _) => ShowSettings();
        View.SelectionTab.Click += (_, _) => ShowSettings(View.SelectionPrefs);
        View.AppearanceTab.Click += (_, _) => ShowSettings(View.Appearance);
        View.AboutTab.Click += (_, _) => ShowSettings(View.About);
        View.ShowWelcome.Click += (_, _) => Welcome();
        View.Connect.Click += (_, _) => ShowSettings();
        View.Demo.Click += (_, _) => ShowExample();
        View.Provider.SelectionChanged += (_, _) =>
        {
            View.CustomKey.Clear();
            ToggleFields();
        };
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
        View.Address.TextChanged += (_, _) => View.CustomKey.Clear();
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
        if (!customFile.IsSaved) return;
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

    private void ToggleFields()
    {
        bool custom = View.Provider.SelectedIndex == 1;
        View.CustomFields.Visibility = View.RemoveService.Visibility = custom ? Wpf.Visibility.Visible : Wpf.Visibility.Collapsed;
        View.ServiceHint.Text = custom
            ? "兼容接口接收文本、划词、总结、解释和同传文字。语音仍使用百炼，需单独配置百炼密钥。"
            : "北京区按量结算。使用自己的百炼账户，FastTranslate 不加价。";
        View.CustomHint.Text = currentAddress != null
            ? "地址不变时可留空沿用该地址的专用密钥。更换地址后必须重新填写。"
            : "请填写专用密钥。不会自动使用你的百炼密钥。";
        ShowServiceState();
    }

    private void ShowServiceState()
    {
        bool configured = TranslationCredential.IsSaved;
        bool locked = captions?.Running == true || testing != null;
        var model = Model == TranslationModel.Flash ? "Qwen-MT Flash" : "Qwen-MT Plus";
        View.TextService.Text = "文本翻译  ·  " + (useCustom ? currentModel : model);
        View.ServiceStatus.Text = "当前文本服务  ·  " + Destination;
        View.KeyStatus.Text = configured ? "已配置百炼密钥  ·  当前 Windows 用户加密保管" : "尚未配置百炼密钥";
        View.ManageBailian.Content = configured ? "管理百炼密钥" : "配置百炼密钥";
        View.ManageBailian.IsEnabled = View.ApplyService.IsEnabled = !locked;
        View.RemoveService.IsEnabled = !locked && customFile.IsSaved;
        View.CheckText.IsEnabled = View.CheckSpeech.IsEnabled = !locked;
        View.Provider.IsEnabled = View.CustomFields.IsEnabled = !locked;
        View.Model.Visibility = useCustom ? Wpf.Visibility.Collapsed : Wpf.Visibility.Visible;
        View.CustomLabel.Text = useCustom ? $"{Destination}   ·   {currentModel}" : "";
        View.CustomLabel.ToolTip = View.CustomLabel.Text;
        if (captions?.Running == true) View.ServiceStatus.Text += "，请结束同传后调整。";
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
        if (testing != null || captions?.Running == true) return;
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
            bool custom = View.Provider.SelectedIndex == 1;
            var profile = custom ? customFile.Prepare(View.Address.Text, View.ApiModel.Text, View.CustomKey.Password) : null;
            string receiver = profile?.Authority ?? "dashscope.aliyuncs.com";
            if (custom || useCustom)
            {
                string warning = mode == 2 ? "当前已开启自动翻译。切换后将恢复为工具条模式，需重新开启自动翻译。" : "";
                if (MessageBox.Show(this,
                    $"将文本翻译、划词、总结、解释和同传文字发送至 {receiver}，费用由所选服务商收取。语音识别仍使用百炼。{warning}确认使用？",
                    "确认文本服务", MessageBoxButtons.YesNo, MessageBoxIcon.Question,
                    MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
                if (mode == 2) View.ToolbarMode.IsChecked = true;
            }
            CancelPreview();
            StopTranslation();
            if (profile != null) customFile.Save(profile);
            useCustom = custom;
            LoadProfile();
            bool saved = Persist();
            ResetChecks();
            ToggleFields();
            ResetTranslation();
            captions?.RefreshProvider();
            View.ServiceStatus.Text = saved ? "已应用  ·  " + Destination : "已切换，但偏好写入失败。重启后请核对服务。";
        }
        catch (TranslationException e) { View.ServiceStatus.Text = e.Message; }
        finally { View.CustomKey.Clear(); }
    }

    private void RemoveService()
    {
        if (captions?.Running == true || testing != null) return;
        if (useCustom) { View.ServiceStatus.Text = "请先切换为百炼并保存，再移除兼容接口。"; return; }
        if (MessageBox.Show(this, "从这台电脑移除兼容接口地址、模型和专用密钥？", "移除兼容接口",
            MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        try
        {
            customFile.Remove();
            LoadProfile();
            View.Address.Clear();
            View.ApiModel.Clear();
            View.CustomKey.Clear();
            ToggleFields();
        }
        catch (TranslationException e) { View.ServiceStatus.Text = e.Message; }
    }
}

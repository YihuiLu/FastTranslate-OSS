using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;

namespace FastTranslate.Windows;

internal partial class CaptionSurface : UserControl
{
    private static readonly int[] Limits = [0, 1, 5, 10, 15, 30];
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(180) };
    private readonly Dictionary<int, TextBlock> displayed = [];
    private int rendered;
    private readonly CaptionArchive archive;
    internal Guid? ActiveRecord => Running ? session?.Id : null;
    private readonly MainSurface owner;
    private readonly Func<string, bool> copy;
    private CaptionSession? session;
    private TextBlock? partial;
    private bool configured;
    private bool follow = true;
    private bool disposed;
    private string? notice;
    private DateTime nextUpdate;
    internal CaptionOverlay Overlay { get; }
    internal bool UpdateBusy => Running || installation != null;
    internal bool Unsaved => session?.HasUnsavedRows == true;
    internal bool Running => session?.Active == true || retry != null;
    internal event Action? Updated;
    internal event Action? PreferencesChanged;
    internal event Action? ShowOverlay;
    internal event Action? Configure;
    internal event Action? Estimate;
    private readonly Func<CompatibleProfile?> selectedProfile;
    private readonly Func<string?> customDomain;
    private bool hideSource;
    internal Task Completion { get; private set; } = Task.CompletedTask;

    internal CaptionSurface(MainSurface main, ResidentSettings preferences, Func<string, bool> copyText,
        Func<CompatibleProfile?> selectedProfile, Func<string?> customDomain, CaptionArchive archive)
    {
        this.archive = archive;
        owner = main;
        this.selectedProfile = selectedProfile;
        this.customDomain = customDomain;
        hideSource = preferences.HideOriginal;
        copy = copyText;
        InitializeComponent();
        Overlay = new(main, preferences);
        Overlay.PreferenceChanged += () => PreferencesChanged?.Invoke();
        Overlay.Toggle.Click += (_, _) => StartOrStop();
        Toggle.Click += (_, _) => StartOrStop();
        Float.Click += (_, _) => ShowOverlay?.Invoke();
        Key.Click += (_, _) => Configure?.Invoke();
        Cost.Click += (_, _) => Estimate?.Invoke();
        SourceToggle.Click += (_, _) => SetSourceVisibility(!hideSource);
        Overlay.SourceToggle.Click += (_, _) => SetSourceVisibility(!hideSource);
        SetSourceVisibility(hideSource);
        Refresh.Click += (_, _) => Devices();
        Settings.Click += (_, _) => ShowSetup();
        Previous.Click += (_, _) =>
        {
            Setup.Visibility = Visibility.Collapsed;
            Live.Visibility = Visibility.Visible;
            Render();
        };
        Latest.Click += (_, _) => { follow = true; Scroll.ScrollToEnd(); };
        Scroll.ScrollChanged += (_, e) =>
        {
            if (e.ExtentHeightChange == 0 && e.VerticalChange != 0) follow = Scroll.ScrollableHeight - Scroll.VerticalOffset < 20;
            Latest.Visibility = !follow && Scroll.ScrollableHeight > 0 ? Visibility.Visible : Visibility.Collapsed;
        };
        Copy.Click += (_, _) =>
        {
            if (session != null) Feedback(copy(CaptionArchive.Text(session.Snapshot())) ? "已复制双语记录" : "剪贴板正忙，请重试");
        };
        Save.Click += (_, _) =>
        {
            if (session == null || Running) return;
            try { archive.Save(session.Snapshot()); session.MarkSaved(); Feedback("已保存至本机会议记录"); }
            catch (TranslationException e) { Feedback(e.Message); }
        };
        timer.Tick += (_, _) => Tick();
        Idle.SelectedIndex = Array.IndexOf(Limits, preferences.IdleMinutes);
        Drafts.IsChecked = preferences.CaptionDrafts;
        Archive.IsChecked = preferences.SaveMeetings;
        InitializeCaptionLanguages(preferences);
        Domain.SelectedIndex = owner.Domain.SelectedIndex;
        Domain.SelectionChanged += (_, _) => owner.Domain.SelectedIndex = Domain.SelectedIndex;
        owner.Domain.SelectionChanged += (_, _) => Domain.SelectedIndex = owner.Domain.SelectedIndex;
        Engine.SelectedIndex = preferences.CaptionModel;
        new[] { Mic, Both, SystemOnly }[preferences.CaptionMode].IsChecked = true;
        foreach (var choice in new[] { Mic, Both, SystemOnly })
            choice.Checked += (_, _) => { RefreshSettings(); SavePreferences(); };
        foreach (var choice in new[] { Drafts, Archive })
        {
            choice.Checked += (_, _) => SavePreferences();
            choice.Unchecked += (_, _) => SavePreferences();
        }
        foreach (var choice in new[] { Engine, Idle })
            choice.SelectionChanged += (_, _) => SavePreferences();
        InitializeLocal(preferences);
        Devices();
        configured = true;
        Microsoft.Win32.SystemEvents.SessionSwitch += SessionChanged;
        Microsoft.Win32.SystemEvents.PowerModeChanged += PowerChanged;
    }

    private void SavePreferences()
    {
        if (configured) PreferencesChanged?.Invoke();
    }

    internal ResidentSettings Preferences(ResidentSettings settings) => settings with
    {
        HideOriginal = hideSource,
        LocalRecognition = owner.LocalRecognition.IsChecked == true,
        TranscribeOnly = OfflineOnly.IsChecked == true,
        SpeechModel = SpeechModel.SelectedIndex, UseCpu = Device.SelectedIndex == 1,
        CaptionMode = SystemOnly.IsChecked == true ? 2 : Both.IsChecked == true ? 1 : 0,
        IdleMinutes = Limits[Math.Max(0, Idle.SelectedIndex)],
        SubtitleOpacity = (int)Overlay.Alpha.Value,
        SubtitleSize = Overlay.SubtitleSize,
        SaveMeetings = Archive.IsChecked == true, CaptionDrafts = Drafts.IsChecked == true,
        CaptionModel = Engine.SelectedIndex, CaptionDirection = Target.SelectedIndex,
        CaptionFrom = Languages.First.Code, CaptionTo = Languages.Second.Code
    };

    internal void ThemeChanged() => SurfaceTheme.Apply(Overlay.Resources, owner.Dark);

    internal void RefreshProvider()
    {
        if (!Running && Setup.Visibility == Visibility.Visible) RefreshSettings();
    }

    private void SetSourceVisibility(bool hidden)
    {
        hideSource = hidden;
        SourceToggle.Content = hidden ? "显示原文" : "隐藏原文";
        Overlay.SourceToggle.Content = hidden ? "显示原文" : "隐藏原文";
        var visible = hidden ? Visibility.Collapsed : Visibility.Visible;
        Overlay.Original.Visibility = visible;
        foreach (var child in Feed.Children.OfType<Border>())
            if (child.Child is StackPanel panel && panel.Children.Count > 1)
                panel.Children[1].Visibility = panel.Tag is CaptionRow { SameLanguage: true } && !session!.TranscribeOnly
                    ? Visibility.Collapsed : visible;
        SavePreferences();
    }

    private void Devices()
    {
        var old = Microphone.SelectedItem as string;
        string[] names = CaptionAudio.Microphones();
        Microphone.ItemsSource = names;
        Microphone.SelectedIndex = names.Length == 0 ? -1 : Math.Max(0, Array.IndexOf(names, old));
        Mic.IsEnabled = Both.IsEnabled = names.Length != 0;
        if (names.Length == 0) SystemOnly.IsChecked = true;
        RefreshSettings();
    }

    private string Mode => SystemOnly.IsChecked == true ? "系统声音" : Both.IsChecked == true ? "在线会议" : "面对面交流";

    private void RefreshSettings()
    {
        bool system = SystemOnly.IsChecked == true;
        Microphone.Visibility = system ? Visibility.Collapsed : Visibility.Visible;
        Output.Visibility = system ? Visibility.Visible : Visibility.Collapsed;
        SourceLabel.Text = system ? "系统输出" : "麦克风";
        var custom = customDomain();
        RefreshLocal();
        bool ready = TranscribeOnly || (Local && custom != null) || TranslationCredential.IsSaved;
        Key.Content = ready ? "翻译方案" : "配置百炼密钥";
        Engine.Visibility = custom == null ? Visibility.Visible : Visibility.Collapsed;
        CustomModel.Text = custom ?? "";
        CustomModel.ToolTip = custom;
        Readiness.Text = Local && installation != null ? "正在安装本地模型"
            : Local && !SelectedSpeech.Installed ? "请先下载或导入本地模型"
            : ready ? "准备就绪" : "请先配置百炼密钥";
        string tip = !Mic.IsEnabled ? "未检测到麦克风，当前仅采集系统声音。"
            : Both.IsChecked == true ? "建议佩戴耳机，避免回声。" : "";
        Notice.Text = tip + (TranscribeOnly ? "仅本机转写，不发送音频或文字。"
            : Local ? $"混合模式 · 声音留在本机，仅文字发往 {custom ?? "百炼"}，按量计费。"
            : custom == null ? "开始后音频与文字将发送至百炼，按量计费。"
            : $"音频发送至百炼，文字发送至 {custom}，按量计费。");
        Overlay.Original.Text = Mode + (Local ? $"  ·  Whisper {SelectedSpeech.Name}" : "  ·  百炼线上识别");
        Overlay.Translated.Text = Readiness.Text == "准备就绪" ? "准备就绪，点击开始" : Readiness.Text;
        Overlay.Status.Text = Notice.Text;
        Overlay.Clock.Text = "悬浮字幕";
        SetButtons();
    }

    private void Feedback(string message)
    {
        notice = message;
        nextUpdate = DateTime.UtcNow.AddSeconds(3);
        Notice.Text = Overlay.Status.Text = message;
    }

    internal void ShowSetup()
    {
        if (Running) return;
        Previous.Visibility = session?.Rows.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        Live.Visibility = Visibility.Collapsed;
        Setup.Visibility = Visibility.Visible;
        notice = null;
        Devices();
    }

    internal void StartOrStop()
    {
        if (Running) { Stop(); return; }
        if (disposed || installation != null) return;
        if (Local && !SelectedSpeech.Installed)
        {
            ShowSetup();
            Feedback("请先在主窗下载或导入 " + SelectedSpeech.FileName);
            return;
        }
        string credential;
        CompatibleProfile? provider;
        try
        {
            provider = TranscribeOnly ? null : selectedProfile();
            credential = TranscribeOnly || (Local && provider != null) ? "" : TranslationCredential.Read();
        }
        catch (TranslationException e)
        {
            Feedback(e.Message + " 请在服务设置中配置。");
            if (!Overlay.IsVisible) Configure?.Invoke();
            return;
        }
        var prefs = Preferences(new());
        var options = new CaptionOptions(prefs.CaptionMode == 2 ? -1 : Microphone.SelectedIndex,
            prefs.CaptionMode != 0, Mode, prefs.IdleMinutes, (TranslationModel)prefs.CaptionModel,
            TranslationDirection.Auto,
            !TranscribeOnly && prefs.CaptionDrafts, prefs.SaveMeetings, (TranslationDomain)Domain.SelectedIndex,
            Local ? new LocalSpeechOptions(SelectedSpeech, prefs.UseCpu) : null, TranscribeOnly, owner.ActiveGlossary, Languages);
        if (prefs.CaptionMode != 2 && options.Mic < 0) { Feedback("请刷新并选择麦克风。"); return; }
        BeginSession(options, credential, provider);
    }

    internal void BeginSession(CaptionOptions options, string credential, CompatibleProfile? provider,
        Func<CaptionSession, System.Threading.CancellationToken, Task>? source = null)
    {
        if (Running || disposed) throw new InvalidOperationException();
        Feed.Children.Clear();
        displayed.Clear();
        rendered = 0;
        partial = null;
        notice = null;
        follow = true;
        Setup.Visibility = Visibility.Collapsed;
        Live.Visibility = Visibility.Visible;
        Description.Text = options.Mode + "   ·   " + (options.Languages == null ? "" : options.Languages.Label + "   ·   ") + (options.TranscribeOnly ? "仅本地转写" :
            provider?.Model ?? (options.Model == TranslationModel.Flash ? "MT Flash" : "MT Plus"));
        LiveInfo.Text = (options.Drafts ? "长句预译已开启" : "定稿后翻译") + "  ·  " + (provider?.Authority ?? "百炼直连");
        if (options.TranscribeOnly) LiveInfo.Text = "仅本地转写 · 音频与文字不联网";
        session = new(options, archive);
        Overlay.Original.Visibility = !hideSource || session.TranscribeOnly ? Visibility.Visible : Visibility.Collapsed;
        session.Changed += Render;
        timer.Start();
        Completion = session.RunAsync(credential, provider, source == null ? null : token => source(session, token));
    }

    internal void Stop(string? reason = null)
    {
        retry?.Cancel();
        session?.Stop(reason);
    }

    private void SessionChanged(object sender, Microsoft.Win32.SessionSwitchEventArgs args)
    {
        if (args.Reason is Microsoft.Win32.SessionSwitchReason.SessionLock or Microsoft.Win32.SessionSwitchReason.RemoteDisconnect
            or Microsoft.Win32.SessionSwitchReason.ConsoleDisconnect or Microsoft.Win32.SessionSwitchReason.SessionLogoff)
            Dispatcher.InvokeAsync(() => Stop("桌面已锁定或断开，已停止字幕"));
    }

    private void PowerChanged(object sender, Microsoft.Win32.PowerModeChangedEventArgs args)
    {
        if (args.Mode == Microsoft.Win32.PowerModes.Suspend)
            Dispatcher.InvokeAsync(() => Stop("电脑进入睡眠，已停止字幕"));
    }

    internal void Destroy()
    {
        disposed = true;
        installation?.Cancel();
        retry?.Cancel();
        Microsoft.Win32.SystemEvents.SessionSwitch -= SessionChanged;
        Microsoft.Win32.SystemEvents.PowerModeChanged -= PowerChanged;
        timer.Stop();
        if (session != null) { session.Changed -= Render; session.Abort(); }
        Overlay.Destroy();
    }

    private void SetButtons()
    {
        bool stopping = session?.Active == true && session.Stopping;
        LocalPanel.IsEnabled = !Running;
        foreach (var b in new[] { Toggle, Overlay.Toggle })
        {
            b.IsEnabled = !stopping && installation == null;
            b.Content = retry != null ? "停止补译" : stopping ? "结束中"
                : Running ? session!.Listening ? session.TranscribeOnly ? "结束转写" : "结束同传" : "取消连接"
                : TranscribeOnly ? "开始转写" : "开始同传";
            b.Tag = Running ? "M3,3 H13 V13 H3 Z" : "M4,2 L14,8 L4,14 Z";
            if (Running) b.Background = System.Windows.Media.Brushes.Crimson;
            else b.ClearValue(BackgroundProperty);
        }
        bool live = Live.Visibility == Visibility.Visible;
        Grid.SetRow(ControlBar, live ? 0 : 2);
        Grid.SetRow(BottomBar, live ? 2 : 0);
        BottomBar.Visibility = live ? Visibility.Visible : Visibility.Collapsed;
        SourceToggle.Visibility = Overlay.SourceToggle.Visibility = live && session?.TranscribeOnly == false
            ? Visibility.Visible : Visibility.Collapsed;
        Retry.Visibility = !Running && session?.Rows.Any(r => r.CanRetry) == true
            ? Visibility.Visible : Visibility.Collapsed;
        if (live) Readiness.Text = session!.Error.Length != 0 && !Running ? "同传已停止" : Running ? (stopping ? "正在结束" : session!.Listening ? "正在聆听" : "连接中") : "同传已结束";
        if (session?.PreparingLocal == true)
        {
            Readiness.Text = "准备本地识别";
            Toggle.Content = Overlay.Toggle.Content = "取消加载";
        }
        if (retry != null) Readiness.Text = "正在补译";
        Copy.IsEnabled = session?.Rows.Count > 0;
        Save.Visibility = !Running && Copy.IsEnabled ? Visibility.Visible : Visibility.Collapsed;
        Settings.Visibility = Running ? Visibility.Collapsed : Visibility.Visible;
    }

    private void Tick()
    {
        if (session == null || disposed) return;
        session.Checkpoint();
        var stamp = session.Elapsed;
        bool preparing = session.PreparingLocal;
        Preparing.Visibility = preparing ? Visibility.Visible : Visibility.Collapsed;
        StartupProgress.IsIndeterminate = preparing;
        if (preparing) StartupTime.Text = $"已等待 {(int)stamp.TotalSeconds} 秒 · 尚未收音，准备好后自动开始";
        Clock.Text = stamp.ToString(stamp.TotalHours < 1 ? @"mm\:ss" : @"hh\:mm\:ss");
        Overlay.Clock.Text = Running ? Clock.Text : "已结束";
        Meter.Visibility = session.Listening && Running ? Visibility.Visible : Visibility.Collapsed;
        Meter.Value = session.Level;
        int seconds = session.IdleSeconds;
        if (Running && !session.Stopping && seconds <= 0) { session.Stop("长时间未识别到语音，已自动停止"); return; }
        var message = retry != null ? "正在补译" : session.Error.Length > 0 ? session.Error
            : session.SaveWarning.Length > 0 && session.Listening ? session.SaveWarning
            : Running && !session.Stopping && seconds <= 30 ? $"未听到语音，{seconds} 秒后自动停止"
            : session.Status;
        string label = DateTime.UtcNow < nextUpdate && notice != null ? notice : message;
        Notice.Text = label == Readiness.Text ? $"{session.Mode}  ·  {session.Rows.Count} 条"
            : label + $"   ·   {session.Rows.Count} 条";
        Overlay.Status.Text = preparing ? $"{session.Status} · {(int)stamp.TotalSeconds} 秒 · 尚未收音" : label + "   ·   " + session.Mode;
        if (!Running) timer.Stop();
    }

    private static TextBlock Text(string text, double size, string color)
    {
        var block = new TextBlock { Text = text, FontSize = size, TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 3, 0, 3) };
        block.SetResourceReference(ForegroundProperty, color);
        return block;
    }

    private void Render()
    {
        if (session == null || disposed) return;
        SetButtons();
        Tick();
        var rows = session.Rows;
        if (partial != null) { Feed.Children.Remove(partial); partial = null; }
        while (rendered < rows.Count)
        {
            int index = rendered++;
            var row = rows[index];
            var panel = new StackPanel { Margin = new Thickness(6, 6, 6, 11), Tag = row };
            string language = row.Label;
            var label = Text($"{language}    {row.Time:HH:mm:ss}", 12, row.Route?.Source?.Code == "zh" ? "Success" : "Accent");
            var translated = Text("", 19, "Ink");
            translated.FontWeight = FontWeights.SemiBold;
            panel.Children.Add(label);
            panel.Children.Add(Text(row.Original, 15, "Muted"));
            panel.Children.Add(translated);
            displayed.Add(index, translated);
            panel.Children[1].Visibility = (hideSource || row.SameLanguage) && !session.TranscribeOnly ? Visibility.Collapsed : Visibility.Visible;
            if (Feed.Children.Count > 0 && Feed.Children[Feed.Children.Count - 1] is Border previous)
            {
                previous.ClearValue(Border.BackgroundProperty);
                previous.ClearValue(Border.BorderBrushProperty);
                if (displayed.TryGetValue(index - 1, out var old) && rows[index - 1].Error.Length == 0)
                    old.SetResourceReference(ForegroundProperty, "Ink");
            }
            var card = new Border { Child = panel, CornerRadius = new CornerRadius(13),
                Padding = new Thickness(15, 5, 12, 5), BorderThickness = new Thickness(3, 0, 0, 0) };
            card.SetResourceReference(Border.BackgroundProperty, "Panel");
            card.SetResourceReference(Border.BorderBrushProperty, "Accent");
            Feed.Children.Add(card);
            if (Feed.Children.Count > 180) { Feed.Children.RemoveAt(0); displayed.Remove(index - 180); }
        }
        for (int i = Math.Max(0, rows.Count - 180); i < rows.Count; i++)
        {
            var block = displayed[i];
            var row = rows[i];
            string text = !row.Complete ? "正在翻译…" : row.Translation.Length > 0 ? row.Translation : row.Error;
            block.Visibility = row.LocalOnly && row.Error.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
            if (block.Text == text) continue;
            block.Text = text;
            block.SetResourceReference(ForegroundProperty, row.Complete ? row.Error.Length > 0 ? "Warning" : i == rows.Count - 1 ? "Accent" : "Ink" : "Muted");
        }
        var last = rows.LastOrDefault();
        bool pending = session.Partial.Length > 0;
        if (pending)
        {
            partial = Text(session.Partial + (session.Draft.Length == 0 ? "" : "\n预译  " + session.Draft), 17, "Accent");
            partial.Margin = new Thickness(6, 8, 6, 12);
            Feed.Children.Add(partial);
        }
        Empty.Visibility = last == null && !pending ? Visibility.Visible : Visibility.Collapsed;
        Empty.Text = !Running ? "本次没有识别到语音" : session.Listening ? "正在聆听，识别后会在这里显示字幕" : session.Status;
        Overlay.Original.Visibility = !session.TranscribeOnly && (hideSource || (!pending && last?.SameLanguage == true))
            ? Visibility.Collapsed : Visibility.Visible;
        Overlay.Original.Text = pending ? session.Partial : last?.Original ?? session.Mode;
        Overlay.Translated.Text = session.TranscribeOnly && last?.Translation.Length is null or 0 ? ""
            : pending && session.Draft.Length > 0 ? "预译  " + session.Draft
            : last == null ? pending ? "正在识别…" : Empty.Text
            : last.Error.Length > 0 ? last.Error : last.Complete ? (pending ? "上句  " : "") + last.Translation : "正在翻译…";
        Overlay.Scroll.ScrollToEnd();
        if (follow) Scroll.ScrollToEnd();
        Updated?.Invoke();
    }
}

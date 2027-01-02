using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace FastTranslate.Windows;

internal static class Program
{
    [STAThread]
    private static void Main(string[] args)
    {
        if (args is ["--local-speech-worker", ..])
        {
            Environment.ExitCode = LocalSpeechWorker.RunAsync(args).GetAwaiter().GetResult();
            return;
        }
        Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
        Application.EnableVisualStyles();
        if (!Setup.TryRun(args)) ResidentInstance.Run();
    }
}

internal sealed partial class Probe : Form
{
    private const int Hotkey = 101;
    private readonly Preview preview = new();
    private readonly System.Windows.Forms.Timer timer = new() { Interval = 50 };
    private Point? origin;
    private bool ignoreUntilRelease;
    private nint dragOwner;
    private uint? dragRevision;
    private nint previewOwner;
    private nint requestOwner;
    private uint? previewRevision;
    private long dismissAt;
    private int generation;
    private readonly SemaphoreSlim reader = new(1, 1);
    private CancellationTokenSource? captureCancellation;
    private uint lastClipboardRevision;
    private CancellationTokenSource? pending;

    private readonly SpeechReader voice = new();
    private readonly Func<TextAction, string, CancellationToken, Task<string>>? inlineRequest;
    private readonly Func<string, bool> copyText;
    private readonly Func<string, bool> speakText;
    private readonly Func<uint> dragSequence;
    private readonly Func<nint, Point?, Point?, Point?, CancellationToken, SelectionCapture> readSelection;
    private readonly bool useSystemVoice;
    private CancellationTokenSource? inline;
    private DocumentRange? selectedDocument;
    private bool Drag => View.ToolbarMode.IsChecked == true || View.AutoMode.IsChecked == true;
    private bool Keyboard => View.HotkeyPreview.IsChecked == true;
    private bool ClipboardEnabled => View.ClipboardPreview.IsChecked == true;
    private bool Highlight => View.HighlightPreview.IsChecked == true;
    private TranslationModel Model => View.Model.SelectedIndex == 1 ? TranslationModel.Plus : TranslationModel.Flash;
    private TranslationDomain Domain => (TranslationDomain)View.Domain.SelectedIndex;
    private TranslationDirection Direction => View.Direction.SelectedIndex switch
    {
        1 => TranslationDirection.ToChinese,
        2 => TranslationDirection.ToEnglish,
        _ => TranslationDirection.Auto
    };

    internal Probe(bool resident = false, string? settingsPath = null,
        Func<TextAction, string, CancellationToken, Task<string>>? inlineRequest = null,
        Func<string, bool>? copyText = null, Func<string, bool>? speakText = null,
        Func<uint>? dragSequence = null,
        Func<nint, Point?, Point?, Point?, CancellationToken, SelectionCapture>? readSelection = null)
    {
        this.inlineRequest = inlineRequest;
        this.copyText = copyText ?? CopyText;
        this.speakText = speakText ?? voice.Toggle;
        this.dragSequence = dragSequence ?? ClipboardPreview.GetClipboardSequenceNumber;
        this.readSelection = readSelection ?? SelectionCapture.Read;
        useSystemVoice = speakText == null;
        BuildWindow();
        View.ClearSource.Click += (_, _) => { View.SourceText.Clear(); View.SourceText.Focus(); };
        View.SourceText.TextChanged += (_, _) => ResetTranslation();
        View.Model.SelectionChanged += (_, _) => ResetTranslation();
        View.Domain.SelectionChanged += (_, _) => ResetTranslation();
        View.Direction.SelectionChanged += (_, _) => ResetTranslation();
        View.Translate.Click += (_, _) => TranslateOrCancel();
        View.OpenCaptions.Click += (_, _) => ShowCaptions();
        View.ApiKey.Click += (_, _) => ShowSettings();
        View.CopyResult.Click += (_, _) =>
        {
            if (!View.CopyResult.IsEnabled || View.ResultText.Text.Length == 0) return;
            bool copied = this.copyText(View.ResultText.Text);
            ShowMessage(copied ? "已复制译文。" : "剪贴板正忙，请稍后重试。", !copied);
        };
        View.PreviewKeyDown += (_, e) =>
        {
            if (!View.Viewport.IsVisible) return;
            if (e.Key != System.Windows.Input.Key.Enter ||
                System.Windows.Input.Keyboard.Modifiers != System.Windows.Input.ModifierKeys.Control) return;
            e.Handled = true;
            if (!e.IsRepeat && pending == null && View.Translate.IsEnabled) TranslateOrCancel();
        };
        preview.OpenSelection += OpenSelection;
        preview.ActionRequested += action =>
        {
            if (DragInterrupted()) { CancelPreview(); return; }
            // An explicit copy may change the sequence itself. Stop guarding once an inline result opens.
            // 主动复制本身会改变序号。进入结果气泡后不再监测拖选时的序号。
            bool fromDrag = dragRevision.HasValue;
            int ticket = generation;
            dragRevision = null;
            PerformInline(action);
            if (fromDrag && ticket == generation && preview.ToolbarVisible) dragRevision = this.dragSequence();
        };
        preview.CloseRequested += CancelPreview;
        preview.ReplaceRequested += ReplaceSelection;
        preview.Dark = View.Dark;
        View.ThemeChanged += () => preview.Dark = View.Dark;
        timer.Tick += (_, _) => Poll();
        InitializeResident(resident, settingsPath);
        InitializeDraft();
        InitializeGlossary();
        InitializeServices(resident, settingsPath);
        UpdateStatus();
        ResetTranslation();
    }

    private static bool CopyText(string value)
    {
        try { Clipboard.SetText(value); return true; }
        catch (ExternalException) { return false; }
    }

    private void ShowMessage(string text, bool error = false, bool success = false)
    {
        View.Message.SetResourceReference(System.Windows.Controls.TextBlock.ForegroundProperty, error ? "Warning" : success ? "Success" : "Muted");
        View.Message.Text = text;
    }

    private void Configure()
    {
        CancelPreview();
        try
        {
            if (new CredentialDialog(Handle, View.Theme.SelectedIndex).ShowDialog() == true) ResetTranslation();
        }
        catch (TranslationException error) { ShowMessage(error.Message, true); }
    }

    private void StopTranslation()
    {
        var active = pending;
        pending = null;
        active?.Cancel();
        View.Translate.Content = "翻译   Ctrl + Enter";
        View.ApiKey.IsEnabled = true;
    }

    private void ResetTranslation()
    {
        StopTranslation();
        View.ResultText.Clear();
        View.CopyResult.IsEnabled = false;
        View.TargetLabel.Text = Direction == TranslationDirection.Auto && string.IsNullOrWhiteSpace(View.SourceText.Text)
            ? "中英互译" : ResolvedDirection() == TranslationDirection.ToChinese ? "中文" : "英语";
        View.ClearSource.IsEnabled = View.SourceText.Text.Length > 0;
        bool tooLong = View.SourceText.Text.Length > Selection.MaximumLength;
        View.Count.SetResourceReference(System.Windows.Controls.TextBlock.ForegroundProperty, tooLong ? "Warning" : "Muted");
        View.Count.Text = $"{View.SourceText.Text.Length} / {Selection.MaximumLength}";
        View.Translate.IsEnabled = !tooLong && !string.IsNullOrWhiteSpace(View.SourceText.Text);
        try
        {
            View.ApiKey.Content = useCustom ? "兼容 API" : TranslationCredential.IsSaved ? "百炼直连" : "配置服务";
            if (tooLong) ShowMessage("原文过长，请分段输入。", true);
            else if (View.SourceText.Text.Length > 0 && !TranslationService.NeedsNetwork(View.SourceText.Text, Direction)) ShowMessage("这段内容可以在本机处理，无需联网。");
            else ShowMessage(useCustom ? $"原文将发至 {Destination}" : "服务商按量计费  ·  FastTranslate 不加价。");
        }
        catch (TranslationException error) { ShowMessage(error.Message, true); }
    }

    private async void TranslateOrCancel()
    {
        if (pending != null)
        {
            StopTranslation();
            ShowMessage("已停止翻译。");
            return;
        }
        string input = View.SourceText.Text;
        if (Selection.Validate(input).Status != ReadStatus.Ready) return;
        CancelPreview();
        View.ResultText.Clear();
        View.CopyResult.IsEnabled = false;
        using var request = new CancellationTokenSource();
        try
        {
            var network = TranslationService.NeedsNetwork(input, Direction);
            if (network && (useCustom ? !customFile.IsSaved : !TranslationCredential.IsSaved))
            {
                // Saving a key must never implicitly send a draft. / 保存密钥后不自动发送草稿。
                ShowSettings();
                return;
            }
            var profile = network ? SelectedProfile() : null;
            string key = network && profile == null ? TranslationCredential.Read() : "";
            var engine = Model;
            var target = Direction;
            pending = request;
            View.Translate.Content = "停止翻译";
            View.ApiKey.IsEnabled = false;
            ShowMessage("正在翻译…");
            string value = await TranslationService.TranslateAsync(input, key, engine, target, request.Token, profile, Domain, View.ActiveGlossary);
            if (pending != request || request.IsCancellationRequested) return;
            View.ResultText.Text = value;
            View.CopyResult.IsEnabled = !string.IsNullOrWhiteSpace(value);
            if (View.CopyResult.IsEnabled) DraftSubmitted(input);
            ShowMessage(network ? "翻译完成。" : value == input ? "已在本机保留原文，未发送网络请求。" : "代码含义已在本机生成，未发送网络请求。", success: true);
        }
        catch (Exception error)
        {
            if (!request.IsCancellationRequested)
                ShowMessage(error is TranslationException ? error.Message : "翻译未完成，请检查网络后重试。", true);
        }
        finally
        {
            if (pending == request) StopTranslation();
        }
    }

    private void OpenSelection(string text)
    {
        if (!preview.Pinned && !PreviewCurrent(Native.GetForegroundWindow())) { CancelPreview(); return; }
        CancelPreview();
        ShowTextPage();
        if (View.SourceText.Text != text && View.SourceText.Text.Length > 0 &&
            MessageBox.Show(this, "用新选区替换当前原文并清空译文？", "带入选区",
                MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes)
            return;
        View.SourceText.Text = text;
        View.SourceText.Focus();
        View.SourceText.SelectionStart = View.SourceText.Text.Length;
    }

    private void UpdateStatus()
    {
        timer.Enabled = (!SelectionPaused && (Keyboard || Drag)) || preview.Visible;
        timer.Interval = Drag && !SelectionPaused ? 20 : 50;
        View.Status.Text = SelectionPaused ? "划词已暂停，可在托盘菜单中恢复。"
            : ClipboardEnabled ? "复制后按 Ctrl + Alt + F8 查看工具条。剪贴板内容仅在点击后发送。"
            : View.AutoMode.IsChecked == true ? $"自动翻译已开启。拖选的文字将发送至{Destination}。"
            : Drag && Highlight ? "支持高亮取词 · 在本机识别单行和连续多行选区，点击操作前可核对原文。"
            : Drag ? "拖选文字即可使用工具条。点击翻译、总结或解释时才联网。"
            : Keyboard ? "按 Ctrl + Alt + F8 对当前选区使用工具条。"
            : "拖选已关闭，可在上方切换划词方式。";
    }

    protected override void WndProc(ref Message message)
    {
        if (message.Msg == 0x312 && message.WParam == Hotkey && Keyboard && Enabled && !SelectionPaused && !changingMode)
            Request(Native.GetForegroundWindow(), null, ClipboardEnabled);
        base.WndProc(ref message);
    }

    private void CancelPreview()
    {
        generation++;
        captureCancellation?.Cancel();
        captureCancellation = null;
        inline?.Cancel();
        inline = null;
        selectedDocument = null;
        voice.Stop();
        origin = null;
        dragRevision = null;
        requestOwner = previewOwner = 0;
        previewRevision = null;
        preview.Dismiss();
        UpdateStatus();
    }

    private bool PreviewCurrent(nint foreground) => foreground != 0 && foreground == previewOwner &&
        (previewRevision == null || previewRevision == ClipboardPreview.GetClipboardSequenceNumber());

    private bool DragInterrupted(Keys modifiers, bool secondaryDown) =>
        dragRevision is uint revision && (secondaryDown || modifiers != Keys.None || revision != dragSequence());

    private bool DragInterrupted() => DragInterrupted(ModifierKeys, (MouseButtons & MouseButtons.Right) != 0);

    private void Poll() => ObservePointer(Native.GetForegroundWindow(), Cursor.Position,
        (MouseButtons & MouseButtons.Left) != 0, ModifierKeys, (MouseButtons & MouseButtons.Right) != 0);

    internal void ObservePointer(nint foreground, Point point, bool down, Keys modifiers, bool secondaryDown = false)
    {
        if (changingMode) { ignoreUntilRelease = down; return; }
        if (preview.Visible)
        {
            if (GetAsyncKeyState(0x1B) < 0) { CancelPreview(); return; }
            if (useSystemVoice && preview.Speaking && !voice.Speaking) preview.SetSpeaking(false);
            if (preview.Pinned) { ignoreUntilRelease = down; return; }
        }
        if (!down) ignoreUntilRelease = false;
        if (down && ignoreUntilRelease) return;
        // Give native multi-select, copy and context menus priority without opening the clipboard.
        // 优先让原应用处理多选、复制和右键菜单，不打开剪贴板。
        if (DragInterrupted(modifiers, secondaryDown) ||
            (down && (modifiers != Keys.None || secondaryDown || SelectionPaused || !Enabled)))
        {
            ignoreUntilRelease = down;
            CancelPreview();
            return;
        }
        if ((requestOwner != 0 && foreground != requestOwner) || (origin.HasValue && foreground != dragOwner))
        {
            ignoreUntilRelease = down;
            CancelPreview();
            return;
        }
        if (preview.Visible)
        {
            if (!PreviewCurrent(foreground)) CancelPreview();
            else if (preview.Bounds.Contains(point)) return;
            else if (down || (preview.Transient && Environment.TickCount64 >= dismissAt)) CancelPreview();
        }
        if (!Enabled || SelectionPaused) return;
        if (!Drag)
        {
            if (down && requestOwner != 0) CancelPreview();
            return;
        }
        if (down)
        {
            if (origin.HasValue) return;
            CancelPreview();
            if (foreground == 0 || foreground == Handle || foreground == captions?.Overlay.Handle ||
                Native.GetAncestor(Native.WindowFromPoint(point), 2) != foreground)
            {
                ignoreUntilRelease = true;
                return;
            }
            origin = point;
            dragOwner = foreground;
            dragRevision = dragSequence();
        }
        else if (origin is Point start)
        {
            origin = null;
            if (Drag && foreground == dragOwner && modifiers == Keys.None &&
                (Math.Abs(point.X - start.X) >= SystemInformation.DragSize.Width ||
                 Math.Abs(point.Y - start.Y) >= SystemInformation.DragSize.Height))
                Request(foreground, point, dragStart: start);
            else dragRevision = null;
        }
    }

    private async Task<SelectionCapture> ReadOnce(nint owner, Point? point, uint? revision,
        ClipboardApproval? approval, Point? dragStart, CancellationToken token)
    {
        // A slow native provider may outlive its caller. Only the newest request may wait for it.
        // 原生接口可能在请求取消后才返回。只允许最新请求等待该次读取结束。
        await reader.WaitAsync(token);
        try
        {
            token.ThrowIfCancellationRequested();
            if (owner != Native.GetForegroundWindow() || DragInterrupted())
                return SelectionCapture.Rejected(ReadStatus.FocusChanged);
            bool allowHighlight = Highlight;
            return await Task.Run(() => revision is uint number
                ? ClipboardPreview.Read(owner, number, approval)
                : readSelection(owner, point, allowHighlight ? dragStart : null, dragStart, token), token);
        }
        finally { reader.Release(); }
    }

    private async void Request(nint owner, Point? point, bool clipboard = false, ClipboardApproval? approval = null, Point? dragStart = null)
    {
        uint? sequence = dragStart.HasValue ? dragRevision : null;
        CancelPreview();
        if (owner == 0 || owner == Handle || owner == captions?.Overlay.Handle || SelectionPaused) return;
        dragRevision = sequence;
        uint? revision = clipboard ? ClipboardPreview.GetClipboardSequenceNumber() : null;
        if (clipboard && (revision == 0 || revision == lastClipboardRevision))
        {
            View.Status.Text = "请先复制需要翻译的文字，然后按快捷键预览。";
            return;
        }
        if (revision is uint version)
        {
            if (approval is ClipboardApproval confirmed && !confirmed.Matches(owner, version)) return;
            if (approval == null && !ClipboardPreview.FromForeground(owner))
            {
                if (Native.GetForegroundWindow() != owner) return;
                previewOwner = owner;
                previewRevision = version;
                dismissAt = Environment.TickCount64 + 8000;
                preview.RequestApproval(new Rectangle(Cursor.Position, new Size(1, 1)), owner, () =>
                {
                    if (!PreviewCurrent(Native.GetForegroundWindow())) { CancelPreview(); return; }
                    Request(owner, null, true, new ClipboardApproval(owner, version));
                });
                timer.Start();
                return;
            }
        }
        int ticket = generation;
        requestOwner = owner;
        Point position = point ?? Cursor.Position;
        using var lifetime = new CancellationTokenSource();
        captureCancellation = lifetime;
        SelectionCapture capture;
        try
        {
            await Task.Delay(85, lifetime.Token);
            lifetime.Token.ThrowIfCancellationRequested();
            lifetime.CancelAfter(TimeSpan.FromSeconds(dragStart == null ? 1 : 2));
            capture = await ReadOnce(owner, point, revision, approval, dragStart, lifetime.Token).WaitAsync(lifetime.Token);
        }
        catch (OperationCanceledException) { capture = SelectionCapture.Rejected(ReadStatus.TimedOut); }
        catch (Exception) { capture = SelectionCapture.Rejected(ReadStatus.Unavailable); }
        finally { if (captureCancellation == lifetime) captureCancellation = null; }
        if (ticket != generation) return;
        requestOwner = 0;
        if (!Selection.CanPublish(owner, Native.GetForegroundWindow(), ticket, generation) || DragInterrupted() ||
            (clipboard && revision != ClipboardPreview.GetClipboardSequenceNumber()))
        {
            CancelPreview();
            return;
        }
        if (capture.Selection.Status != ReadStatus.Ready) dragRevision = null;
        Display(owner, capture, position, revision);
    }

    private void Display(nint owner, SelectionCapture capture, Point fallback, uint? revision = null)
    {
        bool clipboard = revision.HasValue;
        var selection = capture.Selection;
        View.Status.Text = selection.Status switch
        {
            ReadStatus.Ready when clipboard => "已预览主动复制的文字，未发送到翻译服务。",
            ReadStatus.Ready when capture.Visual => "已在本机识别高亮文字，翻译前请核对原文。",
            ReadStatus.Ready => "已读取单段文字。",
            ReadStatus.Protected => "敏感或无法确认为普通文本的控件，已跳过。",
            ReadStatus.Multiple => "已跳过多段选区。请使用原应用的复制功能，手动粘贴到原文栏。",
            ReadStatus.TooLong => "超出 2048 个 UTF-16 单元，请缩小选区。",
            ReadStatus.Empty when clipboard => "剪贴板中没有可预览的文字。",
            ReadStatus.Unavailable when clipboard => "无法确认文字来自当前应用，请重新复制或手动粘贴。",
            ReadStatus.Empty => "没有选中文字，可手动输入。",
            ReadStatus.FocusChanged => "焦点已变化，已取消读取。",
            ReadStatus.TimedOut => "读取超时，可手动粘贴原文。",
            _ => "当前控件无法安全取词，请手动复制并粘贴到原文栏。"
        };
        if (selection.Status != ReadStatus.Ready) return;
        previewOwner = owner;
        previewRevision = revision;
        if (revision is uint number) lastClipboardRevision = number;
        dismissAt = Environment.TickCount64 + 7500;
        selectedDocument = capture.Document;
        preview.Display(capture.Anchor ?? new Rectangle(fallback, new Size(1, 1)), selection.Text, owner, clipboard, visual: capture.Visual);
        timer.Start();
        if (!clipboard && mode == 2 && !changingMode)
        {
            UpdateStatus();
            preview.Perform(TextAction.Translate);
        }
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        testing?.Cancel();
        View.CustomKey.Clear();
        captions?.Destroy();
        StopTranslation();
        CancelPreview();
        voice.Dispose();
        timer.Dispose();
        preview.Dispose();
        if (Keyboard) Native.UnregisterHotKey(Handle, Hotkey);
        base.OnFormClosed(e);
    }
}

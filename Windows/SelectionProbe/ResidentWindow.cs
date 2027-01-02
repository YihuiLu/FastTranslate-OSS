using System;
using System.IO;
using System.Windows.Forms;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    private NotifyIcon? tray;
    private ToolStripMenuItem? pauseItem;
    private string? residentPath;
    private bool exitRequested;
    private bool trayHintShown;

    internal bool SelectionPaused { get; private set; }

    private int mode;
    private bool changingMode;

    private void InitializeResident(bool resident, string? settingsPath)
    {
        if (resident)
        {
            residentPath = settingsPath;
            if (settingsPath == null)
            {
                string directory = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                if (Path.IsPathFullyQualified(directory))
                    residentPath = Path.Combine(directory, "FastTranslate", "settings.json");
                CreateTray();
            }
        }
        var saved = residentPath == null ? new ResidentSettings() : ResidentSettings.Load(residentPath);
        originalPreferences = saved;
        View.Model.SelectedIndex = saved.Model;
        View.Domain.SelectedIndex = saved.Domain;
        InitializeTextLanguages(saved);
        View.Theme.SelectedIndex = saved.Theme;
        mode = !saved.Drag ? 0 : saved.AutoTranslate ? 2 : 1;
        var choices = new[] { View.ManualMode, View.ToolbarMode, View.AutoMode };
        choices[mode].IsChecked = true;
        View.HighlightPreview.IsEnabled = saved.Drag;
        View.HighlightPreview.IsChecked = saved.Highlight;
        View.CloseToTray.IsChecked = saved.CloseToTray;
        View.HotkeyPreview.Checked += (_, _) =>
        {
            CancelPreview();
            if (!Native.RegisterHotKey(Handle, Hotkey, 0x4003, (uint)Keys.F8))
            {
                View.HotkeyPreview.IsChecked = false;
                View.Status.Text = "快捷键不可用。可改用拖选或手动输入。";
                return;
            }
            View.ClipboardPreview.IsEnabled = true;
        };
        View.HotkeyPreview.Unchecked += (_, _) =>
        {
            Native.UnregisterHotKey(Handle, Hotkey);
            View.ClipboardPreview.IsEnabled = false;
            View.ClipboardPreview.IsChecked = false;
            CancelPreview();
        };
        View.HotkeyPreview.IsChecked = saved.Hotkey;
        View.ClipboardPreview.IsChecked = saved.Clipboard && Keyboard;
        lastClipboardRevision = ClipboardEnabled ? ClipboardPreview.GetClipboardSequenceNumber() : 0;
        foreach (var button in choices)
        {
            button.Checked += (_, _) =>
            {
                if (changingMode) return;
                changingMode = true;
                try
                {
                    CancelPreview();
                    int next = Array.IndexOf(choices, button);
                    if (next == 2 && inlineRequest == null &&
                        MessageBox.Show($"开启后，每次拖选或使用划词快捷键读取的文字（含高亮识别结果）都会自动发送至{Destination}，可能产生费用。请避免选中敏感内容。是否开启？",
                            "开启自动翻译", MessageBoxButtons.YesNo, MessageBoxIcon.Warning,
                            MessageBoxDefaultButton.Button2) != DialogResult.Yes)
                        choices[mode].IsChecked = true;
                    else mode = next;
                    View.HighlightPreview.IsEnabled = Drag && !SelectionPaused;
                    if (!Drag) View.HighlightPreview.IsChecked = false;
                    RefreshTrigger();
                    UpdateStatus();
                    SavePreferences();
                }
                finally { changingMode = false; }
            };
        }
        foreach (var item in new[] { View.HotkeyPreview, View.ClipboardPreview, View.HighlightPreview, View.CloseToTray })
        {
            void Changed(object sender, System.Windows.RoutedEventArgs e)
            {
                if (item == View.ClipboardPreview)
                    lastClipboardRevision = ClipboardEnabled ? ClipboardPreview.GetClipboardSequenceNumber() : 0;
                if (item != View.CloseToTray) CancelPreview();
                if (!changingMode) SavePreferences();
            }
            item.Checked += Changed;
            item.Unchecked += Changed;
        }
        foreach (var item in new[] { View.Model, View.Domain, View.Theme })
            item.SelectionChanged += (_, _) => { CancelPreview(); SavePreferences(); };
    }

    private void SavePreferences() => _ = Persist();

    private bool Persist()
    {
        if (residentPath == null) return true;
        var settings = originalPreferences with
        {
            UseCompatible = useCustom,
            TextProvider = activeProvider,
            LocalRecognition = View.LocalRecognition.IsChecked == true,
            Model = View.Model.SelectedIndex,
            Domain = View.Domain.SelectedIndex,
            Direction = View.Direction.SelectedIndex is 1 or 2 ? View.Direction.SelectedIndex : 0,
            TextFrom = LanguagePicker.Value(View.TextSource)?.Code ?? "",
            TextTo = LanguagePicker.Value(View.Direction)?.Code ?? "",
            Theme = View.Theme.SelectedIndex,
            Drag = Drag,
            AutoTranslate = mode == 2,
            Hotkey = Keyboard,
            Clipboard = ClipboardEnabled,
            Highlight = Highlight,
            CloseToTray = View.CloseToTray.IsChecked == true
        };
        if (captions != null) settings = captions.Preferences(settings);
        if (settings.Save(residentPath)) return true;
        View.Status.Text = "设置未保存，请检查本机用户目录的写入权限。";
        return false;
    }

    private void CreateTray()
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("打开翻译窗口", null, (_, _) => ShowTextPage());
        menu.Items.Add("AI 同传", null, (_, _) => ShowCaptions());
        menu.Items.Add("悬浮字幕", null, (_, _) => ShowCaptions(true));
        var stopCaptions = menu.Items.Add("■  结束同传", null, (_, _) => captions?.Stop());
        menu.Items.Add("记录", null, (_, _) => ShowCaptionHistory());
        menu.Items.Add("翻译方案", null, (_, _) => ShowSettings());
        menu.Items.Add("费用估算", null, (_, _) => ShowCosts());
        menu.Opening += (_, _) => stopCaptions.Visible = captions?.Running == true;
        menu.Items.Add(new ToolStripSeparator());
        void AddMode(string name, System.Windows.Controls.RadioButton button)
        {
            var entry = menu.Items.Add(name, null, (_, _) => button.IsChecked = true);
            menu.Opening += (_, _) =>
            {
                entry.Enabled = !SelectionPaused && Enabled;
                ((ToolStripMenuItem)entry).Checked = button.IsChecked == true;
            };
        }
        AddMode("工具条", View.ToolbarMode);
        AddMode("自动翻译", View.AutoMode);
        AddMode("手动", View.ManualMode);
        menu.Items.Add(new ToolStripSeparator());
        pauseItem = new ToolStripMenuItem("暂停划词", null, (_, _) => PauseSelection(!SelectionPaused));
        menu.Items.Add(pauseItem);
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("退出 FastTranslate", null, (_, _) => ExitApplication());
        var icon = new NotifyIcon
        {
            Icon = Icon, Text = "FastTranslate", ContextMenuStrip = menu, Visible = true
        };
        tray = icon;
        icon.MouseClick += (_, e) =>
        {
            if (e.Button == MouseButtons.Left) ShowMainWindow();
        };
        Disposed += (_, _) =>
        {
            icon.Dispose();
            menu.Dispose();
        };
    }

    internal void ShowMainWindow()
    {
        if (exitRequested || Disposing || IsDisposed) return;
        if (captions?.Overlay.IsVisible == true) captions.Overlay.Hide();
        if (!Visible) Show();
        if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
        foreach (Form dialog in OwnedForms)
        {
            if (!dialog.Visible) continue;
            dialog.Activate();
            return;
        }
        Activate();
    }

    internal void PauseSelection(bool paused)
    {
        if (paused == SelectionPaused) return;
        SelectionPaused = paused;
        RefreshTrigger();
        CancelPreview();
        View.ToolbarMode.IsEnabled = View.ManualMode.IsEnabled = View.AutoMode.IsEnabled =
            View.HotkeyPreview.IsEnabled = !paused;
        View.HighlightPreview.IsEnabled = !paused && Drag;
        View.ClipboardPreview.IsEnabled = !paused && Keyboard;
        if (tray != null) tray.Text = paused ? "FastTranslate · 划词已暂停" : "FastTranslate";
        if (pauseItem != null) pauseItem.Text = paused ? "恢复划词" : "暂停划词";
        if (!Keyboard) return;
        if (paused)
        {
            Native.UnregisterHotKey(Handle, Hotkey);
            return;
        }

        // Ignore clipboard revisions created while the application was paused.
        // 忽略暂停期间产生的剪贴板版本。
        if (ClipboardEnabled) lastClipboardRevision = ClipboardPreview.GetClipboardSequenceNumber();
        if (!Native.RegisterHotKey(Handle, Hotkey, 0x4003, (uint)Keys.F8))
        {
            View.HotkeyPreview.IsChecked = false;
            View.Status.Text = "快捷键已被占用，请关闭冲突后重新勾选。";
        }
    }

    internal void ExitApplication()
    {
        exitRequested = true;
        Close();
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        FlushDraft();
        if (captions?.Running == true && e.CloseReason is CloseReason.UserClosing or CloseReason.TaskManagerClosing)
        {
            e.Cancel = true;
            EndBeforeClose();
            return;
        }
        if ((residentPath != null || tray != null) && !exitRequested && View.CloseToTray.IsChecked == true && e.CloseReason == CloseReason.UserClosing)
        {
            e.Cancel = true;
            CancelPreview();
            Hide();
            if (tray != null && !trayHintShown)
            {
                trayHintShown = true;
                tray.ShowBalloonTip(3000, "FastTranslate 正在后台运行", "单击托盘图标打开，右键可暂停划词或退出。", ToolTipIcon.Info);
            }
        }
        base.OnFormClosing(e);
    }
}

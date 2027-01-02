using System;
using System.IO;
using System.Linq;
using System.Windows.Forms;
using UI = System.Windows.Controls;
using Wpf = System.Windows;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    private CaptionArchive history = new();
    private CaptionRecord[] allRecords = [];
    private CaptionRecord[] matching = [];

    private static void HighlightTab(UI.Button item, bool selected)
    {
        item.SetResourceReference(UI.Control.ForegroundProperty, selected ? "Accent" : "Muted");
        if (selected) item.SetResourceReference(UI.Control.BackgroundProperty, "Hover");
        else item.ClearValue(UI.Control.BackgroundProperty);
    }

    private void Navigate(Wpf.FrameworkElement page, UI.Button? navigation, string title)
    {
        CancelPreview();
        if (page != View.SettingsPage)
        {
            captions?.MountLocalModels(null);
            View.CustomKey.Clear();
            testing?.Cancel();
        }
        foreach (var part in new Wpf.FrameworkElement[]
            { View.Viewport, View.Captions, View.HistoryPage, View.SettingsPage, View.Welcome })
            part.Visibility = part == page ? Wpf.Visibility.Visible : Wpf.Visibility.Collapsed;
        foreach (var button in new[] { View.OpenText, View.OpenCaptions, View.OpenHistory, View.OpenSettings, View.OpenCost })
            HighlightTab(button, button == navigation);
        Text = "FastTranslate · " + title;
        UpdateSessionBar();
    }

    private void UpdateSessionBar()
    {
        bool active = captions?.Running == true;
        refreshUpdate?.Invoke();
        View.ActiveBar.Visibility = active && View.Captions.Visibility != Wpf.Visibility.Visible
            ? Wpf.Visibility.Visible : Wpf.Visibility.Collapsed;
        View.CurrentStatus.Text = LocalOnly ? "仅本地转写  ·  不上传音频和文字" : "AI 同传进行中  ·  " + Destination;
        if (tray != null) tray.Text = active ? "FastTranslate · 同传进行中"
            : SelectionPaused ? "FastTranslate · 划词已暂停" : "FastTranslate";
        if (View.SettingsPage.Visibility == Wpf.Visibility.Visible) ShowServiceState();
    }

    private void ShowSettings(UI.StackPanel? section = null, Wpf.FrameworkElement? pane = null)
    {
        if (Disposing || IsDisposed || !Enabled) return;
        section ??= View.Services;
        if (section != View.Models) captions?.MountLocalModels(null);
        if (section != (comparing ? View.Compare : View.Providers)) testing?.Cancel();
        Navigate(View.SettingsPage, View.OpenSettings, "设置");
        foreach (var pair in new[] { (View.Services, View.ServicesTab), (View.Providers, View.ProvidersTab),
            (View.Models, View.ModelsTab), (View.Estimate, View.EstimateTab), (View.Compare, View.CompareTab),
            (View.SelectionPrefs, View.SelectionTab), (View.Profiles, View.ProfilesTab), (View.Audio, View.AudioTab),
            (View.Appearance, View.AppearanceTab), (View.About, View.AboutTab) })
        {
            pair.Item1.Visibility = VisibleIf(pair.Item1 == section);
            HighlightTab(pair.Item2, pair.Item1 == section);
        }
        View.CustomKey.Clear();
        if (section == View.Providers) ChoosePane(pane);
        else if (section == View.Models) BindCaptionControls().MountLocalModels(View.ModelHost);
        else if (section == View.Audio) { BindCaptionControls(); CheckDevices(); }
        else if (section == View.Compare) DescribeComparison();
        else if (section == View.SelectionPrefs) RefreshTrigger();
        ShowServiceState();
        View.SettingsScroll.ScrollToTop();
        ShowMainWindow();
    }

    private void ShowCosts()
    {
        costs.FollowSession(View.LocalRecognition.IsChecked == true,
            captions?.Engine.SelectedIndex ?? originalPreferences.CaptionModel, useCustom, LocalOnly);
        ShowSettings(View.Estimate);
    }

    private void Welcome() => Navigate(View.Welcome, null, "首次使用");

    private void ShowExample()
    {
        var sample = (example++ % 3) switch
        {
            0 => ("We can get up to eight hours on a single charge.", "充一次电，最长可以用八小时。"),
            1 => ("明天上午我会再检查一遍。", "I’ll check it again tomorrow morning."),
            _ => ("I'll send you the slides this afternoon.", "我今天下午把演示文稿发给你。")
        };
        View.DemoSource.Text = sample.Item1;
        View.DemoTarget.Text = sample.Item2;
        View.Demo.Content = "下一句";
        View.DemoBlock.Visibility = Wpf.Visibility.Visible;
    }

    private void ShowCaptionHistory()
    {
        Navigate(View.HistoryPage, View.OpenHistory, "同传记录");
        ShowMainWindow();
        try
        {
            allRecords = history.Load(captions?.ActiveRecord);
            View.SearchRecords.Clear();
            FilterHistory();
        }
        catch (TranslationException e)
        {
            allRecords = [];
            FilterHistory();
            View.RecordNotice.Text = e.Message;
        }
    }

    private void FilterHistory()
    {
        var query = View.SearchRecords.Text.Trim();
        matching = query.Length == 0 ? allRecords : allRecords.Where(record =>
            record.Start.LocalDateTime.ToString("yyyy-MM-dd HH:mm").Contains(query, StringComparison.OrdinalIgnoreCase)
            || record.Mode.Contains(query, StringComparison.OrdinalIgnoreCase)
            || record.Lines.Any(line => line.Original.Contains(query, StringComparison.OrdinalIgnoreCase)
                || line.Translation.Contains(query, StringComparison.OrdinalIgnoreCase))).ToArray();
        View.RecordList.ItemsSource = matching.Select(record =>
            $"{record.Start.LocalDateTime:yyyy-MM-dd HH:mm}\n{record.Mode}  ·  {record.Lines.Length} 条").ToArray();
        View.RecordList.SelectedIndex = matching.Length == 0 ? -1 : 0;
        ShowRecord();
    }

    private CaptionRecord? SelectedRecord => View.RecordList.SelectedIndex is int index && index >= 0 && index < matching.Length
        ? matching[index] : null;

    private void ShowRecord()
    {
        var record = SelectedRecord;
        View.DuplicateRecord.IsEnabled = View.ExportRecord.IsEnabled = View.RemoveRecord.IsEnabled = record != null;
        View.RecordTitle.Text = record == null ? "同传记录" : $"{record.Mode}  ·  {record.Start.LocalDateTime:MM-dd HH:mm}";
        View.RecordNotice.Text = "仅保存在本机  ·  当前 Windows 用户加密保管";
        View.RecordBody.Text = record != null
            ? string.Join("\n\n", record.Lines.Select(line => $"{line.Time.LocalDateTime:HH:mm:ss}    {line.Original}\n{line.Translation}"))
            : allRecords.Length == 0 ? "这里会显示你保存的同传记录。可在同传结束后选择保存。" : "没有匹配的记录。";
        View.RecordBody.ScrollToHome();
    }

    private void InitializeHistory()
    {
        View.SearchRecords.TextChanged += (_, _) => FilterHistory();
        View.RecordList.SelectionChanged += (_, _) => ShowRecord();
        View.DuplicateRecord.Click += (_, _) =>
        {
            if (SelectedRecord is { } record)
                View.RecordNotice.Text = copyText(CaptionArchive.Text(record)) ? "已复制双语记录。" : "剪贴板正忙，请稍后重试。";
        };
        View.ExportRecord.Click += (_, _) =>
        {
            if (SelectedRecord is not { } record) return;
            using var save = new SaveFileDialog
            {
                Title = "导出未加密的 Markdown 记录", Filter = "Markdown 文件 (*.md)|*.md",
                FileName = $"FastTranslate-{record.Start.LocalDateTime:yyyyMMdd-HHmmss}.md"
            };
            if (save.ShowDialog(this) != DialogResult.OK) return;
            try
            {
                File.WriteAllText(save.FileName, CaptionArchive.Text(record));
                View.RecordNotice.Text = "已导出明文记录，请妥善保管。";
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException)
            {
                View.RecordNotice.Text = "导出失败，请检查文件权限。";
            }
        };
        View.RemoveRecord.Click += (_, _) =>
        {
            if (SelectedRecord is not { } record || MessageBox.Show(this, "删除选中的同传记录？此操作无法撤销。",
                "删除记录", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            try { history.Delete(record.Id); ShowCaptionHistory(); }
            catch (TranslationException e) { View.RecordNotice.Text = e.Message; }
        };
    }
}

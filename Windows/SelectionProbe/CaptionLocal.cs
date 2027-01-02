using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;

namespace FastTranslate.Windows;

internal partial class CaptionSurface
{
    private CancellationTokenSource? installation;
    private CancellationTokenSource? retry;
    private bool Local => LocalMode.IsChecked == true;
    internal bool TranscribeOnly => Local && OfflineOnly.IsChecked == true;
    private LocalSpeechModel SelectedSpeech => SpeechModel.SelectedItem as LocalSpeechModel ?? LocalSpeechModel.Models[0];

    private ContentControl? modelHost;

    // Move one live panel so downloads, progress and cancellation stay in sync between views.
    // 两个页面共用同一模型面板，保持下载、进度和取消操作同步。
    internal void MountLocalModels(ContentControl? host)
    {
        if (modelHost == host) return;
        if (modelHost == null) LocalSlot.Children.Remove(LocalPanel);
        else modelHost.Content = null;
        modelHost = host;
        if (host == null) LocalSlot.Children.Add(LocalPanel);
        else host.Content = LocalPanel;
        RefreshLocal();
    }

    private void InitializeLocal(ResidentSettings settings)
    {
        LocalMode.SetBinding(CheckBox.IsCheckedProperty, new Binding(nameof(CheckBox.IsChecked))
            { Source = owner.LocalRecognition, Mode = BindingMode.TwoWay });
        OfflineOnly.IsChecked = settings.TranscribeOnly;
        Device.SelectedIndex = settings.UseCpu ? 1 : 0;
        SpeechModel.ItemsSource = LocalSpeechModel.Models;
        SpeechModel.SelectedIndex = settings.SpeechModel;
        void Update(object sender, RoutedEventArgs args)
        {
            if (Running) return;
            RefreshSettings();
            SavePreferences();
        }
        LocalMode.Checked += Update;
        LocalMode.Unchecked += Update;
        OfflineOnly.Checked += Update;
        OfflineOnly.Unchecked += Update;
        Device.SelectionChanged += Update;
        SpeechModel.SelectionChanged += Update;
        DownloadModel.Click += async (_, _) =>
        {
            if (installation != null) { installation.Cancel(); return; }
            await Install(null);
        };
        ImportModel.Click += async (_, _) =>
        {
            var picker = new Microsoft.Win32.OpenFileDialog
            {
                Title = "导入 " + SelectedSpeech.FileName,
                Filter = "Whisper (*.bin)|*.bin",
                CheckFileExists = true
            };
            if (picker.ShowDialog() == true) await Install(picker.FileName);
        };
        DeleteModel.Click += (_, _) =>
        {
            var model = SelectedSpeech;
            if (Running || installation != null || MessageBox.Show(
                $"从本机删除 {model.FileName}？不会影响其他模型、会议记录或导入原件。",
                "删除本地识别模型", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No)
                != MessageBoxResult.Yes) return;
            try { File.Delete(model.Location); RefreshSettings(); }
            catch (Exception) { SpeechStatus.Text = "删除失败，请在模型不再使用时重试。"; }
        };
        Retry.Click += (_, _) => RetryTranslations();
    }

    private void RefreshLocal()
    {
        LocalPanel.Visibility = Local || modelHost != null ? Visibility.Visible : Visibility.Collapsed;
        LocalPanel.IsEnabled = !Running;
        OfflineOnly.Visibility = Local ? Visibility.Visible : Visibility.Collapsed;
        CloudMode.Visibility = Local ? Visibility.Collapsed : Visibility.Visible;
        TranslationOptions.Visibility = TranscribeOnly ? Visibility.Collapsed : Visibility.Visible;
        Drafts.IsEnabled = Target.IsEnabled = !TranscribeOnly;
        bool busy = installation != null;
        Device.IsEnabled = SpeechModel.IsEnabled = ImportModel.IsEnabled = !busy;
        DownloadModel.Content = busy ? "取消" : SelectedSpeech.Installed ? "重新下载" : "下载模型";
        DownloadModel.ToolTip = SelectedSpeech.Url;
        ImportModel.ToolTip = $"导入 {SelectedSpeech.FileName}，自动校验 SHA-256";
        DeleteModel.Visibility = SelectedSpeech.Installed && !busy ? Visibility.Visible : Visibility.Collapsed;
        ModelProgress.Visibility = busy ? Visibility.Visible : Visibility.Collapsed;
        if (!busy)
            SpeechStatus.Text = (SelectedSpeech.Installed ? "已安装，启动时校验 SHA-256。" : "首次使用请从 Hugging Face 下载或导入文件。")
                + (Device.SelectedIndex == 1 ? "纯 CPU 建议用 Base。" : "GPU 不可用时自动改用 CPU。");
    }

    private async Task Install(string? source)
    {
        if (Running || disposed || installation != null) return;
        var model = SelectedSpeech;
        using var pending = new CancellationTokenSource();
        installation = pending;
        ModelProgress.Value = 0;
        RefreshSettings();
        string stage = source == null ? "正在下载并校验" : "正在导入并校验";
        SpeechStatus.Text = stage + " " + model.FileName;
        var progress = new Progress<int>(percent =>
        {
            if (disposed || pending != installation) return;
            ModelProgress.Value = percent;
            SpeechStatus.Text = $"{stage} {model.FileName}  ·  {percent}%";
        });
        string? failure = null;
        try { await Task.Run(() => model.InstallAsync(source, progress, pending.Token)); }
        catch (TranslationException e) { failure = e.Message; }
        catch (OperationCanceledException) when (pending.IsCancellationRequested) { failure = "已取消。"; }
        catch (Exception) { failure = "模型安装失败，请检查网络、磁盘空间和访问权限，或导入 " + model.FileName; }
        finally
        {
            installation = null;
            if (!disposed)
            {
                RefreshSettings();
                if (failure != null) SpeechStatus.Text = failure;
            }
        }
    }

    private void RetryTranslations()
    {
        if (Running || disposed || session == null) return;
        var pending = session.Rows.Where(r => r.Translation.Length == 0).ToArray();
        if (pending.Length == 0) return;
        try
        {
            var provider = selectedProfile();
            var credential = provider == null ? TranslationCredential.Read() : "";
            string target = provider?.Authority ?? "百炼";
            if (MessageBox.Show($"把本次会话的 {pending.Length} 条未译原文发送给 {target} 补译？可能产生文字接口费用。",
                "补译本次会话", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No)
                != MessageBoxResult.Yes) return;
            retry = new CancellationTokenSource();
            Completion = RetryAsync(session, pending, credential, provider, retry);
        }
        catch (TranslationException e) { Feedback(e.Message + " 请先配置翻译服务。"); }
    }

    private async Task RetryAsync(CaptionSession current, CaptionRow[] pending, string credential,
        CompatibleProfile? provider, CancellationTokenSource request)
    {
        try
        {
            Render();
            await current.RetryAsync(pending, credential, provider, request.Token);
        }
        finally
        {
            request.Dispose();
            retry = null;
            if (!disposed)
            {
                int completed = pending.Count(row => row.Translation.Length != 0);
                Feedback(current.SaveWarning.Length == 0 ? $"已补译 {completed} / {pending.Length} 条" : current.SaveWarning);
                Render();
            }
        }
    }
}

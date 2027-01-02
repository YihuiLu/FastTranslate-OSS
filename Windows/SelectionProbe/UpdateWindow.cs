using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    private Action? refreshUpdate;

    // Check immediately before download and again before handing over. A session can start mid-transfer.
    // 下载前和交接前都检查，避免打断下载期间新开始的同传。
    internal bool CanRestartForUpdate()
    {
        if (IsDisposed || Disposing || exitRequested) return false;
        string? warning = null;
        if (captions?.UpdateBusy == true || closingCaptions)
            warning = "请先结束同传或等待本地模型准备完毕。";
        else if (captions?.Unsaved == true)
            warning = "同传记录尚未保存。请在同传页保存记录后再更新。";
        else if (pending != null || inline != null || testing != null || !Enabled)
            warning = "还有任务正在进行，请稍后更新。";
        else if (View.Glossary.Text.Replace("\r\n", "\n") != (View.ActiveGlossary?.Text ?? "").Replace("\r\n", "\n"))
            warning = "术语表尚未保存，请先到「风格与术语」保存修改。";
        else if (View.ResultText.Text.Length > 0)
            warning = "译文尚在窗口中，请先复制需要保留的内容并清空原文。";
        else
        {
            FlushDraft();
            try
            {
                if (draftPending || (View.SourceText.Text.Length > 0 && (View.KeepDraft.IsChecked != true ||
                    draftStore?.Restore(DateTimeOffset.UtcNow)?.Text != View.SourceText.Text)))
                    warning = "原文尚未保存。请先保留原文并清空输入框，或开启加密草稿。";
            }
            catch (Exception e) when (DraftStore.StorageError(e)) { warning = "无法确认原文已保存，请保留原文后重试。"; }
        }
        if (warning == null && !Persist()) warning = "设置保存失败，请检查用户目录权限。";
        if (warning == null) return true;
        View.UpdateStatus.Text = warning;
        return false;
    }

    // Bound only by the interactive entry point. Tests, setup and speech workers never schedule requests.
    // 仅交互入口绑定更新。测试、安装器与语音进程不会自动请求。
    internal void InitializeUpdates(UpdateService? fixture = null)
    {
        if (residentPath == null) return;
        var service = fixture ?? new UpdateService(Path.GetDirectoryName(residentPath)!);
        bool installed = fixture == null && UpdateHandoff.Installed;
        ReleasePackage? available = null;
        string? downloaded = null;
        CancellationTokenSource? automatic = null, manual = null, transfer = null;
        bool wasRunning = false;
        View.AutomaticUpdates.IsChecked = service.Enabled;
        View.UpdatePolicy.Text = installed
            ? "确认更新后将下载、验证并重启应用。安装包未签名，请留意 Windows 安全提示。保留旧版本和已保存数据。"
            : "便携版仅下载并验证安装包，请稍后自行安装。安装包未签名，请留意 Windows 安全提示。";

        void Refresh()
        {
            bool running = captions?.Running == true;
            bool checking = automatic != null || manual != null;
            bool show = available != null && !running;
            bool finished = wasRunning && !running;
            wasRunning = running;
            if (running) transfer?.Cancel();
            View.OpenSettings.Content = show ? "设置 · 新版" : "设置";
            View.AboutTab.Content = show ? "关于与支持 · 新版" : "关于与支持";
            View.CheckUpdate.IsEnabled = !checking && !running && transfer == null;
            View.UpdateOffer.Visibility = show ? Visibility.Visible : Visibility.Collapsed;
            View.UpdateBar.Visibility = show && transfer == null && !checking && !View.About.IsVisible
                ? Visibility.Visible : Visibility.Collapsed;
            View.DownloadUpdate.IsEnabled = !checking && !running;
            View.DownloadUpdate.Content = transfer != null ? "取消更新"
                : installed ? "立即更新并重启" : downloaded == null ? "下载并校验" : "打开所在文件夹";
            View.SkipUpdate.IsEnabled = View.SnoozeUpdate.IsEnabled = !checking && transfer == null;
            if (finished) _ = Check(true);
        }

        void Offer(ReleasePackage? result)
        {
            if (available != result) downloaded = null;
            available = result;
            if (result == null) return;
            View.UpdateTitle.Text = $"发现新版 FastTranslate {result.Tag}";
            View.NewVersion.Text = $"{result.Tag}   ·   {result.Size / 1048576d:F1} MB";
            View.ReleaseNotes.Text = result.Notes.Length == 0 ? "本次更新未附带说明。" : result.Notes;
        }

        void Dismiss(bool skip)
        {
            if (available == null || transfer != null) return;
            try
            {
                service.Dismiss(available.Tag, skip);
                View.UpdateStatus.Text = skip ? $"已跳过 {available.Tag}。手动检查仍可查看。" : "24 小时后再次打开应用时提醒。";
                Offer(null);
                Refresh();
            }
            catch (Exception) { View.UpdateStatus.Text = "未能保存提醒设置，请检查用户目录。"; }
        }

        refreshUpdate = Refresh;
        View.About.IsVisibleChanged += (_, _) => Refresh();
        View.ViewUpdate.Click += (_, _) => ShowSettings(View.About);
        View.SkipUpdate.Click += (_, _) => Dismiss(true);
        View.SnoozeBanner.Click += (_, _) => Dismiss(false);
        View.SnoozeUpdate.Click += (_, _) => Dismiss(false);
        View.AutomaticUpdates.Click += (_, _) =>
        {
            bool enabled = View.AutomaticUpdates.IsChecked == true;
            if (!enabled) automatic?.Cancel();
            try
            {
                service.Enable(enabled);
                if (!enabled && transfer == null) Offer(null);
                View.UpdateStatus.Text = enabled ? "下次打开应用时将按计划检查。" : "自动检查和使用统计已关闭。";
                Refresh();
            }
            catch (Exception)
            {
                View.AutomaticUpdates.IsChecked = service.Enabled;
                View.UpdateStatus.Text = "未能保存设置，请检查本机用户目录的写入权限。";
            }
        };
        async Task Check(bool scheduled)
        {
            if (automatic != null || manual != null || transfer != null || IsDisposed || Disposing || exitRequested ||
                captions?.Running == true || (scheduled && !service.Due)) return;
            using var request = new CancellationTokenSource();
            if (scheduled) automatic = request;
            else manual = request;
            Refresh();
            if (!scheduled) View.UpdateStatus.Text = "正在检查更新…";
            try
            {
                var result = await service.CheckAsync(scheduled, request.Token);
                if (request.IsCancellationRequested || IsDisposed) return;
                Offer(result);
                View.UpdateStatus.Text = result == null
                    ? scheduled ? "" : $"未发现更高版本 · {Setup.InstallVersion}" : "已验证更新清单。";
            }
            catch (Exception)
            {
                if (!request.IsCancellationRequested && !IsDisposed)
                {
                    Offer(null);
                    View.UpdateStatus.Text = "暂时无法检查更新，请稍后重试。";
                }
            }
            finally
            {
                if (scheduled) automatic = null;
                else manual = null;
                if (!IsDisposed) Refresh();
            }
        }
        Shown += async (_, _) => await Check(true);
        Activated += async (_, _) => await Check(true);
        View.CheckUpdate.Click += async (_, _) => await Check(false);
        View.DownloadUpdate.Click += async (_, _) =>
        {
            if (available == null) return;
            if (transfer != null) { transfer.Cancel(); return; }
            if (installed && !CanRestartForUpdate()) return;
            using var request = new CancellationTokenSource();
            transfer = request;
            Refresh();
            try
            {
                if (downloaded == null || !File.Exists(downloaded))
                {
                    View.UpdateStatus.Text = "正在连接下载站点…";
                    var progress = new Progress<int>(percent =>
                    {
                        if (transfer == request && !IsDisposed && percent < 100)
                            View.UpdateStatus.Text = $"正在下载 {percent}%";
                    });
                    downloaded = await service.DownloadAsync(available, progress, request.Token);
                    request.Token.ThrowIfCancellationRequested();
                    if (IsDisposed) return;
                    View.UpdateStatus.Text = "已校验安装包。";
                    if (!installed) return;
                }
                if (!installed)
                {
                    var explorer = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");
                    Process.Start(new ProcessStartInfo(explorer)
                    {
                        UseShellExecute = false, ArgumentList = { Path.GetDirectoryName(downloaded)! }
                    });
                    return;
                }
                View.UpdateStatus.Text = "正在准备重启，请确认 Windows 安全提示…";
                if (await UpdateHandoff.BeginAsync(downloaded, available, CanRestartForUpdate, request.Token))
                    ExitApplication();
            }
            catch (Exception)
            {
                if (!IsDisposed)
                {
                    if (!request.IsCancellationRequested) downloaded = null;
                    View.UpdateStatus.Text = request.IsCancellationRequested ? "更新已取消，仍可稍后重试。"
                        : "更新未完成。请检查网络、安装包和系统提示后重试。原版本仍可使用。";
                }
            }
            finally
            {
                transfer = null;
                if (!IsDisposed) Refresh();
            }
        };
        FormClosed += (_, _) => { refreshUpdate = null; automatic?.Cancel(); manual?.Cancel(); transfer?.Cancel(); };
    }
}

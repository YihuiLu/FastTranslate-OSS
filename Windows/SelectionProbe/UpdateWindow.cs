using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    // Bound only by the interactive entry point. Tests, setup and speech workers never schedule requests.
    // 仅交互入口绑定更新。测试、安装器与语音进程不会自动请求。
    internal void InitializeUpdates(UpdateService? fixture = null)
    {
        if (residentPath == null) return;
        var service = fixture ?? new UpdateService(Path.GetDirectoryName(residentPath)!);
        ReleasePackage? available = null;
        string? downloaded = null;
        CancellationTokenSource? automatic = null, manual = null, transfer = null;
        View.AutomaticUpdates.IsChecked = service.Enabled;
        View.AutomaticUpdates.Click += (_, _) =>
        {
            bool enabled = View.AutomaticUpdates.IsChecked == true;
            if (!enabled) automatic?.Cancel();
            try
            {
                service.Enable(enabled);
                View.UpdateStatus.Text = enabled ? "下次打开应用时将按计划检查。" : "自动检查和使用统计已关闭。";
            }
            catch (Exception)
            {
                View.AutomaticUpdates.IsChecked = service.Enabled;
                View.UpdateStatus.Text = "未能保存设置，请检查本机用户目录的写入权限。";
            }
        };
        async Task Check(bool scheduled)
        {
            if (automatic != null || manual != null || transfer != null ||
                (scheduled && (!service.Due || captions?.Running == true))) return;
            using var request = new CancellationTokenSource();
            if (scheduled) automatic = request;
            else manual = request;
            View.CheckUpdate.IsEnabled = false;
            View.DownloadUpdate.IsEnabled = false;
            if (!scheduled) View.UpdateStatus.Text = "正在检查更新…";
            try
            {
                var result = await service.CheckAsync(scheduled, request.Token);
                if (request.IsCancellationRequested || IsDisposed) return;
                if (available != result) downloaded = null;
                available = result;
                View.OpenSettings.Content = result == null ? "设置" : "设置 · 新版";
                View.AboutTab.Content = result == null ? "关于与支持" : "关于与支持 · 新版";
                View.DownloadUpdate.Visibility = result == null ? Visibility.Collapsed : Visibility.Visible;
                View.DownloadUpdate.Content = downloaded == null ? "下载并校验" : "打开所在文件夹";
                View.UpdateStatus.Text = result == null ? $"未发现更高版本 · {Setup.Version}"
                    : $"发现 {result.Version}  ·  {result.Size / 1048576d:F1} MB。下载自 GitHub，失败时尝试 Gitee。安装包未签名，下载后需手动安装。";
            }
            catch (Exception)
            {
                if (!request.IsCancellationRequested && !IsDisposed)
                    View.UpdateStatus.Text = "暂时无法检查更新，请稍后重试。";
            }
            finally
            {
                if (scheduled) automatic = null;
                else manual = null;
                if (!IsDisposed) View.CheckUpdate.IsEnabled = View.DownloadUpdate.IsEnabled = true;
            }
        }
        Shown += async (_, _) => await Check(true);
        Activated += async (_, _) => await Check(true);
        View.CheckUpdate.Click += async (_, _) => await Check(false);
        View.DownloadUpdate.Click += async (_, _) =>
        {
            if (available == null) return;
            if (transfer != null) { transfer.Cancel(); return; }
            if (downloaded != null && File.Exists(downloaded))
            {
                try
                {
                    var explorer = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe");
                    Process.Start(new ProcessStartInfo(explorer)
                    {
                        UseShellExecute = false, ArgumentList = { Path.GetDirectoryName(downloaded)! }
                    });
                }
                catch (Exception) { View.UpdateStatus.Text = "请在文件资源管理器中打开 " + Path.GetDirectoryName(downloaded); }
                return;
            }
            downloaded = null;
            using var request = new CancellationTokenSource();
            transfer = request;
            View.DownloadUpdate.Content = "取消下载";
            View.CheckUpdate.IsEnabled = false;
            View.UpdateStatus.Text = "正在连接下载站点…";
            try
            {
                var progress = new Progress<int>(percent =>
                {
                    if (transfer == request && !IsDisposed) View.UpdateStatus.Text = $"正在下载 {percent}%";
                });
                downloaded = await service.DownloadAsync(available, progress, request.Token);
                if (!IsDisposed) View.UpdateStatus.Text = "已校验安装包。请保存原文、结束同传并从托盘退出，再打开 " + available.Filename;
            }
            catch (Exception)
            {
                if (!IsDisposed) View.UpdateStatus.Text = request.IsCancellationRequested ? "已取消下载。" : "下载或校验失败，未打开安装包。请稍后重试。";
            }
            finally
            {
                transfer = null;
                if (!IsDisposed)
                {
                    View.CheckUpdate.IsEnabled = true;
                    View.DownloadUpdate.Content = downloaded == null ? "重新下载" : "打开所在文件夹";
                }
            }
        };
        FormClosed += (_, _) => { automatic?.Cancel(); manual?.Cancel(); transfer?.Cancel(); };
    }
}

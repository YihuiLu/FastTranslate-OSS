using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Windows.Forms;

namespace FastTranslate.Windows;

// The standalone distribution installs a verified copy of itself; portable builds bypass setup.
// 独立分发包安装校验过的自身副本，便携构建跳过安装。
internal static class Setup
{
    internal static bool TryRun()
    {
        var source = Environment.ProcessPath!;
        if (!Path.GetFileName(source).StartsWith("FastTranslate-Setup", StringComparison.OrdinalIgnoreCase)) return false;
        using var notices = typeof(Setup).Assembly.GetManifestResourceStream("FastTranslate.Windows.Notices.txt");
        if (notices == null) return false;
        string version = typeof(Setup).Assembly.GetName().Version!.ToString(3);
        string title = "安装 FastTranslate " + version;
        using var mutex = new System.Threading.Mutex(false, @"Local\FastTranslate.Setup");
        try
        {
            try { if (!mutex.WaitOne(0)) return true; }
            catch (System.Threading.AbandonedMutexException) { }
            bool Running() => Process.GetProcessesByName("FastTranslate").Any(p => p.SessionId == Process.GetCurrentProcess().SessionId);
            while (Running())
            {
                if (MessageBox.Show("请先保存原文、结束同传，再右键托盘图标退出 FastTranslate。安装程序不会关闭正在运行的应用。",
                    title, MessageBoxButtons.RetryCancel, MessageBoxIcon.Information) != DialogResult.Retry) return true;
            }
            if (MessageBox.Show("为当前用户安装 FastTranslate，更新桌面和开始菜单快捷方式。\n\n保留原来的设置、密钥、会议记录及旧版本。安装完成后启动应用。",
                title, MessageBoxButtons.OKCancel, MessageBoxIcon.Information) != DialogResult.OK) return true;
            var folder = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (!Path.IsPathFullyQualified(folder) || Running()) throw new IOException();
            var destination = Path.Combine(folder, "Programs", "FastTranslate", version);
            var path = Install(source, notices, destination,
                [Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Environment.GetFolderPath(Environment.SpecialFolder.Programs)]);
            Process.Start(new ProcessStartInfo(path) { WorkingDirectory = destination, UseShellExecute = true });
        }
        catch (Exception)
        {
            MessageBox.Show("安装或启动未完成。请检查磁盘空间、安装目录权限和同版本文件，退出 FastTranslate 后重试。原有版本仍可单独启动。",
                title, MessageBoxButtons.OK, MessageBoxIcon.Error);
            Environment.ExitCode = 1;
        }
        return true;
    }

    private static byte[] Hash(string path)
    {
        using var file = File.OpenRead(path);
        return SHA256.HashData(file);
    }

    internal static string Install(string source, Stream notices, string target, string[] shortcutFolders)
    {
        string exe = Path.Combine(target, "FastTranslate.exe");
        string staging = target + "." + Guid.NewGuid().ToString("N") + ".tmp";
        var changed = new List<(string Path, byte[]? Previous)>();
        try
        {
            Directory.CreateDirectory(staging);
            string copy = Path.Combine(staging, "FastTranslate.exe");
            File.Copy(source, copy);
            string licenses = Path.Combine(staging, "ThirdPartyNotices.txt");
            using (var file = File.Create(licenses)) notices.CopyTo(file);
            if (!Hash(copy).SequenceEqual(Hash(source))) throw new IOException();
            if (Directory.Exists(target))
            {
                if (!Hash(copy).SequenceEqual(Hash(exe)) ||
                    !Hash(licenses).SequenceEqual(Hash(Path.Combine(target, "ThirdPartyNotices.txt")))) throw new IOException();
            }
            else Directory.Move(staging, target);

            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true)!)!;
            foreach (var folder in shortcutFolders.Distinct(StringComparer.OrdinalIgnoreCase))
            {
                if (!Path.IsPathFullyQualified(folder)) throw new IOException();
                Directory.CreateDirectory(folder);
                var link = Path.Combine(folder, "FastTranslate.lnk");
                byte[]? old = null;
                if (File.Exists(link))
                {
                    string previous = shell.CreateShortcut(link).TargetPath;
                    if (!Path.GetFileName(previous).Equals("FastTranslate.exe", StringComparison.OrdinalIgnoreCase))
                        throw new IOException();
                    old = File.ReadAllBytes(link);
                }
                var temp = Path.Combine(folder, "FastTranslate-" + Guid.NewGuid().ToString("N") + ".lnk");
                try
                {
                    var shortcut = shell.CreateShortcut(temp);
                    shortcut.TargetPath = exe;
                    shortcut.WorkingDirectory = target;
                    shortcut.IconLocation = exe + ",0";
                    shortcut.Save();
                    if (!string.Equals((string)shell.CreateShortcut(temp).TargetPath, exe, StringComparison.OrdinalIgnoreCase))
                        throw new IOException();
                    File.Move(temp, link, true);
                    changed.Add((link, old));
                }
                finally { File.Delete(temp); }
            }
            return exe;
        }
        catch
        {
            foreach (var (path, previous) in changed)
            {
                if (previous == null) File.Delete(path);
                else File.WriteAllBytes(path, previous);
            }
            throw;
        }
        finally { if (Directory.Exists(staging)) Directory.Delete(staging, recursive: true); }
    }
}

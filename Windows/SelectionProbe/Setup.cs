using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace FastTranslate.Windows;

// The standalone distribution installs a verified copy of itself; portable builds bypass setup.
// 独立分发包安装校验过的自身副本，便携构建跳过安装。
internal static class Setup
{
    internal static string Version
    {
        get
        {
            var app = typeof(Setup).Assembly;
            string numeric = app.GetName().Version!.ToString(3);
            string? label = app.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
            // Only clean, numbered preview labels may extend the installation directory.
            // 安装目录仅接受与程序集版本匹配且带数字序号的试用版标签。
            return label != null && Regex.IsMatch(label, @"\A" + Regex.Escape(numeric) + @"-preview\.[1-9][0-9]*\z")
                ? label : numeric;
        }
    }

    internal static string UpdateTag
    {
        get
        {
            var assembly = typeof(Setup).Assembly;
            var tag = assembly.GetCustomAttributes<AssemblyMetadataAttribute>().Single(a => a.Key == "ReleaseTag").Value;
            string numeric = assembly.GetName().Version!.ToString(3);
            if (tag == null || !Regex.IsMatch(tag, @"\Av" + Regex.Escape(numeric) + @"(?:-beta\.[1-9][0-9]{0,8})?\z"))
                throw new InvalidDataException();
            return tag;
        }
    }

    internal static string InstallVersion => Version.Contains("-preview.") ? Version : UpdateTag[1..];

    internal static bool TryRun(string[] args)
    {
        var source = Environment.ProcessPath!;
        bool installer = Path.GetFileName(source).StartsWith("FastTranslate-Setup", StringComparison.OrdinalIgnoreCase);
        bool unattended = args is ["--install-current-user"];
        if (args is ["--check-package"] or ["--check-startup"])
        {
            Environment.ExitCode = PackageCheck.Run(source, args[0] == "--check-package");
            return true;
        }
        int parent = 0;
        bool updating = installer && args is ["--apply-update", var id] && int.TryParse(id, out parent) && parent > 0;
        if (args.Length != 0)
        {
            // Require an exact explicit switch and the standalone installer. Never accept a custom target.
            // 只接受独立安装器与完整的显式参数，不接受自定义目标路径。
            if ((!unattended && !updating) || !installer) { Environment.ExitCode = 2; return true; }
        }
        if (!installer) return false;
        using var notices = typeof(Setup).Assembly.GetManifestResourceStream("FastTranslate.Windows.Notices.txt");
        if (notices == null) { Environment.ExitCode = 2; return true; }
        string title = "安装 FastTranslate " + InstallVersion;
        string? previous = null;
        bool Running() => Process.GetProcessesByName("FastTranslate").Any(p =>
            unattended || p.SessionId == Process.GetCurrentProcess().SessionId);
        using var mutex = new System.Threading.Mutex(false, @"Local\FastTranslate.Setup");
        try
        {
            try
            {
                if (!mutex.WaitOne(0)) { Environment.ExitCode = 3; return true; }
            }
            catch (System.Threading.AbandonedMutexException) { }
            if (updating)
            {
                previous = UpdateHandoff.WaitForExit(source, parent);
                if (previous == null) { Environment.ExitCode = 3; return true; }
            }
            while (Running())
            {
                if (updating) throw new IOException();
                if (unattended) { Environment.ExitCode = 3; return true; }
                if (MessageBox.Show("请先保存原文、结束同传，再右键托盘图标退出 FastTranslate。安装程序不会关闭正在运行的应用。",
                    title, MessageBoxButtons.RetryCancel, MessageBoxIcon.Information) != DialogResult.Retry) return true;
            }
            if (!unattended && !updating && MessageBox.Show("为当前用户安装 FastTranslate，更新桌面和开始菜单快捷方式。\n\n保留原来的设置、密钥、会议记录及旧版本。安装完成后启动应用。\n\n请先阅读 Windows SDK 组件许可 https://aka.ms/WinSDKLicenseURL\n同意适用于这些组件的条款后，点击「确定」安装。",
                title, MessageBoxButtons.OKCancel, MessageBoxIcon.Information, MessageBoxDefaultButton.Button2) != DialogResult.OK) return true;
            var folder = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (!Path.IsPathFullyQualified(folder) || Running()) throw new IOException();
            var destination = Path.Combine(folder, "Programs", "FastTranslate", InstallVersion);
            Install(source, notices, destination,
                [Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Environment.GetFolderPath(Environment.SpecialFolder.Programs)],
                unattended ? null : UpdateHandoff.Launch);
        }
        catch (Exception)
        {
            if (previous != null)
            {
                try { if (!Running()) UpdateHandoff.Launch(previous); }
                catch (Exception) { /* Keep the old installation available. / 仍可手动打开旧版本。 */ }
            }
            if (!unattended && (!updating || previous != null))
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

    internal static string Install(string source, Stream notices, string target, string[] shortcutFolders, Action<string>? launch = null)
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
            launch?.Invoke(exe);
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

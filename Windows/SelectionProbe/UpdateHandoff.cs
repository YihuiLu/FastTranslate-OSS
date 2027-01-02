using System;
using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

namespace FastTranslate.Windows;

// A per-download rendezvous keeps the current app alive until the OS accepts the new installer.
// 每次下载单独握手，系统允许新安装器运行之前保留当前应用。
internal static class UpdateHandoff
{
    private static string Local => Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
    private static string Root => Path.Combine(Local, "Programs", "FastTranslate");

    private static bool Same(string? a, string b) => string.Equals(a, b, StringComparison.OrdinalIgnoreCase);

    internal static bool Installed => Same(Environment.ProcessPath,
        Path.Combine(Root, Setup.InstallVersion, "FastTranslate.exe"));

    private static string Channel(string path, string version, int parent)
    {
        string id = Path.GetFileName(Path.GetDirectoryName(path)) ?? "";
        string expected = Path.Combine(Local, "FastTranslate", "Updates", id, $"FastTranslate-Setup-{version}-x64.exe");
        if (!Guid.TryParseExact(id, "N", out _) || !Same(path, expected) || !Path.IsPathFullyQualified(Local))
            throw new InvalidDataException();
        return $@"Local\FastTranslate.Update.{parent}.{id}";
    }

    internal static async Task<bool> BeginAsync(string path, ReleasePackage package, Func<bool> safe, CancellationToken token)
    {
        if (!Installed || !package.NewerThan(Setup.UpdateTag)) throw new InvalidDataException();
        string name = Channel(path, package.Version, Environment.ProcessId);
        using var ready = new EventWaitHandle(false, EventResetMode.ManualReset, name + ".ready", out bool created);
        using var proceed = new EventWaitHandle(false, EventResetMode.ManualReset, name + ".proceed", out bool unique);
        if (!created || !unique) throw new IOException();
        // Recheck the exact file and pin it read-only through ShellExecute, including OS security prompts.
        // 再次校验实际文件并保持只读锁，保留系统启动时的安全确认。
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 65536, true);
        if (file.Length != package.Size || !CryptographicOperations.FixedTimeEquals(
            await SHA256.HashDataAsync(file, token), Convert.FromHexString(package.Digest))) throw new InvalidDataException();
        if (!safe()) return false;
        token.ThrowIfCancellationRequested();
        using var child = Process.Start(new ProcessStartInfo(path)
        {
            UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(path)!,
            ArgumentList = { "--apply-update", Environment.ProcessId.ToString() }
        }) ?? throw new IOException();
        var timeout = Stopwatch.StartNew();
        while (!ready.WaitOne(0))
        {
            if (child.HasExited || timeout.Elapsed > TimeSpan.FromSeconds(45)) throw new IOException();
            await Task.Delay(120, token);
        }
        token.ThrowIfCancellationRequested();
        if (child.HasExited || !safe()) return false;
        return proceed.Set();
    }

    // The installer never receives a path or command from the caller. No process is force-closed.
    // 安装器不从调用方接收路径或命令，不强制关闭进程。
    internal static string? WaitForExit(string source, int parentId)
    {
        using var parent = Process.GetProcessById(parentId);
        using var self = Process.GetCurrentProcess();
        string name = Channel(source, Setup.Version, parentId);
        string? previous = parent.MainModule?.FileName;
        string? installed = Path.GetFileName(Path.GetDirectoryName(previous));
        if (parent.SessionId != self.SessionId || previous == null || installed == null ||
            !Same(previous, Path.Combine(Root, installed, "FastTranslate.exe")) ||
            !ReleasePackage.IsNewer(Setup.UpdateTag, installed)) return null;
        using var ready = EventWaitHandle.OpenExisting(name + ".ready");
        using var proceed = EventWaitHandle.OpenExisting(name + ".proceed");
        if (!ready.Set() || !proceed.WaitOne(55_000) || !parent.WaitForExit(30_000)) return null;
        return previous;
    }

    internal static void Launch(string path)
    {
        using var app = Process.Start(new ProcessStartInfo(path)
            { WorkingDirectory = Path.GetDirectoryName(path)!, UseShellExecute = true }) ?? throw new IOException();
        var timeout = Stopwatch.StartNew();
        while (timeout.Elapsed < TimeSpan.FromSeconds(45))
        {
            if (app.WaitForExit(250)) throw new IOException();
            app.Refresh();
            if (app.MainWindowHandle != 0 && app.Responding && !app.WaitForExit(1200)) return;
        }
        throw new TimeoutException();
    }
}

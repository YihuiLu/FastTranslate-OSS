using FastTranslate.Windows;
using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    private const string RestartSample = "草稿 🌎\r\nBattery 85%";

    private static int RunDraftWindow(string folder)
    {
        Forms.Application.SetHighDpiMode(Forms.HighDpiMode.PerMonitorV2);
        Forms.Application.EnableVisualStyles();
        using var form = new Probe(true, Path.Combine(folder, "settings.json"));
        using var timeout = new Forms.Timer { Interval = 20_000 };
        timeout.Tick += (_, _) => form.ExitApplication();
        form.Shown += (_, _) =>
        {
            form.View.SourceText.Text = RestartSample;
            File.WriteAllText(Path.Combine(folder, "ready"), "");
            timeout.Start();
        };
        form.VisibleChanged += (_, _) =>
        {
            if (!form.Visible && !form.Disposing && !form.IsDisposed)
                form.BeginInvoke((Action)(() => form.ExitApplication()));
        };
        Forms.Application.Run(form);
        return 0;
    }

    private static void CheckRecovery(string folder)
    {
        var path = Path.Combine(folder, "settings.json");
        var store = new DraftStore(folder);
        var now = DateTimeOffset.UtcNow;
        store.Save(new(now, RestartSample), now);
        var bytes = File.ReadAllBytes(store.FilePath);
        Check(!Encoding.UTF8.GetString(bytes).Contains("Battery") && store.Restore(now)?.Text == RestartSample,
            "draft round trips with emoji and line breaks without plaintext");
        Check(store.Restore(now.AddHours(24).AddTicks(-1)) != null && store.Restore(now.AddHours(24)) == null &&
            !File.Exists(store.FilePath), "24h expiry uses editing time, never read time");
        File.WriteAllBytes(store.FilePath, [0, 1, 2]);
        Check(store.Restore(now) == null && !File.Exists(store.FilePath), "corrupt draft discarded");
        File.WriteAllBytes(store.FilePath + ".tmp", bytes);
        Check(store.Restore(now)?.Text == RestartSample && !File.Exists(store.FilePath + ".tmp"),
            "recover an interrupted complete write");
        File.WriteAllBytes(store.FilePath + ".tmp", [0, 1, 2]);
        Check(store.Restore(now)?.Text == RestartSample, "partial file cannot replace a valid encrypted original");
        store.Clear();

        // The process handle belongs only to this newly launched isolated fixture.
        // 仅向本次创建的独立样例进程发出关闭消息，绝不操作已安装的应用。
        var start = new ProcessStartInfo(Environment.ProcessPath!) { UseShellExecute = false, CreateNoWindow = true };
        start.ArgumentList.Add("--draft-window");
        start.ArgumentList.Add(folder);
        using (var child = Process.Start(start)!)
        {
            Check(SpinWait.SpinUntil(() => File.Exists(Path.Combine(folder, "ready")), 15000),
                "isolated draft process ready");
            child.Refresh();
            Check(child.CloseMainWindow() && child.WaitForExit(12000) && child.ExitCode == 0,
                "reproduce external close with an isolated process and a fresh edit");
        }
        using (var form = new Probe(true, path))
        {
            form.ShowMainWindow();
            var view = form.View;
            Check(view.SourceText.Text == RestartSample && view.ResultText.Text == "" && view.Translate.IsEnabled &&
                view.DraftStatus.Text.Contains("未发送"), "restart restores exactly the unsent original");
            Press(view.ClearSource);
            Check(!File.Exists(store.FilePath) && view.SourceText.Text.Length == 0, "clearing removes the draft immediately");
            view.SourceText.Text = RestartSample;
            form.Close();
            Check(!form.Visible && store.Restore(DateTimeOffset.UtcNow)?.Text == RestartSample, "tray close flushes pending edit");
            form.ShowMainWindow();
            view.KeepDraft.IsChecked = false;
            Check(!store.Enabled && !File.Exists(store.FilePath) && view.SourceText.Text == RestartSample,
                "disabling removes persisted draft only");
            view.SourceText.Text += " changed";
            form.ExitApplication();
        }
        using (var form = new Probe(true, path))
        {
            form.ShowMainWindow();
            var view = form.View;
            Check(view.SourceText.Text == "" && view.KeepDraft.IsChecked == false && !File.Exists(store.FilePath),
                "opt out survives restart");
            view.KeepDraft.IsChecked = true;
            view.SourceText.Text = "85% 😀";
            form.Close();
            form.ShowMainWindow();
            Check(store.Enabled && File.Exists(store.FilePath), "re-enabled storage flushes on hide");
            Press(view.Translate);
            Check(view.ResultText.Text == "85% 😀" && !File.Exists(store.FilePath), "successful translation retires the submitted draft");
            view.SourceText.Text = "new input";
            form.ExitApplication();
            Check(store.Restore(DateTimeOffset.UtcNow)?.Text == "new input", "subsequent edits survive explicit exit");
        }
    }

    private static void CheckSetup(string folder)
    {
        var folders = new[] { Path.Combine(folder, "desktop"), Path.Combine(folder, "programs") };
        var source = Path.Combine(folder, "test.exe");
        File.WriteAllBytes(source, [1, 2, 3]);
        string Run(string version, string[] links) =>
            Setup.Install(source, new MemoryStream([4, 5, 6]), Path.Combine(folder, version), links);
        var old = Run("v1", folders);
        string profile = Path.Combine(folder, "profile");
        var draft = new DraftStore(profile);
        var now = DateTimeOffset.UtcNow;
        draft.Save(new Draft(now, "Battery 85%"), now);
        var archive = new CaptionArchive(Path.Combine(profile, "CaptionRecords"));
        var line = new CaptionLine(now, "Battery", "电池");
        archive.Save(new CaptionRecord(Guid.NewGuid(), now, "Demo", [line]));
        var credential = new CredentialFile(Path.Combine(profile, "Credentials", "fixture.dpapi"), text => text);
        string sample = Guid.NewGuid().ToString();
        credential.Save(sample);

        var link = Path.Combine(folders[0], "FastTranslate.lnk");
        byte[] shortcut = File.ReadAllBytes(link);
        File.WriteAllBytes(source, [4, 5, 6]);
        bool refused = false;
        try { Run("v1", folders); }
        catch (IOException) { refused = true; }
        Check(refused && File.ReadAllBytes(old).SequenceEqual(new byte[] { 1, 2, 3 }),
            "installer never replaces a different existing executable of the same version");
        bool failed = false;
        try { Run("v2", [folders[0], source]); }
        catch (IOException) { failed = true; }
        Check(failed && File.ReadAllBytes(link).SequenceEqual(shortcut), "shortcut rollback when second destination fails");
        failed = false;
        var before = folders.Select(f => File.ReadAllBytes(Path.Combine(f, "FastTranslate.lnk"))).ToArray();
        try
        {
            Setup.Install(source, new MemoryStream([4, 5, 6]), Path.Combine(folder, "v2"), folders,
                _ => throw new IOException("Startup failed"));
        }
        catch (IOException) { failed = true; }
        Check(failed && folders.Select((f, i) => File.ReadAllBytes(Path.Combine(f, "FastTranslate.lnk")).SequenceEqual(before[i])).All(equal => equal),
            "failed restart restores both original shortcuts");
        string next = Run("v2", folders);
        dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true)!)!;
        Check(File.Exists(old) && File.Exists(next) && folders.All(f =>
            (string)shell.CreateShortcut(Path.Combine(f, "FastTranslate.lnk")).TargetPath == next),
            "install verifies both shortcut targets and retains the previous version");
        Check(draft.Restore(DateTimeOffset.UtcNow)?.Text == "Battery 85%" && credential.Read() == sample &&
            archive.Load().Single().Lines.Single() == line,
            "DPAPI draft, credential and caption record survive failed and successful upgrades");
    }
}

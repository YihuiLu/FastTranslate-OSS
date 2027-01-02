using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Threading;
using FastTranslate.Windows;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    private const string Sample = "Lens 光轴 42";
    private const string FixtureTitle = "FastTranslate · synthetic UIA window";

    [DllImport("user32.dll")]
    private static extern uint GetClipboardSequenceNumber();

    [STAThread]
    private static int Main(string[] args)
    {
        if (args.Length == 1 && args[0] == "--fixture") return RunFixture();
        try
        {
            if (args is ["--upgrade-check", var old, var fromHash, var next, var toHash])
                return CheckReleaseUpgrade(old, fromHash, next, toHash);
            if (args is ["--draft-window", var folder]) return RunDraftWindow(folder);
            if (args is ["--soak"]) return CheckSoak();
            if (args is ["--soak" or "--audio-soak" or "--mixed-soak", var minutes])
            {
                if (!int.TryParse(minutes, out int duration) || duration is < 2 or > 480) return 2;
                if (args[0] != "--audio-soak") return CheckSoak(duration, args[0] == "--mixed-soak");
                CaptionStreamChecks.AudioSoak(duration * 60, Check).GetAwaiter().GetResult();
                return 0;
            }
            if (args is ["--soak" or "--audio-soak" or "--mixed-soak", ..]) return 2;
            if (args is ["--highlight-only"])
            {
                CheckHighlight();
                return 0;
            }
            if (args is ["--local-asr" or "--live-hybrid", var app, var model, var wav])
                return CheckLocalEngine(app, model, wav, args[0] == "--live-hybrid").GetAwaiter().GetResult();
            if (args is ["--live-multilingual", var french, var japanese])
                return CheckMultilingual(french, japanese);
            if (args is ["--live-caption-ui", var english, var chinese])
                return CheckLiveCaptionUi(english, chinese);
            return RunChecks(args is ["--resident-only"], args is ["--noninteractive"]);
        }
        catch (Exception ex)
        {
            Console.WriteLine($"FAIL desktop checks: {ex.GetType().Name}");
            return 1;
        }
    }

    private static int RunChecks(bool residentOnly, bool noninteractive)
    {
        Forms.Application.SetHighDpiMode(Forms.HighDpiMode.PerMonitorV2);
        Forms.Application.EnableVisualStyles();
        if (residentOnly)
        {
            CheckResident();
            return 0;
        }
        Task.Run(CheckUpdates).GetAwaiter().GetResult();
        CheckUpdateWindow();
        CheckLocalSpeech().GetAwaiter().GetResult();
        CaptionAudioChecks.Run(Check);
        CaptionArchiveChecks.Run(Check);
        CaptionStreamChecks.Run(Check);
        CheckCaptionWindow();
        CheckProduct();
        CheckTranslationSettings();
        CheckCredentials();
        CheckClipboardDecoding();
        CheckHighlight();
        if (noninteractive)
        {
            // A service session has no interactive desktop for UIA and child-window activation.
            // 服务会话没有可供 UIA 和子窗口激活使用的交互桌面。
            CheckMainWindow();
            var sandbox = Directory.CreateTempSubdirectory("FastTranslate-setup-");
            try { CheckSetup(sandbox.FullName); }
            finally { sandbox.Delete(true); }
            Console.WriteLine("SKIP interactive UIA and resident lifecycle checks. Run the default suite on a signed-in desktop.");
            return 0;
        }
        using var child = Process.Start(new ProcessStartInfo(Environment.ProcessPath!, "--fixture")
        {
            UseShellExecute = false, CreateNoWindow = true
        })!;
        try
        {
            if (!SpinWait.SpinUntil(() =>
            {
                child.Refresh();
                return child.MainWindowHandle != 0 && child.MainWindowTitle == FixtureTitle;
            }, TimeSpan.FromSeconds(15))) throw new TimeoutException("Fixture did not appear.");

            var owner = child.MainWindowHandle;
            uint sequence = GetClipboardSequenceNumber();
            var result = OnWorker(() => Inspect(owner, child.Id));
            Check(result.Status == ReadStatus.Ready, "real UIA single range");
            var before = Native.GetForegroundWindow();
            bool foreground = before == owner;
            if (foreground)
            {
                var live = OnWorker(() => SelectionCapture.Read(owner));
                Check(live.Selection == result, "foreground read");
                CheckDrag(owner, live);
            }
            else
            {
                Console.WriteLine("SKIP foreground read: fixture is not foreground on this desktop.");
                Check(OnWorker(() => SelectionCapture.Read(owner)).Selection.Status == ReadStatus.FocusChanged, "reject inactive fixture");
            }

            using var preview = new Preview();
            preview.Display(new System.Drawing.Rectangle(70, 70, 100, 20), result.Text, owner);
            Forms.Application.DoEvents();
            Check(preview.Visible, "preview visible");
            Check(Native.GetForegroundWindow() == before, "preview did not change foreground");
            Check(OnWorker(() => Inspect(owner, child.Id)) == result, "original selection unchanged");
            Check(GetClipboardSequenceNumber() == sequence, "clipboard revision unchanged");
            preview.Dismiss();
            Check(!preview.Visible, "preview dismissed");
            CheckMainWindow();
            CheckResident();
            return 0;
        }
        finally
        {
            if (!child.HasExited)
            {
                child.CloseMainWindow();
                if (!child.WaitForExit(3000)) child.Kill();
            }
        }
    }

    private static void CheckMainWindow()
    {
        const string emoji = "[微笑] 👩‍💻";
        if (TranslationService.NeedsNetwork(emoji)) throw new InvalidOperationException("Fixture must stay offline");
        using var form = new Probe();
        var view = form.View;
        form.Show();
        try
        {
            Forms.Application.DoEvents();
            Check(view.ManualMode.IsChecked == true && view.ToolbarMode.IsChecked == false &&
                view.AutoMode.IsChecked == false && view.HotkeyPreview.IsChecked == false,
                "manual mode on startup with no drag, automatic translation or hotkey");
            Check(!view.ClipboardPreview.IsEnabled && view.ClipboardPreview.IsChecked == false,
                "clipboard preview opt-in disabled on startup");
            Check(ClipboardPreview.Read(form.Handle, 0).Selection.Status == ReadStatus.FocusChanged,
                "reject missing clipboard revision before reading");
            uint revision = GetClipboardSequenceNumber();
            view.SourceText.Text = emoji;
            Check(view.Translate.IsEnabled, "valid input enables the WPF translate button");
            view.Translate.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Forms.Application.DoEvents();
            Check(view.ResultText.Text == emoji && view.CopyResult.IsEnabled, "local emoji available to copy");
            view.SourceText.Text = "changed";
            Check(view.ResultText.Text.Length == 0 && !view.CopyResult.IsEnabled, "editing input invalidates stale output");
            view.SourceText.Text = new string('x', Selection.MaximumLength + 1);
            Check(!view.Translate.IsEnabled && !view.CopyResult.IsEnabled, "oversized input disables translation");
            view.ClearSource.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            Check(view.SourceText.Text.Length == 0 && !view.Translate.IsEnabled, "clear source resets controls");
            Check(GetClipboardSequenceNumber() == revision, "translation does not auto-copy");
        }
        finally { form.Close(); }
    }

    private static void CheckClipboardDecoding()
    {
        // Use private buffers and never put test data on the user's clipboard.
        // 使用独立的内存缓冲区，不把测试内容写到用户剪贴板。
        static Selection FromBuffer(string value, int count)
        {
            nint pointer = Marshal.StringToHGlobalUni(value);
            try { return ClipboardPreview.Decode(pointer, count); }
            finally { Marshal.FreeHGlobal(pointer); }
        }
        string sample = Sample + " 👨‍💻";
        Check(FromBuffer(sample, sample.Length + 1) == new Selection(ReadStatus.Ready, sample), "explicit clipboard Unicode decoding");
        Check(FromBuffer(sample, sample.Length).Status == ReadStatus.Unavailable, "reject unterminated clipboard data");
        Check(FromBuffer("", 1).Status == ReadStatus.Empty, "reject empty clipboard text");
        string longText = new string('a', Selection.MaximumLength + 1);
        Check(FromBuffer(longText, longText.Length + 1).Status == ReadStatus.TooLong, "reject long clipboard text without truncation");
    }

    private static void CheckCredentials()
    {
        var directory = Directory.CreateTempSubdirectory("FastTranslate-test-");
        try
        {
            string file = Path.Combine(directory.FullName, "test.dpapi");
            var credential = new CredentialFile(file);
            credential.Save("sk-sample");
            Check(credential.IsSaved && credential.Read() == "sk-sample", "DPAPI round trip in isolated directory");
            Check(File.ReadAllBytes(file).AsSpan().IndexOf("sk-sample"u8) < 0, "no plaintext credential");
            try { credential.Save("invalid"); throw new InvalidOperationException("Invalid key allowed"); }
            catch (TranslationException) { }
            Check(credential.Read() == "sk-sample", "invalid replacement preserves saved key");
            credential.Save("sk-replacement");
            Check(credential.Read() == "sk-replacement", "verified key replacement");
            File.WriteAllBytes(file, [0]);
            try { credential.Read(); throw new InvalidOperationException("Corruption accepted"); }
            catch (TranslationException) { }
            credential.Remove();
            Check(!credential.IsSaved && directory.GetFiles().Length == 0, "damaged key rejected and removed");
        }
        finally { directory.Delete(true); }
    }

    private static T OnWorker<T>(Func<T> action) =>
        Task.Run(action).WaitAsync(TimeSpan.FromSeconds(20)).GetAwaiter().GetResult();

    private static Selection Inspect(nint owner, int pid)
    {
        // Limit the test to its own generated text and a real password control.
        // 测试仅读取自建窗口的合成文本，并检查真实密码控件。
        var root = AutomationElement.FromHandle(owner);
        if (root.Current.ProcessId != pid) throw new InvalidOperationException("Unexpected window");
        TextSource Find(string id) => new(root.FindFirst(TreeScope.Descendants,
            new PropertyCondition(AutomationElement.AutomationIdProperty, id))
            ?? throw new InvalidOperationException("Missing fixture control"));
        var source = Find("sample");
        var selection = Selection.Read(source);
        Check(selection == new Selection(ReadStatus.Ready, Sample), "exact selected Unicode text");
        Check(Selection.Read(Find("secret")).Status == ReadStatus.Protected, "password rejected");
        Check(Selection.Read(Find("blank")).Status == ReadStatus.Empty, "collapsed selection rejected");
        return selection;
    }

    private static int RunFixture()
    {
        var app = new Application();
        var input = new TextBox { Text = "Pre " + Sample + " Post", IsReadOnly = true };
        var secret = new PasswordBox();
        var blank = new TextBox();
        AutomationProperties.SetAutomationId(input, "sample");
        AutomationProperties.SetAutomationId(secret, "secret");
        AutomationProperties.SetAutomationId(blank, "blank");
        var window = new Window
        {
            Title = "Preparing fixture", Width = 410, Height = 225,
            Content = new StackPanel { Children = { input, secret, blank } }
        };
        window.ContentRendered += (_, _) =>
        {
            input.Focus();
            input.Select(4, Sample.Length);
            window.Title = FixtureTitle;
        };
        var timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(75) };
        timer.Tick += (_, _) => window.Close();
        timer.Start();
        return app.Run(window);
    }

    private static void Check(bool ok, string title)
    {
        if (!ok)
        {
            Console.WriteLine("FAIL " + title);
            throw new InvalidOperationException();
        }
        Console.WriteLine("PASS " + title);
    }
}

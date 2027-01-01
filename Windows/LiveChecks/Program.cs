using System.Linq;
using System;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Automation.Text;
using System.Windows.Forms;
using FastTranslate.Windows;

internal static class Program
{
    [DllImport("user32.dll")]
    private static extern uint GetClipboardSequenceNumber();

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(nint window, StringBuilder text, int capacity);

    [DllImport("user32.dll")]
    private static extern nint WindowFromPoint(Point point);

    [DllImport("user32.dll")]
    private static extern nint GetAncestor(nint window, uint flags);

    [STAThread]
    private static int Main(string[] args)
    {
        Options options;
        try { options = Options.Parse(args); }
        catch (Exception ex) when (ex is ArgumentException or FormatException or OverflowException)
        {
            Console.WriteLine("Usage: LiveChecks --process name-or-pid --title fragment " +
                "[--expect sample | --expect-base64 UTF8Base64 | --reject status | --inspect | --observe] " +
                "[--count 1..100] [--wait 1..180] [--point x,y] [--check-hit] [--observe --highlight] [--copied-sample [--confirm-copy]]");
            return 2;
        }
        try
        {
            Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
            var owner = WaitForTarget(options);
            if (owner == 0) return Fail("target-not-foreground");
            using var preview = new Preview();
            // Show the same action area as the client without opening the translator.
            // 显示与客户端相同的操作区，验收期间不打开翻译窗口。
            preview.OpenSelection += _ => { };
            int passed = 0;
            for (int i = 1; i <= options.Count; i++)
            {
                Point? point = options.Point;
                Point? origin = null;
                if (options.Observe)
                {
                    var drag = WaitForDrag(owner, options);
                    if (drag == null) return Fail("drag-not-observed");
                    point ??= drag.Value.End;
                    origin = drag.Value.Start;
                }
                if (!Matches(owner, options)) return Fail("target-changed");
                if (point is Point hit && GetAncestor(WindowFromPoint(hit), 2) != owner &&
                    (origin == null || GetAncestor(WindowFromPoint(hit), 3) != owner))
                    return Fail("point-outside-target");
                if (options.Inspect || options.Diagnostic)
                    Worker(() => Inspect(owner, point), 6);
                if (options.Diagnostic) continue;
                if (Verify(owner, options, point, origin, preview, i)) passed++;
                if (i < options.Count) Thread.Sleep(100);
            }
            if (options.Diagnostic)
            {
                Console.WriteLine("DIAGNOSTIC ONLY no text comparison or preview");
                return 0;
            }
            string metric = options.Highlight ? "highlight-and-preserved" :
                            options.CopiedSample ? "copied-sample-and-clipboard" :
                            options.Rejection != null ? "rejected-as-expected" : "exact-and-preserved";
            Console.WriteLine($"RESULT {metric}={passed}/{options.Count}");
            return passed == options.Count ? 0 : 1;
        }
        catch (TimeoutException) { return Fail("uia-timeout"); }
        // Exceptions may contain provider-supplied text. / 异常可能包含外部控件提供的正文。
        catch (Exception ex) { return Fail(ex.GetType().Name); }
    }

    private static int Fail(string reason)
    {
        Console.WriteLine("FAIL " + reason);
        return 1;
    }

    private static T Worker<T>(Func<T> action, int seconds = 1) =>
        Task.Run(action).WaitAsync(TimeSpan.FromSeconds(seconds)).GetAwaiter().GetResult();

    private static bool Matches(nint owner, Options options)
    {
        if (owner == 0 || Native.GetForegroundWindow() != owner) return false;
        Native.GetWindowThreadProcessId(owner, out uint pid);
        if (pid == 0 || pid == Environment.ProcessId) return false;
        if (int.TryParse(options.Process, out int expected))
        {
            if (pid != expected) return false;
        }
        else
        {
            try
            {
                using var process = Process.GetProcessById((int)pid);
                string name = process.ProcessName;
                if (!name.Equals(options.Process, StringComparison.OrdinalIgnoreCase) &&
                    !(name + ".exe").Equals(options.Process, StringComparison.OrdinalIgnoreCase)) return false;
            }
            catch (ArgumentException) { return false; }
        }
        var title = new StringBuilder(1024);
        return GetWindowText(owner, title, title.Capacity) > 0 &&
               title.ToString().Contains(options.Title, StringComparison.OrdinalIgnoreCase);
    }

    private static nint WaitForTarget(Options options)
    {
        var end = Environment.TickCount64 + options.Wait * 1000;
        while (Environment.TickCount64 < end)
        {
            var foreground = Native.GetForegroundWindow();
            if (Matches(foreground, options)) return foreground;
            Thread.Sleep(80);
        }
        return 0;
    }

    private static (Point Start, Point End)? WaitForDrag(nint owner, Options options)
    {
        var end = Environment.TickCount64 + options.Wait * 1000;
        Point? origin = null;
        while (Environment.TickCount64 < end && Native.GetForegroundWindow() == owner)
        {
            if ((Control.MouseButtons & MouseButtons.Left) != 0)
            {
                if (origin == null && GetAncestor(WindowFromPoint(Cursor.Position), 2) != owner) return null;
                origin ??= Cursor.Position;
            }
            else if (origin is Point start)
            {
                var finish = Cursor.Position;
                if (Math.Abs(finish.X - start.X) >= SystemInformation.DragSize.Width ||
                    Math.Abs(finish.Y - start.Y) >= SystemInformation.DragSize.Height)
                {
                    Thread.Sleep(85);
                    return (start, finish);
                }
                origin = null;
            }
            Thread.Sleep(25);
        }
        return null;
    }

    private static bool Verify(nint owner, Options options, Point? point, Point? origin, Preview preview, int round)
    {
        if (!Matches(owner, options)) throw new InvalidOperationException();
        uint before = GetClipboardSequenceNumber();
        int[]? focus = Worker(() => AutomationElement.FocusedElement?.GetRuntimeId(), 4);
        bool FocusSame() => focus is { Length: > 0 } &&
            focus.AsSpan().SequenceEqual(Worker(() => AutomationElement.FocusedElement?.GetRuntimeId(), 4));
        bool ClipboardSame() => before != 0 && before == GetClipboardSequenceNumber();
        ClipboardApproval? approval = null;
        if (options.ConfirmCopy && !ClipboardPreview.FromForeground(owner))
        {
            var blocked = Worker(() => ClipboardPreview.Read(owner, before));
            if (blocked.Selection.Status != ReadStatus.Unavailable || !ClipboardSame()) return false;
            try
            {
                preview.RequestApproval(new Rectangle(Cursor.Position, new Size(1, 1)), owner, () =>
                {
                    if (Matches(owner, options) && ClipboardSame()) approval = new ClipboardApproval(owner, before);
                });
                Application.DoEvents();
                if (!Matches(owner, options) || !FocusSame() || !ClipboardSame() || !preview.Visible ||
                    preview.SourceText == options.Expected) return false;
                preview.InvokeAction();
            }
            finally { preview.Dismiss(); }
            if (approval == null || !ClipboardSame() || !FocusSame()) return false;
            Console.WriteLine("CONFIRMED brokered copy after verifying default rejection and preview action");
        }
        SelectionCapture Read() => Worker(() =>
        {
            if (!Matches(owner, options)) return SelectionCapture.Rejected(ReadStatus.FocusChanged);
            if (!options.CopiedSample) return SelectionCapture.Read(owner, point, options.Highlight ? origin : null, origin);
            return ClipboardPreview.Read(owner, before, approval);
        }, origin.HasValue ? 2 : 1);

        var capture = Read();
        if (options.Rejection is ReadStatus rejection)
        {
            bool stable = capture.Selection.Status == rejection && Read() == capture;
            bool stayed = Matches(owner, options);
            bool focused = stayed && FocusSame();
            bool original = ClipboardSame();
            bool safe = stable && focused && original && !preview.Visible;
            Console.WriteLine($"{(safe ? "PASS" : "FAIL")} round={round} status={capture.Selection.Status} " +
                $"expected={rejection} stable={stable} foreground={stayed} focus={focused} clipboardSequence={original}");
            return safe;
        }
        // Each capture creates a fresh one-use edit token. Compare the observed range, not the token.
        // 每次取词产生独立的一次性编辑令牌，只比较实际选区和位置。
        bool Unchanged(SelectionCapture next) =>
            (next with { Document = null }) == (capture with { Document = null }) &&
            next.Document?.Start == capture.Document?.Start && next.Document?.End == capture.Document?.End;
        bool exact = capture.Selection.Status == ReadStatus.Ready && capture.Selection.Text == options.Expected &&
            capture.Visual == options.Highlight;
        bool hitMatches = !options.CheckHit;
        if (exact && options.CheckHit && capture.Anchor is Rectangle bounds)
        {
            var middle = new Point(bounds.X + bounds.Width / 2, bounds.Y + bounds.Height / 2);
            var hit = Worker(() => SelectionCapture.Read(owner, middle));
            hitMatches = hit.Selection == capture.Selection;
            if (!hitMatches) Console.WriteLine($"HIT status={hit.Selection.Status}");
        }
        bool foreground = Matches(owner, options);
        bool placement = false, rendered = false, preserved = false, focusedDuring = false;
        // Only render a known synthetic match. / 仅预览与合成样例完全相符的文字。
        if (exact && foreground)
        {
            var anchor = capture.Anchor ?? new Rectangle(point ?? Cursor.Position, new Size(1, 1));
            try
            {
                preview.Display(anchor, capture.Selection.Text, owner, options.CopiedSample, visual: capture.Visual);
                Application.DoEvents();
                placement = preview.Visible && Screen.FromRectangle(anchor).WorkingArea.Contains(preview.Bounds);
                rendered = preview.ToolbarVisible && preview.SourceText == options.Expected &&
                    Enum.GetValues<TextAction>().All(action => preview.Controls["Do" + action] is { Visible: true });
                foreground = Matches(owner, options);
                focusedDuring = foreground && FocusSame();
                if (foreground)
                {
                    // Wait for the compositor before rechecking the pixels of the original highlight.
                    // 等待合成器完成绘制，再复查原高亮区域的像素。
                    if (options.Highlight) Thread.Sleep(180);
                    var during = Read();
                    preserved = Unchanged(during);
                    if (!preserved)
                        Console.WriteLine($"CHANGE status={during.Selection.Status} sameText={during.Selection == capture.Selection} " +
                            $"initialAnchor={capture.Anchor.HasValue} subsequentAnchor={during.Anchor.HasValue}");
                }
            }
            finally
            {
                preview.Dismiss();
                Application.DoEvents();
            }
        }
        foreground &= Matches(owner, options);
        if (preserved && foreground) preserved = Unchanged(Read());
        bool focusSame = foreground && FocusSame() && (!exact || focusedDuring);
        bool clipboard = ClipboardSame();
        bool ok = exact && hitMatches && placement && rendered && preserved && focusSame && foreground && clipboard && !preview.Visible;
        Console.WriteLine($"{(ok ? "PASS" : "FAIL")} round={round} status={capture.Selection.Status} " +
            $"exact={exact} hit={(options.CheckHit ? hitMatches.ToString() : "n/a")} previewContent={rendered} previewInWorkArea={placement} {(options.CopiedSample ? "copiedText" : "selectionAndAnchor")}={preserved} " +
            $"foreground={foreground} focus={focusSame} clipboardSequence={clipboard} dismissed={!preview.Visible}");
        return ok;
    }

    private static bool Inspect(nint owner, Point? point)
    {
        Native.GetWindowThreadProcessId(owner, out uint pid);
        InspectChain("focus", AutomationElement.FocusedElement, pid);
        if (point is Point hit && Native.GetForegroundWindow() == owner)
            InspectChain("point", AutomationElement.FromPoint(new System.Windows.Point(hit.X, hit.Y)), pid);
        return true;
    }

    private static void InspectChain(string path, AutomationElement? element, uint pid)
    {
        for (int i = 0; i < 12 && element != null; ++i)
        {
            var current = element.Current;
            if (current.ProcessId != pid) { Console.WriteLine($"{path}[{i}] other-process"); return; }
            string framework = current.FrameworkId switch
            {
                "Win32" or "WinForm" or "WPF" or "Qt" or "Chrome" or "XAML" or "Edge" => current.FrameworkId,
                _ => "other"
            };
            var password = element.GetCurrentPropertyValue(AutomationElement.IsPasswordProperty, true) as bool?;
            string info = $"{path}[{i}] type={current.ControlType.ProgrammaticName} framework={framework} " +
                $"password={password?.ToString() ?? "unknown"}";
            if (password != false) { Console.WriteLine(info + " skipped"); return; }
            // Never query Name, Value or the range text. / 不读取控件名称、值或选区正文。
            if (element.TryGetCurrentPattern(TextPattern.Pattern, out var pattern) && pattern is TextPattern text)
            {
                var mode = text.SupportedTextSelection;
                var ranges = mode == SupportedTextSelection.None ? 0 : text.GetSelection()?.Length ?? 0;
                Console.WriteLine(info + $" textPattern=True mode={mode} ranges={ranges}");
            }
            else Console.WriteLine(info + " textPattern=False");
            if (current.ControlType == ControlType.Window) return;
            element = TreeWalker.RawViewWalker.GetParent(element);
        }
    }
}

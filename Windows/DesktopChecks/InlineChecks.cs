using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.Drawing;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using FastTranslate.Windows;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    private sealed record Request(TextAction Action, string Text, CancellationToken Token)
    {
        // Complete late even after cancellation to exercise stale-result handling in the real UI.
        // 故意允许取消后仍然返回结果，检查真实界面对过期响应的处理。
        internal TaskCompletionSource<string> Reply { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
    }

    private static async Task Until(Func<bool> condition, string description)
    {
        var timer = Stopwatch.StartNew();
        while (!condition() && timer.ElapsedMilliseconds < 3000) await Task.Delay(12);
        Check(condition(), description);
    }

    // Replay pointer samples on the test form only. Never inject desktop mouse or keyboard input.
    // 仅向测试窗体回放指针样本，不向系统注入鼠标或键盘输入。
    private static void CheckDrag(nint owner, SelectionCapture capture)
    {
        var bounds = capture.Anchor ?? throw new InvalidOperationException("Missing selection bounds");
        var requests = new ConcurrentQueue<Request>();
        string? copied = null, spoken = null;
        bool speaking = false;
        uint sequence = 42;
        int reads = 0;
        CancellationToken firstRead = default;
        var releaseFirst = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        SelectionCapture Read(nint window, Point? point, Point? visualStart, Point? gestureStart, CancellationToken token)
        {
            // Hold the first worker only, never the desktop message loop or the fixture application.
            // 只延迟首个后台读取，不阻塞桌面消息循环或测试窗口。
            if (Volatile.Read(ref reads) == 0) firstRead = token;
            if (Interlocked.Increment(ref reads) == 1)
            {
                if (!releaseFirst.Task.Wait(3000)) throw new TimeoutException();
                return new SelectionCapture(Selection.Validate("obsolete"), bounds);
            }
            return SelectionCapture.Read(window, point, visualStart, gestureStart, token);
        }
        using var translator = new Probe(inlineRequest: (action, text, token) =>
        {
            var request = new Request(action, text, token);
            requests.Enqueue(request);
            return request.Reply.Task;
        }, copyText: text => { copied = text; sequence++; return true; },
            speakText: text => { spoken = text; return speaking = !speaking; },
            dragSequence: () => sequence, readSelection: Read);
        _ = translator.Handle;
        Check(!ClipboardPreview.SameApplication(owner, 0), "reject unknown clipboard owner");
        Check(!ClipboardPreview.SameApplication(owner, translator.Handle), "reject clipboard owned by another process");
        Check(ClipboardPreview.SameApplication(owner, owner), "allow foreground clipboard owner");
        var approval = new ClipboardApproval(owner, 42);
        Check(approval.Matches(owner, 42) && !approval.Matches(owner, 43) &&
            !approval.Matches(translator.Handle, 42) && !default(ClipboardApproval).Matches(0, 0),
            "explicit clipboard approval is bound to one revision and one window");
        var start = new Point(bounds.Left + 2, bounds.Top + bounds.Height / 2);
        var end = new Point(bounds.Right - 2, start.Y);
        Check(Native.GetAncestor(Native.WindowFromPoint(start), 2) == owner &&
            Native.GetAncestor(Native.WindowFromPoint(end), 2) == owner, "both drag endpoints belong to the fixture");
        var view = translator.View;
        void Replay()
        {
            translator.ObservePointer(owner, start, true, Forms.Keys.None);
            translator.ObservePointer(owner, end, false, Forms.Keys.None);
        }

        static Preview? Current() => Forms.Application.OpenForms.OfType<Preview>().SingleOrDefault(form => form.Visible);

        async Task<Preview> Select(bool automatic = false)
        {
            Check(Native.GetForegroundWindow() == owner, "synthetic fixture in foreground before drag");
            Replay();
            await Until(() => Current() != null, "selection surface appeared");
            var visible = Current()!;
            Check(!visible.InvokeRequired && !translator.InvokeRequired, "preview on UI thread");
            Check(visible.SourceText == Sample, "drag samples display exact preview");
            Check(!translator.Visible && Native.GetForegroundWindow() == owner, "drag preview leaves original window active");
            if (!automatic)
                Check(visible.ToolbarVisible && !visible.Busy && requests.IsEmpty,
                    "selection toolbar waits for an explicit action");
            return visible;
        }

        async Task<Request> Take(Preview visible, TextAction expected)
        {
            await Until(() => visible.Busy && !requests.IsEmpty, "inline request is pending");
            if (!requests.TryDequeue(out var request)) throw new InvalidOperationException("Missing inline request");
            Check(request.Text == Sample && request.Action == expected && !request.Token.IsCancellationRequested &&
                requests.IsEmpty, $"one {expected} request uses the exact selection");
            return request;
        }

        async Task Complete(Preview visible, Request request, string answer)
        {
            request.Reply.SetResult(answer);
            await Until(() => !visible.Busy && visible.OutputText == answer, $"{request.Action} result shown inline");
            Check(ReferenceEquals(visible, Current()) && visible.SourceText == Sample && !visible.HasError &&
                !translator.Visible && Native.GetForegroundWindow() == owner,
                "same selection window retains the result without opening the main window or taking focus");
        }

        void CheckLocalActions(Preview visible, string expected)
        {
            copied = spoken = null;
            visible.Perform(TextAction.Copy);
            translator.ObservePointer(owner, end, false, Forms.Keys.None);
            Check(copied == expected && spoken == null && visible.Visible, "explicit copy keeps the current surface open");
            visible.Perform(TextAction.Speak);
            Check(spoken == expected && visible.Speaking, "speech starts with the displayed text");
            visible.Perform(TextAction.Speak);
            Check(!speaking && !visible.Speaking && requests.IsEmpty && Native.GetForegroundWindow() == owner,
                "speech stops and local actions preserve focus without a network request");
        }

        using var loop = new Forms.ApplicationContext();
        Exception? failure = null;
        translator.BeginInvoke(new Action(async () =>
        {
            try
            {
                Replay();
                await Task.Delay(180);
                Check(Current() == null && requests.IsEmpty, "manual mode ignores drag");
                view.ToolbarMode.IsChecked = true;
                Replay();
                translator.ObservePointer(translator.Handle, end, false, Forms.Keys.None);
                translator.ObservePointer(owner, end, false, Forms.Keys.None);
                await Task.Delay(250);
                Check(Current() == null && requests.IsEmpty, "a focus change cancels a delayed preview even after returning");
                Check(Native.GetForegroundWindow() == owner, "fixture still foreground before drag");
                var hit = await Task.Run(() => SelectionCapture.Read(owner, end)).WaitAsync(TimeSpan.FromSeconds(2));
                Check(hit.Selection == capture.Selection, $"pointer selection before drag ({hit.Selection.Status})");

                translator.ObservePointer(owner, new Point(-1000000, -1000000), true, Forms.Keys.None);
                translator.ObservePointer(owner, start, true, Forms.Keys.None);
                translator.ObservePointer(owner, end, false, Forms.Keys.None);
                await Task.Delay(180);
                Check(Volatile.Read(ref reads) == 0 && Current() == null, "ignore a drag that began outside the owner");
                translator.ObservePointer(owner, start, true, Forms.Keys.Shift);
                translator.ObservePointer(owner, end, false, Forms.Keys.None);
                Replay();
                translator.ObservePointer(owner, end, false, Forms.Keys.Control);
                await Task.Delay(180);
                Check(Volatile.Read(ref reads) == 0 && Current() == null, "multi-select and copy cancel delayed reads");
                Replay();
                sequence++;
                await Task.Delay(180);
                Check(Volatile.Read(ref reads) == 0 && Current() == null, "native copy before capture cancels drag");
                Replay();
                translator.ObservePointer(owner, end, false, Forms.Keys.None, secondaryDown: true);
                await Task.Delay(180);
                Check(Volatile.Read(ref reads) == 0 && Current() == null, "native context menu cancels delayed reads");

                Replay();
                await Until(() => Volatile.Read(ref reads) == 1, "first capture reached slow worker");
                Replay();
                await Task.Delay(135);
                Replay();
                await Task.Delay(135);
                Check(Volatile.Read(ref reads) == 1 && Current() == null, "overlapping reads remain serialized");
                Check(firstRead.IsCancellationRequested, "superseded OCR receives cancellation");
                releaseFirst.TrySetResult();
                await Until(() => Current()?.SourceText == Sample, "latest drag survives a slow previous read");
                Check(Volatile.Read(ref reads) == 2 && requests.IsEmpty, "obsolete queued read never starts");
                sequence++;
                translator.ObservePointer(owner, end, false, Forms.Keys.None);
                Check(Current() == null && requests.IsEmpty, "native copy dismisses a passive toolbar without sending");
                var visible = await Select();
                sequence++;
                visible.Perform(TextAction.Copy);
                Check(copied == null && !visible.Visible, "a stale toolbar cannot overwrite a newer native copy");
                visible = await Select();
                CheckLocalActions(visible, Sample);
                visible.Perform(TextAction.Translate);
                await Complete(visible, await Take(visible, TextAction.Translate), "synthetic translation");
                CheckLocalActions(visible, "synthetic translation");
                sequence++;
                translator.ObservePointer(owner, end, false, Forms.Keys.Control);
                Check(visible.Visible && visible.OutputText == "synthetic translation", "native copy preserves a result bubble");
                visible.TogglePin();
                translator.ObservePointer(owner, start, true, Forms.Keys.Shift);
                translator.ObservePointer(owner, end, false, Forms.Keys.None);
                Check(visible.Pinned && visible.Visible, "pin keeps the result visible");
                visible.TogglePin();
                Check(!visible.Pinned, "unpin restores dismissal");

                visible = await Select();
                visible.Perform(TextAction.Summarize);
                var failed = await Take(visible, TextAction.Summarize);
                failed.Reply.SetException(new TranslationException("Synthetic failure"));
                await Until(() => visible.HasError && !visible.Busy, "failed action offers retry");
                Check(visible.Visible && visible.SourceText == Sample && requests.IsEmpty,
                    "failure keeps the selected text and does not retry automatically");
                visible.Retry();
                await Complete(visible, await Take(visible, TextAction.Summarize), "synthetic summary");

                visible = await Select();
                visible.Perform(TextAction.Explain);
                await Complete(visible, await Take(visible, TextAction.Explain), "synthetic explanation");

                visible = await Select();
                visible.Perform(TextAction.Translate);
                var old = await Take(visible, TextAction.Translate);
                view.ManualMode.IsChecked = true;
                Check(old.Token.IsCancellationRequested && !visible.Visible && visible.SourceText.Length == 0 &&
                    visible.OutputText.Length == 0, "manual mode cancels and clears the previous selection");
                view.AutoMode.IsChecked = true;
                Check(requests.IsEmpty && Current() == null, "enabling automatic translation does not send an old selection");
                Replay();
                sequence++;
                await Task.Delay(180);
                Check(Current() == null && requests.IsEmpty, "native copy during automatic mode prevents upload");
                visible = await Select(automatic: true);
                var current = await Take(visible, TextAction.Translate);
                await Complete(visible, current, "automatic result");
                old.Reply.SetResult("obsolete result");
                await Task.Delay(120);
                Check(visible.OutputText == "automatic result" && !visible.HasError && !visible.Busy && requests.IsEmpty,
                    "late completion cannot replace the current result");
                translator.PauseSelection(true);
                Check(!visible.Visible && visible.SourceText.Length == 0 && visible.OutputText.Length == 0,
                    "pausing immediately dismisses the preview and clears both texts");
                Replay();
                await Task.Delay(180);
                Check(Current() == null && requests.IsEmpty, "paused automatic mode ignores drag");
                Check(Native.GetForegroundWindow() == owner, "inline operations preserve the original foreground window");

                // Substitute only the captured text. Use the real toolbar and local translation path.
                // 只替换读取到的选区，使用真实工具条和本机翻译流程。
                const string code = "import ctypes as c\n\uFFFC\n";
                using var local = new Probe(readSelection: (_, _, _, _, _) => new SelectionCapture(Selection.Validate(code), bounds));
                _ = local.Handle;
                local.View.ToolbarMode.IsChecked = true;
                local.ObservePointer(owner, start, true, Forms.Keys.None);
                local.ObservePointer(owner, end, false, Forms.Keys.None);
                await Until(() => Current()?.SourceText == code, "code opens the selection toolbar");
                var bubble = Current()!;
                bubble.Perform(TextAction.Translate);
                await Until(() => !bubble.Busy, "local code translation finished");
                Check(bubble.Visible && !bubble.HasError && bubble.SourceText == code && bubble.OutputText.Trim() == "导入 ctypes 模块，并用 c 作为它的别名。"
                    && !local.Visible && Native.GetForegroundWindow() == owner, "show the import meaning in place without taking focus");
                local.PauseSelection(true);
            }
            catch (Exception error) { failure = error; }
            finally { releaseFirst.TrySetResult(); loop.ExitThread(); }
        }));
        Forms.Application.Run(loop);
        translator.Close();
        if (failure != null) throw failure;
    }
}

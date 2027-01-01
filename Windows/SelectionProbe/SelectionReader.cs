using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Automation.Text;

namespace FastTranslate.Windows;

internal static class Native
{
    [DllImport("user32.dll")]
    internal static extern nint GetForegroundWindow();

    [DllImport("user32.dll")]
    internal static extern uint GetWindowThreadProcessId(nint window, out uint process);

    [DllImport("user32.dll")]
    internal static extern nint GetAncestor(nint window, uint flags);

    [DllImport("user32.dll")]
    internal static extern bool GetWindowRect(nint window, out Rectangle edges);

    [DllImport("user32.dll")]
    internal static extern bool IsChild(nint parent, nint window);

    [DllImport("user32.dll")]
    internal static extern nint WindowFromPoint(Point point);

    [DllImport("user32.dll")]
    internal static extern bool RegisterHotKey(nint window, int id, uint modifiers, uint key);

    [DllImport("user32.dll")]
    internal static extern bool UnregisterHotKey(nint window, int id);

    [DllImport("user32.dll")]
    internal static extern uint GetDpiForWindow(nint window);
}

internal sealed class TextSource(AutomationElement element) : ISelectionSource
{
    private TextPatternRange[]? ranges;

    public bool? IsPassword =>
        element.GetCurrentPropertyValue(AutomationElement.IsPasswordProperty, true) as bool?;

    public int RangeCount
    {
        get
        {
            if (!element.TryGetCurrentPattern(TextPattern.Pattern, out object pattern) ||
                pattern is not TextPattern text || text.SupportedTextSelection == SupportedTextSelection.None)
                return -1;
            ranges = text.GetSelection();
            return ranges?.Length ?? 0;
        }
    }

    public string GetText(int maximum) => ranges![0].GetText(maximum);

    public Rectangle? Anchor()
    {
        if (ranges is not { Length: 1 }) return null;
        var boxes = ranges[0].GetBoundingRectangles();
        if (boxes.Length == 0) return null;
        var box = boxes[^1];
        if (box.IsEmpty || !double.IsFinite(box.X + box.Y + box.Width + box.Height)) return null;
        return new Rectangle((int)box.X, (int)box.Y, (int)box.Width, (int)box.Height);
    }
}

internal readonly record struct SelectionCapture(Selection Selection, Rectangle? Anchor = null, bool Visual = false,
    DocumentRange? Document = null)
{
    internal static SelectionCapture Rejected(ReadStatus reason) => new(new Selection(reason));

    // UI Automation calls may block on another application. Run exclusively off the UI thread.
    // 其他应用可能拖慢辅助功能调用，始终在后台线程读取。
    internal static SelectionCapture Read(nint owner, Point? point = null, Point? dragStart = null, Point? gestureStart = null,
        CancellationToken token = default)
    {
        try
        {
            if (owner == 0 || Native.GetForegroundWindow() != owner)
                return Rejected(ReadStatus.FocusChanged);
            Native.GetWindowThreadProcessId(owner, out uint process);
            if (process == 0 || process == Environment.ProcessId)
                return Rejected(ReadStatus.Unavailable);
            var focus = AutomationElement.FocusedElement;
            if (focus == null || !BelongsTo(focus, owner, process)) return Rejected(ReadStatus.FocusChanged);
            var start = focus;
            if (point is Point hit)
            {
                // A custom-drawn root exposes no field or text provider. A separate opt-in can read a visible highlight.
                // 自绘根窗口没有暴露具体控件或选区时，只有用户单独开启后才识别拖选的高亮。
                if (dragStart is Point origin && HighlightSelection.IsSurface(focus, owner, origin, hit))
                {
                    var visual = HighlightSelection.Read(owner, origin, hit, token);
                    return owner == Native.GetForegroundWindow() && focus.Equals(AutomationElement.FocusedElement)
                        ? visual : Rejected(ReadStatus.FocusChanged);
                }
                // Never search behind a protected control or a different window.
                // 遇到敏感控件或不同的窗口，停止向上查找。
                if (new TextSource(focus).IsPassword != false) return Rejected(ReadStatus.Protected);
                nint hitWindow = Native.GetAncestor(Native.WindowFromPoint(hit), 2);
                if (hitWindow != owner)
                {
                    // An editor may show an owned formatting palette at mouse-up. Revalidate the original document.
                    // 编辑器可能在松开鼠标后弹出自有排版面板，需重新核验原文档选区。
                    if (gestureStart is not Point down || hitWindow == 0 || Native.GetAncestor(hitWindow, 3) != owner)
                        return Rejected(ReadStatus.FocusChanged);
                    var native = DocumentSelection.Read(owner, focus);
                    if (native.Selection.Status != ReadStatus.Ready || native.Anchor is not Rectangle bounds ||
                        !Selection.MatchesDrag(bounds, down, hit, (int)Native.GetDpiForWindow(owner)) ||
                        owner != Native.GetForegroundWindow() || !focus.Equals(AutomationElement.FocusedElement))
                        return Rejected(ReadStatus.FocusChanged);
                    if (Native.GetWindowRect(hitWindow, out var edges))
                    {
                        var palette = Rectangle.FromLTRB(edges.Left, edges.Top, edges.Width, edges.Height);
                        if (bounds.IntersectsWith(palette) && palette.Height <= bounds.Height * 8)
                            native = native with { Anchor = Rectangle.FromLTRB(bounds.Left, Math.Min(palette.Top, bounds.Top),
                                bounds.Right, Math.Max(palette.Bottom, bounds.Bottom)) };
                    }
                    return native;
                }
                start = AutomationElement.FromPoint(new System.Windows.Point(hit.X, hit.Y));
                if (start == null || !BelongsTo(start, owner, process)) return Rejected(ReadStatus.FocusChanged);
            }

            var capture = ReadNearest(start, owner, process);
            if (capture.Selection.Status == ReadStatus.Unavailable && owner == Native.GetForegroundWindow() &&
                focus.Equals(AutomationElement.FocusedElement) && (point == null || InEditor(focus, start)))
                capture = DocumentSelection.Read(owner, focus);
            if (owner != Native.GetForegroundWindow() || !focus.Equals(AutomationElement.FocusedElement))
                return Rejected(ReadStatus.FocusChanged);
            return capture;
        }
        catch (Exception error) when (error is ElementNotAvailableException or InvalidOperationException
                                     or COMException or UnauthorizedAccessException or NotSupportedException
                                     or ArgumentException)
        {
            return Rejected(ReadStatus.Unavailable);
        }
    }

    // Do not reuse a document selection after dragging over its toolbar or another pane.
    // 在工具栏或其他窗格拖动时，不复用文档中保留的选区。
    private static bool InEditor(AutomationElement focus, AutomationElement start)
    {
        if (focus.Equals(start)) return true;
        nint editor = focus.Current.NativeWindowHandle;
        if (editor == 0) return false;
        AutomationElement? node = start;
        for (int depth = 0; depth < 10 && node != null; depth++)
        {
            var handle = node.Current.NativeWindowHandle;
            if (handle != 0) return handle == editor || Native.IsChild(editor, handle);
            node = TreeWalker.RawViewWalker.GetParent(node);
        }
        return false;
    }

    internal static bool BelongsTo(AutomationElement element, nint owner, uint process)
    {
        if (element.Current.ProcessId == process && element.Current.NativeWindowHandle == 0) return true;
        // An embedded editor may have its own process. Require a native parent link.
        // 嵌入式编辑器可能使用独立进程，跨进程时必须验证原生父窗口归属。
        AutomationElement? node = element;
        for (int level = 0; level < 12 && node != null; level++)
        {
            var handle = node.Current.NativeWindowHandle;
            if (handle != 0) return Native.GetAncestor(handle, 2) == owner;
            node = TreeWalker.RawViewWalker.GetParent(node);
        }
        return false;
    }

    private static SelectionCapture ReadNearest(AutomationElement start, nint owner, uint process)
    {
        // A static text node may delegate its selection to the containing document.
        // 静态文本的选区可能由上层文档提供，不遍历兄弟节点或其他窗口。
        AutomationElement? node = start;
        for (int depth = 0; depth < 10 && node != null; depth++)
        {
            if (owner != Native.GetForegroundWindow() || !BelongsTo(node, owner, process))
                return Rejected(ReadStatus.FocusChanged);
            var kind = node.Current.ControlType;
            var source = new TextSource(node);
            if (kind == ControlType.Window)
                return Rejected(source.IsPassword == false ? ReadStatus.Unavailable : ReadStatus.Protected);
            var selection = Selection.Read(source);
            if (selection.Status == ReadStatus.Ready)
            {
                var anchor = source.Anchor();
                // Browsers can expose the text before their first layout rectangles are available.
                // 浏览器首次提供文字时可能还没有选区坐标，短暂等待后再次核对同一选区。
                if (anchor == null) Thread.Sleep(90);
                if (owner != Native.GetForegroundWindow() || Selection.Read(source) != selection)
                    return Rejected(ReadStatus.FocusChanged);
                return new(selection, anchor ?? source.Anchor());
            }
            if (selection.Status != ReadStatus.Unavailable || kind == ControlType.Edit || kind == ControlType.Document)
                return new(selection);
            node = TreeWalker.RawViewWalker.GetParent(node);
        }
        return Rejected(ReadStatus.Unavailable);
    }
}

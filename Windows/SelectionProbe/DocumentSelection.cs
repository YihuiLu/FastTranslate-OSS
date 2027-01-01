using System;
using System.Drawing;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Automation;
using Microsoft.CSharp.RuntimeBinder;

namespace FastTranslate.Windows;

// Retain the exact COM document identity, never a path or a mutable Selection object.
// 保留原始 COM 文档身份，不使用路径或可随焦点变化的选区对象。
internal sealed class DocumentRange(nint owner, nint editor, nint window, AutomationElement focus,
    object identity, int start, int end, string text)
{
    internal nint Owner { get; } = owner;
    internal nint Editor { get; } = editor;
    internal nint Window { get; } = window;
    internal AutomationElement Focus { get; } = focus;
    internal object Identity { get; } = identity;
    internal int Start { get; } = start;
    internal int End { get; } = end;
    internal string Text { get; } = text;
    private int used;
    internal bool TryUse() => Interlocked.Exchange(ref used, 1) == 0;
}

internal static class DocumentSelection
{
    private const uint NativeObjectModel = 0xFFFFFFF0;
    private const int NormalText = 2;
    private const int MainTextStory = 1;
    private const int NoProtection = -1;

    [DllImport("oleacc.dll")]
    private static extern int AccessibleObjectFromWindow(nint window, uint objectId, ref Guid iid,
        [MarshalAs(UnmanagedType.IDispatch)] out object? result);

    private static object? GetWindow(nint handle)
    {
        var dispatch = new Guid("00020400-0000-0000-C000-000000000046");
        return AccessibleObjectFromWindow(handle, NativeObjectModel, ref dispatch, out var window) == 0 ? window : null;
    }

    // Only ask the focused document window for its own object model. Never attach to a global active document.
    // 仅请求焦点文档窗口自身的对象模型，绝不连接全局活动文档。
    internal static SelectionCapture Read(nint owner, AutomationElement focus)
    {
        var handle = focus.Current.NativeWindowHandle;
        if (new TextSource(focus).IsPassword != false)
            return SelectionCapture.Rejected(ReadStatus.Protected);
        if (handle == 0 || Native.GetAncestor(handle, 2) != owner)
            return SelectionCapture.Rejected(ReadStatus.Unavailable);
        var window = GetWindow(handle);
        if (window == null) return SelectionCapture.Rejected(ReadStatus.Unavailable);

        try
        {
            dynamic document = window;
            nint documentHandle = (nint)(int)document.Hwnd;
            if (Native.GetAncestor(documentHandle, 2) != owner || Native.GetForegroundWindow() != owner)
                return SelectionCapture.Rejected(ReadStatus.FocusChanged);
            dynamic range = document.Selection;
            int type = range.Type;
            if (type is 0 or 1) return SelectionCapture.Rejected(ReadStatus.Empty);
            if (type != NormalText) return SelectionCapture.Rejected(ReadStatus.Multiple);
            int start = range.Start, end = range.End;
            if (start < 0 || end <= start) return SelectionCapture.Rejected(ReadStatus.Empty);
            if (end - start > Selection.MaximumLength) return SelectionCapture.Rejected(ReadStatus.TooLong);
            string? value = range.Text;
            var result = Selection.Validate(value);
            if (result.Status != ReadStatus.Ready) return new(result);
            var anchor = Anchor(window, (object)range);
            var token = CaptureRange(owner, handle, documentHandle, focus, (object)range, start, end, result.Text);
            if (Native.GetForegroundWindow() != owner || Native.GetAncestor(documentHandle, 2) != owner ||
                (int)range.Type != type || (int)range.Start != start || (int)range.End != end ||
                (string?)range.Text != value)
                return SelectionCapture.Rejected(ReadStatus.FocusChanged);
            return new(result, anchor, Document: token);
        }
        catch (Exception error) when (ProviderUnavailable(error))
        {
            return SelectionCapture.Rejected(ReadStatus.Unavailable);
        }
    }

    private static bool ProviderUnavailable(Exception error) =>
        error is RuntimeBinderException or InvalidCastException or COMException or InvalidOperationException
            or UnauthorizedAccessException or NotSupportedException or ArgumentException or ElementNotAvailableException
            or InvalidComObjectException or OverflowException;

    private static bool PlainText(string text) =>
        !string.IsNullOrWhiteSpace(text) && !text.Any(c => char.IsControl(c) || c is '\uFFFC' or '\u2028' or '\u2029');

    private static bool Editable(object identity) =>
        ((dynamic)identity).ReadOnly is false && ((dynamic)identity).ProtectionType is NoProtection;

    private static bool Matches(object range, int start, int end, string text) =>
        (int)((dynamic)range).Start == start && (int)((dynamic)range).End == end &&
        (string?)((dynamic)range).Text == text;

    private static DocumentRange? CaptureRange(nint owner, nint editor, nint window, AutomationElement focus,
        object selection, int start, int end, string text)
    {
        // Skip structural selections and read-only providers, while keeping translation available.
        // 结构化选区和只读文档仍可翻译，但不提供替换能力。
        if (end - start != text.Length || !PlainText(text)) return null;
        try
        {
            dynamic range = ((dynamic)selection).Range;
            if ((int)range.StoryType != MainTextStory || !Matches((object)range, start, end, text)) return null;
            object identity = range.Document;
            if (!Marshal.IsComObject(identity) || !Editable(identity)) return null;
            return new(owner, editor, window, focus, identity, start, end, text);
        }
        catch (Exception error) when (ProviderUnavailable(error))
        {
            return null;
        }
    }

    private static bool Focused(DocumentRange document)
    {
        if (Native.GetForegroundWindow() != document.Owner || Native.GetAncestor(document.Editor, 2) != document.Owner ||
            Native.GetAncestor(document.Window, 2) != document.Owner) return false;
        var focus = AutomationElement.FocusedElement;
        return focus != null && focus.Equals(document.Focus) && focus.Current.NativeWindowHandle == document.Editor &&
            new TextSource(focus).IsPassword == false;
    }

    internal static bool TryReplace(nint owner, DocumentRange document, string originalText, string translation)
    {
        if (owner == 0 || document.Owner != owner || originalText != document.Text ||
            !PlainText(translation) || translation == originalText) return false;
        try
        {
            if (!Focused(document)) return false;
            var window = GetWindow(document.Editor);
            if (window == null || (nint)(int)((dynamic)window).Hwnd != document.Window) return false;
            dynamic selection = ((dynamic)window).Selection;
            if ((int)selection.Type != NormalText) return false;
            // Check COM identity before reading text. Write only to a fixed range, never to the live selection.
            // 读取正文前先确认 COM 身份。仅写入锁定位置的范围，绝不写入可能移动的当前选区。
            dynamic target = selection.Range;
            if ((int)target.StoryType != MainTextStory || !ReferenceEquals((object)target.Document, document.Identity) ||
                !Editable(document.Identity) || !Matches((object)target, document.Start, document.End, originalText))
                return false;
            if (!Focused(document)) return false;
            dynamic current = ((dynamic)window).Selection;
            if ((int)current.Type != NormalText) return false;
            dynamic activeRange = current.Range;
            if ((int)activeRange.StoryType != MainTextStory ||
                !ReferenceEquals((object)activeRange.Document, document.Identity) ||
                !Matches((object)activeRange, document.Start, document.End, originalText) ||
                !Matches((object)target, document.Start, document.End, originalText) ||
                Native.GetForegroundWindow() != owner || !document.TryUse()) return false;
            target.Text = translation;
            return (string?)target.Text == translation;
        }
        catch (Exception error) when (ProviderUnavailable(error))
        {
            return false;
        }
    }

    private static Rectangle? Anchor(object window, object selection)
    {
        // Some providers can return text but no rectangle for an offscreen range.
        // 部分文档能提供文字，但不能提供屏幕以外选区的坐标。
        try
        {
            int left = 0, top = 0, width = 0, height = 0;
            ((dynamic)window).GetPoint(ref left, ref top, ref width, ref height, ((dynamic)selection).Range);
            if (width > 0 && height > 0) return new Rectangle(left, top, width, height);
        }
        catch (Exception error) when (error is RuntimeBinderException or InvalidCastException or COMException)
        {
            return null;
        }
        return null;
    }
}

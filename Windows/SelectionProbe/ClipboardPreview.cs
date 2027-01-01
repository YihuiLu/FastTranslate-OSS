using System;
using System.Runtime.InteropServices;

namespace FastTranslate.Windows;

internal readonly record struct ClipboardApproval(nint Window, uint Revision)
{
    internal bool Matches(nint owner, uint revision) =>
        Window != 0 && Window == owner && Revision != 0 && Revision == revision;
}

internal static class ClipboardPreview
{
    private const uint UnicodeText = 13;

    [DllImport("user32.dll")]
    internal static extern uint GetClipboardSequenceNumber();

    [DllImport("user32.dll")]
    private static extern nint GetClipboardOwner();

    internal static bool FromForeground(nint owner) => SameApplication(owner, GetClipboardOwner());

    internal static bool SameApplication(nint foreground, nint source)
    {
        if (foreground == 0 || source == 0) return false;
        Native.GetWindowThreadProcessId(foreground, out uint target);
        Native.GetWindowThreadProcessId(source, out uint actual);
        return target != 0 && target == actual;
    }

    [DllImport("user32.dll")]
    private static extern bool OpenClipboard(nint owner);

    [DllImport("user32.dll")]
    private static extern bool CloseClipboard();

    [DllImport("user32.dll")]
    private static extern nint GetClipboardData(uint format);

    [DllImport("kernel32.dll")]
    private static extern nint GlobalLock(nint handle);

    [DllImport("kernel32.dll")]
    private static extern bool GlobalUnlock(nint handle);

    [DllImport("kernel32.dll")]
    private static extern nuint GlobalSize(nint handle);

    // No listener. Only the explicit clipboard hotkey can request a bounded text read.
    // 不监听剪贴板，仅当用户明确按下剪贴板快捷键时读取有长度上限的文字。
    internal static SelectionCapture Read(nint owner, uint revision, ClipboardApproval? approval = null)
    {
        bool Current() => revision != 0 && revision == GetClipboardSequenceNumber() &&
            owner != 0 && owner == Native.GetForegroundWindow();
        if (!Current()) return SelectionCapture.Rejected(ReadStatus.FocusChanged);
        if (!OpenClipboard(0)) return SelectionCapture.Rejected(ReadStatus.Unavailable);
        try
        {
            if (!Current()) return SelectionCapture.Rejected(ReadStatus.FocusChanged);
            // Check ownership while the clipboard is locked, before asking for any data.
            // 打开剪贴板后先核对来源进程，再请求文字，避免显示其他应用的内容。
            if (!FromForeground(owner) && approval?.Matches(owner, revision) != true)
                return SelectionCapture.Rejected(ReadStatus.Unavailable);
            var data = GetClipboardData(UnicodeText);
            if (data == 0) return SelectionCapture.Rejected(ReadStatus.Empty);
            int count = (int)Math.Min((ulong)(GlobalSize(data) / 2), (ulong)Selection.MaximumLength + 1);
            if (count == 0) return SelectionCapture.Rejected(ReadStatus.Empty);
            var pointer = GlobalLock(data);
            if (pointer == 0) return SelectionCapture.Rejected(ReadStatus.Unavailable);
            try
            {
                var value = Decode(pointer, count);
                return Current() ? new SelectionCapture(value) : SelectionCapture.Rejected(ReadStatus.FocusChanged);
            }
            finally { GlobalUnlock(data); }
        }
        finally { CloseClipboard(); }
    }

    internal static Selection Decode(nint pointer, int count)
    {
        if (pointer == 0 || count <= 0) return new(ReadStatus.Unavailable);
        int length = 0;
        while (length < count && length <= Selection.MaximumLength && Marshal.ReadInt16(pointer, length * 2) != 0)
            length++;
        if (length > Selection.MaximumLength) return new(ReadStatus.TooLong);
        if (length == count) return new(ReadStatus.Unavailable);
        return Selection.Validate(Marshal.PtrToStringUni(pointer, length));
    }
}

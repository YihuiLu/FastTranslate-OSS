using System;
using System.Drawing;

namespace FastTranslate.Windows;

public enum ReadStatus
{
    Ready, Unavailable, Protected, Multiple, Empty, TooLong, FocusChanged, TimedOut
}

public interface ISelectionSource
{
    bool? IsPassword { get; }
    int RangeCount { get; }
    string GetText(int maximum);
}

public readonly record struct Selection(ReadStatus Status, string Text = "")
{
    public const int MaximumLength = 2048;

    public static Selection Read(ISelectionSource source, Func<bool>? acceptsRange = null)
    {
        // Do not ask for any text pattern until password status is known.
        // 明确排除密码输入框后才请求文本模式。
        if (source.IsPassword != false) return new(ReadStatus.Protected);
        return source.RangeCount switch
        {
            < 0 => new(ReadStatus.Unavailable),
            0 => new(ReadStatus.Empty),
            > 1 => new(ReadStatus.Multiple),
            _ when acceptsRange != null && !acceptsRange() => new(ReadStatus.FocusChanged),
            _ => Validate(source.GetText(MaximumLength + 1))
        };
    }

    public static Selection Validate(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return new(ReadStatus.Empty);
        if (text.Length > MaximumLength) return new(ReadStatus.TooLong);
        return new(ReadStatus.Ready, text);
    }

    public static bool MatchesDrag(Rectangle range, Point start, Point end, int dpi)
    {
        if (range.Width <= 0 || range.Height <= 0 || dpi is < 48 or > 960) return false;
        int margin = (int)Math.Ceiling(6 * dpi / 96.0);
        range.Inflate(margin, margin);
        return range.Contains(start) && range.Contains(end);
    }

    // Check the first and last text runs, not the whitespace between lines.
    // 核对首尾文字片段，不将多行之间的空白算作选区。
    public static bool MatchesTextRange(Rectangle first, Rectangle last, Point? start, Point end, int dpi)
    {
        if (dpi is < 48 or > 960 || first.Width < 1 || first.Height < 1 || last.Width < 1 || last.Height < 1)
            return false;
        int Unit(int value) => (int)Math.Ceiling(value * dpi / 96.0);
        first.Inflate(Unit(8), Unit(6));
        last.Inflate(Unit(8), Unit(6));
        if (start is not Point down) return first.Contains(end) || last.Contains(end);
        // Allow a release just beyond a line only if the press touched its opposite end.
        // 仅在起点位于选区首端时允许在行末留白处松开，反向亦然。
        int extra = Unit(88);
        bool AtEnd(Rectangle box, Point p, bool right) =>
            p.Y >= box.Top && p.Y < box.Bottom && (right
                ? p.X >= box.Left && p.X < box.Right + extra
                : p.X >= box.Left - extra && p.X < box.Right);
        return first.Contains(down) && AtEnd(last, end, true)
            || last.Contains(down) && AtEnd(first, end, false);
    }

    public static bool CanPublish(long initialWindow, long currentWindow, int ticket, int latest) =>
        initialWindow != 0 && initialWindow == currentWindow && ticket == latest;
}

public static class Placement
{
    // Monitor coordinates may be negative and the work area need not fill the screen.
    // 副屏坐标可以为负数，工作区也可能小于屏幕。
    public static Rectangle Fit(Rectangle work, Rectangle anchor, Size desired, int gap)
    {
        int width = Math.Min(work.Width, desired.Width);
        int height = Math.Min(work.Height, desired.Height);
        int left = Math.Clamp(anchor.Left, work.Left, work.Right - width);
        int top = anchor.Bottom + gap;
        if (top + height > work.Bottom) top = anchor.Top - height - gap;
        return new(left, Math.Clamp(top, work.Top, work.Bottom - height), width, height);
    }
}

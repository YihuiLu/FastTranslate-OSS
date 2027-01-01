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

    public static Selection Read(ISelectionSource source)
    {
        // Do not ask for any text pattern until password status is known.
        // 明确排除密码输入框后才请求文本模式。
        if (source.IsPassword != false) return new(ReadStatus.Protected);
        return source.RangeCount switch
        {
            < 0 => new(ReadStatus.Unavailable),
            0 => new(ReadStatus.Empty),
            > 1 => new(ReadStatus.Multiple),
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

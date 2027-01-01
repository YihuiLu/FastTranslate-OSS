using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Automation;
using System.Windows.Forms;
using global::Windows.Graphics.Imaging;
using global::Windows.Media.Ocr;
using global::Windows.Storage.Streams;

namespace FastTranslate.Windows;

internal static partial class HighlightSelection
{
    [DllImport("user32.dll")]
    private static extern bool GetClientRect(nint window, out Rectangle rect);

    [DllImport("user32.dll")]
    private static extern bool ClientToScreen(nint window, ref Point origin);

    private static bool Inside(nint owner, Point p) => Native.GetAncestor(Native.WindowFromPoint(p), 2) == owner;

    internal static bool IsSurface(AutomationElement focus, nint owner, Point start, Point end)
    {
        // Do not fall back from an edit field, password, document or a failed native text read.
        // 编辑框、密码框、文档和原生文字读取失败的情况均不进入图像识别。
        if (owner == 0 || focus.Current.ControlType != ControlType.Window ||
            focus.Current.NativeWindowHandle != owner || new TextSource(focus).IsPassword == true ||
            focus.GetCurrentPropertyValue(AutomationElement.IsTextPatternAvailableProperty) is true ||
            !Inside(owner, start) || !Inside(owner, end)) return false;
        bool SameRoot(Point p)
        {
            var node = AutomationElement.FromPoint(new System.Windows.Point(p.X, p.Y));
            return node != null && node.Equals(focus);
        }
        return SameRoot(start) && SameRoot(end) && SameRoot(new Point((start.X + end.X) / 2, (start.Y + end.Y) / 2));
    }

    internal static SelectionCapture Read(nint owner, Point start, Point end, CancellationToken token = default)
    {
        var unavailable = SelectionCapture.Rejected(ReadStatus.Unavailable);
        int dpi = (int)Native.GetDpiForWindow(owner);
        if (dpi <= 0 || !GetClientRect(owner, out var client)) return unavailable;
        Point top = default;
        if (!ClientToScreen(owner, ref top)) return unavailable;
        client.Location = top;
        var screen = Screen.FromPoint(start).Bounds;
        client.Intersect(screen);
        if (!client.Contains(start) || !client.Contains(end)) return unavailable;
        int Unit(int n) => (int)Math.Round(n * dpi / 96.0);
        int width = Math.Abs(start.X - end.X), height = Math.Abs(start.Y - end.Y);
        bool mayWrap = height >= Unit(7);
        if ((!mayWrap && width < Unit(7)) || width > 2300 || height > Unit(42 * MaxRows)) return unavailable;
        // Bound the search to the drag corridor. Only validated highlight strips are passed to OCR.
        // 只在拖选附近有限范围内定位高亮，仅将通过验证的逐行选区交给本机识别。
        int padding = Unit(mayWrap ? 460 : 24);
        var area = new Rectangle(Math.Min(start.X, end.X) - padding, Math.Min(start.Y, end.Y) - Unit(36),
                                 width + 2 * padding, height + Unit(72));
        area.Intersect(client);
        if (area.Width < 12 || area.Height < 8 || area.Width * (long)area.Height > MaxPixels) return unavailable;
        var localStart = new Point(start.X - area.X, start.Y - area.Y);
        var localEnd = new Point(end.X - area.X, end.Y - area.Y);
        if (Native.GetForegroundWindow() != owner) return unavailable;
        token.ThrowIfCancellationRequested();
        using var region = Capture(area);
        Rectangle[] rows = mayWrap ? FindRows(region, localStart, localEnd, dpi) : [];
        if (rows.Length == 0)
        {
            if (height > Unit(24) || Find(region, localStart, localEnd, dpi) is not Rectangle box ||
                localStart.Y < box.Top || localStart.Y >= box.Bottom ||
                localEnd.Y < box.Top || localEnd.Y >= box.Bottom) return unavailable;
            rows = [box];
        }

        var anchors = rows.Select(row => new Rectangle(area.X + row.X, area.Y + row.Y, row.Width, row.Height)).ToArray();
        if (anchors.Any(rect => !Uncovered(owner, rect))) return unavailable;
        var engine = OcrEngine.TryCreateFromUserProfileLanguages();
        if (engine == null) return unavailable;
        var lines = new List<string>();
        var snapshots = new List<byte[]>();
        for (int i = 0; i < rows.Length; i++)
        {
            token.ThrowIfCancellationRequested();
            if (!Uncovered(owner, anchors[i])) return unavailable;
            using var line = region.Clone(rows[i], PixelFormat.Format32bppArgb);
            snapshots.Add(Pixels(line));
            string? text = Recognize(line, engine, rows.Length > 1, token);
            if (string.IsNullOrWhiteSpace(text) || !text.Any(char.IsLetterOrDigit)) return unavailable;
            lines.Add(text);
        }

        // A single unstable row invalidates the whole result, including in automatic mode.
        // 任一行变化即丢弃整段结果，自动模式同样适用。
        for (int i = 0; i < rows.Length; i++)
        {
            token.ThrowIfCancellationRequested();
            if (!Uncovered(owner, anchors[i])) return SelectionCapture.Rejected(ReadStatus.FocusChanged);
            using var check = Capture(anchors[i]);
            if (!snapshots[i].AsSpan().SequenceEqual(Pixels(check)))
                return SelectionCapture.Rejected(ReadStatus.FocusChanged);
        }
        return new SelectionCapture(Selection.Validate(string.Join(Environment.NewLine, lines)),
            anchors.Aggregate(Rectangle.Union), true);
    }

    private static Bitmap Capture(Rectangle area)
    {
        var bitmap = new Bitmap(area.Width, area.Height, PixelFormat.Format32bppArgb);
        try
        {
            using var graphics = Graphics.FromImage(bitmap);
            graphics.CopyFromScreen(area.Location, Point.Empty, area.Size);
            return bitmap;
        }
        catch { bitmap.Dispose(); throw; }
    }

    private static bool Uncovered(nint owner, Rectangle area)
    {
        if (Native.GetForegroundWindow() != owner) return false;
        for (int x = area.Left; x < area.Right; x += 18)
        {
            if (!Inside(owner, new Point(x, area.Top)) || !Inside(owner, new Point(x, area.Bottom - 1)) ||
                !Inside(owner, new Point(x, area.Top + area.Height / 2))) return false;
        }
        return Inside(owner, new Point(area.Right - 1, area.Bottom - 1));
    }

    private static byte[] Pixels(Bitmap bitmap)
    {
        var data = bitmap.LockBits(new Rectangle(Point.Empty, bitmap.Size), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try
        {
            var pixels = new byte[data.Stride * data.Height];
            Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);
            return pixels;
        }
        finally { bitmap.UnlockBits(data); }
    }

    // Require straight colored edges spanning both drag endpoints and a contrasting text interior.
    // 要求两个拖选端点之间存在有色直边，并且内部包含与底色有明显反差的文字。
    internal static Rectangle? Find(Bitmap image, Point start, Point end, int dpi)
    {
        int w = image.Width, h = image.Height;
        var bounds = new Rectangle(Point.Empty, image.Size);
        if (w < 9 || h < 9 || dpi < 48 || !bounds.Contains(start) || !bounds.Contains(end)) return null;
        var bytes = Pixels(image);
        int Pixel(int x, int y) => BitConverter.ToInt32(bytes, (y * w + x) * 4) & 0xffffff;
        int tolerance = Math.Max(5, 18 * dpi / 96);
        int x1 = Math.Min(start.X, end.X), x2 = Math.Max(start.X, end.X);
        int mid = (x1 + x2) / 2;
        if (x2 - x1 < 7 * dpi / 96 || Math.Abs(start.Y - end.Y) > 24 * dpi / 96) return null;
        var edges = new Dictionary<(int left, int right, int color), (int first, int last)>();
        for (int y = 1; y < h - 1; ++y)
        {
            int color = Pixel(mid, y);
            int r = color >> 16, g = (color >> 8) & 255, b = color & 255;
            if (Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b)) < 24) continue;
            int left = mid, right = mid + 1;
            while (left > 0 && Pixel(left - 1, y) == color) left--;
            while (right < w && Pixel(right, y) == color) right++;
            if (left == 0 || right == w || Math.Abs(left - x1) > tolerance || Math.Abs(right - x2) > tolerance ||
                right - left < Math.Max(6, (x2 - x1) * 2 / 3) || right - left > (x2 - x1) * 2 + 4) continue;
            var key = (left, right, color);
            edges[key] = edges.TryGetValue(key, out var old) ? (old.first, y) : (y, y);
        }

        Rectangle? match = null;
        foreach (var (edge, rows) in edges)
        {
            int y1 = rows.first, y2 = rows.last;
            int height = y2 - y1 + 1;
            if (height < 9 * dpi / 96 || height > 42 * dpi / 96 || y1 < 2 || y2 + 2 >= h ||
                Math.Min(start.Y, end.Y) < y1 - height / 3 || Math.Max(start.Y, end.Y) > y2 + height / 3) continue;
            // Rounded message backgrounds can span the same endpoints. Require two actual horizontal edges.
            // 圆角气泡底色也可能覆盖拖选端点，要求上下两条边确实与外部底色分离。
            int background = 0, ink = 0, color = edge.color;
            int spill = 0;
            for (int row = y1; row <= y2; row++)
                if (Pixel(edge.left - 1, row) == color || Pixel(edge.right, row) == color) spill++;
            if (spill > height / 10) continue;
            if (!ClearEdge(bytes, w, edge.left, edge.right, y1 - 1, color) ||
                !ClearEdge(bytes, w, edge.left, edge.right, y2 + 1, color)) continue;
            for (int x = edge.left; x < edge.right; ++x)
            {
                for (int y = y1; y <= y2; ++y)
                {
                    int pixel = Pixel(x, y);
                    if (pixel == color) background++;
                    else if (Math.Abs((pixel >> 16) - (color >> 16)) + Math.Abs(((pixel >> 8) & 255) - ((color >> 8) & 255)) +
                             Math.Abs((pixel & 255) - (color & 255)) > 160) ink++;
                }
            }
            int area = height * (edge.right - edge.left);
            if (background < area * 0.44 || ink < Math.Max(8, area * 0.012) || ink > area * 0.5) continue;
            if (match != null) return null;
            match = Rectangle.FromLTRB(edge.left, y1, edge.right, y2 + 1);
        }
        return match;
    }

    internal static string? Recognize(Bitmap line)
    {
        var engine = OcrEngine.TryCreateFromUserProfileLanguages();
        if (engine == null) return null;
        return Recognize(line, engine, false);
    }

    private static string? Recognize(Bitmap line, OcrEngine engine, bool multiline, CancellationToken token = default)
    {
        // Flatten the selection tint to keep narrow glyphs legible against colored chat backgrounds.
        // 去掉高亮底色，减少彩色聊天背景下细窄字符的误识别。
        if (multiline)
        {
            var data = Pixels(line);
            int bg = BitConverter.ToInt32(data, 0) & 0xffffff;
            for (int i = 0; i < data.Length; i += 4)
            {
                int pixel = BitConverter.ToInt32(data, i) & 0xffffff;
                data[i] = data[i + 1] = data[i + 2] = Distance(bg, pixel) > 110 ? (byte)0 : (byte)255;
                data[i + 3] = 255;
            }
            var buffer = line.LockBits(new Rectangle(Point.Empty, line.Size), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            try { Marshal.Copy(data, 0, buffer.Scan0, data.Length); }
            finally { line.UnlockBits(buffer); }
        }
        int scale = line.Height <= 24 ? 3 : line.Height <= 48 ? 2 : 1;
        int pad = multiline ? 16 : 12;
        while (scale > 1 && line.Width * scale + 2 * pad > OcrEngine.MaxImageDimension) scale--;
        if (line.Width * scale + 2 * pad > OcrEngine.MaxImageDimension) return null;
        using var enlarged = new Bitmap(line.Width * scale + 2 * pad, line.Height * scale + 2 * pad);
        using (var g = Graphics.FromImage(enlarged))
        {
            g.Clear(line.GetPixel(0, 0));
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawImage(line, new Rectangle(pad, pad, line.Width * scale, line.Height * scale));
        }
        using var writer = new DataWriter();
        writer.WriteBytes(Pixels(enlarged));
        using var input = SoftwareBitmap.CreateCopyFromBuffer(writer.DetachBuffer(), BitmapPixelFormat.Bgra8,
            enlarged.Width, enlarged.Height, BitmapAlphaMode.Ignore);
        var result = engine.RecognizeAsync(input).AsTask(token).GetAwaiter().GetResult();
        if (result.Lines.Count != 1) return null;
        string text = result.Lines[0].Text.Trim();
        return Regex.Replace(text, @"(?<=\d)[ \u3000]*[%％]", "%");
    }
}

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;

namespace FastTranslate.Windows;

internal static partial class HighlightSelection
{
    private const int MaxRows = 10;
    private const int MaxPixels = 1_600_000;

    // A continuous text selection may wrap, but separate chat bubbles must never be joined.
    // 连续文字选区可以换行，不拼接多个聊天气泡。
    internal static Rectangle[] FindRows(Bitmap image, Point start, Point end, int dpi)
    {
        int width = image.Width, height = image.Height;
        var bounds = new Rectangle(0, 0, width, height);
        if (dpi is < 48 or > 960 || width * (long)height > MaxPixels ||
            !bounds.Contains(start) || !bounds.Contains(end)) return [];
        if (end.Y < start.Y) (start, end) = (end, start);
        int Unit(int value) => Math.Max(1, (int)Math.Round(value * dpi / 96d));
        if (end.Y - start.Y < Unit(7)) return [];
        var data = Pixels(image);
        int Pixel(int x, int y) => BitConverter.ToInt32(data, 4 * (y * width + x)) & 0xffffff;
        int minWidth = Unit(5), minHeight = Unit(9), maxHeight = Unit(42);
        int margin = Unit(14), gap = Unit(5);
        var strips = new List<(int color, Rectangle box)>();
        int candidates = 0;

        // Seed a strip at a solid top edge. Follow both vertical edges, even through the text.
        // 从实色上边缘开始，沿两侧直边追踪包含字迹的高亮条。
        for (int y = 2; y < height - 2; y++)
        {
            for (int x = 0; x < width;)
            {
                int left = x, color = Pixel(x++, y);
                while (x < width && Pixel(x, y) == color) x++;
                if (left < 2 || x > width - 2 || x - left < minWidth) continue;
                int r = color >> 16, g = (color >> 8) & 255, b = color & 255;
                if (Math.Max(r, Math.Max(g, b)) - Math.Min(r, Math.Min(g, b)) < 24) continue;
                int right = x;
                bool Edges(int row) => Pixel(left - 1, row) != color && Pixel(right, row) != color &&
                    (Pixel(left, row) == color || Pixel(left + 1, row) == color) &&
                    (Pixel(right - 1, row) == color || Pixel(right - 2, row) == color);
                if (!Edges(y) || Edges(y - 1)) continue;
                int bottom = y + 1;
                while (bottom < height && Edges(bottom)) bottom++;
                if (bottom > height - 2 || bottom - y < minHeight || bottom - y > MaxRows * maxHeight) continue;
                if (++candidates > 128) return [];
                // Adjacent unequal rows share an edge, so check the outer boundary of the group below.
                // 相邻的非等宽行共用一条边，只在下方验证整组的外边界。
                int inkStart = -1, lastInk = -1;
                var ink = new List<(int first, int last)>();
                int background = 0, marks = 0;
                for (int row = y; row < bottom; row++)
                {
                    int count = 0;
                    for (int col = left; col < right; col++)
                    {
                        int pixel = Pixel(col, row);
                        if (pixel == color) background++;
                        else if (Distance(color, pixel) > 150) count++;
                    }
                    marks += count;
                    if (count < Math.Max(1, (right - left) / 160)) continue;
                    if (inkStart < 0) inkStart = row;
                    else if (row - lastInk > Unit(3))
                    {
                        ink.Add((inkStart, lastInk));
                        inkStart = row;
                    }
                    lastInk = row;
                }
                int area = (right - left) * (bottom - y);
                if (background < area * 0.44 || marks < Math.Max(8, area * 0.012) || marks > area * 0.5 ||
                    inkStart < 0 || inkStart == y || lastInk + 1 >= bottom) continue;
                ink.Add((inkStart, lastInk));
                if (ink.Count > MaxRows) continue;

                // Equal-width adjoining rows can form one rectangle. Only cut through blank scanlines.
                // 等宽相邻行可能连成整块，只沿无字迹的水平间隙分割。
                var boxes = new List<Rectangle>();
                for (int i = 0; i < ink.Count; i++)
                {
                    int top = y + (bottom - y) * i / ink.Count;
                    int next = y + (bottom - y) * (i + 1) / ink.Count;
                    int lineHeight = next - top;
                    if (lineHeight < minHeight || lineHeight > maxHeight ||
                        ink[i].first <= top || ink[i].last >= next - 1 ||
                        ink[i].last - ink[i].first + 1 < lineHeight * 0.28) break;
                    boxes.Add(Rectangle.FromLTRB(left, top, right, next));
                }
                if (boxes.Count == ink.Count)
                    foreach (var box in boxes) strips.Add((color, box));
            }
        }
        Rectangle[]? match = null;
        foreach (var group in strips.GroupBy(item => item.color))
        {
            var rows = group.Select(item => item.box).Where(box => box.Bottom > start.Y && box.Top <= end.Y)
                .OrderBy(box => box.Top).ToArray();
            if (rows.Length is < 2 or > MaxRows || rows[0].Top > start.Y || rows[^1].Bottom <= end.Y ||
                Math.Abs(rows[0].Left - start.X) > margin || Math.Abs(rows[^1].Right - end.X) > margin) continue;
            int line = rows.Min(box => box.Height);
            int column = rows[1].Left;
            if (rows[0].Left + gap < column || rows.Skip(1).Any(box => Math.Abs(box.Left - column) > gap) ||
                rows.Any(box => box.Height > line * 1.32)) continue;
            bool adjacent = true;
            for (int i = 1; i < rows.Length; i++)
            {
                int space = rows[i].Top - rows[i - 1].Bottom;
                if (space < 0 || space > Math.Min(gap, line / 4)) adjacent = false;
            }
            if (!adjacent || !ClearEdge(data, width, rows[0].Left, rows[0].Right, rows[0].Top - 1, group.Key) ||
                !ClearEdge(data, width, rows[^1].Left, rows[^1].Right, rows[^1].Bottom, group.Key)) continue;
            if (match != null) return [];
            match = rows;
        }
        return match ?? [];
    }

    private static bool ClearEdge(byte[] pixels, int width, int left, int right, int y, int color)
    {
        int same = 0;
        for (int x = left; x < right; x++)
            if ((BitConverter.ToInt32(pixels, 4 * (y * width + x)) & 0xffffff) == color) same++;
        return same * 2 < right - left;
    }

    private static int Distance(int a, int b) => Math.Abs((a >> 16) - (b >> 16)) +
        Math.Abs(((a >> 8) & 255) - ((b >> 8) & 255)) + Math.Abs((a & 255) - (b & 255));
}

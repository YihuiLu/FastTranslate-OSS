using System.Drawing;
using System.Drawing.Imaging;
using System.Windows.Automation;
using FastTranslate.Windows;

internal static partial class Program
{
    private static void CheckSelectionPath()
    {
        // Replay a list nested inside a focused scroll pane, then its outer document.
        // 重放焦点滚动区域内的嵌套列表，文档在其上方多级祖先。
        static SelectionPath.Step Replay(int depth, int focus, ControlType hit)
        {
            var path = new SelectionPath();
            for (int i = 0; i < depth; i++)
            {
                var kind = i == 0 ? hit : i == 1 ? ControlType.List : ControlType.Group;
                var step = path.Visit(kind, i == focus);
                if (step == SelectionPath.Step.Stop) return step;
                if (i >= 10 && step != SelectionPath.Step.SkipContainer)
                    throw new System.InvalidOperationException("Unexpected deep container read");
            }
            return path.Visit(ControlType.Document, false);
        }
        Check(Replay(21, 5, ControlType.ListItem) == SelectionPath.Step.CheckRange,
            "nested code list requires selected document geometry");
        Check(Replay(21, -1, ControlType.ListItem) == SelectionPath.Step.Stop,
            "unfocused deep document cannot reuse another pane selection");
        Check(Replay(21, 5, ControlType.Button) == SelectionPath.Step.Stop,
            "drag on a button does not climb to a distant document");
        Check(Replay(60, 5, ControlType.Text) == SelectionPath.Step.Stop,
            "deep ancestor search is bounded");
    }

    private static void CheckHighlight()
    {
        CheckSelectionPath();
        // Pure geometry checks with synthetic bars. No screen capture, fonts or OCR.
        // 仅用合成色块和短线检查几何范围，不截屏、不加载字体、不调用文字识别。
        const int width = 160, height = 72;
        var blue = Color.FromArgb(48, 136, 232);
        var box = new Rectangle(24, 24, 112, 24);
        using var bitmap = new Bitmap(width, height, PixelFormat.Format32bppArgb);
        void Paint(Rectangle rectangle, Color background, Color? marks)
        {
            using var canvas = Graphics.FromImage(bitmap);
            canvas.Clear(Color.White);
            using var fill = new SolidBrush(background);
            canvas.FillRectangle(fill, rectangle);
            if (marks is not Color ink) return;
            using var bar = new SolidBrush(ink);
            for (int x = rectangle.Left + 6; x < rectangle.Right - 5; x += 9)
                canvas.FillRectangle(bar, x, rectangle.Top + 5, 3, 14);
        }

        Rectangle? Find(Point start, Point end, int dpi = 96) => HighlightSelection.Find(bitmap, start, end, dpi);
        var left = new Point(box.Left + 1, 35);
        var right = new Point(box.Right - 1, 37);
        Paint(box, blue, Color.White);
        Check(Find(left, right) == box, "highlight forward drag returns exact rectangle");
        Check(Find(right, left) == box, "highlight reverse drag returns same rectangle");
        Check(Find(left, right, 144) == box, "highlight at 150 percent scaling");
        Check(Find(new Point(50, 35), right) == null, "highlight misses horizontal drag boundary");
        Check(Find(new Point(25, 4), new Point(135, 4)) == null, "highlight outside drag row rejected");
        Check(Find(left, new Point(left.X + 2, left.Y)) == null, "highlight ignores short drag");
        Check(Find(new Point(25, 10), new Point(135, 60)) == null, "single row cannot explain a tall drag");
        Check(Find(new Point(-1, 35), right) == null && Find(left, new Point(width, 37)) == null,
            "highlight rejects out-of-bounds endpoints");

        Paint(box, blue, null);
        Check(Find(left, right) == null, "solid color without marks rejected");
        Paint(box, Color.LightGray, Color.Black);
        Check(Find(left, right) == null, "monochrome region rejected");
        Paint(box, blue, Color.FromArgb(51, 140, 235));
        Check(Find(left, right) == null, "low-contrast decoration rejected");

        foreach (var offset in new[] { new Point(-24, 0), new Point(24, 0), new Point(0, -24), new Point(0, 24) })
        {
            var clipped = box;
            clipped.Offset(offset);
            Paint(clipped, blue, Color.White);
            var start = new Point(clipped.Left + 1, clipped.Top + 11);
            var end = new Point(clipped.Right - 1, clipped.Top + 13);
            Check(Find(start, end) == null, $"highlight cut by image edge rejected ({offset.X},{offset.Y})");
        }
        CheckHighlightRows(blue);
        CheckMessageBackground();
    }

    private static void CheckMessageBackground()
    {
        using var image = new Bitmap(240, 100, PixelFormat.Format32bppArgb);
        var selected = new Rectangle(40, 31, 160, 38);
        void PaintMessage(bool highlight)
        {
            using var g = Graphics.FromImage(image);
            g.Clear(Color.White);
            using var message = new SolidBrush(Color.FromArgb(157, 242, 159));
            using var fill = new SolidBrush(Color.FromArgb(110, 228, 146));
            g.FillRoundedRectangle(message, new Rectangle(16, 14, 208, 72), new Size(12, 12));
            if (highlight) g.FillRectangle(fill, selected);
            for (int x = 44; x < 195; x += 15)
                g.FillRectangle(Brushes.Black, x, 39, 5, 22);
        }
        Rectangle? Locate() => HighlightSelection.Find(image, new Point(42, 50), new Point(198, 50), 192);
        PaintMessage(false);
        Check(Locate() == null, "rounded message alone is not a selection");
        PaintMessage(true);
        Check(Locate() == selected, "isolate a highlighted line within a colored message");
    }

    private static void CheckHighlightRows(Color blue)
    {
        using var image = new Bitmap(448, 176, PixelFormat.Format32bppArgb);
        void PaintRows(Rectangle[] rows, int blank = -1, int otherColor = -1)
        {
            using var canvas = Graphics.FromImage(image);
            canvas.Clear(Color.White);
            using var fill = new SolidBrush(blue);
            using var other = new SolidBrush(Color.FromArgb(220, 102, 32));
            for (int i = 0; i < rows.Length; i++)
            {
                var row = rows[i];
                canvas.FillRectangle(i == otherColor ? other : fill, row);
                if (i == blank) continue;
                int scale = row.Height / 20;
                for (int x = row.Left + 4 * scale; x <= row.Right - 7 * scale; x += 9 * scale)
                    canvas.FillRectangle(Brushes.White, x, row.Top + 4 * scale, 3 * scale, 13 * scale);
            }
        }

        static Point Start(Rectangle row) => new(row.Left + 1, row.Top + row.Height / 2);
        static Point End(Rectangle row) => new(row.Right - 1, row.Top + row.Height / 2);
        void Accept(string name, Rectangle[] rows, int dpi = 96)
        {
            PaintRows(rows);
            Point top = Start(rows[0]), bottom = End(rows[^1]);
            foreach (bool reverse in new[] { false, true })
            {
                var found = HighlightSelection.FindRows(image, reverse ? bottom : top, reverse ? top : bottom, dpi);
                string direction = reverse ? "reverse" : "forward";
                Check(found.Length == rows.Length, $"{name} {direction} returns every row");
                for (int i = 0; i < rows.Length; i++)
                {
                    // Permit a different split in the blank margin, but never include adjacent unselected text.
                    // 允许在行间空白中调整切分位置，不得纳入相邻未选文字。
                    var actual = found[i];
                    var row = rows[i];
                    int scale = row.Height / 20;
                    Check(actual.Left >= row.Left && actual.Right <= row.Right &&
                        actual.Left <= row.Left + 4 * scale && actual.Right >= row.Right - 12 * scale &&
                        actual.Top <= row.Top + 4 * scale && actual.Bottom >= row.Top + 17 * scale &&
                        actual.Top >= row.Top - 3 * scale && actual.Bottom <= row.Bottom + 3 * scale &&
                        (i == 0 || found[i - 1].Bottom <= actual.Top),
                        $"{name} {direction} isolates row {i + 1} in reading order");
                }
            }
        }

        void Reject(string name, Rectangle[] rows, int blank = -1, int otherColor = -1)
        {
            PaintRows(rows, blank, otherColor);
            Point top = Start(rows[0]), bottom = End(rows[^1]);
            Check(HighlightSelection.FindRows(image, top, bottom, 96).Length == 0 &&
                HighlightSelection.FindRows(image, bottom, top, 96).Length == 0, name);
        }

        var first = new Rectangle(24, 20, 178, 20);
        var second = new Rectangle(24, 42, 124, 20);
        var third = new Rectangle(24, 64, 62, 20);
        var suffix = new Rectangle(123, 20, 79, 20);
        var middle = new Rectangle(24, 42, 178, 20);
        Accept("two lines of unequal width", [first, second]);
        Accept("partial first and last lines", [suffix, middle, third]);
        Accept("vertical drag", [suffix, middle, new Rectangle(24, 64, 101, 20)]);
        Accept("touching equal-width lines", [first, new Rectangle(24, 40, 178, 20)]);
        Accept("touching unequal-width lines", [first, new Rectangle(24, 40, 124, 20)]);
        Accept("high DPI lines", [new Rectangle(48, 40, 356, 40), new Rectangle(48, 84, 248, 40)], 192);

        Reject("single line skipped by multiline detection", [first]);
        Reject("blank highlight between text lines rejected", [first, middle, third], blank: 1);
        Reject("missing middle line rejected", [first, third]);
        Reject("wide gap between messages rejected", [first, new Rectangle(24, 98, 124, 20)]);
        Reject("separate bubbles rejected", [first, new Rectangle(245, 42, 120, 20)]);
        Reject("different highlight colors rejected", [first, second], otherColor: 1);
        Reject("first line clipped at top rejected", [new Rectangle(24, 0, 178, 20), new Rectangle(24, 22, 124, 20)]);
        Reject("last line clipped at bottom rejected", [new Rectangle(24, 134, 178, 20), new Rectangle(24, 156, 124, 20)]);
        Reject("left edge clipped rejected", [new Rectangle(0, 20, 178, 20), new Rectangle(0, 42, 124, 20)]);
        Reject("right edge clipped rejected", [new Rectangle(270, 20, 178, 20), new Rectangle(270, 42, 124, 20)]);
    }
}

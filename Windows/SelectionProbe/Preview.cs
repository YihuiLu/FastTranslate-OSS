using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace FastTranslate.Windows;

internal sealed class Preview : Form
{
    private static readonly string[] Titles = ["翻译", "总结", "解释", "复制", "朗读"];
    private static readonly string[] Glyphs = ["\uE8C1", "\uE8A4", "\uE946", "\uE8C8", "\uE767"];
    private readonly Dictionary<string, Label> parts = new();
    private readonly List<string> pages = new();
    private readonly Font normal = new("Microsoft YaHei UI", 10);
    private readonly Font hint = new("Microsoft YaHei UI", 9);
    private readonly Font body = new("Microsoft YaHei UI", 11);
    private readonly Font icons = new("Segoe Fluent Icons", 11);
    private readonly Timer feedbackTimeout = new() { Interval = 1400 };
    private Action? approve;
    private Rectangle anchor;
    private double scale;
    private int page;
    private string origin = "", error = "", feedback = "";
    private TextAction operation;
    private bool replace, confirmReplace;
    private bool fromHighlight;
    private bool dark;
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    internal bool Dark
    {
        get => dark;
        set { dark = value; if (Visible) Render(); }
    }
    internal string SourceText { get; private set; } = "";
    internal string OutputText { get; private set; } = "";
    internal bool ToolbarVisible { get; private set; }
    internal bool Busy { get; private set; }
    internal bool HasError => error.Length > 0;
    internal bool HasTranslation => operation == TextAction.Translate && OutputText.Length != 0;
    internal bool Pinned { get; private set; }
    internal bool Speaking { get; private set; }
    internal bool Transient => !Speaking && (ToolbarVisible || approve != null);
    internal event Action<string>? OpenSelection;
    internal event Action<TextAction>? ActionRequested;
    internal event Action? CloseRequested;
    internal event Action? ReplaceRequested;

    internal Preview()
    {
        AutoScaleMode = AutoScaleMode.None;
        FormBorderStyle = FormBorderStyle.None;
        DoubleBuffered = TopMost = true;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        Name = "InlinePreview";
        feedbackTimeout.Tick += (_, _) => { feedbackTimeout.Stop(); feedback = ""; if (Visible) Render(); };
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(nint window, int attribute, ref int value, int size);

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000)) return;
        int rounded = 2;
        _ = DwmSetWindowAttribute(Handle, 33, ref rounded, sizeof(int));
    }

    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams
    {
        get
        {
            var options = base.CreateParams;
            // Tool window without activation, with native shadow. / 不激活的工具窗口，带系统阴影。
            options.ExStyle |= 0x08000080;
            options.ClassStyle |= 0x20000;
            return options;
        }
    }

    protected override void WndProc(ref Message message)
    {
        if (message.Msg == 0x21) { message.Result = 3; return; }
        base.WndProc(ref message);
    }

    internal void RequestApproval(Rectangle anchor, nint owner, Action confirm) =>
        Display(anchor, "剪贴板可能由远程桌面代管。确认刚复制的是你要查看的内容后再继续。", owner, true, confirm);

    internal void InvokeAction()
    {
        if (!Visible) return;
        if (approve != null) approve();
        else OpenSelection?.Invoke(SourceText);
    }

    internal void Display(Rectangle anchor, string value, nint owner, bool clipboard = false, Action? confirm = null, bool visual = false)
    {
        Dismiss();
        this.anchor = anchor;
        uint dpi = Native.GetDpiForWindow(owner);
        scale = dpi == 0 ? 1 : dpi / 96.0;
        SourceText = value;
        approve = confirm;
        fromHighlight = visual;
        origin = visual ? "本机识别" : clipboard ? "剪贴板" : "";
        ToolbarVisible = confirm == null;
        Render();
        Show();
    }

    internal void Perform(TextAction action)
    {
        if (!Visible || Busy || approve != null || (!ToolbarVisible && action is not (TextAction.Copy or TextAction.Speak))) return;
        ActionRequested?.Invoke(action);
    }

    internal void Retry()
    {
        if (Visible && HasError && !Busy) ActionRequested?.Invoke(operation);
    }

    internal void TogglePin()
    {
        if (!Visible || ToolbarVisible || approve != null) return;
        Pinned = !Pinned;
        Render();
    }

    internal void Start(TextAction action)
    {
        operation = action;
        Busy = true;
        ToolbarVisible = Speaking = replace = confirmReplace = false;
        feedback = error = OutputText = "";
        Render();
        Update();
    }

    internal void Fail(string message)
    {
        Busy = false;
        error = message;
        Render();
    }

    internal void Complete(string result, bool editable)
    {
        Busy = false;
        OutputText = result;
        replace = editable;
        page = 0;
        SplitPages(result);
        Render();
    }

    internal void Feedback(string note)
    {
        feedback = note;
        feedbackTimeout.Stop();
        feedbackTimeout.Start();
        Render();
    }

    internal void SetSpeaking(bool value)
    {
        Speaking = value;
        Render();
    }

    internal void Dismiss()
    {
        Hide();
        feedbackTimeout.Stop();
        approve = null;
        Pinned = Busy = ToolbarVisible = Speaking = confirmReplace = replace = false;
        SourceText = OutputText = error = feedback = origin = "";
        pages.Clear();
        foreach (var item in parts.Values) item.Text = "";
    }

    private int Px(int n) => (int)Math.Round(n * scale);
    private Color Tint(int light, int night) => Color.FromArgb(unchecked((int)0xFF000000) | (Dark ? night : light));
    private Color Muted => Tint(0x50607A, 0xB5C4D9);
    private Color Accent => Tint(0x2659DC, 0x90B6FF);
    private const TextFormatFlags Wrap = TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.TextBoxControl;

    private int HeightOf(string text)
    {
        using var graphics = CreateGraphics();
        int height = TextRenderer.MeasureText(graphics, text, body, new Size(Px(364), int.MaxValue), Wrap).Height;
        return (int)Math.Ceiling(height / scale) + 6;
    }

    // Never split an emoji or a combining character between pages. / 翻页时保持表情和组合字符完整。
    private void SplitPages(string text)
    {
        pages.Clear();
        int[] stops = StringInfo.ParseCombiningCharacters(text);
        for (int start = 0; start < text.Length;)
        {
            int low = Array.BinarySearch(stops, start) + 1, high = stops.Length;
            while (low < high)
            {
                int mid = (low + high + 1) / 2;
                int end = mid == stops.Length ? text.Length : stops[mid];
                if (HeightOf(text[start..end]) <= 226) low = mid;
                else high = mid - 1;
            }
            int limit = low == stops.Length ? text.Length : stops[low];
            pages.Add(text[start..limit]);
            start = limit;
        }
    }

    private Label Place(string id, string text, int x, int y, int w, int h, Font font, Color color,
        Action? click = null, string glyph = "", bool active = false)
    {
        if (!parts.TryGetValue(id, out var control))
        {
            control = click == null ? new Label { UseMnemonic = false, TextAlign = ContentAlignment.MiddleLeft }
                : new Chip(this);
            control.Name = id;
            parts[id] = control;
            Controls.Add(control);
        }
        if (control is Chip chip)
        {
            chip.Command = click;
            chip.Glyph = glyph;
            chip.Active = active;
            chip.AccessibleName = text;
        }
        control.Font = font;
        control.ForeColor = color;
        control.Text = text;
        control.SetBounds(Px(x), Px(y), Px(w), Px(h));
        control.Visible = true;
        return control;
    }

    private void Render()
    {
        SuspendLayout();
        BackColor = Tint(0xFFFFFF, 0x171F31);
        ForeColor = Tint(0x101F3C, 0xF1F5FC);
        foreach (var part in parts.Values) part.Visible = false;
        int width = 400, height;
        void Button(string id, string caption, int x, int y, int w, Action click, bool active = false, string icon = "") =>
            Place(id, caption, x, y, w, 32, normal, active ? Accent : ForeColor, click, icon, active);
        if (ToolbarVisible)
        {
            int lineCount = Math.Min(3, SourceText.AsSpan().Count('\n') + 1);
            int y = origin.Length == 0 ? 5 : 34 + (lineCount - 1) * 19;
            if (origin.Length > 0)
            {
                Place("Origin", origin, 13, 6, 63, 23, hint, Accent);
                var sample = Place("SelectionText", SourceText, 80, 6, 309, y - 11, hint, Muted);
                sample.AutoEllipsis = true;
                sample.TextAlign = lineCount == 1 ? ContentAlignment.MiddleLeft : ContentAlignment.TopLeft;
            }
            foreach (TextAction action in Enum.GetValues<TextAction>())
            {
                int i = (int)action;
                bool talking = action == TextAction.Speak && Speaking;
                string name = talking ? "停止" : Titles[i];
                if (feedback.Length > 0 && (action == TextAction.Copy && feedback != "朗读不可用" ||
                    action == TextAction.Speak && feedback == "朗读不可用"))
                    Button("Do" + action, feedback, 5 + i * 78, y, 78, () => Perform(action), true);
                else Button("Do" + action, name, 5 + i * 78, y, 78, () => Perform(action),
                    i == 0 || talking, talking ? "\uE71A" : Glyphs[i]);
            }
            height = y + 37;
        }
        else
        {
            string title = approve != null ? "剪贴板预览" : Titles[(int)operation] + (origin.Length == 0 ? "" : "  ·  " + origin);
            Place("Title", title, 16, 7, 160, 30, normal, Accent);
            if (feedback.Length > 0) Place("Notice", feedback, 183, 7, 90, 30, hint, Muted);
            if (approve == null) Button("Pin", Pinned ? "已固定" : "固定", 276, 6, 72, TogglePin, Pinned, "\uE718");
            Button("Dismiss", "×", 356, 6, 35, () => CloseRequested?.Invoke());
            var source = Place("SelectionText", SourceText, 16, 41, 368, 42, hint, Muted);
            source.AutoEllipsis = true;
            source.TextAlign = ContentAlignment.MiddleLeft;
            if (approve != null)
            {
                Button("Approve", "仅预览本次复制", 248, 93, 140, InvokeAction, true);
                height = 137;
            }
            else
            {
                string content = Busy ? $"正在{Titles[(int)operation]}…" : HasError ? error : pages.Count > 0 ? pages[page] : "";
                int h = Math.Clamp(HeightOf(content), 34, 230);
                Place("OutputText", content, 16, 91, 368, h, body, HasError ? Tint(0xB03032, 0xFF9D9C) : ForeColor);
                int bar = 101 + h;
                if (!Busy && pages.Count > 1)
                {
                    if (page > 0) Button("Previous", "上一页", 88, bar, 78, () => { page--; Render(); });
                    Place("Pages", $"{page + 1} / {pages.Count}", 170, bar, 60, 32, hint, Muted).TextAlign = ContentAlignment.MiddleCenter;
                    if (page + 1 < pages.Count) Button("Next", "下一页", 234, bar, 78, () => { page++; Render(); });
                    bar += 36;
                }
                if (!Busy)
                {
                    if (HasError) Button("Retry", "重试", 10, bar, 80, Retry, true, "\uE72C");
                    else
                    {
                        Button("CopyOutput", "复制", 10, bar, 80, () => Perform(TextAction.Copy), true, Glyphs[3]);
                        Button("ReadOutput", Speaking ? "停止" : "朗读", 94, bar, 80, () => Perform(TextAction.Speak), Speaking, Glyphs[4]);
                        if (replace) Button("Replace", confirmReplace ? "确认替换" : "替换原文", 181, bar, 100, () =>
                        {
                            if (!confirmReplace) { confirmReplace = true; Render(); }
                            else { replace = false; Render(); ReplaceRequested?.Invoke(); }
                        }, confirmReplace);
                    }
                    Button("OpenSelection", "打开主窗", 292, bar, 98, InvokeAction, false, "\uE8A7");
                }
                height = bar + (Busy ? 4 : 43);
            }
        }
        // Keep the window shadow clear of the highlighted pixels when the selection is rechecked.
        // 让窗口阴影避开高亮区域，便于复核原始选区。
        Bounds = Placement.Fit(Screen.FromRectangle(anchor).WorkingArea, anchor, new Size(Px(width), Px(height)),
            Px(fromHighlight ? 18 : 9));
        ResumeLayout(false);
        Invalidate(true);
    }

    private sealed class Chip : Label
    {
        internal Action? Command;
        internal string Glyph = "";
        internal bool Active;
        private readonly Preview host;
        internal Chip(Preview host)
        {
            this.host = host;
            Cursor = Cursors.Hand;
            AccessibleRole = AccessibleRole.PushButton;
            UseMnemonic = false;
            DoubleBuffered = true;
            SetStyle(ControlStyles.StandardDoubleClick, false);
            MouseEnter += (_, _) => Invalidate();
            MouseLeave += (_, _) => Invalidate();
            Click += (_, _) => Command?.Invoke();
        }
        protected override void OnPaint(PaintEventArgs e)
        {
            bool hover = ClientRectangle.Contains(PointToClient(Cursor.Position));
            if (Active || hover)
            {
                using var brush = new SolidBrush(hover ? host.Tint(0xDFEBFF, 0x394E6F) : host.Tint(0xE9F0FF, 0x253964));
                e.Graphics.SmoothingMode = SmoothingMode.AntiAlias;
                e.Graphics.FillRoundedRectangle(brush, ClientRectangle, new Size(host.Px(7), host.Px(7)));
            }
            const TextFormatFlags flags = TextFormatFlags.SingleLine | TextFormatFlags.VerticalCenter |
                TextFormatFlags.HorizontalCenter | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix;
            var area = ClientRectangle;
            if (Glyph.Length > 0)
            {
                int left = Math.Max(0, (Width - TextRenderer.MeasureText(e.Graphics, Text, Font, Size.Empty, flags).Width - host.Px(22)) / 2);
                TextRenderer.DrawText(e.Graphics, Glyph, host.icons, new Rectangle(left, 0, host.Px(18), Height), ForeColor, flags);
                area = new Rectangle(host.Px(22), 0, Width - host.Px(22), Height);
            }
            TextRenderer.DrawText(e.Graphics, Text, Font, area, ForeColor, flags);
        }
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            feedbackTimeout.Dispose();
            normal.Dispose();
            body.Dispose();
            hint.Dispose();
            icons.Dispose();
        }
        base.Dispose(disposing);
    }
}

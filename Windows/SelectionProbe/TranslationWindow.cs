using System.Drawing;
using System.Windows.Forms;
using System.Windows.Forms.Integration;
using System.Windows.Media.Imaging;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    internal MainSurface View { get; } = new();

    private void BuildWindow()
    {
        SuspendLayout();
        Text = "FastTranslate · 文本翻译";
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(972, 632);
        MinimumSize = new Size(736, 530);

        using var resource = typeof(Probe).Assembly.GetManifestResourceStream("FastTranslate.Windows.FastTranslate.ico");
        Icon = new Icon(resource!, 128, 128);
        View.BrandIcon.Source = new BitmapImage(new System.Uri("pack://application:,,,/FastTranslate;component/Assets/FastTranslate.png"));
        var host = new ElementHost { Dock = DockStyle.Fill, Child = View, Name = "TranslationHost" };
        Controls.Add(host);

        void RefreshFrame()
        {
            BackColor = View.Dark ? Color.FromArgb(14, 20, 34) : Color.FromArgb(246, 248, 252);
            if (IsHandleCreated) SurfaceTheme.TitleBar(Handle, View.Dark);
        }
        View.ThemeChanged += RefreshFrame;
        HandleCreated += (_, _) => RefreshFrame();
        Load += (_, _) =>
        {
            // Clamp the outer frame after DPI scaling. Smaller desktops can scroll the WPF surface.
            // 在 DPI 缩放后限制窗口外框，小屏使用 WPF 视图内滚动。
            var work = Screen.FromControl(this).WorkingArea;
            int width = System.Math.Min(Width, work.Width);
            int height = System.Math.Min(Height, work.Height);
            MinimumSize = new Size(System.Math.Min(MinimumSize.Width, width), System.Math.Min(MinimumSize.Height, height));
            Bounds = new Rectangle(work.Left + (work.Width - width) / 2, work.Top + (work.Height - height) / 2, width, height);
        };
        Shown += (_, _) => { if (View.Viewport.IsVisible) View.SourceText.Focus(); };
        Disposed += (_, _) => View.DetachTheme();
        RefreshFrame();
        ResumeLayout(true);
    }
}

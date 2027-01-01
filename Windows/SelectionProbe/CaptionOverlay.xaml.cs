using System;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Forms.Integration;

namespace FastTranslate.Windows;

internal partial class CaptionOverlay : Window
{
    private bool disposing;
    internal event Action? Restore;
    internal event Action? PreferenceChanged;
    internal int SubtitleSize { get; private set; }
    internal nint Handle => new WindowInteropHelper(this).Handle;

    internal CaptionOverlay(MainSurface owner, ResidentSettings preferences)
    {
        InitializeComponent();
        Resources["ActionButton"] = owner.FindResource("ActionButton");
        Resources["PrimaryButton"] = owner.FindResource("PrimaryButton");
        Icon = owner.BrandIcon.Source;
        SurfaceTheme.Apply(Resources, owner.Dark);
        Glass.Opacity = preferences.SubtitleOpacity / 100d;
        Alpha.Value = preferences.SubtitleOpacity;
        SetSize(preferences.SubtitleSize);
        Alpha.ValueChanged += (_, _) =>
        {
            Glass.Opacity = Alpha.Value / 100d;
            PreferenceChanged?.Invoke();
        };
        Minimal.Click += (_, _) =>
        {
            bool minimal = Sizing.Visibility == Visibility.Visible;
            Sizing.Visibility = minimal ? Visibility.Collapsed : Visibility.Visible;
            Minimal.Content = minimal ? "标准" : "极简";
            Original.TextAlignment = Translated.TextAlignment = minimal ? TextAlignment.Center : TextAlignment.Left;
            MinWidth = minimal ? 475 : 706;
            if (Width < MinWidth) Width = MinWidth;
            Height = minimal ? 166 : 231;
            Status.Visibility = minimal ? Visibility.Collapsed : Visibility.Visible;
            Glass.Opacity = minimal ? Math.Min(0.75, Alpha.Value / 100d) : Alpha.Value / 100d;
        };
        Smaller.Click += (_, _) => SetSize(SubtitleSize - 2);
        Larger.Click += (_, _) => SetSize(SubtitleSize + 2);
        Expand.Click += (_, _) => Restore?.Invoke();
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) { e.Handled = true; Restore?.Invoke(); }
        };
        Grip.MouseLeftButtonDown += (_, _) => DragMove();
        Closing += (_, e) =>
        {
            if (disposing) return;
            e.Cancel = true;
            Dispatcher.InvokeAsync(() => Restore?.Invoke());
        };
        ElementHost.EnableModelessKeyboardInterop(this);
    }

    private void SetSize(int size)
    {
        SubtitleSize = Math.Clamp(size, 16, 36);
        Translated.FontSize = SubtitleSize;
        Original.FontSize = SubtitleSize * 0.8;
        Smaller.IsEnabled = SubtitleSize > 16;
        Larger.IsEnabled = SubtitleSize < 36;
        PreferenceChanged?.Invoke();
    }

    internal void Present(System.Drawing.Rectangle work)
    {
        _ = new WindowInteropHelper(this).EnsureHandle();
        var source = HwndSource.FromHwnd(Handle);
        var scale = source.CompositionTarget.TransformToDevice;
        if (!IsVisible)
        {
            var bounds = new Rect(work.Left / scale.M11, work.Top / scale.M22, work.Width / scale.M11, work.Height / scale.M22);
            if (double.IsNaN(Left) || double.IsNaN(Top) ||
                !bounds.Contains(new Point(Left + Width / 2, Top + Height / 2)))
            {
                Width = Math.Min(Width, bounds.Width - 20);
                Left = bounds.Left + (bounds.Width - Width) / 2;
                Top = Math.Max(bounds.Top, bounds.Bottom - Height - 42);
            }
            Show();
        }
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
    }

    internal void Destroy()
    {
        disposing = true;
        Close();
    }
}

using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Microsoft.Win32;

namespace FastTranslate.Windows;

internal static class SurfaceTheme
{
    internal static bool IsDark(int index)
    {
        if (index != 0) return index == 2;
        try
        {
            return Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "AppsUseLightTheme", 1) is 0;
        }
        catch (Exception error) when (error is System.Security.SecurityException or UnauthorizedAccessException or System.IO.IOException)
        {
            return false;
        }
    }

    internal static void Apply(ResourceDictionary resources, bool dark)
    {
        void Brush(string name, uint light, uint night)
        {
            uint rgb = dark ? night : light;
            var brush = new SolidColorBrush(Color.FromRgb((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb));
            brush.Freeze();
            resources[name] = brush;
        }
        Brush("Canvas",     0xF6F8FC, 0x0E1422);
        Brush("Panel",      0xFFFFFF, 0x171F31);
        Brush("ResultPane", 0xFAFCFF, 0x1A2336);
        Brush("Line",       0xDCE3ED, 0x2B3952);
        Brush("Ink",        0x101F3C, 0xF0F4FA);
        Brush("Muted",      0x50607A, 0xB4C2D7);
        Brush("Placeholder",0x74849A, 0x98A8BF);
        Brush("Track",      0xE5EBF3, 0x121925);
        Brush("SwitchOff",  0x8293AA, 0x61728B);
        Brush("Hover",      0xE9F0FF, 0x253964);
        Brush("Accent",     0x2659DC, 0x90B6FF);
        Brush("Action",     0x2459E1, 0x355FEA);
        Brush("ActionHover",0x134BAE, 0x397BE5);
        Brush("Selection",  0xB7D2FF, 0x35598F);
        Brush("Success",    0x06795F, 0x69E3BE);
        Brush("Warning",    0xA9490C, 0xFFB57E);
        Brush("Danger",     0xB5223E, 0xFF8EA3);
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(nint window, int attribute, ref int value, int size);

    internal static void TitleBar(nint handle, bool dark)
    {
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000)) return;
        int enabled = dark ? 1 : 0;
        _ = DwmSetWindowAttribute(handle, 20, ref enabled, sizeof(int));
    }
}

internal partial class MainSurface : UserControl
{
    internal bool Dark { get; private set; }
    internal event Action? ThemeChanged;
    private int selectedTheme;

    internal MainSurface()
    {
        InitializeComponent();
        ProductVersion.Text = "FastTranslate " + Setup.InstallVersion;
        Theme.SelectionChanged += (_, _) => ApplyTheme(Theme.SelectedIndex);
        Loaded += (_, _) =>
        {
            DetachTheme();
            SystemEvents.UserPreferenceChanged += SystemChanged;
            ApplyTheme(Theme.SelectedIndex);
        };
        Unloaded += (_, _) => DetachTheme();
        ApplyTheme(0);
    }

    internal void ApplyTheme(int index)
    {
        selectedTheme = index;
        bool dark = SurfaceTheme.IsDark(index);
        if (Dark == dark && Resources.Contains("Canvas")) return;
        Dark = dark;
        SurfaceTheme.Apply(Resources, dark);
        ThemeChanged?.Invoke();
    }

    private void SystemChanged(object? sender, UserPreferenceChangedEventArgs e) =>
        Dispatcher.InvokeAsync(() =>
        {
            if (IsLoaded && selectedTheme == 0) ApplyTheme(0);
        });

    internal void DetachTheme() => SystemEvents.UserPreferenceChanged -= SystemChanged;
}

using System;
using System.Windows.Forms;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    private CaptionSurface? captions;
    private ResidentSettings originalPreferences = new();
    private bool closingCaptions;
    internal CaptionSurface? Captions => captions;

    internal CaptionSurface EnsureCaptions()
    {
        if (captions == null)
        {
            captions = new CaptionSurface(View, originalPreferences, copyText, SelectedProfile,
                () => useCustom ? Destination : null, history);
            View.Captions.Content = captions;
            captions.ShowOverlay += ShowFloating;
            captions.Overlay.Restore += ShowMainWindow;
            captions.Configure += () => ShowSettings();
            captions.Estimate += ShowCosts;
            captions.PreferencesChanged += SavePreferences;
            captions.Updated += UpdateSessionBar;
            View.ThemeChanged += captions.ThemeChanged;
        }
        return captions;
    }

    internal void ShowCaptions(bool floating = false)
    {
        if (exitRequested || !Enabled || IsDisposed || Disposing || closingCaptions) return;
        CancelPreview();
        var surface = EnsureCaptions();
        surface.MountLocalModels(null);
        Navigate(View.Captions, View.OpenCaptions, "AI 同传");
        surface.RefreshProvider();
        if (floating) ShowFloating();
        else ShowMainWindow();
    }

    private void ShowTextPage()
    {
        ShowMainWindow();
        Navigate(View.Viewport, View.OpenText, "文本翻译");
        View.SourceText.Focus();
    }

    private void ShowFloating()
    {
        if (captions == null) return;
        var work = Screen.FromControl(this).WorkingArea;
        Hide();
        captions.Overlay.Present(work);
    }

    // Stop capture before closing to the tray. Drain ASR and pending translations before exit.
    // 最小化到托盘前先停止收音，退出前等待识别和翻译收尾。
    private async void EndBeforeClose()
    {
        if (captions == null || closingCaptions) return;
        closingCaptions = true;
        captions.Stop();
        await captions.Completion;
        if (IsDisposed || Disposing) return;
        BeginInvoke((Action)(() =>
        {
            closingCaptions = false;
            Close();
        }));
    }
}

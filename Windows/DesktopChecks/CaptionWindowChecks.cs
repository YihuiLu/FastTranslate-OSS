using System;
using System.IO;
using FastTranslate.Windows;

internal static partial class Program
{
    private static void CheckCaptionWindow()
    {
        Check(CaptionSession.Remaining(0, TimeSpan.FromDays(1)) == int.MaxValue &&
              CaptionSession.Remaining(1, TimeSpan.FromSeconds(30.5)) == 30 &&
              CaptionSession.Remaining(1, TimeSpan.FromSeconds(60)) == 0,
              "subtitle silence deadline, countdown and disabled timer");
        var folder = Directory.CreateTempSubdirectory("FT-window-");
        try
        {
            string path = Path.Combine(folder.FullName, "test.json");
            using var form = new Probe(true, path);
            form.ShowMainWindow();
            form.View.SourceText.Text = "unsent draft";
            form.ShowCaptions();
            System.Windows.Forms.Application.DoEvents();
            form.View.UpdateLayout();
            var captions = form.Captions!;
            var overlay = captions.Overlay;
            Check(!captions.Running && !overlay.IsVisible && form.Visible && captions.Toggle.IsEnabled &&
                captions.Setup.IsVisible && !captions.Live.IsVisible && captions.Archive.IsChecked == false,
                "caption setup starts with no audio capture, translation or automatic archive");
            form.ShowCaptions(true);
            Check(overlay.IsVisible && overlay.Topmost && !form.Visible && !captions.Running,
                "floating and full captions are mutually exclusive before starting");
            overlay.Alpha.Value = 65;
            captions.Idle.SelectedIndex = 2;
            captions.Target.SelectedIndex = 2;
            captions.Engine.SelectedIndex = 1;
            captions.Archive.IsChecked = true;
            form.ShowMainWindow();
            Check(!overlay.IsVisible && form.Visible && overlay.Glass.Opacity == 0.65 &&
                form.View.SourceText.Text == "unsent draft" && form.View.ResultText.Text.Length == 0 &&
                form.View.Direction.SelectedIndex == 0 && form.View.Model.SelectedIndex == 0,
                "overlay restore preserves the draft and isolates subtitle translation preferences");
            var saved = ResidentSettings.Load(path);
            Check(saved is { IdleMinutes: 5, SubtitleOpacity: 65, CaptionDirection: 2, CaptionModel: 1, SaveMeetings: true }
                && !File.ReadAllText(path).Contains("unsent draft", StringComparison.Ordinal),
                "save display and session preferences without storing translation text");
            form.ExitApplication();
            Check(form.IsDisposed && !overlay.IsVisible && !captions.Running, "explicit exit releases caption windows");
        }
        finally { folder.Delete(true); }
    }
}

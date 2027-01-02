using System;
using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Controls;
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
            var slot = new ContentControl();
            captions.MountLocalModels(slot);
            Check(slot.Content == captions.LocalPanel && captions.LocalPanel.Visibility == System.Windows.Visibility.Visible &&
                !ResidentSettings.Load(path).LocalRecognition, "model management does not opt in to local speech");
            captions.MountLocalModels(null);
            Check(slot.Content == null && captions.LocalPanel.Visibility == System.Windows.Visibility.Collapsed,
                "model controls return to the caption page without changing the active plan");
            form.View.LocalRecognition.IsChecked = true;
            Check(captions.LocalPanel.IsVisible && captions.LocalMode.IsChecked == true &&
                captions.Device.SelectedIndex == 0 && captions.SpeechModel.SelectedIndex == 0,
                "caption panel follows the global plan with GPU preferred");
            if (Environment.GetEnvironmentVariable("FT_CAPTURE_TEST_VIEWS") == "1")
            {
                var view = form.View;
                form.ClientSize = new System.Drawing.Size(1190, 832);
                captions.SystemOnly.IsChecked = true;
                view.Theme.SelectedIndex = 1;
                void Capture(string name)
                {
                    System.Windows.Forms.Application.DoEvents();
                    view.UpdateLayout();
                    var image = new RenderTargetBitmap((int)view.ActualWidth, (int)view.ActualHeight, 96, 96, PixelFormats.Pbgra32);
                    image.Render(view);
                    var png = new PngBitmapEncoder();
                    png.Frames.Add(BitmapFrame.Create(image));
                    using var output = File.Create($"windows-{name}.png");
                    png.Save(output);
                }
                Capture("local");
                Press(view.OpenSettings);
                Capture("plans");
                Press(view.OpenCost);
                Capture("cost");
                Press(view.OpenCaptions);
            }
            captions.SpeechModel.SelectedIndex = 1;
            captions.Device.SelectedIndex = 1;
            captions.OfflineOnly.IsChecked = true;
            Check(ResidentSettings.Load(path) is { LocalRecognition: true, SpeechModel: 1, UseCpu: true, TranscribeOnly: true } &&
                !captions.TranslationOptions.IsVisible && !captions.Drafts.IsEnabled,
                "offline transcription persists separately and disables online translation controls");
            captions.LocalMode.SetCurrentValue(CheckBox.IsCheckedProperty, false);
            Check(form.View.LocalRecognition.IsChecked == false && !ResidentSettings.Load(path).LocalRecognition &&
                captions.TranslationOptions.IsVisible, "caption plan syncs back to global settings");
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
            bool waiting = false;
            var options = new CaptionOptions(-1, true, "系统声音", 1, TranslationModel.Flash, TranslationDirection.Auto,
                false, false, TranslationDomain.General, new LocalSpeechOptions(LocalSpeechModel.Models[0], false), true);
            captions.BeginSession(options, "", null, (session, _) =>
            {
                session.Startup(SpeechStartup.WarmingGpu);
                waiting = captions.StartupProgress.IsIndeterminate && captions.Empty.Text.Contains("GPU") &&
                    captions.StartupTime.Text.Contains("尚未收音") && captions.Toggle.Content.Equals("取消加载") &&
                    overlay.Toggle.Content.Equals("取消加载") && !captions.LocalPanel.IsEnabled;
                captions.StartOrStop();
                return System.Threading.Tasks.Task.CompletedTask;
            });
            Check(waiting && !captions.Running && !captions.StartupProgress.IsIndeterminate && captions.LocalPanel.IsEnabled,
                "both caption views indicate GPU warmup, support cancellation and unlock model selection");
            form.ExitApplication();
            Check(form.IsDisposed && !overlay.IsVisible && !captions.Running, "explicit exit releases caption windows");
        }
        finally { folder.Delete(true); }
    }
}

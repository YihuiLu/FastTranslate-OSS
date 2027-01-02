using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Media;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using FastTranslate.Windows;
using NAudio.CoreAudioApi;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    // Explicit opt-in on a quiet test desktop. Send only the two synthetic samples over loopback.
    // 仅在安静的测试桌面上显式运行，系统回环只播放两条合成样本。
    private static int CheckLiveCaptionUi(string english, string chinese)
    {
        Forms.Application.SetHighDpiMode(Forms.HighDpiMode.PerMonitorV2);
        Forms.Application.EnableVisualStyles();
        var folder = Directory.CreateTempSubdirectory("FT-voice-");
        using var form = new Probe(true, Path.Combine(folder.FullName, "settings.json"));
        var view = form.View;
        void WaitFor(Func<bool> complete, string condition, int seconds = 24)
        {
            var timer = Stopwatch.StartNew();
            do
            {
                Forms.Application.DoEvents();
                if (complete()) { Check(true, condition); return; }
                Thread.Sleep(30);
            } while (timer.Elapsed.TotalSeconds < seconds);
            Console.WriteLine("FAIL timeout " + condition);
            throw new TimeoutException();
        }
        void Screenshot(string name, FrameworkElement? element = null)
        {
            if (Environment.GetEnvironmentVariable("FT_CAPTURE_TEST_VIEWS") != "1") return;
            var visual = element ?? view;
            visual.UpdateLayout();
            Forms.Application.DoEvents();
            var image = new RenderTargetBitmap((int)visual.ActualWidth, (int)visual.ActualHeight, 96, 96, PixelFormats.Pbgra32);
            image.Render(visual);
            var png = new PngBitmapEncoder();
            png.Frames.Add(BitmapFrame.Create(image));
            using var output = File.Create(name + ".png");
            png.Save(output);
        }

        try
        {
            form.ShowMainWindow();
            view.Theme.SelectedIndex = 1;
            view.Domain.SelectedIndex = 1;
            view.SourceText.Text = "The battery level is 85%. [微笑]";
            var store = new DraftStore(folder.FullName);
            WaitFor(() => File.Exists(store.FilePath), "unsent draft flushed during editing");
            Screenshot("draft");
            Press(view.Translate);
            WaitFor(() => view.ResultText.Text.Contains("85") && view.ResultText.Text.Contains("[微笑]"), "desktop translation with protected emoji");
            Check(!File.Exists(store.FilePath), "successful live translation removes encrypted draft");
            Screenshot("text");
            Press(view.OpenCost);
            Screenshot("cost");
            Press(view.OpenSettings);
            Screenshot("plans");
            Press(view.ProvidersTab);
            Check(view.CheckText.IsVisible, "translation test is reachable from provider settings");
            Press(view.CheckText);
            WaitFor(() => view.CheckText.IsEnabled, "translation check completed");
            Check(view.TextTest.Text.Contains("通过"), "translation check validated");
            Screenshot("services");
            Press(view.VoiceTab);
            Check(view.CheckSpeech.IsVisible, "speech test is reachable from speech settings");
            Press(view.CheckSpeech);
            WaitFor(() => view.CheckSpeech.IsEnabled, "ASR handshake completed");
            Check(view.SpeechTest.Text.Contains("通过"), "ASR handshake without microphone");
            Screenshot("speech");
            Press(view.AppearanceTab);
            Screenshot("draft-settings");
            Press(view.ShowWelcome);
            Press(view.Demo);
            Screenshot("welcome");
            Press(view.OpenCaptions);
            var captions = form.Captions!;
            var overlay = captions.Overlay;
            Check(captions.Domain.SelectedIndex == 1, "shared technical profile");
            captions.SystemOnly.IsChecked = true;
            Check(!captions.Running && captions.Archive.IsChecked == false, "no automatic capture or archive");
            Screenshot("setup");
            view.Theme.SelectedIndex = 2;
            Screenshot("setup-dark");
            using var endpoints = new MMDeviceEnumerator();
            using var output = endpoints.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            for (int i = 0; i < 20; i++)
            {
                if (output.AudioMeterInformation.MasterPeakValue > 0.0001)
                    throw new InvalidOperationException("Output device already playing audio");
                Thread.Sleep(50);
            }
            Press(captions.Toggle);
            WaitFor(() => captions.Toggle.Content?.ToString() == "结束同传", "listening through loopback");
            Press(view.OpenCost);
            Check(view.ActiveBar.IsVisible && captions.Running, "cost page keeps session running");
            Press(view.ResumeSession);
            Check(captions.Live.IsVisible && captions.Running, "return to same live session");

            bool HasPair(string source, string target) => captions.Feed.Children.OfType<Border>().Any(item =>
                item.Child is StackPanel panel && panel.Children[1] is TextBlock original && panel.Children[2] is TextBlock translated
                && original.Text.Contains(source, StringComparison.OrdinalIgnoreCase)
                && translated.Text.Contains(target, StringComparison.OrdinalIgnoreCase));
            using var en = new SoundPlayer(english);
            using var zh = new SoundPlayer(chinese);
            en.Load();
            zh.Load();
            en.Play();
            WaitFor(() => HasPair("battery", "电池"), "English audio translated to Chinese");
            Screenshot("live");
            Press(captions.Float);
            Check(!form.Visible && overlay.IsVisible && captions.Running, "switch to overlay without stopping");
            Press(overlay.Larger);
            overlay.Alpha.Value = 85;
            zh.Play();
            WaitFor(() => HasPair("开会", "meeting") || HasPair("会议", "meeting"), "Chinese audio translated to English");
            Screenshot("overlay", (FrameworkElement)overlay.Content);
            Press(overlay.Minimal);
            Screenshot("minimal", (FrameworkElement)overlay.Content);
            Press(overlay.Toggle);
            WaitFor(() => !captions.Running && captions.Completion.IsCompleted, "stop from overlay and drain pending text");
            Press(overlay.Expand);
            Check(form.Visible && !overlay.IsVisible && !captions.Running && captions.Feed.Children.Count >= 2, "return after stop");
            Screenshot("result");
            return 0;
        }
        finally
        {
            form.Captions?.Stop();
            if (form.Captions?.Running == true) WaitFor(() => !form.Captions.Running, "release audio after error");
            form.ExitApplication();
            folder.Delete(true);
        }
    }
}

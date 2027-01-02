using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using FastTranslate.Windows;
using NAudio.Wave;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    // Explicit opt-in only. Feed two synthetic samples without opening any audio devices.
    // 仅手动运行，直接传入两条合成语音，不打开音频设备。
    private static int CheckMultilingual(string french, string japanese)
    {
        var fr = Language.FromCode("fr")!;
        var ja = Language.FromCode("ja")!;
        var pair = new Interpretation(InterpretationMode.Pair, fr, ja);
        Forms.Application.SetHighDpiMode(Forms.HighDpiMode.PerMonitorV2);
        Forms.Application.EnableVisualStyles();
        var folder = Directory.CreateTempSubdirectory("FT-pair-");
        try
        {
            using var form = new Probe(true, Path.Combine(folder.FullName, "settings.json"));
            form.ShowMainWindow();
            var view = form.View;
            view.Theme.SelectedIndex = 1;
            form.ClientSize = form.LogicalToDeviceUnits(new System.Drawing.Size(1040, 676));
            void Capture(string name)
            {
                if (Environment.GetEnvironmentVariable("FT_CAPTURE_TEST_VIEWS") != "1") return;
                Forms.Application.DoEvents();
                view.UpdateLayout();
                var image = new RenderTargetBitmap((int)view.ActualWidth, (int)view.ActualHeight, 96, 96, PixelFormats.Pbgra32);
                image.Render(view);
                var png = new PngBitmapEncoder();
                png.Frames.Add(BitmapFrame.Create(image));
                using var output = File.Create($"windows-{name}.png");
                png.Save(output);
            }
            void WaitFor(Func<bool> done)
            {
                var watch = Stopwatch.StartNew();
                while (!done())
                {
                    if (watch.Elapsed.TotalSeconds > 50) throw new TimeoutException();
                    Forms.Application.DoEvents();
                    Thread.Sleep(15);
                }
            }
            var key = TranslationCredential.Read();
            view.TextSource.SelectedValue = "fr";
            view.Direction.SelectedValue = "ja";
            view.SourceText.Text = "La réunion commence demain à quinze heures.";
            Press(view.Translate);
            WaitFor(() => view.ResultText.Text.Contains("明日"));
            Check(view.ResultText.Text.Contains("会議"), "live French to Japanese desktop translation");
            Capture("text-ja");
            form.ShowCaptions();
            var captions = form.Captions!;
            captions.SystemOnly.IsChecked = true;
            captions.FirstLanguage.SelectedValue = fr.Code;
            captions.SecondLanguage.SelectedValue = ja.Code;
            var options = new CaptionOptions(-1, true, "视频与媒体", 0, TranslationModel.Flash,
                TranslationDirection.Auto, false, false, TranslationDomain.General, Languages: pair);
            CaptionSession? current = null;
            captions.Dispatcher.Invoke(() => captions.BeginSession(options, key, null, async (session, token) =>
            {
                current = session;
                var samples = new System.Collections.Generic.List<byte[]>();
                foreach (string path in new[] { french, japanese })
                {
                    using var reader = new WaveFileReader(path);
                    Check(reader.WaveFormat.SampleRate == 16000 && reader.WaveFormat.BitsPerSample == 16 &&
                        reader.WaveFormat.Channels == 1 && reader.TotalTime.TotalSeconds < 10, "synthetic mono 16 kHz WAV");
                    for (var frame = new byte[3200]; reader.Read(frame, 0, frame.Length) > 0; frame = new byte[3200])
                        samples.Add(frame);
                    for (int i = 0; i < 12; i++) samples.Add(new byte[3200]);
                }
                var queue = Channel.CreateUnbounded<byte[]>();
                await using var stream = new CaptionStream();
                var connected = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
                var interaction = stream.RunAsync(key, queue.Reader,
                    () =>
                    {
                        captions.Dispatcher.Invoke(() => session.Connected());
                        connected.SetResult();
                    },
                    (text, final) =>
                    {
                        string? code = stream.LanguageCode;
                        if (final) Console.WriteLine("ASR " + (Language.Recognized(code)?.Code ?? "unknown"));
                        captions.Dispatcher.Invoke(() => session.Receive(text, final, code));
                    }, token);
                if (await Task.WhenAny(connected.Task, interaction) == interaction) await interaction;
                foreach (var sample in samples)
                {
                    queue.Writer.TryWrite(sample);
                    await Task.Delay(100, token);
                }
                queue.Writer.Complete();
                await interaction;
            }));
            WaitFor(() => captions.Completion.IsCompleted);
            captions.Completion.GetAwaiter().GetResult();
            Console.WriteLine($"session rows={current?.Rows.Count} error={current?.Error}");
            Check(current is { Error.Length: 0, Rows.Count: >= 2 }, "live ASR delivered both utterances");
            Check(current!.Rows.Any(row => row.Route == new LanguageRoute(fr, ja) &&
                row.Translation.Contains("明日")), "live French ASR to Japanese");
            Check(current.Rows.Any(row => row.Route == new LanguageRoute(ja, fr) &&
                row.Translation.Contains("demain", StringComparison.OrdinalIgnoreCase)), "live Japanese ASR to French");
            Capture("live-ja-fr");
            form.ExitApplication();
            return 0;
        }
        finally { folder.Delete(true); }
    }
}

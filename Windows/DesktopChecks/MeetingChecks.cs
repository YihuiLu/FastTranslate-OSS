using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using FastTranslate.Windows;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    private static int CheckSoak(int minutes = 0, bool mixed = false)
    {
        Forms.Application.SetHighDpiMode(Forms.HighDpiMode.PerMonitorV2);
        Forms.Application.EnableVisualStyles();
        var folder = Directory.CreateTempSubdirectory("FastTranslate-soak-");
        try
        {
            using var form = new Probe(true, Path.Combine(folder.FullName, "settings.json"));
            form.ShowCaptions();
            var live = form.Captions!;
            var archive = new CaptionArchive(Path.Combine(folder.FullName, "CaptionRecords"));
            var options = new CaptionOptions(-1, true, "系统声音", 0, TranslationModel.Flash,
                TranslationDirection.Auto, false, true, TranslationDomain.General);
            int sessions = 0, lines = 0, failures = 0, nextSample = 0;
            int periodic = 0, previousCount = 0, connectionStart = 0;
            var connectedAt = TimeSpan.Zero;
            var goal = TimeSpan.FromMinutes(minutes);
            var timeout = goal + TimeSpan.FromMinutes(minutes == 0 ? 6 : 1);
            var clock = Stopwatch.StartNew();
            using var process = Process.GetCurrentProcess();
            void Sample()
            {
                if (live.Feed.Children.Count > 181) throw new InvalidOperationException("Unbounded live cards");
                process.Refresh();
                Console.WriteLine(FormattableString.Invariant($"SAMPLE seconds={clock.Elapsed.TotalSeconds:F2} connection={sessions} lines={lines} visible={live.Feed.Children.Count} managed={GC.GetTotalMemory(false)} working={process.WorkingSet64} private={process.PrivateMemorySize64} handles={process.HandleCount} cpuMs={process.TotalProcessorTime.TotalMilliseconds:F0}"));
            }
            CaptionSession? current = null;
            live.Dispatcher.Invoke(() => live.BeginSession(options, "", null, async (session, token) =>
            {
                current = session;
                int index = ++sessions;
                connectionStart = lines;
                connectedAt = clock.Elapsed;
                int remaining = (int)Math.Ceiling((goal - connectedAt).TotalSeconds);
                bool reconnect = minutes == 0 ? index < 6 : remaining > 74;
                int seconds = reconnect ? 59 : remaining;
                session.Connected();
                void Deliver(string text, bool final)
                {
                    if (final) lines++;
                    session.Receive(text, final);
                }
                if (mixed)
                {
                    // Deliver validated numeric transcripts to the UI for offline translation and storage.
                    // 将已校验的数字识别结果交给界面进行离线翻译和存档。
                    await Task.Run(() => CaptionStreamChecks.AudioSoak(seconds, Check, connectionStart, (text, final) =>
                        live.Dispatcher.Invoke(() => Deliver(text, final)), token), token);
                }
                else
                {
                    var end = connectedAt + TimeSpan.FromSeconds(seconds);
                    for (int i = 0; minutes == 0 ? i < 320 : clock.Elapsed < end; i++)
                    {
                        if (session.Stopping) return;
                        Deliver((lines + 1).ToString(), true);
                        if (i % 10 == 0) Deliver("000", false);
                        await Task.Delay(minutes == 0 ? 100 : 150, token);
                    }
                }
                if (reconnect)
                {
                    failures++;
                    throw new TranslationException(CaptionStream.Congested);
                }
                session.Stop();
            }));
            int verified = 0;
            while (!live.Completion.IsCompleted && clock.Elapsed < timeout)
            {
                Forms.Application.DoEvents();
                Thread.Sleep(20);
                if (clock.Elapsed.TotalSeconds >= nextSample)
                {
                    Sample();
                    nextSample += 30;
                }
                if (minutes > 0 && periodic < sessions && clock.Elapsed - connectedAt >= TimeSpan.FromSeconds(45))
                {
                    var checkpoint = archive.Load().Single();
                    int savedCount = checkpoint.Lines.Length;
                    Check(current?.SaveWarning == "" && savedCount > connectionStart && savedCount <= lines &&
                        checkpoint.Lines[^1].Original == savedCount.ToString(),
                        $"periodic encrypted snapshot before reconnect {sessions}, lines={savedCount}");
                    periodic++;
                }
                if (verified < sessions && lines > connectionStart + (mixed ? 6 : 40) && current != null)
                {
                    var saved = archive.Load().SingleOrDefault();
                    int count = saved?.Lines.Length ?? 0;
                    Check(count > previousCount && count <= lines &&
                        saved!.Lines[0].Original == "1" && saved.Lines[^1].Original == count.ToString() &&
                        archive.Load(live.ActiveRecord).Length == 0,
                        $"recoverable encrypted checkpoint during connection {sessions}, lines={count}");
                    Check(live.Feed.Children.Count <= 181, "rolling UI uses a bounded number of cards");
                    previousCount = count;
                    verified++;
                }
            }
            Check(live.Completion.IsCompletedSuccessfully && current?.Error == "" && !live.Running,
                "simulated meeting finished without audio input or pending writes");
            var record = archive.Load().Single();
            Check(clock.Elapsed >= goal && (minutes == 0 ? sessions == 6 && lines == 1920 : failures > 0 && periodic >= sessions - 1)
                && failures + 1 == sessions && verified == sessions && record.Lines.Length == lines &&
                 record.Lines.Select((line, i) => line.Original == (i + 1).ToString() && line.Translation == line.Original).All(v => v),
                $"{failures} recoveries and all {lines} original and translated rows in order");
            var exported = CaptionArchive.Text(record).Split(Environment.NewLine)
                .Where(line => line.StartsWith("> ", StringComparison.Ordinal));
            Check(live.Feed.Children.Count == Math.Min(lines, 180) && live.ActiveRecord == null &&
                exported.SequenceEqual(record.Lines.Select(row => "> " + row.Translation)), "bounded visible history and full export");
            Sample();
            form.ExitApplication();
            return 0;
        }
        finally { folder.Delete(true); }
    }
}

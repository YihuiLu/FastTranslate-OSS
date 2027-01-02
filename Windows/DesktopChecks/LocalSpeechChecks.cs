using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using FastTranslate.Windows;
using NAudio.Wave;

internal static partial class Program
{
    private static async Task CheckLocalSpeech()
    {
        var folder = Directory.CreateTempSubdirectory("FastTranslate-asr-");
        try
        {
            var token = CancellationToken.None;
            var bytes = new byte[] { 1, 2, 3 };
            var hash = Convert.ToHexStringLower(SHA256.HashData(bytes));
            var model = new LocalSpeechModel("test", "local.bin", bytes.Length, hash) { Folder = folder.FullName };
            var input = Path.Combine(folder.FullName, "source.bin");
            File.WriteAllBytes(input, bytes);
            await model.InstallAsync(input, new Progress<int>(), token);
            using (var stream = File.OpenRead(model.Location))
                Check(model.Matches(stream), "verified speech model import");
            File.WriteAllBytes(input, [2, 3, 4]);
            try
            {
                await model.InstallAsync(input, new Progress<int>(), token);
                Check(false, "corrupt speech model rejected");
            }
            catch (TranslationException) { }
            Check(File.ReadAllBytes(model.Location).SequenceEqual(bytes) && !folder.GetFiles("*.part").Any(),
                "rejected overwrite preserves installed model and cleans temporary data");
            try
            {
                await model.InstallAsync(input, new Progress<int>(), new CancellationToken(true));
                Check(false, "cancelled model import");
            }
            catch (OperationCanceledException) { }
            Check(!folder.GetFiles("*.part").Any(), "cancelled import cleans temporary data");

            const string mixed = "會議記錄 · 電池電量 85% · Lens 42";
            Check(LocalSpeechWorker.TranscriptText(mixed, "zh") == "会议记录 · 电池电量 85% · Lens 42" &&
                LocalSpeechWorker.TranscriptText(mixed, "ja") == mixed && LocalSpeechWorker.TranscriptText("", "zh") == "",
                "Windows simplifies Chinese ASR without changing other languages, identifiers or numbers");

            var options = new CaptionOptions(-1, true, "test", 1, TranslationModel.Flash, TranslationDirection.Auto,
                false, false, TranslationDomain.General, new LocalSpeechOptions(model, false), true);
            var session = new CaptionSession(options, new CaptionArchive(folder.FullName));
            bool waiting = false, ready = false;
            await session.RunAsync("", listen: _ =>
            {
                session.Startup(SpeechStartup.WarmingGpu);
                waiting = session.PreparingLocal && session.Status.Contains("GPU") && session.IdleSeconds == int.MaxValue;
                session.Connected("CPU");
                session.Startup(SpeechStartup.WarmingGpu);
                ready = !session.PreparingLocal && session.IdleSeconds == 60 && session.Status.Contains("CPU");
                session.Stop();
                return Task.CompletedTask;
            });
            Check(waiting && ready, "startup cannot consume the silence timeout or replace the actual backend");

            var audio = Channel.CreateUnbounded<byte[]>();
            var silence = new byte[3200];
            var speech = Enumerable.Repeat((byte)14, 3200).ToArray();
            for (int i = 0; i < 100; i++) audio.Writer.TryWrite(silence);
            audio.Writer.TryWrite(speech);
            for (int i = 0; i < 10; i++) audio.Writer.TryWrite(silence);
            for (int i = 0; i < 7; i++) audio.Writer.TryWrite(speech);
            for (int i = 0; i < 6; i++) audio.Writer.TryWrite(silence);
            for (int i = 0; i < 120; i++) audio.Writer.TryWrite(speech);
            audio.Writer.Complete();
            var finals = new List<int>();
            await new LocalSpeechStream().SegmentAsync(audio.Reader,
                (pcm, _) => Task.FromResult((pcm.Length / 3200).ToString()),
                (text, final) => { if (final) finals.Add(int.Parse(text)); }, token);
            Check(finals.SequenceEqual([16, 108, 12]), "local ASR ignores silence and clicks, keeps pre-roll, bounds duration and flushes the tail");

            var pause = Channel.CreateUnbounded<byte[]>();
            for (int i = 0; i < 52; i++) pause.Writer.TryWrite(speech);
            var falling = (byte[])speech.Clone();
            falling.AsSpan(2560).Clear();
            pause.Writer.TryWrite(falling);
            pause.Writer.TryWrite(silence);
            for (int i = 0; i < 9; i++) pause.Writer.TryWrite(speech);
            pause.Writer.Complete();
            finals.Clear();
            await new LocalSpeechStream().SegmentAsync(pause.Reader,
                (pcm, _) => Task.FromResult((pcm.Length / 3200).ToString()),
                (text, final) => { if (final) finals.Add(int.Parse(text)); }, token);
            Check(finals.SequenceEqual([54, 9]), "an intra-frame pause ends a long sentence before more speech arrives");

            var continuous = Channel.CreateUnbounded<byte[]>();
            var expected = new List<byte>();
            var decoded = new List<byte>();
            finals.Clear();
            for (int i = 0; i < 120; i++)
            {
                var frame = (byte[])speech.Clone();
                if (i == 83) frame.AsSpan(2560).Clear();
                if (i == 84) frame.AsSpan(0, 640).Clear();
                continuous.Writer.TryWrite(frame);
                expected.AddRange(frame);
            }
            continuous.Writer.Complete();
            await new LocalSpeechStream().SegmentAsync(continuous.Reader,
                (pcm, _) => { decoded.AddRange(pcm.ToArray()); return Task.FromResult((pcm.Length / 3200).ToString()); },
                (text, final) => { if (final) finals.Add(int.Parse(text)); }, token);
            Check(finals.SequenceEqual([84, 36]) && expected.SequenceEqual(decoded),
                "long speech uses a short energy valley without replaying or dropping samples");
        }
        finally { folder.Delete(true); }
    }

    // Optional synthetic smoke test. Only --live-hybrid sends a validated transcript to Bailian.
    // 可选合成语音冒烟测试。仅 --live-hybrid 会将通过校验的转写文本发往百炼。
    private static async Task<int> CheckLocalEngine(string app, string modelPath, string wav, bool live)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromMinutes(4));
        var model = LocalSpeechModel.Models.Single(m => m.FileName == Path.GetFileName(modelPath))
            with { Folder = Path.GetDirectoryName(Path.GetFullPath(modelPath))! };
        foreach (bool cpu in new[] { false, true })
        {
            using var reader = new WaveFileReader(wav);
            Check(reader.WaveFormat.SampleRate == 16000 && reader.WaveFormat.BitsPerSample == 16 &&
                reader.WaveFormat.Channels == 1 && reader.TotalTime.TotalSeconds < 12, "synthetic 16 kHz test input");
            var audio = Channel.CreateBounded<byte[]>(128);
            var text = "";
            var watch = Stopwatch.StartNew();
            long warm = 0;
            string device = "";
            string? detected = null;
            var startup = new List<SpeechStartup>();
            for (var frame = new byte[3200]; reader.Read(frame, 0, frame.Length) > 0; frame = new byte[3200])
                audio.Writer.TryWrite(frame);
            audio.Writer.Complete();
            await LocalSpeechStream.RunAsync(new(model, cpu), TranslationDirection.Auto, audio.Reader,
                backend => { device = backend; warm = watch.ElapsedMilliseconds; },
                (part, final) => { if (final) text += part; }, timeout.Token, Path.GetFullPath(app), startup.Add,
                onLanguage: code => detected = code);
            Check(startup.Count >= 3 && startup[^1] == (device == "CPU" ? SpeechStartup.WarmingCpu : SpeechStartup.WarmingGpu),
                "worker reports verified model, loading and warmup phases");
            Console.WriteLine($"model={model.Name} device={device} startup_ms={warm} decode_ms={watch.ElapsedMilliseconds - warm}");
            Check(device == "CPU" || (!cpu && device == "GPU · Vulkan"), "actual local backend");
            Check(text.Contains("battery", StringComparison.OrdinalIgnoreCase) && text.Contains("85") &&
                text.Contains("Friday", StringComparison.OrdinalIgnoreCase), "local ASR preserved number, topic and date");
            var pair = new Interpretation(InterpretationMode.Pair, Language.FromCode("zh")!, Language.FromCode("en")!);
            var route = pair.Resolve(text, detected);
            Check(Language.Recognized(detected)?.Code == "en" && route?.Target.Code == "zh",
                "local ASR preserves its detected language for pair routing");
            if (!live || cpu) continue;
            var result = await TranslationService.TranslateAsync(text, TranslationCredential.Read(), TranslationModel.Flash,
                route!, timeout.Token);
            Check(result.Contains("85") && (result.Contains("周五") || result.Contains("星期五") || result.Contains("礼拜五")),
                "local ASR to Bailian text translation preserved number and date");
        }
        return 0;
    }
}

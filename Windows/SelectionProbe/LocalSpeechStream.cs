using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;

namespace FastTranslate.Windows;

internal sealed record LocalSpeechOptions(LocalSpeechModel Model, bool UseCpu);

// Frame counts are based on the mixer's 100 ms mono PCM chunks. / 以混音器每帧 100 毫秒单声道 PCM 计数。
internal sealed class LocalSpeechStream
{
    private readonly Queue<byte[]> lead = new();
    private readonly MemoryStream speech = new();
    private int voiced, quiet, frames;
    private double noise = 45;

    internal static async Task RunAsync(LocalSpeechOptions options, TranslationDirection direction,
        ChannelReader<byte[]> audio, Action<string> ready, Action<string, bool> transcript, CancellationToken token,
        string? executable = null, Action<SpeechStartup>? progress = null, string? fixedLanguage = null,
        Action<string?>? onLanguage = null)
    {
        using var worker = await LocalSpeechWorker.StartAsync(options.Model, direction, options.UseCpu, token, executable, progress, fixedLanguage);
        ready(worker.Backend);
        await new LocalSpeechStream().SegmentAsync(audio, worker.RecognizeAsync, (text, final) =>
        {
            onLanguage?.Invoke(worker.DetectedLanguage);
            transcript(text, final);
        }, token);
    }

    // At the hard limit, look for a short energy valley in the last 3.6 s. A uniform tone has no safe cut.
    // 连续说话到达上限时，优先从末尾 3.6 秒寻找低能量间隙。持续等强声音仍按上限切分。
    private int TailFrames(int bytesPerFrame)
    {
        var pcm = speech.GetBuffer();
        int length = (int)speech.Length;
        double minimum = double.MaxValue, sum = 0;
        int best = 0;
        for (int tail = 3; tail <= 36; tail++)
        {
            int split = length - tail * bytesPerFrame;
            int radius = bytesPerFrame / 5;
            double energy = 0;
            for (int i = split - radius; i < split + radius; i += 2)
            {
                double sample = BitConverter.ToInt16(pcm, i);
                energy += sample * sample;
            }
            sum += energy;
            if (energy < minimum) { minimum = energy; best = tail; }
        }
        return minimum * 4 < sum / 34 ? best : 0;
    }

    internal async Task SegmentAsync(ChannelReader<byte[]> audio,
        Func<ReadOnlyMemory<byte>, CancellationToken, Task<string>> recognize,
        Action<string, bool> transcript, CancellationToken token)
    {
        async Task Decode(bool final, int retainFrames = 0, int bytesPerFrame = 0)
        {
            int retained = retainFrames * bytesPerFrame;
            int end = checked((int)speech.Length) - retained;
            if (voiced >= 3)
            {
                var text = await recognize(speech.GetBuffer().AsMemory(0, end), token);
                if (!text.Any(char.IsLetterOrDigit) || (text.StartsWith('[') && text.EndsWith(']'))) text = "";
                transcript(text, final);
            }
            if (!final) return;
            // Shift unconsumed audio forward exactly once. / 未解码尾段仅保留一次，避免漏字或重复解码。
            if (retained != 0) Buffer.BlockCopy(speech.GetBuffer(), end, speech.GetBuffer(), 0, retained);
            speech.SetLength(retained);
            speech.Position = retained;
            voiced = frames = retainFrames;
            quiet = 0;
        }

        await foreach (var frame in audio.ReadAllAsync(token))
        {
            // A pause can start mid-frame. Measure 20 ms slices without changing the capture cadence.
            // 停顿可能始于一帧之内。保持收音频率，按每 20 毫秒统计静音。
            const int sliceSamples = 320;
            double threshold = Math.Clamp(noise * 2.6, 90, 620);
            double energy = 0;
            for (int offset = 0; offset < frame.Length; offset += sliceSamples * 2)
            {
                double slice = 0;
                for (int i = offset; i < offset + sliceSamples * 2; i += 2)
                {
                    double sample = BitConverter.ToInt16(frame, i);
                    slice += sample * sample;
                }
                quiet = slice < threshold * threshold * sliceSamples ? quiet + 1 : 0;
                energy += slice;
            }
            double rms = Math.Sqrt(energy / (frame.Length / 2));
            bool active = rms >= threshold;
            if (frames == 0 && !active)
            {
                quiet = 0;
                noise = noise * 0.94 + rms * 0.06;
                lead.Enqueue(frame);
                if (lead.Count > 3) lead.Dequeue();
                continue;
            }
            while (lead.TryDequeue(out var previous)) speech.Write(previous);
            speech.Write(frame);
            frames++;
            if (active) voiced++;
            // Prefer a short pause to splitting a word. Skip speculative work if decoding is behind.
            // 长句优先在停顿切分，处理积压时只识别定稿。
            int pause = frames switch { >= 84 => 5, >= 52 => 6, >= 36 => 14, _ => 30 };
            if (quiet >= pause) await Decode(true);
            else if (frames >= 108) await Decode(true, TailFrames(frame.Length), frame.Length);
            else if (frames % 20 == 0 && !audio.TryPeek(out _)) await Decode(false);
        }
        if (frames > 0) await Decode(true);
    }
}

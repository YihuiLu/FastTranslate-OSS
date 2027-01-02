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
        string? executable = null)
    {
        using var worker = await LocalSpeechWorker.StartAsync(options.Model, direction, options.UseCpu, token, executable);
        ready(worker.Backend);
        await new LocalSpeechStream().SegmentAsync(audio, worker.RecognizeAsync, transcript, token);
    }

    internal async Task SegmentAsync(ChannelReader<byte[]> audio,
        Func<ReadOnlyMemory<byte>, CancellationToken, Task<string>> recognize,
        Action<string, bool> transcript, CancellationToken token)
    {
        async Task Decode(bool final)
        {
            if (voiced >= 3)
            {
                var text = await recognize(speech.GetBuffer().AsMemory(0, (int)speech.Length), token);
                if (!text.Any(char.IsLetterOrDigit) || (text.StartsWith('[') && text.EndsWith(']'))) text = "";
                transcript(text, final);
            }
            if (!final) return;
            speech.SetLength(0);
            voiced = quiet = frames = 0;
        }

        await foreach (var frame in audio.ReadAllAsync(token))
        {
            double energy = 0;
            for (int i = 0; i < frame.Length; i += 2)
            {
                double sample = BitConverter.ToInt16(frame, i);
                energy += sample * sample;
            }
            double rms = Math.Sqrt(energy / (frame.Length / 2));
            bool active = rms >= Math.Clamp(noise * 2.6, 90, 620);
            if (frames == 0 && !active)
            {
                noise = noise * 0.94 + rms * 0.06;
                lead.Enqueue(frame);
                if (lead.Count > 3) lead.Dequeue();
                continue;
            }
            while (lead.TryDequeue(out var previous)) speech.Write(previous);
            speech.Write(frame);
            frames++;
            if (active) { voiced++; quiet = 0; }
            else quiet++;
            // Prefer a short pause to splitting a word. Skip speculative work if decoding is behind.
            // 长句优先在停顿切分，处理积压时只识别定稿。
            if (quiet >= 6 || (frames >= 72 && quiet >= 2) || frames >= 108) await Decode(true);
            else if (frames % 20 == 0 && !audio.TryPeek(out _)) await Decode(false);
        }
        if (frames > 0) await Decode(true);
    }
}

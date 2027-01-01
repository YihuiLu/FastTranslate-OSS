using System;
using System.Buffers.Binary;
using System.Collections.Generic;
using System.Linq;
using NAudio.Wave;
using NAudio.Wave.SampleProviders;

namespace FastTranslate.Windows;

internal sealed class CaptionAudioMixer
{
    internal const int FrameMilliseconds = 100;
    internal const int MaxFrames = 5;
    private const int SampleRate = 16000;
    private const int FrameSamples = SampleRate * FrameMilliseconds / 1000;
    private readonly List<Source> sources = [];
    private readonly float[] sum = new float[FrameSamples];

    internal sealed class Source
    {
        private readonly BufferedWaveProvider queue;
        private readonly ISampleProvider samples;
        private readonly int channels;
        private readonly float[] buffer;

        internal Source(WaveFormat format)
        {
            // Keep the device mix format, including for redirected audio and multichannel outputs.
            // 保留设备原生混音格式，兼顾远程桌面重定向和多声道输出。
            queue = new BufferedWaveProvider(format)
            {
                BufferDuration = TimeSpan.FromMilliseconds(FrameMilliseconds * MaxFrames)
            };
            channels = format.Channels;
            buffer = new float[FrameSamples * channels];
            samples = queue.ToSampleProvider();
            if (format.SampleRate != SampleRate) samples = new WdlResamplingSampleProvider(samples, SampleRate);
        }

        internal bool Buffered => queue.BufferedBytes != 0;

        internal void Write(byte[] bytes, int count)
        {
            if (count == 0) return;
            if (queue.BufferedBytes + count > queue.BufferLength) queue.ClearBuffer();
            queue.AddSamples(bytes, 0, count);
        }

        internal void Mix(float[] output)
        {
            int read = samples.Read(buffer, 0, buffer.Length);
            for (int i = 0; i < read; i += channels)
            {
                float sample = 0;
                for (int j = 0; j < channels; j++) sample += buffer[i + j];
                if (float.IsFinite(sample)) output[i / channels] += sample / channels;
            }
        }
    }

    internal Source Add(WaveFormat format)
    {
        var source = new Source(format);
        sources.Add(source);
        return source;
    }

    internal bool Buffered => sources.Any(source => source.Buffered);

    internal void Clear()
    {
        sources.Clear();
        Array.Clear(sum);
    }

    internal byte[] ReadFrame()
    {
        Array.Clear(sum);
        foreach (var source in sources) source.Mix(sum);
        var packet = new byte[FrameSamples * sizeof(short)];
        for (int i = 0; i < FrameSamples; i++)
        {
            short value = (short)Math.Clamp(MathF.Round(sum[i] * 32768), short.MinValue, short.MaxValue);
            BinaryPrimitives.WriteInt16LittleEndian(packet.AsSpan(i * sizeof(short)), value);
        }
        return packet;
    }
}

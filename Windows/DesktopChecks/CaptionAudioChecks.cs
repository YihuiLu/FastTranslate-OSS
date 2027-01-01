using System;
using System.Buffers.Binary;
using System.Linq;
using FastTranslate.Windows;
using NAudio.Wave;

internal static class CaptionAudioChecks
{
    internal static void Run(Action<bool, string> check)
    {
        using var unused = new CaptionAudio();
        bool rejected = false;
        try { unused.Start(-1, false, _ => { }, _ => { }); }
        catch (InvalidOperationException) { rejected = true; }
        check(rejected, "captions reject missing audio inputs before opening devices");

        var mixer = new CaptionAudioMixer();
        var system = mixer.Add(WaveFormat.CreateIeeeFloatWaveFormat(48000, 2));
        byte[] silent = mixer.ReadFrame();
        check(silent.Length == 3200 && silent.All(b => b == 0), "loopback silence keeps a 100 ms PCM16 clock");

        var stereo = new byte[4800 * 2 * sizeof(float)];
        for (int i = 0; i < stereo.Length; i += 8)
        {
            BinaryPrimitives.WriteSingleLittleEndian(stereo.AsSpan(i), 0.25f);
            BinaryPrimitives.WriteSingleLittleEndian(stereo.AsSpan(i + 4), 0.75f);
        }
        system.Write(stereo, stereo.Length);
        var packet = mixer.ReadFrame();
        check(packet.Length == 3200 && Math.Abs(Sample(packet, 800) - 16384) < 20 && !mixer.Buffered,
            "48 kHz stereo float loopback downmix and resampling to 16 kHz mono");
        check(silent.All(b => b == 0), "each caption frame has independent storage");

        var meeting = new CaptionAudioMixer();
        var mic = meeting.Add(new WaveFormat(16000, 16, 1));
        var speaker = meeting.Add(new WaveFormat(16000, 16, 1));
        var pcm = new byte[3200];
        for (int i = 0; i < pcm.Length; i += 2)
            BinaryPrimitives.WriteInt16LittleEndian(pcm.AsSpan(i), (short)(i < 1600 ? 20000 : -22000));
        mic.Write(pcm, pcm.Length);
        speaker.Write(pcm, pcm.Length);
        packet = meeting.ReadFrame();
        check(Sample(packet, 0) == short.MaxValue && Sample(packet, 1599) == short.MinValue,
            "meeting mix saturates instead of wrapping");
        mic.Write(pcm, 640);
        check(meeting.Buffered, "pending tail retained until explicit flush");
        packet = meeting.ReadFrame();
        check(Sample(packet, 319) == 20000 && Sample(packet, 320) == 0 && !meeting.Buffered,
            "quiet system input preserves microphone gain and short tail is zero padded");
        for (int i = 0; i < 5; i++) mic.Write(pcm, pcm.Length);
        mic.Write(silent, silent.Length);
        check(meeting.ReadFrame().All(b => b == 0) && !meeting.Buffered,
            "stale audio backlog discarded after a stalled clock");
    }

    private static short Sample(byte[] packet, int index) =>
        BinaryPrimitives.ReadInt16LittleEndian(packet.AsSpan(index * sizeof(short)));
}

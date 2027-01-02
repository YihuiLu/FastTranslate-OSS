using System;
using System.Buffers.Binary;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Net.WebSockets;
using System.Text.Json;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using FastTranslate.Windows;
using NAudio.Wave;

internal static class CaptionStreamChecks
{
    internal static void Run(Action<bool, string> check)
    {
        var recovery = new CaptionRecovery();
        check(Enumerable.Range(1, 4).Select(_ => recovery.DelaySeconds(TimeSpan.Zero)).SequenceEqual(new int?[] { 1, 2, 4, 8 }) &&
            recovery.DelaySeconds(TimeSpan.FromSeconds(29)) == null, "bounded backoff after consecutive network drops");
        check(recovery.DelaySeconds(TimeSpan.FromSeconds(30)) == 1, "stable connection renews the retry budget");
        Task.Run(() => Exercise(check)).GetAwaiter().GetResult();
    }

    // Mix two synthetic PCM sources against a monotonic clock, without devices or network access.
    // 用单调时钟驱动两路合成 PCM 混音，不打开设备或网络。
    internal static async Task AudioSoak(int seconds, Action<bool, string> check,
        int offset = 0, Action<string, bool>? deliver = null, CancellationToken cancellation = default)
    {
        int frames = 0, finals = 0, drafts = 0;
        int total = seconds * 10;
        bool flushed = false;
        var mixer = new CaptionAudioMixer();
        var mic = mixer.Add(new WaveFormat(16000, 16, 1));
        var output = mixer.Add(WaveFormat.CreateIeeeFloatWaveFormat(48000, 2));
        var mono = new byte[3200];
        var stereo = new byte[4800 * 8];
        for (int i = 0; i < stereo.Length; i += 8)
        {
            BinaryPrimitives.WriteSingleLittleEndian(stereo.AsSpan(i), .125f);
            BinaryPrimitives.WriteSingleLittleEndian(stereo.AsSpan(i + 4), .375f);
        }
        static short Signal(int index) => (short)(index * 311 % 1024 - 512);
        await using var stream = new CaptionStream();
        using var socket = new Fixture();
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(cancellation);
        var queue = Channel.CreateBounded<byte[]>(30);
        var timer = Stopwatch.StartNew();
        socket.OnAudio = pcm =>
        {
            if (pcm.Length == 25600 && frames == total && !flushed && pcm.All(b => b == 0))
            {
                flushed = true;
                return;
            }
            if (pcm.Length != 3200 || Math.Abs(BinaryPrimitives.ReadInt16LittleEndian(pcm.AsSpan(1600)) - 8192 - Signal(frames)) > 20)
                throw new InvalidOperationException("Unexpected PCM");
            frames++;
            if (frames % 10 == 0)
            {
                const string prefix = "conversation.item.input_audio_transcription.";
                string id = (offset + frames / 10).ToString();
                socket.Emit(new { type = prefix + "text", item_id = id, text = "0", stash = id });
                var result = new { type = prefix + "completed", item_id = id, transcript = id };
                socket.Emit(result);
                socket.Emit(result);
            }
        };
        var conversation = stream.ConverseAsync(socket, queue.Reader, () => { }, (text, final) =>
        {
            int row = final ? ++finals : ++drafts;
            if (text != (final ? "" : "0") + (offset + row)) throw new InvalidOperationException("Out of order");
            deliver?.Invoke(text, final);
        }, deadline);
        for (int frame = 0; frame < total; frame++)
        {
            int delay = (int)((frame + 1) * 100L - timer.ElapsedMilliseconds);
            if (delay > 0) await Task.Delay(delay, cancellation);
            if (conversation.IsCompleted) await conversation;
            for (int j = 0; j < mono.Length; j += 2)
                BinaryPrimitives.WriteInt16LittleEndian(mono.AsSpan(j), Signal(frame));
            mic.Write(mono, mono.Length);
            output.Write(stereo, stereo.Length);
            if (!queue.Writer.TryWrite(mixer.ReadFrame())) throw new InvalidOperationException("Audio queue full");
            if ((frame + 1) % 600 == 0)
                Console.WriteLine(FormattableString.Invariant($"AUDIO seconds={timer.Elapsed.TotalSeconds:F2} sent={frame+1} managed={GC.GetTotalMemory(false)} working={Environment.WorkingSet}"));
        }
        queue.Writer.Complete();
        await conversation.WaitAsync(TimeSpan.FromSeconds(10));
        check(socket.Configured && socket.Closed && flushed && frames == total && drafts == total / 10 &&
            finals == drafts && !mixer.Buffered, $"mixed frames={frames}, partials={drafts}, unique finals={finals}, tail flushed");
    }

    private static async Task Exercise(Action<bool, string> check)
    {
        await using var stream = new CaptionStream();
        using var socket = new Fixture();
        using var lifetime = new CancellationTokenSource(TimeSpan.FromSeconds(3));
        var frames = Channel.CreateUnbounded<byte[]>();
        var lines = new List<(string, bool)>();
        bool ready = false;
        void Note(string text, bool final) => lines.Add((text, final));
        await stream.ConverseAsync(socket, frames.Reader, () =>
        {
            ready = socket.Configured;
            frames.Writer.TryWrite([1, 2, 3, 4]);
            frames.Writer.Complete();
        }, Note, lifetime);
        check(ready, "start audio after the ASR session update");
        check(socket.Audio.Count == 2 && socket.Audio[0].SequenceEqual(new byte[] { 1, 2, 3, 4 }) &&
              socket.Audio[1].Length == 25600 && socket.Audio[1].All(value => value == 0),
              "stream PCM bytes and flush the last speech segment with silence");
        check(socket.Closed && lines.SequenceEqual(new[] { ("The lens 4", false), ("The lens 42.", true) }),
              "process fragmented drafts and corrected final text after finish, ignoring replay");

        const string prefix = "conversation.item.input_audio_transcription.";
        void Event(object data) => stream.Accept(JsonSerializer.SerializeToUtf8Bytes(data), Note);
        Event(new { type = prefix + "text", item_id = "A", text = "late" });
        Event(new { type = prefix + "completed", transcript = "missing ID" });
        Event(new { type = "input_audio_buffer.speech_started" });
        check(lines.Count == 2, "ignore late drafts, missing IDs and unrelated server events");
        Event(new { type = prefix + "failed", item_id = "B" });
        check(lines.Count == 3 && lines[^1] == ("", true), "discard a failed draft without translating it");
        Event(new { type = prefix + "text", item_id = "C", language = "fr", text = "Bon" });
        Event(new { type = prefix + "text", item_id = "D", language = "ja", text = "明" });
        Event(new { type = prefix + "completed", item_id = "C", language = "auto", transcript = "Bonjour" });
        check(stream.LanguageCode == "fr", "match partial language to its own final item");
        Event(new { type = prefix + "completed", item_id = "D", language = "zh", transcript = "明天" });
        check(stream.LanguageCode == "zh", "a corrected final language overrides a draft");
        Event(new { type = prefix + "completed", item_id = "E", transcript = "Hi" });
        check(stream.LanguageCode == null, "do not carry the previous speaker's language into a new item");
        foreach (var (code, retry) in new[] { ("InvalidApiKey", false), ("Arrearage", false),
            ("FreeAllocationQuota", false), ("Throttling.RateQuota", true), ("ServiceUnavailable", true) })
        {
            bool mapped = false;
            try { Event(new { type = "error", error = new { code, message = "private-input" } }); }
            catch (TranslationException error)
            {
                mapped = !error.Message.Contains("private-input") && CaptionStream.IsRetryable(error) == retry;
            }
            check(mapped, $"classify {code} without displaying the server response");
        }

        using var interrupted = new Fixture();
        using var bound = new CancellationTokenSource(TimeSpan.FromSeconds(3));
        var silent = Channel.CreateUnbounded<byte[]>();
        bool stopped = false;
        try
        {
            await stream.ConverseAsync(interrupted, silent.Reader, () => interrupted.Emit(new { type = "session.finished" }),
                Note, bound);
        }
        catch (TranslationException error) { stopped = CaptionStream.IsRetryable(error); }
        check(stopped, "unexpected ASR finish interrupts the idle audio writer");

        using var canceled = new CancellationTokenSource();
        canceled.Cancel();
        bool aborted = false;
        try { await stream.RunAsync("", silent.Reader, () => { }, Note, canceled.Token); }
        catch (OperationCanceledException) { aborted = true; }
        check(aborted, "cancel before opening the ASR connection");
    }

    // A local fake drives both directions, including a final result emitted only after session.finish.
    // 本地模拟双向收发，并在收到结束请求后才返回末句。
    private sealed class Fixture : WebSocket
    {
        private readonly Channel<(byte[] Data, bool End)> events = Channel.CreateUnbounded<(byte[], bool)>();
        internal bool Configured;
        internal bool Closed;
        internal Action<byte[]>? OnAudio;
        internal readonly List<byte[]> Audio = new();
        internal Fixture() => Emit(new { type = "session.created" });
        internal void Emit(object data)
        {
            byte[] bytes = JsonSerializer.SerializeToUtf8Bytes(data);
            events.Writer.TryWrite((bytes[..9], false));
            events.Writer.TryWrite((bytes[9..], true));
        }

        public override async Task<WebSocketReceiveResult> ReceiveAsync(ArraySegment<byte> buffer, CancellationToken token)
        {
            var next = await events.Reader.ReadAsync(token);
            next.Data.AsSpan().CopyTo(buffer.AsSpan());
            return new WebSocketReceiveResult(next.Data.Length, WebSocketMessageType.Text, next.End);
        }

        public override Task SendAsync(ArraySegment<byte> buffer, WebSocketMessageType messageType, bool endOfMessage,
            CancellationToken cancellationToken)
        {
            using var document = JsonDocument.Parse(buffer.AsMemory());
            var root = document.RootElement;
            if (!endOfMessage || messageType != WebSocketMessageType.Text || !root.TryGetProperty("event_id", out _))
                throw new InvalidOperationException();
            switch (root.GetProperty("type").GetString())
            {
                case "session.update":
                    var session = root.GetProperty("session");
                    Configured = session.GetProperty("input_audio_format").GetString() == "pcm" &&
                        session.GetProperty("sample_rate").GetInt32() == 16000 &&
                        session.GetProperty("turn_detection").GetProperty("type").GetString() == "server_vad";
                    Emit(new { type = "session.updated" });
                    break;
                case "input_audio_buffer.append":
                    byte[] bytes = root.GetProperty("audio").GetBytesFromBase64();
                    if (OnAudio != null) { OnAudio(bytes); break; }
                    Audio.Add(bytes);
                    if (Audio.Count == 1)
                        Emit(new { type = "conversation.item.input_audio_transcription.text",
                            item_id = "A", text = "The lens ", stash = "4" });
                    break;
                case "session.finish":
                    var final = new { type = "conversation.item.input_audio_transcription.completed",
                        item_id = "A", transcript = "The lens 42." };
                    if (OnAudio == null) { Emit(final); Emit(final); }
                    Emit(new { type = "session.finished" });
                    break;
                default: throw new InvalidOperationException();
            }
            return Task.CompletedTask;
        }

        public override Task CloseOutputAsync(WebSocketCloseStatus closeStatus, string? description, CancellationToken token)
        {
            Closed = closeStatus == WebSocketCloseStatus.NormalClosure;
            return Task.CompletedTask;
        }

        public override WebSocketCloseStatus? CloseStatus => null;
        public override string? CloseStatusDescription => null;
        public override WebSocketState State => WebSocketState.Open;
        public override string? SubProtocol => null;
        public override void Abort() => events.Writer.TryComplete();
        public override void Dispose() => Abort();
        public override Task CloseAsync(WebSocketCloseStatus status, string? description, CancellationToken token)
            => CloseOutputAsync(status, description, token);
    }
}

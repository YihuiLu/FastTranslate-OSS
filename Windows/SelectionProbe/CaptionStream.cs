using System;
using System.Buffers;
using System.Collections.Generic;
using System.Linq;
using System.Net.Http;
using System.Net.WebSockets;
using System.Security.Authentication;
using System.Text.Json;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;

namespace FastTranslate.Windows;

internal sealed class CaptionStream : IAsyncDisposable
{
    internal const string Model = "qwen3-asr-flash-realtime";
    private static readonly Uri Endpoint = new($"wss://dashscope.aliyuncs.com/api-ws/v1/realtime?model={Model}");
    private static readonly HttpMessageInvoker Transport = new(new SocketsHttpHandler
    {
        AllowAutoRedirect = false, UseCookies = false
    });
    private readonly CancellationTokenSource shutdown = new();
    private readonly Queue<string> finalized = new();
    internal string? LanguageCode { get; private set; }
    internal string? FixedLanguage { get; init; }
    private readonly Dictionary<string, string> itemLanguages = [];
    private int disposed;
    private const string Invalid = "线上识别响应格式异常，请稍后重试。";
    private const string Connection = "无法连接百炼语音识别，请检查网络。";
    private const string Disconnected = "线上识别连接已中断。";
    internal const string Congested = "网络发送过慢，已停止收音。请检查连接。";
    private const string TimedOut = "线上识别响应超时，请检查网络。";
    private const string Busy = "线上识别请求过于频繁，请稍后重试。";
    private const string Unavailable = "百炼语音识别暂不可用，请稍后重试。";

    internal static bool IsRetryable(TranslationException error) =>
        error.Message is Connection or Congested or Disconnected or TimedOut or Busy or Unavailable;

    internal async Task RunAsync(string key, ChannelReader<byte[]> audio, Action connected,
        Action<string, bool> transcript, CancellationToken cancellation)
    {
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(cancellation, shutdown.Token);
        using var socket = new ClientWebSocket();
        bool opened = false;
        try
        {
            deadline.Token.ThrowIfCancellationRequested();
            socket.Options.SetRequestHeader("Authorization", "Bearer " + TranslationService.ValidateKey(key));
            socket.Options.CollectHttpResponseDetails = true;
            socket.Options.KeepAliveInterval = TimeSpan.FromSeconds(6);
            socket.Options.KeepAliveTimeout = TimeSpan.FromSeconds(6);
            deadline.CancelAfter(TimeSpan.FromSeconds(8));
            await socket.ConnectAsync(Endpoint, Transport, deadline.Token).ConfigureAwait(false);
            opened = true;
            await ConverseAsync(socket, audio, connected, transcript, deadline).ConfigureAwait(false);
        }
        catch (Exception) when (cancellation.IsCancellationRequested || shutdown.IsCancellationRequested)
        {
            throw new OperationCanceledException(cancellation);
        }
        catch (TranslationException) { throw; }
        catch (OperationCanceledException) { throw new TranslationException(TimedOut); }
        catch (JsonException) { throw new TranslationException(Invalid); }
        catch (Exception error)
        {
            if ((int)socket.HttpStatusCode >= 300) throw Failure((int)socket.HttpStatusCode, default);
            if (error.GetBaseException() is AuthenticationException ||
                error.InnerException is HttpRequestException { HttpRequestError: HttpRequestError.SecureConnectionError })
                throw new TranslationException("无法安全连接百炼，请检查网络与服务器证书。");
            throw new TranslationException(opened ? Disconnected : Connection);
        }
    }

    // One reader and one writer share a deadline. A failed reader must also wake a writer waiting on audio.
    // 单个收发循环共享超时。接收中断时必须唤醒正在等音频的发送端。
    internal async Task ConverseAsync(WebSocket socket, ChannelReader<byte[]> audio, Action connected,
        Action<string, bool> transcript, CancellationTokenSource deadline)
    {
        var token = deadline.Token;
        var incoming = new ArrayBufferWriter<byte>(8192);
        bool finishing = false;
        static string EventId() => "event_" + Guid.NewGuid().ToString("N");
        ValueTask Send(object data) => socket.SendAsync(JsonSerializer.SerializeToUtf8Bytes(data).AsMemory(),
            WebSocketMessageType.Text, true, token);
        ValueTask Append(byte[] pcm) => Send(new { type = "input_audio_buffer.append", event_id = EventId(), audio = pcm });

        async Task<string> Receive(Action<string, bool>? notify = null)
        {
            incoming.ResetWrittenCount();
            while (true)
            {
                var part = await socket.ReceiveAsync(incoming.GetMemory(8192), token).ConfigureAwait(false);
                token.ThrowIfCancellationRequested();
                if (part.MessageType == WebSocketMessageType.Close)
                    throw new TranslationException(socket.CloseStatus == WebSocketCloseStatus.PolicyViolation
                        ? "百炼拒绝了识别请求，请检查密钥和模型权限。" : Disconnected);
                if (part.MessageType != WebSocketMessageType.Text || part.Count > 1_048_576 - incoming.WrittenCount)
                    throw new TranslationException(Invalid);
                incoming.Advance(part.Count);
                if (part.EndOfMessage) return Accept(incoming.WrittenMemory, notify);
            }
        }

        if (await Receive().ConfigureAwait(false) != "session.created") throw new TranslationException(Invalid);
        await Send(new
        {
            type = "session.update", event_id = EventId(),
            session = new
            {
                modalities = new[] { "text" }, input_audio_format = "pcm", sample_rate = 16000,
                input_audio_transcription = FixedLanguage == null ? new { } as object : new { language = FixedLanguage },
                turn_detection = new { type = "server_vad", threshold = 0.0, silence_duration_ms = 550 }
            }
        }).ConfigureAwait(false);
        if (await Receive().ConfigureAwait(false) != "session.updated") throw new TranslationException(Invalid);
        deadline.CancelAfter(Timeout.Infinite);
        token.ThrowIfCancellationRequested();
        connected();

        async Task WriteAudio()
        {
            bool sent = false;
            await foreach (byte[] frame in audio.ReadAllAsync(token).ConfigureAwait(false))
            {
                token.ThrowIfCancellationRequested();
                if (frame.Length == 0) continue;
                deadline.CancelAfter(4000);
                await Append(frame).ConfigureAwait(false);
                deadline.CancelAfter(Timeout.Infinite);
                sent = true;
            }

            // Flush VAD with 800 ms of silence before finishing. Keep listening for the last corrected sentence.
            // 用 800 毫秒静音结束语音段。发送结束请求后继续接收末句定稿。
            deadline.CancelAfter(5000);
            if (sent) await Append(new byte[25600]).ConfigureAwait(false);
            Volatile.Write(ref finishing, true);
            await Send(new { type = "session.finish", event_id = EventId() }).ConfigureAwait(false);
        }

        async Task ReadResults()
        {
            while (await Receive(transcript).ConfigureAwait(false) != "session.finished") { }
            if (!Volatile.Read(ref finishing)) throw new TranslationException(Disconnected);
        }

        var reader = ReadResults();
        var writer = WriteAudio();
        Task first = await Task.WhenAny(reader, writer).ConfigureAwait(false);
        if (!first.IsCompletedSuccessfully)
        {
            deadline.Cancel();
            await Task.WhenAll(reader, writer).ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
            await first.ConfigureAwait(false);
        }
        await Task.WhenAll(reader, writer).ConfigureAwait(false);
        deadline.CancelAfter(1000);
        try { await socket.CloseOutputAsync(WebSocketCloseStatus.NormalClosure, null, token).ConfigureAwait(false); }
        catch (Exception error) when (error is WebSocketException or OperationCanceledException) { }
    }

    private static string? Field(JsonElement item, string name) =>
        item.ValueKind == JsonValueKind.Object && item.TryGetProperty(name, out var value)
            && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    internal string Accept(ReadOnlyMemory<byte> data, Action<string, bool>? notify)
    {
        using var document = JsonDocument.Parse(data);
        var item = document.RootElement;
        string type = Field(item, "type") ?? throw new TranslationException(Invalid);
        const string prefix = "conversation.item.input_audio_transcription.";
        bool failed = type == prefix + "failed";
        if (type == "error" || failed)
        {
            item.TryGetProperty("error", out var error);
            TranslationException problem = Failure(0, error);
            if (!failed || problem.Message != Rejected) throw problem;
        }
        bool final = type == prefix + "completed" || failed;
        if (notify == null || (!final && type != prefix + "text")) return type;
        string? id = Field(item, "item_id");
        if (string.IsNullOrEmpty(id) || finalized.Contains(id)) return type;
        string? language = Field(item, "language");
        if (string.IsNullOrWhiteSpace(language) || string.Equals(language, "auto", StringComparison.OrdinalIgnoreCase))
            language = itemLanguages.GetValueOrDefault(id);
        LanguageCode = language;
        if (!final && language != null && itemLanguages.Count < 64) itemLanguages[id] = language;
        if (final)
        {
            itemLanguages.Remove(id);
            finalized.Enqueue(id);
            if (finalized.Count > 64) finalized.Dequeue();
        }
        string text = failed ? "" : final ? Field(item, "transcript") ?? ""
            : Field(item, "text") + Field(item, "stash");
        text = text.Trim();
        if (final || text.Length != 0) notify(text, final);
        return type;
    }

    // Provider errors may echo private input. Pass only fixed, actionable messages to the UI.
    // 服务端错误可能回显私人输入。仅向界面传递固定的操作提示。
    private const string Rejected = "百炼拒绝了识别请求，请检查模型与权限。";
    private static TranslationException Failure(int status, JsonElement error)
    {
        string raw = Field(error, "code") ?? Field(error, "type") ?? "";
        string code = string.Concat(raw.Where(char.IsLetterOrDigit)).ToLowerInvariant();
        string message = (Field(error, "message") ?? "").ToLowerInvariant();
        if (status == 402 || code.Contains("arrearage") || code.Contains("overdue") ||
            code.Contains("insufficientbalance") || code == "isvoutofservice" ||
            message.Contains("欠费") || message.Contains("arrearage") || message.Contains("insufficient balance") ||
            message.Contains("account is in good standing"))
            return new TranslationException("百炼账户余额不足，请检查账单。");
        if (status is 401 or 403 || code.Contains("apikey") || code.Contains("unauthor") ||
            code.Contains("accessdenied") || code.Contains("authentication"))
            return new TranslationException("线上识别鉴权失败，请检查百炼密钥、地域及模型权限。");
        if (code.Contains("ratequota") || code.Contains("ratelimit") || code.Contains("throttl"))
            return new TranslationException(Busy);
        if (code.Contains("quota") || code.Contains("freeallocation"))
            return new TranslationException("百炼语音识别额度不足，请检查服务配额。");
        if (status == 429) return new TranslationException(Busy);
        if (status == 408 || code.Contains("timeout")) return new TranslationException(TimedOut);
        if (status is >= 500 and < 600 ||
            code is "internalerror" or "internalservererror" or "servererror" or "serviceunavailable" or "servicebusy")
            return new TranslationException(Unavailable);
        return new TranslationException(Rejected);
    }

    public ValueTask DisposeAsync()
    {
        if (Interlocked.Exchange(ref disposed, 1) == 0)
        {
            shutdown.Cancel();
            shutdown.Dispose();
        }
        return ValueTask.CompletedTask;
    }
}

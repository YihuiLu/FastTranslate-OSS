using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using System.Windows.Threading;

namespace FastTranslate.Windows;

internal sealed record CaptionOptions(int Mic, bool SystemAudio, string Mode, int IdleMinutes,
    TranslationModel Model, TranslationDirection Direction, bool Drafts, bool Save, TranslationDomain Domain);

internal sealed class CaptionRow(string original)
{
    internal DateTimeOffset Time { get; } = DateTimeOffset.Now;
    internal string Original { get; } = original;
    internal string Translation { get; set; } = "";
    internal string Error { get; set; } = "";
    internal bool Complete => Translation.Length > 0 || Error.Length > 0;
}

internal sealed class CaptionRecovery
{
    internal const int Limit = 4;
    internal int Attempts { get; private set; }

    internal int? DelaySeconds(TimeSpan listening)
    {
        if (listening >= TimeSpan.FromSeconds(30)) Attempts = 0;
        if (Attempts >= Limit) return null;
        return 1 << Attempts++;
    }
}

internal sealed class CaptionSession(CaptionOptions options, CaptionArchive archive)
{
    private readonly Dispatcher ui = Dispatcher.CurrentDispatcher;
    private readonly TaskCompletionSource stop = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private readonly CancellationTokenSource lifetime = new();
    private readonly SemaphoreSlim slots = new(3);
    private readonly Stopwatch clock = new();
    internal Guid Id { get; } = Guid.NewGuid();
    private TimeSpan? connectedAt;
    private TimeSpan nextSave;
    private int revision;
    private int savedRevision;
    private Task saving = Task.CompletedTask;
    internal string SaveWarning { get; private set; } = "";
    private readonly List<Task> translations = [];
    private CancellationTokenSource? preview;
    private DateTimeOffset start;
    private TimeSpan activity;
    private TimeSpan lastDraft;
    private string? reason;
    private int level;
    private string key = "";
    private CompatibleProfile? textProvider;
    internal event Action? Changed;
    internal List<CaptionRow> Rows { get; } = [];
    internal string Partial { get; private set; } = "";
    internal string Draft { get; private set; } = "";
    internal string Status { get; private set; } = "正在连接百炼…";
    internal string Error { get; private set; } = "";
    internal bool Listening { get; private set; }
    internal bool Stopping => stop.Task.IsCompleted;
    internal bool Active { get; private set; }
    internal int Level => Volatile.Read(ref level);
    internal TimeSpan Elapsed => clock.Elapsed;
    internal string Mode => options.Mode;
    internal CaptionRecord Snapshot() => new(Id, start, Mode,
        Rows.Select(r => new CaptionLine(r.Time, r.Original, r.Translation)).ToArray());

    internal static int Remaining(int minutes, TimeSpan silent) =>
        minutes <= 0 ? int.MaxValue : Math.Max(0, minutes * 60 - (int)silent.TotalSeconds);

    internal int IdleSeconds => Remaining(options.IdleMinutes, Elapsed - activity);

    internal void Stop(string? message = null)
    {
        if (!Active || Stopping) return;
        reason = message;
        Status = "正在结束并等待最后一句…";
        stop.TrySetResult();
        preview?.Cancel();
        lifetime.CancelAfter(TimeSpan.FromSeconds(14));
        Changed?.Invoke();
    }

    internal void Abort()
    {
        if (!Active) return;
        stop.TrySetResult();
        lifetime.Cancel();
    }

    // Keep a single writer and wait for it before finalizing the same encrypted record.
    // 同一份加密记录串行写入，结束前等待在途快照，防止早期结果覆盖最终存档。
    internal void Checkpoint(bool force = false)
    {
        if (!options.Save || Stopping || !saving.IsCompleted || revision == savedRevision ||
            (!force && Elapsed < nextSave)) return;
        nextSave = Elapsed + TimeSpan.FromSeconds(30);
        saving = SaveSnapshotAsync(Snapshot(), revision);
    }

    private async Task SaveSnapshotAsync(CaptionRecord record, int version)
    {
        try
        {
            await Task.Run(() => archive.Save(record));
            savedRevision = version;
            SaveWarning = "";
        }
        catch (TranslationException e) { SaveWarning = e.Message; }
    }

    internal void Connected()
    {
        connectedAt = Elapsed;
        Listening = true;
        Status = "正在聆听";
        Changed?.Invoke();
    }

    internal async Task RunAsync(string credential, CompatibleProfile? provider = null,
        Func<CancellationToken, Task>? listen = null)
    {
        if (Active || start != default) throw new InvalidOperationException();
        Active = true;
        start = DateTimeOffset.Now;
        key = credential;
        textProvider = provider;
        clock.Start();
        Changed?.Invoke();
        try
        {
            var recovery = new CaptionRecovery();
            while (!Stopping)
            {
                try
                {
                    if (listen == null) await Task.Run(() => ListenAsync(lifetime.Token));
                    else await listen(lifetime.Token);
                    break;
                }
                catch (TranslationException e) when (!Stopping && CaptionStream.IsRetryable(e))
                {
                    var uptime = connectedAt is { } begin ? Elapsed - begin : TimeSpan.Zero;
                    if (recovery.DelaySeconds(uptime) is not { } delay) throw;
                    connectedAt = null;
                    Listening = false;
                    Volatile.Write(ref level, 0);
                    ClearPartial();
                    Checkpoint(force: true);
                    Status = $"连接中断，{delay} 秒后重连（{recovery.Attempts}/{CaptionRecovery.Limit}）· 中断期间未收音";
                    Changed?.Invoke();
                    await Task.WhenAny(stop.Task, Task.Delay(1000 * delay, lifetime.Token));
                }
            }
        }
        catch (OperationCanceledException) when (Stopping) { }
        catch (TranslationException e) { Error = e.Message; }
        catch (Exception) { Error = "字幕连接异常，请检查网络和音频设备后重试。"; }
        finally
        {
            Stop();
            Listening = false;
            clock.Stop();
            ClearPartial();
            await Task.WhenAll(translations);
            if (lifetime.IsCancellationRequested && Error.Length == 0) Error = "已停止，末段可能不完整。";
            key = "";
            textProvider = null;
            if (options.Save && Rows.Count > 0)
            {
                await saving;
                if (savedRevision != revision) await SaveSnapshotAsync(Snapshot(), revision);
                if (SaveWarning.Length != 0) Error = SaveWarning;
            }
            Status = reason ?? "同传已结束";
            if (options.Save && Rows.Count > 0 && Error.Length == 0) Status += " · 已保存";
            Active = false;
            lifetime.Dispose();
            Changed?.Invoke();
        }
    }

    // Each connection owns its input and a bounded queue. No audio is replayed after a reconnect.
    // 每条连接独立采集并限制待发队列，重连时不重放旧音频。
    private async Task ListenAsync(CancellationToken token)
    {
        using var attempt = CancellationTokenSource.CreateLinkedTokenSource(token);
        var input = Channel.CreateBounded<byte[]>(30);
        var ready = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var failed = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        using var audio = new CaptionAudio();
        await using var stream = new CaptionStream();
        Task lastUpdate = Task.CompletedTask;
        var network = stream.RunAsync(key, input.Reader, () => ready.TrySetResult(),
            (text, final) => lastUpdate = ui.InvokeAsync(() => Receive(text, final)).Task, attempt.Token);
        try
        {
            await Task.WhenAny(ready.Task, network, stop.Task);
            if (Stopping) return;
            if (!network.IsCompleted)
            {
                bool accepting = false;
                try
                {
                    audio.Start(options.Mic, options.SystemAudio, frame =>
                    {
                        if (!Volatile.Read(ref accepting)) return;
                        int peak = 0;
                        for (int i = 0; i < frame.Length; i += 8)
                            peak = Math.Max(peak, Math.Abs((int)BitConverter.ToInt16(frame, i)));
                        Volatile.Write(ref level, (int)Math.Min(100, Math.Sqrt(peak / 20000.0) * 100));
                        if (!input.Writer.TryWrite(frame)) failed.TrySetResult(CaptionStream.Congested);
                    }, _ => failed.TrySetResult("音频设备已断开，请重新选择设备。"));
                }
                catch (Exception) { throw new TranslationException("无法打开音频设备，请检查麦克风权限、播放设备和远程音频设置。"); }
                var started = ui.InvokeAsync(() =>
                {
                    if (Stopping || attempt.IsCancellationRequested) return;
                    Volatile.Write(ref accepting, true);
                    Connected();
                }).Task;
                await Task.WhenAny(started, stop.Task);
                if (!Volatile.Read(ref accepting)) return;
                await Task.WhenAny(network, stop.Task, failed.Task);
                if (failed.Task.IsCompleted) throw new TranslationException(await failed.Task);
                audio.Stop();
                input.Writer.TryComplete();
            }
            await network;
            if (!Stopping) throw new TranslationException("语音识别连接已结束，请重新开始。");
        }
        finally
        {
            attempt.Cancel();
            input.Writer.TryComplete();
            audio.Dispose();
            if (!network.IsCompletedSuccessfully)
                try { await network; } catch (Exception) { }
            // Drain the dispatcher before taking the final translation and archive snapshots.
            // 等待界面处理完最后一条识别事件，再等待翻译并生成存档快照。
            await lastUpdate;
        }
    }

    private void ClearPartial()
    {
        preview?.Cancel();
        preview = null;
        Partial = Draft = "";
        lastDraft = TimeSpan.Zero;
    }

    internal void Receive(string text, bool final)
    {
        if (!Active || lifetime.IsCancellationRequested) return;
        text = text.Trim();
        if (text.Any(char.IsLetterOrDigit)) activity = Elapsed;
        if (final)
        {
            ClearPartial();
            if (text.Length != 0)
            {
                var row = new CaptionRow(text);
                Rows.Add(row);
                revision++;
                translations.RemoveAll(t => t.IsCompleted);
                if (translations.Count < 24) translations.Add(Translate(row));
                else row.Error = "翻译积压，已保留原文。";
                Checkpoint();
            }
        }
        else if (!Stopping)
        {
            if (!text.StartsWith(Partial, StringComparison.Ordinal)) Draft = "";
            Partial = text;
            if (options.Drafts && text.Length >= 18 && Elapsed - lastDraft >= TimeSpan.FromSeconds(2)
                && preview == null && translations.Count(t => !t.IsCompleted) < 2)
            {
                lastDraft = Elapsed;
                preview = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
                _ = Preview(text, preview);
            }
        }
        Changed?.Invoke();
    }

    private async Task Preview(string text, CancellationTokenSource request)
    {
        try
        {
            var result = await TranslationService.TranslateAsync(text, textProvider == null ? key : "",
                options.Model, options.Direction, request.Token, textProvider, options.Domain);
            if (!request.IsCancellationRequested && preview == request && Partial.StartsWith(text, StringComparison.Ordinal))
            {
                Draft = result;
                Changed?.Invoke();
            }
        }
        catch (Exception) { }
        finally
        {
            if (preview == request) preview = null;
            request.Dispose();
        }
    }

    private async Task Translate(CaptionRow row)
    {
        using var request = CancellationTokenSource.CreateLinkedTokenSource(lifetime.Token);
        request.CancelAfter(TimeSpan.FromSeconds(12));
        try
        {
            await slots.WaitAsync(request.Token);
            try
            {
                row.Translation = await TranslationService.TranslateAsync(row.Original, textProvider == null ? key : "", options.Model,
                    options.Direction, request.Token, textProvider, options.Domain);
            }
            finally { slots.Release(); }
        }
        catch (TranslationException e) { row.Error = e.Message; }
        catch (Exception) { row.Error = "翻译超时或中断，已保留原文。"; }
        revision++;
        Changed?.Invoke();
    }
}

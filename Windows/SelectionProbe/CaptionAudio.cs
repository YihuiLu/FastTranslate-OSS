using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace FastTranslate.Windows;

internal sealed class CaptionAudio : IDisposable
{
    private static volatile string[] microphoneIds = [];
    private readonly object gate = new();
    private readonly List<WasapiCapture> devices = [];
    private readonly CaptionAudioMixer mixer = new();
    private volatile Exception? deviceError;
    private Timer? timer;
    private Action<byte[]>? send;
    private bool closed;

    internal static string[] Microphones()
    {
        // Resolve the selection by endpoint ID so unplugging a mic cannot silently select another.
        // 按设备 ID 打开用户选择的麦克风，拔出设备时不自动改用另一支麦克风。
        var inputs = new List<(string Id, string Name)>();
        try
        {
            using var audio = new MMDeviceEnumerator();
            using var preferred = audio.HasDefaultAudioEndpoint(DataFlow.Capture, Role.Console)
                ? audio.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Console) : null;
            foreach (var input in audio.EnumerateAudioEndPoints(DataFlow.Capture, DeviceState.Active))
            {
                using (input)
                {
                    var item = (input.ID, input.FriendlyName);
                    if (item.ID == preferred?.ID) inputs.Insert(0, item);
                    else inputs.Add(item);
                }
            }
        }
        catch (Exception error) when (error is COMException or UnauthorizedAccessException)
        {
            inputs.Clear();
        }
        microphoneIds = inputs.Select(input => input.Id).ToArray();
        return inputs.Select(input => input.Name).ToArray();
    }

    internal void Start(int microphoneIndex, bool system, Action<byte[]> onFrame, Action<Exception> onError)
    {
        lock (gate)
        {
            ObjectDisposedException.ThrowIf(closed, this);
            if (timer != null) throw new InvalidOperationException("字幕已在采集声音。");
            var ids = microphoneIds;
            if (microphoneIndex < -1 || microphoneIndex >= ids.Length || (microphoneIndex == -1 && !system))
                throw new InvalidOperationException("请选择可用的麦克风或仅采集系统声音。");

            try
            {
                using var audio = new MMDeviceEnumerator();
                if (microphoneIndex >= 0)
                {
                    using var input = audio.GetDevice(ids[microphoneIndex]);
                    Attach(new WasapiCapture(input));
                }
                if (system)
                {
                    if (!audio.HasDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia))
                        throw new InvalidOperationException("未找到系统播放设备，请检查声音输出设置。");
                    using var output = audio.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                    Attach(new WasapiLoopbackCapture(output));
                }
                foreach (var device in devices) device.StartRecording();
                send = onFrame;
                // Loopback can stop delivering packets while idle. Keep one clock for both sources.
                // 系统声音静音时回环可能不回传数据，两路共用一个时钟，按时补静音。
                timer = new Timer(_ => Tick(onError), null, 150, CaptionAudioMixer.FrameMilliseconds);
            }
            catch
            {
                Dispose();
                throw;
            }
        }
    }

    private void Attach(WasapiCapture capture)
    {
        devices.Add(capture);
        var source = mixer.Add(capture.WaveFormat);
        capture.DataAvailable += (_, args) => source.Write(args.Buffer, args.BytesRecorded);
        capture.RecordingStopped += (_, args) =>
            deviceError = args.Exception ?? new InvalidOperationException("音频设备已停止，请重新选择设备。");
    }

    private void Tick(Action<Exception> onError)
    {
        Exception error;
        lock (gate)
        {
            if (closed) return;
            try
            {
                if (deviceError is { } fault) throw fault;
                send!(mixer.ReadFrame());
                return;
            }
            catch (Exception failure)
            {
                error = failure;
                Dispose();
            }
        }
        onError(error);
    }

    internal void Stop() => Close(true);

    public void Dispose() => Close(false);

    private void Close(bool flush)
    {
        lock (gate)
        {
            if (closed) return;
            closed = true;
            timer?.Dispose();
            foreach (var device in devices)
            {
                try { device.Dispose(); }
                catch (COMException) { }
            }
            devices.Clear();
            var output = send;
            send = null;
            // Only a normal stop may send the tail. Cancellation must discard pending audio.
            // 正常停止时才补发尾音，取消时直接丢弃缓冲的音频。
            try
            {
                if (flush && output != null)
                    for (int i = 0; i < CaptionAudioMixer.MaxFrames && mixer.Buffered; i++) output(mixer.ReadFrame());
            }
            finally { mixer.Clear(); }
        }
    }
}

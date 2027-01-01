package com.fasttranslate.mobile;

import android.annotation.SuppressLint;
import android.media.*;
import android.media.projection.MediaProjection;
import android.os.Handler;
import android.os.Process;
import java.util.Arrays;

final class AudioInput implements AutoCloseable {
    static final int RATE = 16000;
    interface Sink {
        void samples(byte[] pcm, float level);
        void failed(String reason);
    }

    private final Handler main;
    private final Sink sink;
    private final AudioRecord recorder;
    private volatile boolean stopped;
    volatile boolean speaking;

    @SuppressLint("MissingPermission")
    AudioInput(Handler main, Sink sink, MediaProjection projection, AudioManager audio, boolean builtin) {
        this.main = main;
        this.sink = sink;
        AudioFormat format = new AudioFormat.Builder().setSampleRate(RATE)
                .setChannelMask(AudioFormat.CHANNEL_IN_MONO).setEncoding(AudioFormat.ENCODING_PCM_16BIT).build();
        int minimum = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
        AudioRecord.Builder builder = new AudioRecord.Builder().setAudioFormat(format)
                .setBufferSizeInBytes(Math.max(16000, minimum * 2));
        if (projection == null) {
            builder.setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION);
        } else {
            builder.setAudioPlaybackCaptureConfig(new AudioPlaybackCaptureConfiguration.Builder(projection)
                    .addMatchingUsage(AudioAttributes.USAGE_MEDIA).addMatchingUsage(AudioAttributes.USAGE_GAME)
                    .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                    .excludeUid(Process.myUid()).build());
        }
        recorder = builder.build();
        if (projection == null && builtin) {
            for (AudioDeviceInfo device : audio.getDevices(AudioManager.GET_DEVICES_INPUTS)) {
                if (device.getType() == AudioDeviceInfo.TYPE_BUILTIN_MIC && recorder.setPreferredDevice(device)) return;
            }
            recorder.release();
            throw new IllegalStateException("Microphone unavailable");
        }
    }

    void start() {
        new Thread(() -> {
            Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO);
            try {
                recorder.startRecording();
                if (recorder.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING)
                    throw new IllegalStateException();
                byte[] frame = new byte[3200];
                while (!stopped) {
                    int length = recorder.read(frame, 0, frame.length);
                    if (length <= 0) throw new IllegalStateException();
                    if (speaking) Arrays.fill(frame, (byte) 0);
                    byte[] chunk = Arrays.copyOf(frame, length);
                    float level = level(chunk);
                    main.post(() -> { if (!stopped) sink.samples(chunk, level); });
                }
            } catch (RuntimeException error) {
                main.post(() -> { if (!stopped) sink.failed("无法收音，请检查音频权限和设备占用"); });
            } finally {
                recorder.release();
            }
        }, "FastTranslateAudio").start();
    }

    static float level(byte[] bytes) {
        double energy = 0;
        for (int i = 1; i < bytes.length; i += 2) {
            int sample = (bytes[i] << 8) | (bytes[i - 1] & 255);
            energy += (double) sample * sample;
        }
        return bytes.length < 2 ? 0 : (float) Math.min(1, Math.sqrt(energy / (bytes.length / 2)) / 4200);
    }

    @Override public void close() {
        stopped = true;
        try { recorder.stop(); } catch (IllegalStateException ignored) { }
    }
}

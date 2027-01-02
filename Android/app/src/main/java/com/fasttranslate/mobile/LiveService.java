package com.fasttranslate.mobile;

import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.media.AudioManager;
import android.media.projection.*;
import android.os.*;
import android.provider.Settings;
import java.util.ArrayDeque;

public final class LiveService extends Service implements AudioInput.Sink, QwenConnection.Listener {
    static final String STOP = "stop";
    static final String OVERLAY = "overlay";
    static final String RETURN = "return";
    private static final String CHANNEL = "live";
    private final Session session = Session.instance;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ArrayDeque<byte[]> waiting = new ArrayDeque<>();
    private final Runnable timeout = () -> unavailable("连接百炼超时");
    private AudioInput input;
    private MediaProjection projection;
    private QwenConnection cloud;
    private Overlay overlay;
    private Speech speech;
    private SharedPreferences prefs;
    private boolean ready, ended;
    private final ReconnectPolicy retries = new ReconnectPolicy();
    private String token;
    private TranslationRoute translations;
    private ConversationLanguage partner;
    private boolean playback;
    private int idleMinutes;
    private long lastSpeech;
    private boolean idleExpired;
    private final Runnable idleTick = new Runnable() {
        @Override public void run() {
            if (ended || session.finishing || !session.active || idleMinutes <= 0) return;
            int remaining = idleRemaining(idleMinutes, SystemClock.elapsedRealtime() - lastSpeech);
            if (remaining <= 0) { idleExpired = true; finish(); return; }
            String countdown = remaining <= 30 ? "静音，" + remaining + " 秒后结束" : "";
            if (!session.idleStatus.equals(countdown)) {
                session.idleStatus = countdown;
                session.publish();
            }
            main.postDelayed(this, 1000);
        }
    };
    static int idleRemaining(int minutes, long silentMillis) {
        return (int) (minutes * 60L - Math.max(0, silentMillis) / 1000);
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent command, int flags, int startId) {
        if (command == null || STOP.equals(command.getAction())) {
            if (session.active) finish();
            else stopSelf();
            return START_NOT_STICKY;
        }
        if (OVERLAY.equals(command.getAction()) || RETURN.equals(command.getAction())) {
            if (!session.active) stopSelf();
            else if (OVERLAY.equals(command.getAction()) != session.overlay) toggleOverlay();
            return START_NOT_STICKY;
        }
        if (session.active || ended) return START_NOT_STICKY;
        prefs = Prefs.get(this);
        partner = Prefs.partner(prefs);
        playback = prefs.getInt("input", 0) == 2;
        try {
            foreground();
            token = Prefs.credentials(this).read();
            if (token.isEmpty()) {
                end("请先在设置中配置百炼密钥");
                return START_NOT_STICKY;
            }
            try { translations = Prefs.route(prefs); }
            catch (Exception invalid) { end("请在「翻译方案」中检查翻译接口及密钥"); return START_NOT_STICKY; }
            if (playback) {
                Intent data = command.getParcelableExtra("capture");
                if (data == null) throw new SecurityException();
                projection = getSystemService(MediaProjectionManager.class).getMediaProjection(Activity.RESULT_OK, data);
                if (projection == null) throw new SecurityException();
                projection.registerCallback(new MediaProjection.Callback() {
                    @Override public void onStop() { if (!ended) finish(); }
                }, main);
            }
            session.begin("中文 ⇄ " + partner.label, true);
            input = new AudioInput(main, this, projection, getSystemService(AudioManager.class), prefs.getInt("input", 0) == 1);
            input.start();
            idleMinutes = prefs.getInt("idle", 10);
            lastSpeech = SystemClock.elapsedRealtime();
            idleTick.run();
            connect();
            if (command.getBooleanExtra(OVERLAY, false)) toggleOverlay();
            int minutes = prefs.getInt("timer", 0);
            if (minutes > 0) main.postDelayed(this::finish, minutes * 60000L);
        } catch (Exception error) {
            end(playback ? "内部声音启动失败，请重新授权并选择允许采集的应用" : "启动失败，请检查麦克风权限与密钥");
        }
        return START_NOT_STICKY;
    }

    private void foreground() {
        var notifications = getSystemService(NotificationManager.class);
        notifications.createNotificationChannel(new NotificationChannel(CHANNEL, "同声传译", NotificationManager.IMPORTANCE_LOW));
        int flags = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
        var open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), flags);
        var stop = PendingIntent.getService(this, 1, new Intent(this, LiveService.class).setAction(STOP), flags);
        Notification notice = new Notification.Builder(this, CHANNEL)
                .setContentTitle("FastTranslate · 同传中").setSmallIcon(R.drawable.status)
                .setContentText(playback ? "正在翻译内部声音" : "正在翻译麦克风声音")
                .setContentIntent(open).setOngoing(true).setUsesChronometer(true)
                .addAction(new Notification.Action.Builder(null, "结束同传", stop).build()).build();
        int type = playback ? ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                : Build.VERSION.SDK_INT >= 30 ? ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE : 0;
        startForeground(11, notice, type);
    }

    private void toggleOverlay() {
        if (overlay != null) {
            overlay.close();
            overlay = null;
        } else if (Settings.canDrawOverlays(this)) {
            try {
                overlay = new Overlay(this, this::restore, this::finish);
            } catch (RuntimeException e) {
                status("无法显示悬浮字幕，请检查悬浮窗权限");
            }
        }
        session.overlay = overlay != null;
        session.publish();
    }

    private void restore() {
        try {
            startActivity(new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                    | Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP));
        } catch (RuntimeException unavailable) {
            status("请点通知返回同传");
        }
    }

    private void status(String message) {
        session.status = message;
        session.publish();
    }

    private void connect() {
        if (ended || session.finishing) return;
        status(retries.attempts() == 0 ? "正在连接百炼…" : "正在重新连接…");
        cloud = new QwenConnection(main, token, partner, translations,
                Prefs.glossary(prefs), prefs.getBoolean("preview", true), this);
        main.postDelayed(timeout, 12000);
    }

    @Override public void samples(byte[] pcm, float level) {
        if (ended || session.finishing) return;
        session.meter(level);
        if (waiting.size() >= 50) {
            waiting.removeFirst();
            if (!session.status.contains("5 秒")) status("网络中断，暂存最近 5 秒声音");
        }
        waiting.addLast(pcm);
        drain(2);
    }

    private void drain(int limit) {
        while (ready && limit-- > 0 && !waiting.isEmpty()) {
            if (!cloud.append(waiting.peekFirst())) return;
            waiting.removeFirst();
        }
    }

    @Override public void onCloudReady() {
        if (ended || ready || session.finishing) return;
        main.removeCallbacks(timeout);
        ready = true;
        retries.ready(SystemClock.elapsedRealtime());
        status(playback ? "正在听取内部声音" : "正在聆听");
        drain(2);
    }

    @Override public void onLine(String id, Line line) {
        if (ended) return;
        if (!line.original().trim().isEmpty()) {
            lastSpeech = SystemClock.elapsedRealtime();
            session.idleStatus = "";
        }
        session.update(this, id, line);
        if (line.complete() && line.target() != null && !line.translation().isEmpty()
                && !playback && !session.finishing && prefs.getBoolean("speak_" + line.target().code, false)) {
            if (speech == null) speech = new Speech(this, main, () -> setMuted(true), () -> setMuted(false));
            speech.speak(line.target(), line.translation());
        }
    }

    private void setMuted(boolean muted) {
        if (input != null && !session.finishing) {
            input.speaking = muted;
            status(muted ? "正在播报 · 收音暂停" : "正在聆听");
        }
    }

    @Override public void onSkipped(String id) {
        session.removeLine(id);
        status("未识别到所选语种，请继续说话");
    }
    @Override public void onNetworkSlow() { status("网络较慢，正在发送声音"); }
    @Override public void onNetworkRecovered() {
        if (ready && !session.finishing && session.status.equals("网络较慢，正在发送声音"))
            status(playback ? "正在听取内部声音" : "正在聆听");
    }
    @Override public void onCloudUnavailable(String reason) { unavailable(reason); }
    @Override public void onCloudError(String reason) { end(reason); }
    @Override public void failed(String reason) { end(reason); }
    @Override public void onCloudFinished() {
        if (session.finishing) end(idleExpired ? "长时间静音，同传已结束" : "同传已结束");
        else unavailable("云端会话已结束，请检查网络后重试");
    }

    private void unavailable(String reason) {
        if (ended) return;
        ready = false;
        main.removeCallbacks(timeout);
        if (cloud != null) cloud.close();
        long delay = retries.nextDelay(SystemClock.elapsedRealtime());
        if (session.finishing || delay < 0) {
            end(reason);
            return;
        }
        status("连接中断，正在重试 " + retries.attempts() + "/" + ReconnectPolicy.LIMIT);
        main.postDelayed(this::connect, delay);
    }

    private void stopInput() {
        if (input != null) { input.close(); input = null; }
        if (projection != null) { projection.stop(); projection = null; }
        if (speech != null) { speech.close(); speech = null; }
    }

    private void finish() {
        if (ended || session.finishing) return;
        session.finishing = true;
        session.idleStatus = "";
        stopInput();
        if (!ready) {
            end("已停止，待发送的声音已清除");
            return;
        }
        status("正在完成最后一句…");
        main.postDelayed(() -> {
            if (!ended) {
                cloud.interruptForNetwork("等待超时");
                end("最后一句处理超时");
            }
        }, 14000);
        drain(waiting.size());
        if (ready) cloud.finish();
    }

    private void end(String message) {
        if (ended) return;
        ended = true;
        ready = false;
        stopInput();
        if (cloud != null) cloud.close();
        if (overlay != null) overlay.close();
        main.removeCallbacksAndMessages(null);
        waiting.clear();
        token = null;
        translations = null;
        session.end(message);
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    @Override public void onDestroy() {
        if (!ended && session.active) end("同传已停止");
        super.onDestroy();
    }
}

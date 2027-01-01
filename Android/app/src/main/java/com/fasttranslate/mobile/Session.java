package com.fasttranslate.mobile;

import android.content.Context;
import android.os.SystemClock;
import android.view.Choreographer;
import java.util.*;

final class Session {
    static final Session instance = new Session();
    private static final int WINDOW = 80;
    interface Observer {
        void changed();
        void meter(float level);
    }
    final LinkedHashMap<String, Line> lines = new LinkedHashMap<>();
    private final Set<Observer> observers = new LinkedHashSet<>();
    final Map<String, Long> times = new HashMap<>();
    private final Map<String, Long> sequence = new HashMap<>();
    // Retain only the order of pending lines outside the window, never their text.
    // 窗口外等待定稿的字幕只保留顺序，不保留文本。
    private final LinkedHashMap<String, Long> pendingOrder = new LinkedHashMap<>();
    private long nextSequence;
    private boolean redrawScheduled;
    boolean active, finishing, overlay;
    String idleStatus = "";
    String status = "";
    long meeting, startedAt, duration;
    String label;

    void watch(Observer observer) { observers.add(observer); }
    void remove(Observer observer) { observers.remove(observer); }
    void publish() { for (Observer observer : new ArrayList<>(observers)) observer.changed(); }
    void meter(float level) { for (Observer observer : observers) observer.meter(level); }

    void begin(String label, boolean audio) {
        this.label = label;
        meeting = System.currentTimeMillis();
        startedAt = SystemClock.elapsedRealtime();
        active = audio;
        finishing = false;
        duration = 0;
        status = "";
        clearLines();
        idleStatus = "";
        publish();
    }

    void clearLines() {
        lines.clear();
        times.clear();
        sequence.clear();
        pendingOrder.clear();
        nextSequence = 0;
    }

    void removeLine(String id) {
        lines.remove(id);
        times.remove(id);
        sequence.remove(id);
        pendingOrder.remove(id);
    }

    void update(Context context, String id, Line line) {
        Long pending = pendingOrder.get(id);
        if (pending != null && !line.complete()) return;
        long position = pending != null ? pending : sequence.computeIfAbsent(id, key -> ++nextSequence);
        if (line.complete() && !line.original().isEmpty()) {
            try { Records.get(context).put(meeting, position, label, line); }
            catch (android.database.SQLException failure) { status = "本机存储不可用，记录保存失败"; }
        }
        if (pending != null) {
            pendingOrder.remove(id);
            return;
        }
        times.putIfAbsent(id, elapsed());
        lines.put(id, line);
        if (lines.size() > WINDOW) {
            String oldest = lines.keySet().iterator().next();
            Long order = sequence.get(oldest);
            boolean complete = lines.get(oldest).complete();
            removeLine(oldest);
            if (!complete) {
                pendingOrder.put(oldest, order);
                if (pendingOrder.size() > WINDOW) pendingOrder.remove(pendingOrder.keySet().iterator().next());
            }
        }
        // Commit every final line immediately, but render at most once per frame.
        // 每条定稿立即写入，多条字幕在同一帧合并刷新。
        if (!active) publish();
        else if (!redrawScheduled) {
            redrawScheduled = true;
            Choreographer.getInstance().postFrameCallback(frame -> {
                redrawScheduled = false;
                if (active) publish();
            });
        }
    }

    void end(String message) {
        duration = elapsed();
        pendingOrder.clear();
        active = finishing = overlay = false;
        idleStatus = "";
        status = message;
        meter(0);
        publish();
    }

    long elapsed() { return active ? SystemClock.elapsedRealtime() - startedAt : duration; }

    boolean keepScreenOn(boolean enabled) {
        return enabled && active && !finishing;
    }

    static String clock(long millis) {
        long seconds = millis / 1000;
        return String.format(Locale.ROOT, "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60);
    }
}

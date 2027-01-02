package com.fasttranslate.mobile;

import android.app.Application;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.widget.Toast;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Consumer;

final class DraftStore {
    private static final String ENABLED = "remember";
    private static DraftStore instance;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Application context;
    private final SharedPreferences prefs;
    private final CredentialStore storage;
    private final Runnable commit = this::flush;
    private final Runnable expire = () -> read(null);
    private boolean enabled;
    private SavedDraft pending;
    private long revision;
    private boolean saveFailed;

    static DraftStore get(Application context) {
        if (instance == null) instance = new DraftStore(context);
        return instance;
    }

    private DraftStore(Application context) {
        this.context = context;
        prefs = context.getSharedPreferences("manual_draft", Application.MODE_PRIVATE);
        storage = CredentialStore.forDraft(prefs);
        enabled = prefs.getBoolean(ENABLED, true);
        if (storage.configured()) read(null);
    }

    boolean enabled() { return enabled; }

    long submitted() {
        flush();
        return revision;
    }

    void translated(long stamp) {
        if (stamp == revision) edit("");
    }

    void enable(boolean value) {
        if (value == enabled) return;
        enabled = value;
        revision++;
        discardPending();
        io.execute(() -> {
            try {
                storage.clear(prefs.edit().putBoolean(ENABLED, value));
                saveFailed = false;
            } catch (Exception failure) {
                warn("草稿设置保存失败，请检查存储空间后重试");
            }
        });
    }

    void edit(String text) {
        if (!enabled) return;
        revision++;
        discardPending();
        if (text.trim().isEmpty()) {
            io.execute(this::delete);
            return;
        }
        pending = new SavedDraft(System.currentTimeMillis(), text);
        main.postDelayed(commit, 200);
    }

    void flush() {
        if (pending == null) return;
        SavedDraft draft = pending;
        long stamp = revision;
        discardPending();
        io.execute(() -> {
            try {
                storage.save(draft.encode());
                saveFailed = false;
                main.post(() -> scheduleExpiry(stamp, draft));
            } catch (Exception failure) {
                saveFailed = true;
                warn("无法加密保存草稿，请先复制原文");
            }
        });
    }

    // Wait for earlier writes and refuse installation if the draft changed or saving failed.
    // 等待此前写入完成，草稿变化或保存失败时不进入安装。
    void beforeUpdate(Consumer<Boolean> result) {
        flush();
        long stamp = revision;
        io.execute(() -> {
            boolean ok = !saveFailed;
            main.post(() -> result.accept(stamp == revision && (!enabled || ok)));
        });
    }

    // Serialize reads after saves. A delayed read must never replace new input.
    // 读取排在保存之后，延迟返回的草稿不能覆盖新输入。
    void read(Consumer<String> restore) {
        flush();
        long stamp = revision;
        io.execute(() -> {
            if (!storage.configured()) return;
            if (!prefs.getBoolean(ENABLED, true)) { delete(); return; }
            try {
                SavedDraft saved = SavedDraft.decode(storage.read(), System.currentTimeMillis());
                if (saved == null) { delete(); return; }
                main.post(() -> {
                    if (stamp != revision || !enabled) return;
                    scheduleExpiry(stamp, saved);
                    if (restore != null) restore.accept(saved.original());
                });
            } catch (Exception failure) {
                if (restore != null) warn("无法读取加密草稿，解锁设备后重试");
            }
        });
    }

    private void scheduleExpiry(long stamp, SavedDraft draft) {
        if (stamp != revision) return;
        main.removeCallbacks(expire);
        main.postDelayed(expire, Math.max(0, draft.editedAt() + SavedDraft.LIFETIME - System.currentTimeMillis()));
    }

    private void discardPending() {
        main.removeCallbacks(commit);
        main.removeCallbacks(expire);
        pending = null;
    }

    private void delete() {
        try { storage.clear(); saveFailed = false; }
        catch (Exception failure) { warn("草稿删除失败，请检查存储空间后重试"); }
    }

    private void warn(String message) {
        main.post(() -> Toast.makeText(context, message, Toast.LENGTH_LONG).show());
    }
}

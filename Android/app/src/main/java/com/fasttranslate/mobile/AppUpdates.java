package com.fasttranslate.mobile;

import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.ContentValues;
import android.content.SharedPreferences;
import android.net.Uri;
import android.provider.MediaStore;
import java.io.*;
import java.time.LocalDate;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Consumer;
import okhttp3.*;

final class AppUpdates {
    static final String ENABLED = "automatic_updates";
    private static final String LAST_CHECK = "updates_last_check";
    private static final String LAST_DAY = "updates_report_day";
    private static final String LAST_VERSION = "updates_report_version";
    private static final String SIGNED_OFFER = "updates_signed_offer";
    private static final String QUIET_TAG = "updates_quiet_tag";
    private static final String QUIET_UNTIL = "updates_quiet_until";
    private static final String READY_HASH = "updates_ready_hash";
    private static final String READY_ID = "updates_ready_id";
    private static final String HOST = "https://translate.maker3dtech.com";
    private static final Executor WORKER = Executors.newSingleThreadExecutor();
    private static final AtomicBoolean downloading = new AtomicBoolean();
    static volatile AndroidRelease available;

    // Keep update traffic isolated from translation credentials and authenticated clients.
    // 更新请求独立于翻译密钥和已认证的服务连接。
    private static final OkHttpClient CLIENT = new OkHttpClient.Builder()
            .followRedirects(false).followSslRedirects(false).retryOnConnectionFailure(false)
            .callTimeout(8, TimeUnit.SECONDS).connectTimeout(4, TimeUnit.SECONDS).build();
    private static final OkHttpClient DOWNLOAD = CLIENT.newBuilder()
            .followRedirects(true).followSslRedirects(false).callTimeout(120, TimeUnit.SECONDS).build();

    static boolean due(boolean enabled, long previous, long now) {
        return enabled && (previous == 0 || now - previous >= TimeUnit.DAYS.toMillis(1));
    }

    static String event(boolean automatic, boolean enabled, String previous, String lastDay, String today) {
        if (!automatic || !enabled || today.equals(lastDay)) return "";
        return previous.isEmpty() ? "first" : previous.equals(BuildConfig.VERSION_NAME) ? "active" : "upgrade";
    }

    static Request countRequest(String event) {
        String data = "{\"platform\":\"android\",\"event\":\"" + event
                + "\",\"version\":\"" + BuildConfig.VERSION_NAME + "\"}";
        return new Request.Builder().url(HOST + "/api/v1/count")
                .post(RequestBody.create(data, MediaType.get("application/json"))).build();
    }

    private static void count(SharedPreferences prefs) throws IOException {
        String today = LocalDate.now().toString();
        String event = event(true, prefs.getBoolean(ENABLED, true), prefs.getString(LAST_VERSION, ""),
                prefs.getString(LAST_DAY, ""), today);
        if (event.isEmpty() || !prefs.edit().putString(LAST_DAY, today).commit()
                || !prefs.getBoolean(ENABLED, true)) return;
        try (var response = CLIENT.newCall(countRequest(event)).execute()) {
            if (response.code() == 204) prefs.edit().putString(LAST_VERSION, BuildConfig.VERSION_NAME).apply();
        }
    }

    static boolean shouldRemind(String tag, String quietTag, long until, long now) {
        return !tag.equals(quietTag) || now >= until;
    }

    static boolean visible(SharedPreferences prefs, AndroidRelease release) {
        return release != null && shouldRemind(release.tag(), prefs.getString(QUIET_TAG, ""),
                prefs.getLong(QUIET_UNTIL, 0), System.currentTimeMillis());
    }

    static void defer(SharedPreferences prefs, AndroidRelease release, boolean skip) {
        prefs.edit().putString(QUIET_TAG, release.tag()).putLong(QUIET_UNTIL,
                skip ? Long.MAX_VALUE : System.currentTimeMillis() + TimeUnit.DAYS.toMillis(1)).apply();
    }

    static void accept(SharedPreferences prefs) {
        prefs.edit().remove(QUIET_TAG).remove(QUIET_UNTIL).apply();
    }

    private static byte[] latest() throws Exception {
        var request = new Request.Builder().url(HOST + "/updates/v1.json").build();
        try (var response = CLIENT.newCall(request).execute()) {
            if (response.code() != 200) throw new IOException();
            return response.peekBody(AndroidRelease.MAX_FEED + 1L).bytes();
        }
    }

    // An app restart or permission change must not discard an authenticated offer.
    // 应用重启或授权发生变化后，重新验证上次保存的清单。
    static void restore(SharedPreferences prefs, Consumer<AndroidRelease> result) {
        WORKER.execute(() -> {
            if (available == null && prefs.contains(SIGNED_OFFER)) {
                try {
                    var release = AndroidRelease.read(prefs.getString(SIGNED_OFFER, "").getBytes(StandardCharsets.UTF_8));
                    if (release.newerThan(BuildConfig.RELEASE_TAG)) available = release;
                    else prefs.edit().remove(SIGNED_OFFER).remove(READY_ID).remove(READY_HASH).apply();
                } catch (Exception invalid) {
                    prefs.edit().remove(SIGNED_OFFER).remove(READY_ID).remove(READY_HASH).apply();
                }
            }
            result.accept(available);
        });
    }

    static void check(SharedPreferences prefs, boolean automatic, Consumer<String> result) {
        WORKER.execute(() -> {
            if (automatic) {
                long now = System.currentTimeMillis();
                if (!due(prefs.getBoolean(ENABLED, true), prefs.getLong(LAST_CHECK, 0), now)
                        || !prefs.edit().putLong(LAST_CHECK, now).commit()) return;
            }
            AndroidRelease release;
            byte[] envelope;
            try {
                envelope = latest();
                release = AndroidRelease.read(envelope);
            } catch (Exception invalid) {
                if (!automatic) result.accept("无法获取通过验证的版本信息，请稍后再试");
                return;
            }
            if (automatic && !prefs.getBoolean(ENABLED, true)) return;
            available = release.newerThan(BuildConfig.RELEASE_TAG) ? release : null;
            if (available != null) {
                prefs.edit().putString(SIGNED_OFFER, new String(envelope, StandardCharsets.UTF_8)).apply();
            } else {
                prefs.edit().remove(SIGNED_OFFER).remove(READY_ID).remove(READY_HASH).apply();
            }
            result.accept(available == null ? "已是最新版本" : "");
            if (automatic) {
                try { count(prefs); } catch (IOException ignored) {}
            }
        });
    }

    static boolean isDownloading() { return downloading.get(); }

    static boolean hasDownload(SharedPreferences prefs, AndroidRelease release) {
        return release.sha256().equals(prefs.getString(READY_HASH, "")) && prefs.getLong(READY_ID, 0) > 0;
    }

    static boolean download(ContentResolver resolver, SharedPreferences prefs, AndroidRelease release, Consumer<Uri> result) {
        if (!release.newerThan(BuildConfig.RELEASE_TAG) || !downloading.compareAndSet(false, true)) return false;
        WORKER.execute(() -> {
            Uri saved = null;
            try {
                if (hasDownload(prefs, release)) {
                    var uri = ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                            prefs.getLong(READY_ID, 0));
                    // Recheck a saved file after returning from Settings or a previous cancellation.
                    // 用户授权返回或此前取消安装后，重新校验文件。
                    try (var input = resolver.openInputStream(uri)) {
                        if (input == null) throw new IOException();
                        release.copyVerified(input, null);
                        saved = uri;
                        return;
                    } catch (Exception changed) {
                        prefs.edit().remove(READY_ID).remove(READY_HASH).apply();
                    }
                }
                for (boolean mirror : new boolean[]{false, true}) {
                    var request = new Request.Builder().url(release.url(mirror)).build();
                    try (var response = DOWNLOAD.newCall(request).execute()) {
                        if (response.code() != 200 || response.body() == null) continue;
                        saved = save(resolver, release, response.body().byteStream());
                        prefs.edit().putString(READY_HASH, release.sha256())
                                .putLong(READY_ID, ContentUris.parseId(saved)).apply();
                        break;
                    } catch (IOException unavailable) {
                        if (mirror) break;
                    }
                }
            } catch (Exception invalid) {
                saved = null;
            } finally {
                downloading.set(false);
                result.accept(saved);
            }
        });
        return true;
    }

    // Pending files stay private until the exact signed size and digest match.
    // 文件大小和摘要与签名清单一致后，才在系统下载目录显示安装包。
    static Uri save(ContentResolver resolver, AndroidRelease release, InputStream input) throws Exception {
        var values = new ContentValues();
        values.put(MediaStore.Downloads.DISPLAY_NAME, release.name());
        values.put(MediaStore.Downloads.MIME_TYPE, "application/vnd.android.package-archive");
        values.put(MediaStore.Downloads.IS_PENDING, 1);
        Uri uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
        if (uri == null) throw new IOException();
        boolean verified = false;
        try {
            try (OutputStream output = resolver.openOutputStream(uri)) {
                if (output == null) throw new IOException();
                release.copyVerified(input, output);
            }
            values.clear();
            values.put(MediaStore.Downloads.IS_PENDING, 0);
            if (resolver.update(uri, values, null, null) != 1) throw new IOException();
            verified = true;
            return uri;
        } finally {
            if (!verified) resolver.delete(uri, null, null);
        }
    }
}

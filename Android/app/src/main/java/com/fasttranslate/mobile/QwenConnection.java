package com.fasttranslate.mobile;

import android.os.Handler;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.Base64;
import java.util.LinkedHashSet;

import okhttp3.Call;
import java.util.concurrent.TimeUnit;

import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.Response;
import okhttp3.WebSocket;
import okhttp3.WebSocketListener;

final class QwenConnection implements AutoCloseable {
    private static final String MODEL = "qwen3-asr-flash-realtime";
    static final OkHttpClient CLIENT = new OkHttpClient.Builder()
            .connectTimeout(8, TimeUnit.SECONDS)
            .pingInterval(6, TimeUnit.SECONDS)
            .followRedirects(false)
            .followSslRedirects(false)
            .build();

    interface Listener {
        default void onSkipped(String id) {}
        default void onNetworkSlow() {}
        default void onNetworkRecovered() {}
        default void onCloudUnavailable(String reason) { onCloudError(reason); }
        void onCloudReady();
        void onLine(String id, Line line);
        void onCloudFinished();
        void onCloudError(String error);
    }

    private final Handler main;
    private final Listener listener;
    private final JSONObject sessionUpdate;
    private final WebSocket socket;
    private final LanguagePlan plan;
    private final TechnicalGlossary glossary;
    private boolean warned;
    private boolean sentAudio;
    private final TranslationRoute translations;
    private final java.util.LinkedHashMap<String, String> partials = new java.util.LinkedHashMap<>();
    private final java.util.LinkedHashMap<String, String> reportedLanguages = new java.util.LinkedHashMap<>();
    private final LinkedHashSet<String> finalized = new LinkedHashSet<>();
    private final java.util.LinkedHashMap<Call, Turn> pending = new java.util.LinkedHashMap<>();
    private boolean asrFinished;
    private final String stream = java.util.UUID.randomUUID() + ":";
    private record Turn(String id, String text, ConversationLanguage target) {}
    private final boolean live;
    private Call previewCall;
    private String previewId = "";
    private String previewSource = "";
    private String previewText = "";
    private String translatedPrefix = "";
    private ConversationLanguage previewLanguage;
    private long nextPreviewAt;

    private void resetPreview() {
        if (previewCall != null) previewCall.cancel();
        previewCall = null;
        previewId = previewText = previewSource = translatedPrefix = "";
        previewLanguage = null;
    }

    private void preview(String id, String prefix, ConversationLanguage source, ConversationLanguage target) {
        long now = android.os.SystemClock.elapsedRealtime();
        if (!live || prefix.length() > 480 || now < nextPreviewAt || previewCall != null || !pending.isEmpty()) return;
        int growth = prefix.length() - previewSource.length();
        if (growth < (source == ConversationLanguage.CHINESE ? 6 : 16)) return;
        previewId = id;
        previewLanguage = source;
        previewSource = prefix;
        nextPreviewAt = now + 1800;
        previewCall = TextTranslation.start(main, translations, glossary, prefix, source, target,
                (call, line, overdue) -> {
                    if (closed || previewCall != call) return;
                    previewCall = null;
                    if (overdue) { fail(CloudProblem.OVERDUE); return; }
                    String latest = partials.get(id);
                    if (latest == null || !latest.startsWith(prefix) || line.translation().isEmpty()) return;
                    translatedPrefix = prefix;
                    previewText = line.translation();
                    listener.onLine(id, new Line(line.heading(), latest, previewText, false));
                });
    }

    private boolean closed;

    QwenConnection(Handler main, String token, ConversationLanguage partner, TranslationRoute translations,
                   TechnicalGlossary glossary, boolean live, Listener listener) {
        this(main, token, LanguagePlan.legacy(partner), translations, glossary, live, listener, CLIENT);
    }

    QwenConnection(Handler main, String token, LanguagePlan plan, TranslationRoute translations,
                   TechnicalGlossary glossary, boolean live, Listener listener, WebSocket.Factory sockets) {
        this.translations = translations;
        this.live = live;
        this.glossary = glossary;
        this.main = main;
        this.listener = listener;
        this.plan = plan;
        sessionUpdate = sessionUpdate();
        HttpUrl endpoint = endpoint();
        Request request = new Request.Builder().url(endpoint)
                .header("Authorization", "Bearer " + token).build();
        socket = sockets.newWebSocket(request, new WebSocketListener() {
            @Override
            public void onMessage(WebSocket webSocket, String text) {
                main.post(() -> receive(text));
            }

            @Override
            public void onFailure(WebSocket webSocket, Throwable failure, Response response) {
                String message = response == null ? "云端连接中断，请检查网络后重试"
                        : CloudProblem.from(response);
                boolean retry = response == null
                        ? !(failure instanceof javax.net.ssl.SSLPeerUnverifiedException || failure instanceof javax.net.ssl.SSLHandshakeException)
                        : CloudProblem.temporary(response.code(), message);
                main.post(() -> { if (!asrFinished) fail(message, retry); });
            }

            @Override
            public void onClosing(WebSocket webSocket, int code, String reason) {
                main.post(() -> { if (!asrFinished) fail("云端提前结束了连接", code == 1000 || code == 1001
                        || code == 1011 || code == 1012 || code == 1013); });
            }
        });
    }

    static HttpUrl translationEndpoint() {
        return endpoint().newBuilder().encodedPath("/compatible-mode/v1/chat/completions").query(null).build();
    }

    private static HttpUrl endpoint() {
        return new HttpUrl.Builder().scheme("https").host("dashscope.aliyuncs.com")
                .addPathSegments("api-ws/v1/realtime").addQueryParameter("model", MODEL).build();
    }

    private JSONObject sessionUpdate() {
        Object turnDetection = object("type", "server_vad", "threshold", 0.0, "silence_duration_ms", 550);
        return object("type", "session.update", "session", object(
                "modalities", new JSONArray().put("text"),
                "input_audio_format", "pcm",
                "sample_rate", AudioInput.RATE,
                "input_audio_transcription", plan.bidirectional() || plan.meeting() ? object() : object("language", plan.first().asr),
                "turn_detection", turnDetection));
    }

    private void receive(String json) {
        if (closed || asrFinished) return;
        try {
            JSONObject event = new JSONObject(json);
            switch (event.optString("type")) {
                case "session.created" -> send(sessionUpdate);
                case "session.updated" -> listener.onCloudReady();
                case "session.finished" -> {
                    asrFinished = true;
                    resetPreview();
                    interruptPartials();
                    socket.close(1000, null);
                    finishWhenReady();
                }
                case "error" -> {
                    JSONObject error = event.optJSONObject("error");
                    String reason = CloudProblem.from(0, error);
                    fail(reason, CloudProblem.temporary(0, reason));
                }
                case "conversation.item.input_audio_transcription.text" -> transcript(event, false);
                case "conversation.item.input_audio_transcription.completed" -> {
                    transcript(event, true);
                }
                case "conversation.item.input_audio_transcription.failed" -> {
                    String failedId = stream + event.optString("item_id");
                    if (previewId.equals(failedId)) resetPreview();
                    reportedLanguages.remove(failedId);
                    String heard = partials.remove(failedId);
                    String problem = CloudProblem.from(0, event.optJSONObject("error"));
                    listener.onLine(failedId, new Line("本句识别失败 · " + problem, heard == null ? "" : heard, "", true));
                    if (problem.equals(CloudProblem.OVERDUE)) fail(problem);
                }
                default -> { }
            }
        } catch (JSONException invalidMessage) {
            fail("云端返回了无法识别的数据");
        }
    }

    private static <T> void remember(java.util.LinkedHashMap<String, T> map, String id, T value) {
        map.put(id, value);
        if (map.size() > 64) map.remove(map.keySet().iterator().next());
    }

    private void transcript(JSONObject event, boolean complete) {
        String rawId = event.optString("item_id");
        String id = stream + rawId;
        if (rawId.isEmpty() || finalized.contains(id)) return;
        String text = (complete ? event.optString("transcript")
                : event.optString("text") + event.optString("stash")).trim();
        String code = event.optString("language", "");
        if (code.isEmpty() || code.equals("auto")) code = reportedLanguages.getOrDefault(id, "");
        else if (!complete) remember(reportedLanguages, id, code);
        if (complete) reportedLanguages.remove(id);
        ConversationLanguage source = plan.hear(code, text, complete ? glossary : null);
        ConversationLanguage target = plan.targetFor(source);
        if (complete) {
            partials.remove(id);
            finalized.add(id);
            if (finalized.size() > 64) finalized.remove(finalized.iterator().next());
        }
        if (!previewId.isEmpty()) {
            boolean sameTurn = previewId.equals(id);
            if ((!complete && !sameTurn) || (sameTurn && (previewLanguage != source || !text.startsWith(previewSource)))) {
                resetPreview();
            }
        }
        String draft = previewId.equals(id) ? previewText : "";
        boolean matches = !draft.isEmpty() && translatedPrefix.equals(text);
        if (complete && previewId.equals(id)) resetPreview();
        if (complete && glossary != null && target != null) {
            String name = glossary.standaloneName(text);
            if (name != null) {
                listener.onLine(id, Line.name(name));
                return;
            }
        }
        if (target == null) {
            if (complete) listener.onSkipped(id);
            return;
        }
        if (source == target) {
            if (!complete) remember(partials, id, text);
            listener.onLine(id, new Line(source.label + " · 原文", text, text, complete));
            return;
        }
        String heading = source.label + " → " + target.label;
        if (!complete) {
            String previous = partials.get(id);
            remember(partials, id, text);
            listener.onLine(id, new Line(heading, text, draft, false));
            String prefix = event.optString("text").trim();
            if (prefix.isEmpty() && previous != null && text.startsWith(previous)) prefix = previous;
            if (!prefix.isEmpty() && (source == ConversationLanguage.AUTO || source.fits(prefix))) preview(id, prefix, source, target);
            return;
        }
        if (matches) {
            listener.onLine(id, new Line(heading, text, draft, true, target));
            return;
        }
        listener.onLine(id, new Line(heading, text, draft, false));
        translate(id, text, source, target);
    }

    void translate(String id, String text, ConversationLanguage source, ConversationLanguage target) {
        String heading = source.label + " → " + target.label;
        if (closed) return;
        if (pending.size() >= 8) {
            listener.onLine(id, new Line(heading + " · 网络繁忙，原文已保留", text, "", true, target));
            return;
        }
        Runnable slow = () -> listener.onLine(id, new Line(heading + " · 网络响应较慢，正在等译文", text, "", false));
        Call request = TextTranslation.start(main, translations, glossary, text, source, target,
                (call, line, overdue) -> {
                    main.removeCallbacks(slow);
                    if (closed || pending.remove(call) == null) return;
                    listener.onLine(id, line);
                    if (overdue) fail(CloudProblem.OVERDUE);
                    else finishWhenReady();
                });
        main.postAtTime(slow, this, android.os.SystemClock.uptimeMillis() + 2500);
        pending.put(request, new Turn(id, text, target));
    }

    private void interruptPartials() {
        for (var partial : partials.entrySet()) listener.onLine(partial.getKey(),
                new Line("识别已中断 · 本句请重说", partial.getValue(), "", true));
        partials.clear();
        reportedLanguages.clear();
    }

    void interruptForNetwork(String reason) {
        interruptPartials();
        interruptPending(reason);
    }

    void interruptPending(String reason) {
        for (Turn turn : pending.values()) listener.onLine(turn.id,
                new Line(reason, turn.text, "", true, turn.target));
    }

    private void finishWhenReady() {
        if (!closed && asrFinished && pending.isEmpty()) {
            resetPreview();
            closed = true;
            listener.onCloudFinished();
        }
    }


    boolean append(byte[] pcm) {
        if (asrFinished || closed) return false;
        long queued = socket.queueSize();
        if (queued > 32_000 && !warned) listener.onNetworkSlow();
        if (queued <= 32_000 && warned) listener.onNetworkRecovered();
        warned = queued > 32_000;
        if (socket.queueSize() > 128_000) {
            fail("上行网络持续拥堵", true);
            return false;
        }
        if (!send(object("type", "input_audio_buffer.append", "audio", Base64.getEncoder().encodeToString(pcm)))) return false;
        sentAudio = true;
        return true;
    }

    void finish() {
        if (asrFinished || closed) return;
        if (!sentAudio || append(new byte[(AudioInput.RATE * 2) * 8 / 10])) {
            send(object("type", "session.finish"));
        }
    }

    private boolean send(JSONObject event) {
        if (closed) {
            return false;
        }
        try {
            event.put("event_id", "event_" + java.util.UUID.randomUUID());
        } catch (JSONException impossible) {
            throw new IllegalStateException(impossible);
        }
        if (!socket.send(event.toString())) {
            fail("云端连接已断开", true);
            return false;
        }
        return true;
    }

    private void fail(String message) { fail(message, false); }

    private void fail(String message, boolean retry) {
        if (!closed) {
            interruptForNetwork(message);
            close();
            if (retry) listener.onCloudUnavailable(message);
            else listener.onCloudError(message);
        }
    }

    @Override
    public void close() {
        if (!closed) {
            resetPreview();
            closed = true;
            partials.clear();
            main.removeCallbacksAndMessages(this);
            socket.cancel();
            for (Call call : pending.keySet()) call.cancel();
            pending.clear();
        }
    }

    static JSONObject object(Object... entries) {
        JSONObject result = new JSONObject();
        try {
            for (int index = 0; index < entries.length; index += 2) {
                result.put((String) entries[index], entries[index + 1]);
            }
        } catch (JSONException impossible) {
            throw new IllegalArgumentException(impossible);
        }
        return result;
    }
}

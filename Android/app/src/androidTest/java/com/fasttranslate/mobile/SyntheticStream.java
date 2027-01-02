package com.fasttranslate.mobile;

import android.app.Instrumentation;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import java.io.IOException;
import java.util.ArrayList;
import okhttp3.Request;
import okhttp3.WebSocket;
import okhttp3.WebSocketListener;
import okio.ByteString;

// Exercise the real protocol callbacks with no network, recording or provider key.
// 在不联网、不录音、不使用服务商密钥的情况下验证实际协议回调。
final class SyntheticStream implements QwenConnection.Listener {
    private static final class Socket implements WebSocket, WebSocket.Factory {
        final ArrayList<String> outbound = new ArrayList<>();
        private Request request;
        WebSocketListener events;
        boolean closed;

        @Override public WebSocket newWebSocket(Request request, WebSocketListener listener) {
            this.request = request;
            events = listener;
            return this;
        }
        @Override public Request request() { return request; }
        @Override public long queueSize() { return 0; }
        @Override public boolean send(String text) { outbound.add(text); return !closed; }
        @Override public boolean send(ByteString bytes) { throw new AssertionError("unexpected binary frame"); }
        @Override public boolean close(int code, String reason) { closed = true; return true; }
        @Override public void cancel() { closed = true; }

        void receive(String type) {
            events.onMessage(this, QwenConnection.object("type", "session." + type).toString());
        }

        void transcript(boolean complete, String text) {
            events.onMessage(this, QwenConnection.object("type", "conversation.item.input_audio_transcription."
                    + (complete ? "completed" : "text"), "item_id", "1", "language", "en",
                    complete ? "transcript" : "text", text).toString());
        }
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ReconnectPolicy retry = new ReconnectPolicy();
    private final Session session = Session.instance;
    private Context context;
    private int ready, unavailable, finished, errors;
    private long delay;
    private QwenConnection connection;

    @Override public void onCloudReady() {
        ++ready;
        retry.ready(SystemClock.elapsedRealtime());
    }
    @Override public void onCloudUnavailable(String reason) {
        ++unavailable;
        delay = retry.nextDelay(SystemClock.elapsedRealtime());
    }
    @Override public void onCloudFinished() { ++finished; }
    @Override public void onCloudError(String error) { ++errors; }
    @Override public void onLine(String id, Line line) { session.update(context, id, line); }

    private void verifyMultilingual(Instrumentation test) {
        Socket socket = new Socket();
        ArrayList<Line> lines = new ArrayList<>();
        var listener = new QwenConnection.Listener() {
            @Override public void onCloudReady() {}
            @Override public void onCloudFinished() {}
            @Override public void onCloudError(String error) { throw new AssertionError(error); }
            @Override public void onLine(String id, Line line) { lines.add(line); }
        };
        var plan = new LanguagePlan(ConversationLanguage.JAPANESE, ConversationLanguage.fromCode("fr"), true);
        test.runOnMainSync(() -> connection = new QwenConnection(main, "", plan, null, null, false, listener, socket));
        socket.receive("created");
        socket.receive("updated");
        for (String[] sample : new String[][]{{"ja", "おはようございます"}, {"fr", "Bonjour"}, {"en", "Hello"}}) {
            socket.events.onMessage(socket, QwenConnection.object("type", "conversation.item.input_audio_transcription.text",
                    "item_id", sample[0], "language", sample[0], "text", sample[1]).toString());
        }
        test.waitForIdleSync();
        test.runOnMainSync(connection::close);
        if (lines.size() != 2 || !lines.get(0).heading().equals("日语 → 法语")
                || !lines.get(1).heading().equals("法语 → 日语"))
            throw new AssertionError("Japanese and French captions");
    }

    private Socket connect(Instrumentation test) {
        Socket socket = new Socket();
        test.runOnMainSync(() -> connection = new QwenConnection(main, "", LanguagePlan.legacy(ConversationLanguage.ENGLISH),
                null, TechnicalGlossary.load("", "FastTranslate=FastTranslate"), false, this, socket));
        socket.receive("created");
        socket.receive("updated");
        test.waitForIdleSync();
        test.runOnMainSync(() -> connection.append(new byte[3200]));
        if (socket.outbound.size() != 2 || !socket.outbound.get(0).contains("session.update")
                || !socket.outbound.get(1).contains("input_audio_buffer.append"))
            throw new AssertionError("stream handshake or audio");
        return socket;
    }

    void verify(Instrumentation test, Context context, Records records) throws InterruptedException {
        verifyMultilingual(test);
        this.context = context;
        test.runOnMainSync(() -> session.begin("Synthetic stream", true));
        Socket first = connect(test);
        first.transcript(false, "Before interruption");
        first.events.onFailure(first, new IOException("simulated"), null);
        test.waitForIdleSync();
        if (ready != 1 || !first.closed || unavailable != 1 || delay != 1000)
            throw new AssertionError("network interruption");
        Thread.sleep(delay);

        // Reuse the item ID on a fresh stream and reject stale callbacks from the first.
        // 在新连接复用条目编号，同时丢弃旧连接的迟到回调。
        Socket second = connect(test);
        first.transcript(false, "Stale");
        second.transcript(false, "Fast");
        second.transcript(true, "FastTranslate");
        test.waitForIdleSync();
        test.runOnMainSync(connection::finish);
        second.receive("finished");
        test.waitForIdleSync();
        test.runOnMainSync(() -> session.end("同传已结束"));
        if (errors != 0 || ready != 2 || finished != 1 || !second.closed
                || !second.outbound.get(second.outbound.size() - 1).contains("session.finish")
                || !records.text(session.meeting).equals("Before interruption\n\n\nFastTranslate\nFastTranslate"))
            throw new AssertionError("recovered stream transcript");
        records.delete(session.meeting);
    }
}

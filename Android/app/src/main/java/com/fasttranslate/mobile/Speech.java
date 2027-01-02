package com.fasttranslate.mobile;

import android.content.Context;
import android.os.Bundle;
import android.os.Handler;
import android.speech.tts.*;
import android.widget.Toast;
import java.util.*;

final class Speech {
    private final Context context;
    private final Handler main;
    private final TextToSpeech engine;
    private final Runnable mute, unmute;
    private boolean ready, initialized;
    private final ArrayDeque<Runnable> waiting = new ArrayDeque<>();
    private final Runnable initTimeout = () -> initialized(TextToSpeech.ERROR);
    private boolean closed;
    private final Set<String> queued = new HashSet<>();
    private final Runnable resume;

    Speech(Context context, Handler main, Runnable mute, Runnable unmute) {
        this.context = context;
        this.main = main;
        this.mute = mute;
        this.unmute = unmute;
        resume = () -> { if (queued.isEmpty()) unmute.run(); };
        engine = new TextToSpeech(context, status -> main.post(() -> initialized(status)));
        main.postDelayed(initTimeout, 10000);
        engine.setOnUtteranceProgressListener(new UtteranceProgressListener() {
            @Override public void onStart(String id) { }
            @Override public void onDone(String id) { main.post(() -> complete(id)); }
            @Override public void onError(String id) { main.post(() -> complete(id)); }
        });
    }
    private void initialized(int status) {
        if (closed) return;
        main.removeCallbacks(initTimeout);
        initialized = true;
        ready = status == TextToSpeech.SUCCESS;
        while (!waiting.isEmpty()) waiting.removeFirst().run();
    }

    void speak(ConversationLanguage lang, String text) {
        var prefs = Prefs.get(context);
        if (lang == null || prefs.getInt("input", 0) == 2 || !prefs.getBoolean("speak_" + lang.code, false)) return;
        Runnable play = () -> {
            if (closed || !prefs.getBoolean("speak_" + lang.code, false)) return;
            if (!ready) {
                Toast.makeText(context, "语音引擎未就绪，请检查系统语音设置", Toast.LENGTH_SHORT).show();
                return;
            }
            if (engine.setLanguage(Locale.forLanguageTag(lang.code.replace('_', '-'))) < 0) {
                Toast.makeText(context, "系统缺少" + lang.label + "语音，请安装对应语音包", Toast.LENGTH_SHORT).show();
                return;
            }
            engine.setSpeechRate(prefs.getInt("rate", 100) / 100f);
            engine.setPitch(prefs.getInt("pitch", 100) / 100f);
            Bundle params = new Bundle();
            params.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, prefs.getInt("volume", 85) / 100f);
            String id = UUID.randomUUID().toString();
            queued.add(id);
            mute.run();
            if (engine.speak(text, TextToSpeech.QUEUE_ADD, params, id) == TextToSpeech.ERROR) complete(id);
            else main.postDelayed(() -> complete(id), Math.max(15000, text.length() * 900L));
        };
        main.postDelayed(() -> {
            if (closed) return;
            if (initialized) play.run();
            else waiting.addLast(play);
        }, prefs.getInt("delay", 0));
    }
    private void complete(String id) {
        if (queued.remove(id)) main.postDelayed(resume, 350);
    }
    void close() {
        closed = true;
        main.removeCallbacks(initTimeout);
        waiting.clear();
        queued.clear();
        unmute.run();
        engine.stop();
        engine.shutdown();
    }
}

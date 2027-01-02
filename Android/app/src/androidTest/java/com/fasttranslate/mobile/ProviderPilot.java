package com.fasttranslate.mobile;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.UUID;
import org.json.JSONObject;
import okio.Buffer;
import static com.fasttranslate.mobile.TextProvider.*;

final class ProviderPilot {
    private static void check(boolean pass, String detail) {
        if (!pass) throw new AssertionError(detail);
    }

    static void verify(Context context) throws Exception {
        SharedPreferences prefs = Prefs.get(context);
        for (TextProvider provider : values()) check(!provider.credentials(prefs).configured(), "existing profile");
        String bailian = "sk-" + UUID.randomUUID();
        String oldToken = UUID.randomUUID().toString();
        String url = "https://test.example.org/v1/chat/completions";
        new CredentialStore(prefs).save(bailian);
        new CredentialStore(prefs, url).save(oldToken, prefs.edit().putBoolean(Prefs.CUSTOM, true)
                .putString(Prefs.URL, url).putString("compatible_model", "local/test"));
        check(Prefs.provider(prefs) == CUSTOM, "legacy selection");
        inspect(Prefs.route(prefs), oldToken, CUSTOM);
        boolean rejected = false;
        try { new CredentialStore(prefs, url.replace("test.", "changed.")).read(); }
        catch (java.security.GeneralSecurityException expected) { rejected = true; }
        check(rejected, "endpoint binding");
        for (TextProvider provider : new TextProvider[]{DEEPSEEK, SILICONFLOW}) {
            String token = UUID.randomUUID().toString();
            provider.credentials(prefs).save(token, Prefs.activate(prefs, provider));
            check(!prefs.getBoolean("confirmed", true), "fresh consent");
            check(Prefs.reusedKey(prefs, CUSTOM, token), "provider key cannot be reused");
            check(Prefs.reusedKey(prefs, provider, bailian), "bailian key cannot be reused");
            check(!Prefs.reusedKey(prefs, provider, token), "same provider key");
            check(!prefs.getAll().toString().contains(token), "plaintext preference");
            inspect(Prefs.route(prefs), token, provider);
        }
        Prefs.remove(prefs, DEEPSEEK);
        check(Prefs.provider(prefs) == SILICONFLOW, "removing inactive profile");
        Prefs.remove(prefs, SILICONFLOW);
        check(Prefs.provider(prefs) == BAILIAN, "removing active profile");
        inspect(Prefs.route(prefs), bailian, BAILIAN);
        Prefs.activate(prefs, CUSTOM).commit();
        inspect(Prefs.route(prefs), oldToken, CUSTOM);
        Prefs.remove(prefs, CUSTOM);
        Prefs.remove(prefs, BAILIAN);
        for (TextProvider provider : values()) check(!provider.credentials(prefs).configured(), "profile cleanup");
        TranslationRoute official = TranslationRoute.official(bailian, "qwen-mt-flash");
        for (var language : ConversationLanguage.values()) {
            var request = TextTranslation.request(official, new EmojiProtection("Good morning."),
                    ConversationLanguage.AUTO, language, null);
            Buffer buffer = new Buffer();
            request.body().writeTo(buffer);
            var options = new JSONObject(buffer.readUtf8()).getJSONObject("translation_options");
            check("auto".equals(options.getString("source_lang")), "automatic text source");
            check(language.apiName.equals(options.getString("target_lang")), "text target");
        }
        updateDelivery(context);
        responseParsing();
    }

    private static void updateDelivery(Context context) throws Exception {
        var request = AppUpdates.countRequest("first");
        check(request.url().toString().equals("https://translate.maker3dtech.com/api/v1/count"), "counter host");
        check(request.header("Authorization") == null && request.header("Cookie") == null, "empty identity");
        Buffer buffer = new Buffer();
        request.body().writeTo(buffer);
        var body = new JSONObject(buffer.readUtf8());
        check(body.length() == 3 && body.getString("platform").equals("android")
                && body.getString("event").equals("first") && body.getString("version").equals(BuildConfig.VERSION_NAME),
                "counter body");
        var resolver = context.getContentResolver();
        var sample = new AndroidRelease("0.0.1", "v0.0.1", 3,
                "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
        var reminders = context.getSharedPreferences("pilot_reminders", Context.MODE_PRIVATE);
        check(AppUpdates.visible(reminders, sample), "first reminder");
        AppUpdates.defer(reminders, sample, false);
        check(!AppUpdates.visible(reminders, sample), "later");
        AppUpdates.defer(reminders, sample, true);
        check(!AppUpdates.visible(reminders, sample), "skip this version");
        var next = new AndroidRelease("0.0.2", "v0.0.2-beta.1", 3, sample.sha256());
        check(AppUpdates.visible(reminders, next), "a different version is visible");
        AppUpdates.accept(reminders);
        check(AppUpdates.visible(reminders, sample), "manual retry");
        try {
            AppUpdates.save(resolver, sample, new java.io.ByteArrayInputStream("abd".getBytes()));
            throw new AssertionError("corrupt download");
        } catch (java.security.SignatureException expected) {}
        var uri = AppUpdates.save(resolver, sample, new java.io.ByteArrayInputStream("abc".getBytes()));
        try (var input = resolver.openInputStream(uri)) {
            check(input != null && input.read() == 'a' && input.read() == 'b' && input.read() == 'c'
                    && input.read() == -1, "download content");
        } finally {
            resolver.delete(uri, null, null);
        }
    }

    private static void inspect(TranslationRoute route, String token, TextProvider provider) throws Exception {
        var request = TextTranslation.request(route, new EmojiProtection("Good morning."),
                ConversationLanguage.ENGLISH, ConversationLanguage.CHINESE, null);
        check(("Bearer " + token).equals(request.header("Authorization")), "authorization isolation");
        check(request.url().host().equals(switch (provider) {
            case BAILIAN -> "dashscope.aliyuncs.com";
            case CUSTOM -> "test.example.org";
            case DEEPSEEK -> "api.deepseek.com";
            case SILICONFLOW -> "api.siliconflow.cn";
        }), "provider host");
        Buffer buffer = new Buffer();
        request.body().writeTo(buffer);
        JSONObject body = new JSONObject(buffer.readUtf8());
        check(body.has("translation_options") == (provider == BAILIAN), "translation options");
        check(body.has("thinking") == (provider == DEEPSEEK), "deepseek field isolation");
        check(body.has("enable_thinking") == (provider == SILICONFLOW), "siliconflow field isolation");
        if (provider == DEEPSEEK) check("disabled".equals(body.getJSONObject("thinking").getString("type")), "deepseek");
        if (provider == SILICONFLOW) check(!body.getBoolean("enable_thinking"), "siliconflow");
    }

    private static void responseParsing() throws Exception {
        String json = "{\"choices\":[{\"message\":{\"content\":\"你好\"}}]}";
        check(TextTranslation.content(json).equals("你好"), "json");
        String head = "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"hidden\"}}]}\n\n"
                + "data: {\"choices\":[{\"delta\":{\"content\":\"你\"},\"finish_reason\":null}]}\n\n";
        String tail = "data: {\"choices\":[{\"delta\":{\"content\":\"好\"},\"finish_reason\":\"stop\"}]}\n\n"
                + "data: {\"choices\":[]}\n\ndata: [DONE]\n";
        check(TextTranslation.content(head + tail).equals("你好"), "complete stream");
        check(TextTranslation.content(head).isEmpty(), "truncated stream");
        check(TextTranslation.content(head + tail.replace("stop", "length")).isEmpty(), "length limit");
    }
}

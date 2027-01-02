package com.fasttranslate.mobile;

import android.content.Context;
import android.content.SharedPreferences;

final class Prefs {
    static final String KEEP_SCREEN_ON = "keep_screen_on";

    static SharedPreferences get(Context context) {
        return context.getSharedPreferences("translator", Context.MODE_PRIVATE);
    }

    static boolean validKey(String value) {
        return value.matches("sk-[A-Za-z0-9._~+/=-]{8,2048}");
    }

    static CredentialStore credentials(Context context) {
        return new CredentialStore(get(context));
    }

    static final String CUSTOM = "use_compatible_text", URL = "compatible_url", PROVIDER = "text_provider";

    static TextProvider provider(SharedPreferences prefs) {
        try {
            return TextProvider.fromPreferences(prefs.getString(PROVIDER, ""), prefs.getBoolean(CUSTOM, false));
        } catch (IllegalArgumentException invalid) {
            return null;
        }
    }

    static boolean custom(SharedPreferences prefs) { return provider(prefs) != TextProvider.BAILIAN; }

    static String providerName(SharedPreferences prefs) {
        TextProvider provider = provider(prefs);
        return provider == null ? "待配置" : provider.title;
    }

    static String textHost(SharedPreferences prefs) {
        TextProvider provider = provider(prefs);
        if (provider == null) return "待配置";
        if (provider == TextProvider.BAILIAN) return "百炼";
        try { return TranslationRoute.compatibleUrl(provider.address(prefs)).host(); }
        catch (IllegalArgumentException e) { return "兼容接口待配置"; }
    }

    static SharedPreferences.Editor activate(SharedPreferences prefs, TextProvider provider) {
        return prefs.edit().putString(PROVIDER, provider.id).remove(CUSTOM).putBoolean("confirmed", false);
    }

    static TranslationRoute route(SharedPreferences prefs) throws java.io.IOException, java.security.GeneralSecurityException {
        TextProvider provider = provider(prefs);
        if (provider == null) throw new IllegalArgumentException("请重新选择翻译服务");
        return route(prefs, provider, provider.model(prefs));
    }

    static TranslationRoute route(SharedPreferences prefs, TextProvider provider, String model)
            throws java.io.IOException, java.security.GeneralSecurityException {
        String key = provider.credentials(prefs).read();
        return provider == TextProvider.BAILIAN ? TranslationRoute.official(key, model)
                : TranslationRoute.compatible(provider.address(prefs), key, model);
    }

    static boolean reusedKey(SharedPreferences prefs, TextProvider provider, String key)
            throws java.io.IOException, java.security.GeneralSecurityException {
        for (TextProvider other : TextProvider.values()) {
            if (other != provider && key.equals(other.credentials(prefs).read())) return true;
        }
        return false;
    }

    static void remove(SharedPreferences prefs, TextProvider provider) throws java.io.IOException {
        SharedPreferences.Editor changes = prefs.edit().remove("confirmed");
        if (provider == TextProvider.CUSTOM) changes.remove(URL);
        if (provider != TextProvider.BAILIAN) {
            if (provider == provider(prefs)) changes.putString(PROVIDER, TextProvider.BAILIAN.id).remove(CUSTOM);
            changes.remove(provider.modelKey());
        }
        provider.credentials(prefs).clear(changes);
    }

    static LanguagePlan plan(SharedPreferences prefs, boolean voice) {
        LanguagePlan fallback = LanguagePlan.legacy(ConversationLanguage.fromCode(prefs.getString("partner", "en")));
        String key = voice ? "voice_" : "text_";
        return LanguagePlan.restore(prefs.getString(key + "source", ""), prefs.getString(key + "target", ""),
                prefs.getBoolean(key + "pair", true), fallback, voice);
    }

    static void savePlan(SharedPreferences prefs, boolean voice, LanguagePlan plan) {
        String key = voice ? "voice_" : "text_";
        prefs.edit().putString(key + "source", plan.first().code).putString(key + "target", plan.second().code)
                .putBoolean(key + "pair", plan.bidirectional()).apply();
    }
    static String model(SharedPreferences prefs) {
        return prefs.getBoolean("plus", false) ? "qwen-mt-plus" : "qwen-mt-flash";
    }

    static TechnicalGlossary glossary(SharedPreferences prefs) {
        return TechnicalGlossary.load(prefs.getString("domain", ""), prefs.getString("terms", ""));
    }
}

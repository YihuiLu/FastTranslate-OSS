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

    static final String CUSTOM = "use_compatible_text", URL = "compatible_url", MODEL = "compatible_model";

    static boolean custom(SharedPreferences prefs) { return prefs.getBoolean(CUSTOM, false); }

    static String textHost(SharedPreferences prefs) {
        if (!custom(prefs)) return "百炼";
        try { return TranslationRoute.compatibleUrl(prefs.getString(URL, "")).host(); }
        catch (IllegalArgumentException e) { return "兼容接口待配置"; }
    }

    static TranslationRoute route(SharedPreferences prefs) throws java.io.IOException, java.security.GeneralSecurityException {
        if (!custom(prefs)) return TranslationRoute.official(new CredentialStore(prefs).read(), model(prefs));
        String url = TranslationRoute.compatibleUrl(prefs.getString(URL, "")).toString();
        return TranslationRoute.compatible(url, new CredentialStore(prefs, url).read(), prefs.getString(MODEL, ""));
    }

    static ConversationLanguage partner(SharedPreferences prefs) {
        ConversationLanguage language = ConversationLanguage.fromCode(prefs.getString("partner", "en"));
        return language == null || language == ConversationLanguage.CHINESE ? ConversationLanguage.ENGLISH : language;
    }
    static String model(SharedPreferences prefs) {
        return prefs.getBoolean("plus", false) ? "qwen-mt-plus" : "qwen-mt-flash";
    }

    static TechnicalGlossary glossary(SharedPreferences prefs) {
        return TechnicalGlossary.load(prefs.getString("domain", ""), prefs.getString("terms", ""));
    }
}

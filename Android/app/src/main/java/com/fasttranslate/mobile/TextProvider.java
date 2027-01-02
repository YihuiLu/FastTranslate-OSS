package com.fasttranslate.mobile;

import android.content.SharedPreferences;

enum TextProvider {
    BAILIAN("bailian", "阿里云百炼", "", "qwen-mt-flash",
            "https://help.aliyun.com/zh/model-studio/get-api-key"),
    DEEPSEEK("deepseek", "DeepSeek", "https://api.deepseek.com/chat/completions", "deepseek-flash",
            "https://api-docs.deepseek.com/zh-cn/"),
    SILICONFLOW("siliconflow", "硅基流动", "https://api.siliconflow.cn/v1/chat/completions", "deepseek-ai/DeepSeek-V4-Flash",
            "https://docs.siliconflow.cn/cn/userguide/quickstart"),
    CUSTOM("compatible", "自定义接口", "", "", "");

    final String id, title, endpoint, defaultModel, guide;

    TextProvider(String id, String title, String endpoint, String defaultModel, String guide) {
        this.id = id;
        this.title = title;
        this.endpoint = endpoint;
        this.defaultModel = defaultModel;
        this.guide = guide;
    }

    static TextProvider fromPreferences(String id, boolean legacyCustom) {
        if (id.isEmpty()) return legacyCustom ? CUSTOM : BAILIAN;
        for (TextProvider provider : values()) if (provider.id.equals(id)) return provider;
        throw new IllegalArgumentException("请重新选择翻译服务");
    }

    String address(SharedPreferences prefs) {
        return this == CUSTOM ? prefs.getString(Prefs.URL, "") : endpoint;
    }

    String modelKey() { return id + "_model"; }

    String model(SharedPreferences prefs) {
        return this == BAILIAN ? Prefs.model(prefs) : prefs.getString(modelKey(), defaultModel);
    }

    CredentialStore credentials(SharedPreferences prefs) {
        if (this == BAILIAN) return new CredentialStore(prefs);
        if (this == CUSTOM) return new CredentialStore(prefs, address(prefs));
        return CredentialStore.preset(prefs, this);
    }
}

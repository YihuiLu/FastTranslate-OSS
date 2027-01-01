package com.fasttranslate.mobile;

import java.net.URI;
import okhttp3.HttpUrl;
import okhttp3.Request;
import okhttp3.RequestBody;

final class TranslationRoute {
    final HttpUrl endpoint;
    final String model;
    final boolean compatible;
    private final String token;

    private TranslationRoute(HttpUrl endpoint, String token, String model, boolean compatible) {
        this.endpoint = endpoint;
        this.token = token;
        this.model = model;
        this.compatible = compatible;
    }

    static TranslationRoute official(String token, String model) {
        if (!Prefs.validKey(token)) throw new IllegalArgumentException("请填写有效的百炼密钥");
        return new TranslationRoute(QwenConnection.translationEndpoint(), token, model, false);
    }

    static HttpUrl compatibleUrl(String address) {
        try {
            URI uri = URI.create(address);
            if (uri.getHost() != null && "https".equalsIgnoreCase(uri.getScheme())
                    && uri.getRawUserInfo() == null && uri.getQuery() == null && uri.getFragment() == null
                    && uri.getRawPath().endsWith("/chat/completions") && uri.normalize().equals(uri)) {
                HttpUrl url = HttpUrl.get(address);
                if (url.encodedPath().equals(uri.getRawPath())) return url;
            }
        } catch (IllegalArgumentException ignored) { }
        throw new IllegalArgumentException("请填写完整 HTTPS 地址，路径以 /chat/completions 结尾，不能包含账号或参数");
    }

    static TranslationRoute compatible(String address, String token, String model) {
        HttpUrl url = compatibleUrl(address);
        if (!model.matches("[A-Za-z0-9._:/+-]{1,180}")) throw new IllegalArgumentException("请检查模型名称");
        if (!token.matches("[!-~]{1,2048}")) throw new IllegalArgumentException("请填写该地址的独立 API 密钥");
        return new TranslationRoute(url, token, model, true);
    }

    Request request(RequestBody body) {
        return new Request.Builder().url(endpoint).header("Authorization", "Bearer " + token).post(body).build();
    }

    String label() {
        return compatible ? model : "qwen-mt-plus".equals(model) ? "Qwen-MT Plus" : "Qwen-MT Flash";
    }
}

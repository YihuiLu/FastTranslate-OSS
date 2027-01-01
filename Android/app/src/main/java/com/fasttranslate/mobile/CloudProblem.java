package com.fasttranslate.mobile;

import org.json.JSONObject;
import java.util.Locale;

final class CloudProblem {
    static final String OVERDUE = "百炼账户欠费，已停止云端请求。充值后可重试";
    static final String BUSY = "百炼限流，请稍后重试";
    static final String UNAVAILABLE = "百炼服务暂不可用，请稍后重试";

    static boolean temporary(int http, String message) {
        return BUSY.equals(message) || UNAVAILABLE.equals(message) || (http == 408 && !OVERDUE.equals(message));
    }

    static String describe(int http, String code) {
        String key = code.toLowerCase(Locale.ROOT);
        if (key.contains("arrearage") || key.contains("overdue") || key.contains("insufficientbalance") || key.equals("isv.out_of_service"))
            return OVERDUE;
        if (key.contains("ratequota")) return BUSY;
        if (key.contains("quota") || key.contains("freeallocation")) return "百炼额度不足，请检查模型配额或免费额度";
        if (http == 429 || key.contains("throttl") || key.contains("ratelimit")) return BUSY;
        if (http == 401 || http == 403 || key.contains("apikey") || key.contains("unauthor"))
            return "百炼鉴权失败，请检查密钥、工作空间和模型权限";
        if (http >= 500 || key.equals("internalerror") || key.equals("serviceunavailable")) return UNAVAILABLE;
        return "百炼请求失败" + (code.matches("[a-zA-Z0-9._-]{1,80}") ? " · " + code : http > 0 ? " · HTTP " + http : "");
    }

    static String from(int http, JSONObject error) {
        if (error == null) return describe(http, "");
        String message = error.optString("message").toLowerCase(Locale.ROOT);
        if (message.contains("account is in good standing") || message.contains("insufficient balance")
                || message.contains("欠费") || message.contains("arrearage")) return OVERDUE;
        return describe(http, error.optString("code", error.optString("type")));
    }

    static String compatible(int status) {
        if (status >= 300 && status < 400) return "已阻止重定向，请填写最终的接口地址";
        return switch (status) {
            case 401, 403 -> "兼容接口鉴权失败，请检查独立密钥和模型权限";
            case 404 -> "请检查兼容接口路径和模型名称";
            case 429 -> "兼容接口限流，请稍后重试";
            default -> "兼容接口请求失败 · HTTP " + status;
        };
    }

    static String from(okhttp3.Response response) {
        String code = "";
        try {
            JSONObject body = new JSONObject(response.peekBody(8192).string());
            JSONObject nested = body.optJSONObject("error");
            return from(response.code(), nested == null ? body : nested);
        } catch (Exception ignored) { }
        return describe(response.code(), code);
    }
}

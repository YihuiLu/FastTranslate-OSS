using System;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace FastTranslate.Windows;

internal static class BailianChat
{
    private const string Endpoint = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions";
    internal static readonly HttpClient Client = new(new SocketsHttpHandler
    {
        AllowAutoRedirect = false, UseCookies = false, PooledConnectionLifetime = TimeSpan.FromMinutes(5)
    })
    {
        Timeout = TimeSpan.FromSeconds(20), MaxResponseContentBufferSize = 256 * 1024
    };

    internal static string ValidateKey(string key)
    {
        key = key.Trim();
        if (!Regex.IsMatch(key, @"\A(?:sk|st)-[A-Za-z0-9._~+/=\-]{1,2048}\z"))
            throw new TranslationException("请检查百炼 API Key 格式。");
        return key;
    }

    internal static async Task<string> CompleteAsync(HttpClient client, string apiKey, object payload,
        CancellationToken cancellationToken, CompatibleProfile? profile = null)
    {
        cancellationToken.ThrowIfCancellationRequested();
        using var request = new HttpRequestMessage(HttpMethod.Post, profile?.Endpoint.AbsoluteUri ?? Endpoint);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", profile?.Key ?? ValidateKey(apiKey));
        string body = JsonSerializer.Serialize(payload);
        if (profile != null && (profile.Endpoint.AbsoluteUri == CompatibleProfile.DeepSeek ||
            (profile.Endpoint.AbsoluteUri == CompatibleProfile.SiliconFlow && profile.Model == CompatibleProfile.SiliconFlowModel)))
        {
            var fields = JsonNode.Parse(body)!.AsObject();
            if (profile.Endpoint.AbsoluteUri == CompatibleProfile.DeepSeek)
                fields["thinking"] = new JsonObject { ["type"] = "disabled" };
            else fields["enable_thinking"] = false;
            body = fields.ToJsonString();
        }
        request.Content = new StringContent(body, Encoding.UTF8, "application/json");

        try
        {
            using var response = await client.SendAsync(request, cancellationToken).ConfigureAwait(false);
            cancellationToken.ThrowIfCancellationRequested();
            if (!response.IsSuccessStatusCode) throw Failure((int)response.StatusCode);
            var data = await response.Content.ReadAsByteArrayAsync(cancellationToken).ConfigureAwait(false);
            using var document = JsonDocument.Parse(data);
            if (!Property(document.RootElement, "choices", JsonValueKind.Array, out var choices)
                || choices.GetArrayLength() != 1
                || !Property(choices[0], "finish_reason", JsonValueKind.String, out var reason) || reason.GetString() != "stop"
                || !Property(choices[0], "message", JsonValueKind.Object, out var message)
                || !Property(message, "content", JsonValueKind.String, out var content)
                || string.IsNullOrWhiteSpace(content.GetString()))
                throw new TranslationException("服务未返回完整内容，请缩短原文后重试。");
            cancellationToken.ThrowIfCancellationRequested();
            string output = content.GetString()!;
            if (output.Contains('\0')) throw new TranslationException("返回内容含有无法显示的字符，请重试。");
            return output;
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            throw new TranslationException("翻译服务请求超时，请检查网络后重试。");
        }
        catch (HttpRequestException)
        {
            throw new TranslationException("无法连接翻译服务，请检查网络后重试。");
        }
        catch (Exception error) when (error is JsonException or InvalidOperationException)
        {
            throw new TranslationException("翻译服务响应格式异常，请稍后重试。");
        }
    }

    private static bool Property(JsonElement obj, string name, JsonValueKind kind, out JsonElement value)
    {
        value = default;
        return obj.ValueKind == JsonValueKind.Object && obj.TryGetProperty(name, out value) && value.ValueKind == kind;
    }

    // Never display a response body. A failed request may echo private input.
    // 错误响应可能回显私人输入，界面只展示固定提示。
    private static TranslationException Failure(int code) => new(code switch
    {
        >= 300 and < 400 => "翻译服务地址发生重定向，已停止请求。",
        400 => "请检查原文长度与模型配置。",
        401 => "服务密钥无效或已过期，请重新保存。",
        402 => "服务账户余额不足，请检查账单。",
        403 => "当前密钥没有模型权限，请检查地域和授权。",
        404 => "模型或接口不可用，请尝试其他模型。",
        429 => "请求过于频繁或可用额度不足，请稍后重试。",
        _ => $"服务暂时不可用（HTTP {code}），请稍后重试。"
    });
}

using System;
using System.Linq;
using System.Text.RegularExpressions;

namespace FastTranslate.Windows;

// Bind the model and token to the exact URL. A profile is never shared with speech recognition.
// 模型和密钥绑定到完整地址，语音识别从不复用兼容接口配置。
public sealed class CompatibleProfile
{
    public const string DeepSeek = "https://api.deepseek.com/chat/completions";
    public const string SiliconFlow = "https://api.siliconflow.cn/v1/chat/completions";
    public const string DeepSeekModel = "deepseek-flash";
    public const string SiliconFlowModel = "deepseek-ai/DeepSeek-V4-Flash";
    public Uri Endpoint { get; }
    public string Model { get; }
    public string Key { get; }
    public string Authority => Endpoint.GetComponents(UriComponents.HostAndPort, UriFormat.UriEscaped);

    public static Uri ValidateEndpoint(string value)
    {
        value = value.Trim();
        if (value.Length > 1024 || value.Any(char.IsWhiteSpace) || value.Any(char.IsControl)
            || value.IndexOfAny(['?', '#', '@', '\\']) >= 0
            || !Uri.TryCreate(value, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps
            || !uri.IsWellFormedOriginalString() || uri.UserInfo.Length != 0
            || string.IsNullOrEmpty(uri.Host) || uri.Port < 1
            || !uri.AbsolutePath.EndsWith("/chat/completions", StringComparison.Ordinal))
            throw new TranslationException("请输入以 /chat/completions 结尾的完整 HTTPS 地址，不能包含账号、参数或片段。");
        return uri;
    }

    public CompatibleProfile(string endpoint, string model, string key)
    {
        Endpoint = ValidateEndpoint(endpoint);
        Model = model.Trim();
        Key = key.Trim();
        if (!Regex.IsMatch(Model, @"\A[A-Za-z0-9][A-Za-z0-9._:/\-]{0,199}\z"))
            throw new TranslationException("请检查模型名称，支持英文、数字、点、下划线、冒号、短横线和斜杠。");
        if (!Regex.IsMatch(Key, @"\A[A-Za-z0-9._~+/=\-]{1,2048}\z"))
            throw new TranslationException("请检查此地址专用的 API Key。");
    }
}

public readonly record struct UsageEstimate(decimal Speech, decimal Translation)
{
    public decimal Total => decimal.Round(Speech + Translation, 2, MidpointRounding.AwayFromZero);

    public static UsageEstimate Beijing(int minutes, int input, int output, TranslationModel model, bool localRecognition = false)
    {
        if (minutes is < 1 or > 240) throw new ArgumentOutOfRangeException(nameof(minutes));
        if (input is < 0 or > 100_000_000) throw new ArgumentOutOfRangeException(nameof(input));
        if (output is < 0 or > 100_000_000) throw new ArgumentOutOfRangeException(nameof(output));
        var rates = model switch
        {
            TranslationModel.Flash => (Input: 0.70m, Output: 1.95m),
            TranslationModel.Plus => (Input: 1.80m, Output: 5.40m),
            _ => throw new ArgumentOutOfRangeException(nameof(model))
        };
        return new UsageEstimate(localRecognition ? 0m : minutes * 60 * 0.00033m, (input * rates.Input + output * rates.Output) / 1_000_000m);
    }
}

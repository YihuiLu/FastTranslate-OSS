using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using FastTranslate.Windows;

internal static class TranslationChecks
{
    private static JsonDocument Corpus()
    {
        foreach (var start in new[] { Environment.CurrentDirectory, AppContext.BaseDirectory })
            for (DirectoryInfo? folder = new(start); folder != null; folder = folder.Parent)
            {
                string path = Path.Combine(folder.FullName, "Quality", "v1", "cases.json");
                if (File.Exists(path)) return JsonDocument.Parse(File.ReadAllBytes(path));
            }
        throw new FileNotFoundException("Missing shared corpus Quality/v1/cases.json.");
    }

    private static HttpResponseMessage Reply(string text, string? finish = "stop") => new(HttpStatusCode.OK)
    {
        Content = new StringContent(JsonSerializer.Serialize(new
        {
            choices = new[] { new { finish_reason = finish, message = new { content = text } } }
        }))
    };

    internal static async Task RunAsync()
    {
        int passed = 0;
        void Check(bool ok, string name)
        {
            if (!ok) throw new InvalidOperationException(name);
            Console.WriteLine("PASS " + name);
            passed++;
        }

        var mock = new Mock();
        using var client = new HttpClient(mock);
        Task<string> Translate(string text, string key = "sk-test", CancellationToken ct = default) =>
            TranslationService.TranslateAsync(client, text, key, TranslationModel.Flash, TranslationDirection.Auto, ct);
        async Task Reject(Task<string> task, string name)
        {
            try { await task; throw new InvalidOperationException("Accepted " + name); }
            catch (TranslationException error)
            {
                Check(!error.Message.Contains("sk-test") && !error.Message.Contains("sensitive"), name);
            }
        }

        using var corpus = Corpus();
        int directions = 0, local = 0;
        foreach (var row in corpus.RootElement.GetProperty("text").EnumerateArray())
        {
            string source = row.GetProperty("source").GetString()!;
            var target = row.GetProperty("target").GetString() == "en"
                ? TranslationDirection.ToEnglish : TranslationDirection.ToChinese;
            if (TranslationService.ResolveDirection(source) != target || !TranslationService.NeedsNetwork(source))
                throw new InvalidOperationException("Direction mismatch " + row.GetProperty("id").GetString());
            directions++;
        }
        Check(directions >= 216, $"{directions} shared translation directions");
        foreach (var row in corpus.RootElement.GetProperty("local").EnumerateArray())
        {
            var text = row.GetString()!;
            if (TranslationService.NeedsNetwork(text) || await Translate(text, "") != text)
                throw new InvalidOperationException("Local emoji changed");
            local++;
        }
        Check(local >= 10 && mock.Calls == 0, $"{local} local emoji examples without credentials or network");
        Check(TranslationService.NeedsNetwork("[报价]"), "ordinary bracketed words are translatable");
        await Reject(Translate("text", "sk-test\r\nX-Injected: 42"), "invalid key");
        await Reject(Translate(new string('x', Selection.MaximumLength + 1)), "oversized input");
        await Reject(Translate("  "), "empty input");
        try { await Translate("text", ct: new CancellationToken(true)); throw new InvalidOperationException("Not cancelled"); }
        catch (OperationCanceledException) { Check(mock.Calls == 0, "no request after invalid input or cancellation"); }

        mock.Respond = async request =>
        {
            Check(request.Method == HttpMethod.Post &&
                  request.RequestUri?.AbsoluteUri == "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
                  && request.Headers.Authorization?.ToString() == "Bearer sk-test", "fixed endpoint and authorization");
            using var data = JsonDocument.Parse(await request.Content!.ReadAsStringAsync());
            var root = data.RootElement;
            var options = root.GetProperty("translation_options");
            Check(root.GetProperty("model").GetString() == "qwen-mt-flash" && !root.GetProperty("stream").GetBoolean()
                  && options.GetProperty("target_lang").GetString() == "English", "Flash and auto direction");
            string? input = root.GetProperty("messages")[0].GetProperty("content").GetString();
            Check(input == "API 已连接\n⟦E1⟧\n请确认" &&
                  options.GetProperty("terms")[0].GetProperty("target").GetString() == "⟦E1⟧",
                  "emoji kept local and boundary protected");
            return Reply("The API is connected.\n⟦E1⟧\nPlease confirm.😂");
        };
        Check(await Translate("  👩‍🔧API 已连接 [微笑]👍🏽 请确认[OK] ") ==
              "  👩‍🔧The API is connected. [微笑]👍🏽 Please confirm.[OK] ", "restore exact emoji, order and spacing");

        mock.Respond = async request =>
        {
            using var data = JsonDocument.Parse(await request.Content!.ReadAsStringAsync());
            var root = data.RootElement;
            Check(root.GetProperty("model").GetString() == "qwen-mt-plus"
                  && root.GetProperty("translation_options").GetProperty("target_lang").GetString() == "Chinese",
                  "Plus and explicit direction");
            return Reply("准备好了");
        };
        Check(await TranslationService.TranslateAsync(client, "Ready", "sk-test", TranslationModel.Plus,
              TranslationDirection.ToChinese, default) == "准备好了", "complete result");

        foreach (var finish in new string?[] { "length", null, "content_filter" })
        {
            mock.Respond = _ => Task.FromResult(Reply("sensitive", finish));
            await Reject(Translate("Ready"), "reject incomplete result " + (finish ?? "null"));
        }
        mock.Respond = _ => Task.FromResult(Reply(" "));
        await Reject(Translate("Ready"), "empty response");
        mock.Respond = _ => Task.FromResult(Reply("partial\0sensitive"));
        await Reject(Translate("Ready"), "NUL would truncate displayed text");
        mock.Respond = _ => Task.FromResult(Reply("missing boundaries"));
        await Reject(Translate("Ready[微笑]now"), "reject missing emoji boundary");
        mock.Respond = _ => Task.FromResult(Reply("A⟦E2⟧B⟦E1⟧C"));
        await Reject(Translate("Ready[微笑]now[抱拳]please"), "reject reordered emoji boundaries");
        foreach (int status in new[] { 302, 401, 402, 403, 429, 500 })
        {
            mock.Respond = _ => Task.FromResult(new HttpResponseMessage((HttpStatusCode)status)
            {
                Content = new StringContent("sensitive sk-test")
            });
            await Reject(Translate("Ready"), "sanitized HTTP " + status);
        }
        mock.Respond = _ => throw new HttpRequestException("sensitive sk-test");
        await Reject(Translate("Ready"), "sanitized network failure");
        Console.WriteLine($"{passed} translation checks passed.");

        passed = 0;
        int before = mock.Calls;
        Task<string> Run(TextAction action, string text = "sensitive", string key = "sk-test", CancellationToken ct = default) =>
            AssistantService.RunAsync(client, action, text, key, ct);
        foreach (var action in new[] { TextAction.Translate, TextAction.Copy, TextAction.Speak, (TextAction)666 })
            await Reject(Run(action), "do not send " + action + " to assistant");
        await Reject(Run(TextAction.Summarize, " "), "assistant blank source");
        await Reject(Run(TextAction.Explain, new string('x', Selection.MaximumLength + 1)), "assistant oversized source");
        await Reject(Run(TextAction.Summarize, key: "invalid"), "assistant invalid key");
        try { await Run(TextAction.Explain, ct: new CancellationToken(true)); throw new InvalidOperationException("Not cancelled"); }
        catch (OperationCanceledException) { Check(mock.Calls == before, "no assistant request after rejection or cancellation"); }

        foreach (var action in new[] { TextAction.Summarize, TextAction.Explain })
        {
            string source = action == TextAction.Summarize ? "Original text only 18 [微笑]" : "What is a backup?";
            mock.Respond = async request =>
            {
                using var data = JsonDocument.Parse(await request.Content!.ReadAsStringAsync());
                var root = data.RootElement;
                var messages = root.GetProperty("messages");
                Check(request.Method == HttpMethod.Post &&
                      request.RequestUri?.AbsoluteUri == "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions" &&
                      request.Headers.Authorization?.ToString() == "Bearer sk-test" && !root.GetRawText().Contains("sk-test"),
                      action + " fixed endpoint and header-only credential");
                Check(root.GetProperty("model").GetString() == "qwen-plus" &&
                      !root.GetProperty("enable_thinking").GetBoolean() && !root.GetProperty("stream").GetBoolean() &&
                      !root.TryGetProperty("translation_options", out _), action + " non-thinking chat model");
                string prompt = messages[0].GetProperty("content").GetString()!;
                Check(messages.GetArrayLength() == 2 && messages[0].GetProperty("role").GetString() == "system" &&
                      prompt.Contains("简体中文") && prompt.Contains(action == TextAction.Summarize ? "总结" : "解释") &&
                      messages[1].GetProperty("role").GetString() == "user" &&
                      messages[1].GetProperty("content").GetString() == source, action + " isolated prompt and original text");
                return Reply(" 简短结果。 ");
            };
            Check(await Run(action, source) == "简短结果。", action + " Chinese answer");
        }

        foreach (string? finish in new string?[] { "length", "content_filter", null })
        {
            mock.Respond = _ => Task.FromResult(Reply("未完成 sensitive", finish));
            await Reject(Run(TextAction.Summarize), "assistant incomplete " + (finish ?? "null"));
        }
        mock.Respond = _ => Task.FromResult(Reply("sensitive"));
        await Reject(Run(TextAction.Explain), "assistant non-Chinese reply");
        mock.Respond = _ => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            { Content = new StringContent("sensitive sk-test") });
        await Reject(Run(TextAction.Summarize), "assistant malformed JSON");
        mock.Respond = _ => Task.FromResult(new HttpResponseMessage(HttpStatusCode.TemporaryRedirect)
            { Content = new StringContent("sensitive sk-test") });
        await Reject(Run(TextAction.Explain), "assistant redirect");
        mock.Respond = _ => throw new HttpRequestException("sensitive sk-test");
        await Reject(Run(TextAction.Summarize), "assistant sanitized network failure");
        using var cancelled = new CancellationTokenSource();
        mock.Respond = _ =>
        {
            cancelled.Cancel();
            return Task.FromResult(Reply("迟到的结果。"));
        };
        try { await Run(TextAction.Summarize, ct: cancelled.Token); throw new InvalidOperationException("Late result accepted"); }
        catch (OperationCanceledException) { Check(cancelled.IsCancellationRequested, "assistant ignores late result"); }
        Console.WriteLine($"{passed} assistant checks passed.");
        passed = 0;
        var hybrid = UsageEstimate.Beijing(60, 12000, 12000, TranslationModel.Flash, localRecognition: true);
        Check(hybrid.Speech == 0m && hybrid.Translation == 0.0318m && hybrid.Total == 0.03m, "hybrid excludes speech only");
        var flash = UsageEstimate.Beijing(60, 12000, 12000, TranslationModel.Flash);
        Check(flash is { Speech: 1.188m, Translation: 0.0318m, Total: 1.22m }, "Beijing Flash 60 minute estimate");
        Check(UsageEstimate.Beijing(60, 12000, 12000, TranslationModel.Plus).Total == 1.27m,
            "Beijing Plus estimate");
        Check(UsageEstimate.Beijing(10, 0, 0, TranslationModel.Flash).Total == 0.20m,
            "speech only estimate");
        foreach (var invalid in new[] { (0, 0, 0), (241, 0, 0), (1, -1, 0), (1, 0, 100000001) })
        {
            try
            {
                UsageEstimate.Beijing(invalid.Item1, invalid.Item2, invalid.Item3, TranslationModel.Flash);
                throw new InvalidOperationException("Invalid cost accepted");
            }
            catch (ArgumentOutOfRangeException) { Check(true, "reject invalid cost inputs"); }
        }
        foreach (var url in new[] { "http://example.com/v1/chat/completions", "https://example.com/v1",
            "https://name@example.com/v1/chat/completions", "https://example.com/v1/chat/completions?key=sensitive",
            "https://example.com/v1/chat/completions#secret", "https://example.com/v1/chat/completions?redirect=evil" })
        {
            try
            {
                _ = new CompatibleProfile(url, "example", "token");
                throw new InvalidOperationException("Invalid compatible address");
            }
            catch (TranslationException error) { Check(!error.Message.Contains("sensitive"), "reject invalid endpoint"); }
        }
        foreach (var preset in new[]
        {
            new CompatibleProfile(CompatibleProfile.DeepSeek, CompatibleProfile.DeepSeekModel, "test-a"),
            new CompatibleProfile(CompatibleProfile.SiliconFlow, CompatibleProfile.SiliconFlowModel, "test-b")
        })
        {
            mock.Respond = async request =>
            {
                using var body = JsonDocument.Parse(await request.Content!.ReadAsStringAsync());
                var fields = body.RootElement;
                Check(request.RequestUri == preset.Endpoint && request.Headers.Authorization?.Parameter == preset.Key &&
                    fields.GetProperty("model").GetString() == preset.Model, "provider only sees its own key and model");
                Check(preset.Endpoint.AbsoluteUri == CompatibleProfile.DeepSeek
                    ? fields.GetProperty("thinking").GetProperty("type").GetString() == "disabled"
                    : !fields.GetProperty("enable_thinking").GetBoolean(), "preset disables reasoning");
                return Reply("好的");
            };
            await TranslationService.TranslateAsync(client, "Sure", "", TranslationModel.Flash, TranslationDirection.Auto, default, preset);
        }
        const string endpoint = "https://chat.example.com:8443/v1/chat/completions";
        var profile = new CompatibleProfile(endpoint, "org/example:1", "separate-test");
        mock.Respond = async request =>
        {
            Check(request.RequestUri?.AbsoluteUri == endpoint &&
                  request.Headers.Authorization?.ToString() == "Bearer separate-test", "dedicated compatible endpoint and credential");
            using var body = JsonDocument.Parse(await request.Content!.ReadAsStringAsync());
            var root = body.RootElement;
            Check(root.GetProperty("model").GetString() == profile.Model &&
                !root.GetRawText().Contains("sk-test") && !root.GetRawText().Contains("separate-test") &&
                !root.TryGetProperty("translation_options", out _) && !root.TryGetProperty("enable_thinking", out _),
                "compatible payload excludes credentials and vendor-specific arguments");
            return Reply("好的");
        };
        Check(await TranslationService.TranslateAsync(client, "Sure[微笑]", "sk-test",
            TranslationModel.Flash, TranslationDirection.Auto, default, profile) == "好的[微笑]", "custom translation and emoji");
        Check(await AssistantService.RunAsync(client, TextAction.Summarize, "Sure", "sk-test",
            default, profile) == "好的", "custom assistant");
        mock.Respond = _ => Task.FromResult(new HttpResponseMessage(HttpStatusCode.TemporaryRedirect));
        await Reject(TranslationService.TranslateAsync(client, "Hello", "", TranslationModel.Flash,
            TranslationDirection.Auto, default, profile), "custom redirect rejected");
        Console.WriteLine($"{passed} service and cost checks passed.");
    }

    private sealed class Mock : HttpMessageHandler
    {
        internal int Calls { get; private set; }
        internal Func<HttpRequestMessage, Task<HttpResponseMessage>> Respond { get; set; } =
            _ => throw new InvalidOperationException("Unexpected network access");

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            Calls++;
            return Respond(request);
        }
    }
}

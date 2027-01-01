using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using FastTranslate.Windows;

internal static class Program
{
    private static readonly (string Id, string Source, TranslationDirection Target)[] Samples =
    [
        ("zh-en", "电池电量为 42%。[微笑]", TranslationDirection.ToEnglish),
        ("en-zh", "The battery level is 42%. [微笑]", TranslationDirection.ToChinese)
    ];

    private static async Task<int> Main(string[] args)
    {
        try
        {
            return args switch
            {
                [] => Offline(),
                ["--import-stdin"] => Import(),
                ["--live-actions"] => await LiveActions(),
                ["--live"] or ["--live", "--model", "flash"] => await Live(TranslationModel.Flash),
                ["--live", "--model", "plus"] => await Live(TranslationModel.Plus),
                _ => Fail(2, "usage: ProviderChecks [--import-stdin | --live [--model flash|plus] | --live-actions]")
            };
        }
        catch (Exception)
        {
            // Never print arguments, exceptions, provider responses or credentials.
            // 禁止输出命令参数、异常内容、服务响应或密钥。
            return Fail(1, "check_failed");
        }
    }

    private static int Fail(int code, string reason)
    {
        Console.Error.WriteLine(reason);
        return code;
    }

    private static int Offline()
    {
        foreach (var sample in Samples)
        {
            if (!TranslationService.NeedsNetwork(sample.Source) ||
                TranslationService.ResolveDirection(sample.Source) != sample.Target)
                return Fail(1, "offline_direction_failed");
        }
        if (TranslationService.NeedsNetwork("[微笑] 👩‍💻")) return Fail(1, "offline_emoji_failed");
        if (!ActionMatches(TextAction.Summarize, "仓库收到18块电池，无需下单。") ||
             ActionMatches(TextAction.Summarize, "仓库收到18块电池，需要下单。") ||
             ActionMatches(TextAction.Summarize, "仓库收到118块电池，无需下单。") ||
            !ActionMatches(TextAction.Explain, "备份是为了在数据丢失时恢复数据。") ||
             ActionMatches(TextAction.Explain, "备份是另存一份。") ||
             ActionMatches(TextAction.Explain, "备份无法恢复丢失的数据。"))
            return Fail(1, "offline_action_validation_failed");
        Console.WriteLine("offline directions=2 emoji=pass action_validation=pass");
        return 0;
    }

    private static string? SavedKey()
    {
        if (!Path.IsPathFullyQualified(TranslationCredential.StoragePath)) return null;
        try { return TranslationCredential.Read(); }
        catch (TranslationException) { return null; }
    }

    // These are narrow smoke checks for the two fixed samples, not a semantic quality score.
    // 仅校验两条固定样例的关键信息，不据此评定语义准确率。
    private static bool ActionMatches(TextAction action, string result) => action switch
    {
        TextAction.Summarize => result.Contains("电池") &&
            Regex.IsMatch(result, @"(?<![0-9])18(?![0-9])|(?<![一二三四五六七八九百千])十八") &&
            Regex.IsMatch(result, @"(?:无需|无须|不用|不必|不需|不再需要|没有必要|没必要).{0,16}(?:购|订|下单|补货)"),
        TextAction.Explain => result.Contains("备份") && Regex.IsMatch(result, "恢复|还原|找回|复原") &&
            !Regex.IsMatch(result, "(?:无法|不能|不可|没法).{0,5}(?:恢复|还原|找回|复原)"),
        _ => false
    };

    private static async Task<int> LiveActions()
    {
        string? key = SavedKey();
        if (key == null) return Fail(3, "credential_unavailable");
        bool passed = true;
        foreach (var (action, text) in new[]
        {
            (TextAction.Summarize, "The warehouse received 18 batteries today. There is no need to place a new order."),
            (TextAction.Explain, "A backup is a separate copy of a file. It can restore data when the original is lost.")
        })
        {
            var clock = Stopwatch.StartNew();
            string result;
            try { result = await AssistantService.RunAsync(action, text, key, CancellationToken.None); }
            catch (Exception)
            {
                Console.Error.WriteLine($"model={AssistantService.Model} action={action} ms={clock.ElapsedMilliseconds} request_failed");
                return 4;
            }
            clock.Stop();
            bool matched = ActionMatches(action, result);
            passed &= matched;
            Console.WriteLine($"model={AssistantService.Model} action={action} ms={clock.ElapsedMilliseconds} keywords={matched}");
        }
        return passed ? 0 : 5;
    }

    private static async Task<int> Live(TranslationModel model)
    {
        string? key = SavedKey();
        if (key == null) return Fail(3, "credential_unavailable");

        string name = model == TranslationModel.Flash ? "qwen-mt-flash" : "qwen-mt-plus";
        bool passed = true;
        foreach (var sample in Samples)
        {
            var clock = Stopwatch.StartNew();
            string output;
            try
            {
                output = await TranslationService.TranslateAsync(sample.Source, key, model,
                    TranslationDirection.Auto, CancellationToken.None);
            }
            catch (Exception)
            {
                Console.Error.WriteLine($"model={name} sample={sample.Id} ms={clock.ElapsedMilliseconds} request_failed");
                return 4;
            }
            clock.Stop();

            // Report only fixed checks, never the generated text.
            // 只报告固定检查项，绝不打印服务生成的文字。
            const string suffix = "[微笑]";
            bool emoji = output.EndsWith(suffix, StringComparison.Ordinal);
            string body = emoji ? output[..^suffix.Length] : output;
            bool han = body.Any(c => c is >= '\u3400' and <= '\u9FFF');
            bool language = sample.Target == TranslationDirection.ToEnglish
                ? !han && body.Any(char.IsAsciiLetter) : han;
            bool number = string.Concat(body.Where(char.IsAsciiDigit)) == "42" &&
                (body.Contains('%') || body.Contains('％'));
            bool battery = sample.Target == TranslationDirection.ToEnglish
                ? body.Contains("battery", StringComparison.OrdinalIgnoreCase)
                : body.Contains("电量") || body.Contains("电池");
            passed &= emoji && language && number && battery;
            Console.WriteLine($"model={name} sample={sample.Id} ms={clock.ElapsedMilliseconds} " +
                $"target={language} percent={number} battery={battery} emoji={emoji}");
        }
        return passed ? 0 : 5;
    }

    [DllImport("kernel32.dll")]
    private static extern nint GetStdHandle(int handle);

    [DllImport("kernel32.dll")]
    private static extern uint GetFileType(nint handle);

    private static string? ReadPipe()
    {
        const int StdInput = -10;
        const uint Pipe = 3;
        if (!Console.IsInputRedirected || GetFileType(GetStdHandle(StdInput)) != Pipe) return null;

        // Accept one ASCII key and optional LF or CRLF. Require EOF before modifying anything.
        // 仅接受单个 ASCII 密钥及可选的 LF 或 CRLF，读取到管道末尾后才允许写入。
        byte[] data = new byte[3 + 2048 + 2 + 1];
        try
        {
            using var input = Console.OpenStandardInput();
            int count = 0;
            while (count < data.Length)
            {
                int n = input.Read(data, count, data.Length - count);
                if (n == 0) break;
                count += n;
            }
            if (count == data.Length) return null;
            if (count > 0 && data[count - 1] == '\n')
            {
                count--;
                if (count > 0 && data[count - 1] == '\r') count--;
            }
            for (int i = 0; i < count; i++)
                if (data[i] is < 0x21 or > 0x7E) return null;
            return TranslationService.ValidateKey(Encoding.ASCII.GetString(data, 0, count));
        }
        catch (TranslationException) { return null; }
        finally { CryptographicOperations.ZeroMemory(data); }
    }

    private static int Import()
    {
        string? key = ReadPipe();
        if (key == null) return Fail(2, "expected_one_key_via_pipe");
        if (!Path.IsPathFullyQualified(TranslationCredential.StoragePath)) return Fail(3, "user_profile_unavailable");
        if (!TranslationCredential.IsSaved)
        {
            // Validate a same-directory DPAPI file before publishing without replacement.
            // 先回读校验同目录下的 DPAPI 文件，原子发布时绝不覆盖已有记录。
            string target = TranslationCredential.StoragePath;
            string staged = target + ".import-" + Guid.NewGuid().ToString("N");
            var temporary = new CredentialFile(staged);
            try
            {
                temporary.Save(key);
                if (temporary.Read() != key) return Fail(3, "credential_verification_failed");
                try { File.Move(staged, target, overwrite: false); }
                catch (IOException) when (TranslationCredential.IsSaved) { }
            }
            finally { temporary.Remove(); }
        }
        return TranslationCredential.Read() == key ? 0 : Fail(3, "existing_credential_unchanged");
    }
}

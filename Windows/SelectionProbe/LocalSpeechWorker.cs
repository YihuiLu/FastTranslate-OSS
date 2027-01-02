using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.Intrinsics.X86;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using Whisper.net;
using Whisper.net.LibraryLoader;
using Whisper.net.Logger;

namespace FastTranslate.Windows;

// Isolate driver failures and unload all native/GPU memory at the end of the session.
// 隔离驱动故障，会话结束时释放所有原生内存和显存。
internal sealed class LocalSpeechWorker : IDisposable
{
    private readonly Process process;
    private static bool NeedsPortableCpu => !Avx2.IsSupported || !Fma.IsSupported;
    private const int MaxBytes = 32000 * 12;
    private const string InvalidModel = "模型缺失或校验失败，请重新下载或导入。";
    private const string Failed = "本地识别无法运行，请检查 x64 处理器、VC++ 运行库、显卡驱动或改用更小的模型。音频未上传。";
    internal string Backend { get; private set; } = "";

    private LocalSpeechWorker(string executable, LocalSpeechModel model, TranslationDirection direction, bool cpu)
    {
        var info = new ProcessStartInfo(executable)
        {
            UseShellExecute = false, RedirectStandardInput = true, RedirectStandardOutput = true,
            RedirectStandardError = true, CreateNoWindow = true,
            StandardOutputEncoding = new UTF8Encoding(false), StandardInputEncoding = new UTF8Encoding(false),
            WorkingDirectory = Path.GetDirectoryName(executable)!,
            ArgumentList = { "--local-speech-worker", cpu ? "cpu" : "vulkan", model.Location, direction.ToString() }
        };
        process = Process.Start(info) ?? throw new IOException();
        // Native diagnostics can be verbose. Never persist them or mix them into the protocol.
        // 原生库诊断可能较多，持续清空，既不落盘，也不混入通信协议。
        _ = process.StandardError.BaseStream.CopyToAsync(Stream.Null);
    }

    internal static async Task<LocalSpeechWorker> StartAsync(LocalSpeechModel model, TranslationDirection direction,
        bool cpu, CancellationToken token, string? executable = null)
    {
        if (!model.Installed) throw new TranslationException(InvalidModel);
        cpu |= NeedsPortableCpu;
        while (true)
        {
            token.ThrowIfCancellationRequested();
            LocalSpeechWorker? worker = null;
            try
            {
                worker = new(executable ?? Environment.ProcessPath!, model, direction, cpu);
                var ready = await worker.process.StandardOutput.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(75), token);
                if (ready == "invalid") throw new TranslationException(InvalidModel);
                if (ready != (cpu ? "CPU" : "Vulkan")) throw new IOException();
                worker.Backend = cpu ? "CPU" : "GPU · Vulkan";
                return worker;
            }
            catch (Exception error)
            {
                worker?.Dispose();
                token.ThrowIfCancellationRequested();
                if (error is TranslationException) throw;
                if (cpu) throw new TranslationException(Failed);
                cpu = true;
            }
        }
    }

    internal async Task<string> RecognizeAsync(ReadOnlyMemory<byte> pcm, CancellationToken token)
    {
        if (pcm.Length is 0 or > MaxBytes || pcm.Length % 2 != 0) throw new ArgumentException(nameof(pcm));
        try
        {
            var pipe = process.StandardInput.BaseStream;
            await pipe.WriteAsync(BitConverter.GetBytes(pcm.Length), token);
            await pipe.WriteAsync(pcm, token);
            await pipe.FlushAsync(token);
            var line = await process.StandardOutput.ReadLineAsync().WaitAsync(TimeSpan.FromSeconds(25), token);
            return JsonSerializer.Deserialize<string>(line ?? "") ?? "";
        }
        catch (Exception)
        {
            token.ThrowIfCancellationRequested();
            throw new TranslationException("本地识别中断，请切换到 CPU 或改用更小的模型。音频未上传。");
        }
    }

    public void Dispose()
    {
        try { if (!process.HasExited) process.Kill(); }
        catch (Exception error) when (error is InvalidOperationException or System.ComponentModel.Win32Exception) { }
        process.Dispose();
    }

    internal static string RuntimeRoot(RuntimeLibrary library)
    {
        string relative = library switch
        {
            RuntimeLibrary.Vulkan => @"runtimes\vulkan\win-x64",
            RuntimeLibrary.CpuNoAvx => @"runtimes\noavx\win-x64",
            _ => @"runtimes\win-x64"
        };
        string[] files = ["whisper.dll", "ggml-base-whisper.dll", "ggml-cpu-whisper.dll", "ggml-whisper.dll"];
        if (library == RuntimeLibrary.Vulkan) files = [.. files, "ggml-vulkan-whisper.dll"];
        return ((string?)AppContext.GetData("NATIVE_DLL_SEARCH_DIRECTORIES") ?? "")
            .Split(Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries)
            .Append(AppContext.BaseDirectory).First(dir => files.All(file => File.Exists(Path.Combine(dir, relative, file))));
    }

    // The child accepts only pinned, read-locked models and PCM from its parent. No provider or credential access.
    // 子进程只接收固定校验值且加读锁的模型和父进程的 PCM，不接触服务商及密钥。
    internal static async Task<int> RunAsync(string[] args)
    {
        try
        {
            if (args is not [_, "cpu" or "vulkan", var path, var target] ||
                !Enum.TryParse<TranslationDirection>(target, out var direction) ||
                !Console.IsInputRedirected || !Console.IsOutputRedirected) return 1;
            var model = LocalSpeechModel.Models.FirstOrDefault(m => m.FileName == Path.GetFileName(path));
            using var output = new StreamWriter(Console.OpenStandardOutput(), new UTF8Encoding(false)) { AutoFlush = true };
            using var file = File.OpenRead(path);
            if (model == null || !model.Matches(file)) { await output.WriteLineAsync("invalid"); return 2; }

            bool gpu = args[1] == "vulkan", usingGpu = false;
            var library = gpu ? RuntimeLibrary.Vulkan : NeedsPortableCpu ? RuntimeLibrary.CpuNoAvx : RuntimeLibrary.Cpu;
            RuntimeOptions.LibraryPath = Path.Combine(RuntimeRoot(library), "whisper.dll");
            RuntimeOptions.RuntimeLibraryOrder = [library];
            LogProvider.AddLogger((_, message) =>
            {
                if (message?.Contains("whisper_backend_init_gpu: using Vulkan", StringComparison.Ordinal) == true)
                    usingGpu = true;
            });
            using var factory = WhisperFactory.FromPath(path, new WhisperFactoryOptions { UseGpu = gpu, DelayInitialization = false });
            var builder = factory.CreateBuilder().WithNoContext().WithThreads(Math.Clamp(Environment.ProcessorCount / 2, 1, 6));
            builder = direction switch
            {
                TranslationDirection.ToChinese => builder.WithLanguage("en"),
                TranslationDirection.ToEnglish => builder.WithLanguage("zh"),
                _ => builder.WithLanguageDetection()
            };
            using var decoder = builder.Build();
            // Compile shaders before starting capture to avoid a queue spike on the first spoken sentence.
            // 开始收音前完成着色器编译，避免首次识别时音频队列积压。
            await foreach (var _ in decoder.ProcessAsync(new float[16000])) { }
            if (gpu && !usingGpu) return 3;
            await output.WriteLineAsync(gpu ? "Vulkan" : "CPU");
            using var input = Console.OpenStandardInput();
            var prefix = new byte[4];
            while (true)
            {
                await input.ReadExactlyAsync(prefix);
                int size = BitConverter.ToInt32(prefix);
                if (size is <= 0 or > MaxBytes || size % 2 != 0) return 4;
                var pcm = new byte[size];
                await input.ReadExactlyAsync(pcm);
                var samples = new float[Math.Max(16000, size / 2)];
                for (int i = 0; i < pcm.Length; i += 2) samples[i / 2] = BitConverter.ToInt16(pcm, i) / 32768f;
                var text = new StringBuilder();
                await foreach (var result in decoder.ProcessAsync(samples))
                    text.Append(result.Text);
                await output.WriteLineAsync(JsonSerializer.Serialize(text.ToString().Trim()));
            }
        }
        catch (EndOfStreamException) { return 0; }
        catch (Exception) { return 5; }
    }
}

using System;
using System.IO;
using System.Net.Http;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

namespace FastTranslate.Windows;

internal sealed record LocalSpeechModel(string Name, string FileName, long Bytes, string Sha256)
{
    private static readonly HttpClient Client = new() { Timeout = TimeSpan.FromSeconds(45) };
    internal static readonly LocalSpeechModel[] Models =
    [
        new("Base", "ggml-base.bin", 147951465, "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"),
        new("Small", "ggml-small.bin", 487601967, "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b"),
        new("Turbo Q5", "ggml-large-v3-turbo-q5_0.bin", 574041195, "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2")
    ];

    internal string Folder { get; init; } = Path.Combine(Environment.GetFolderPath(
        Environment.SpecialFolder.LocalApplicationData), "FastTranslate", "Models");
    internal string Location => Path.Combine(Folder, FileName);
    internal string Url => "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/" + FileName;
    internal bool Installed => File.Exists(Location);
    public override string ToString() => $"{Name}  ·  {Math.Ceiling(Bytes / 1048576d)} MiB";

    internal bool Matches(Stream stream) => stream.Length == Bytes &&
        Convert.ToHexStringLower(SHA256.HashData(stream)) == Sha256;

    internal async Task InstallAsync(string? source, IProgress<int> progress, CancellationToken token)
    {
        Directory.CreateDirectory(Folder);
        string part = Location + "." + Guid.NewGuid().ToString("N") + ".part";
        try
        {
            using var response = source == null
                ? await Client.GetAsync(Url, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false)
                : null;
            if (response != null && (response.RequestMessage?.RequestUri?.Scheme != Uri.UriSchemeHttps ||
                !response.IsSuccessStatusCode))
                throw new TranslationException("无法从 Hugging Face 下载，可改用本地导入。");
            using var input = response == null ? File.OpenRead(source!) :
                await response.Content.ReadAsStreamAsync(token).ConfigureAwait(false);
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var buffer = new byte[128 * 1024];
            await using (var output = new FileStream(part, FileMode.CreateNew, FileAccess.Write, FileShare.None,
                buffer.Length, FileOptions.Asynchronous | FileOptions.SequentialScan))
            {
                int last = -1;
                using var stalled = CancellationTokenSource.CreateLinkedTokenSource(token);
                while (true)
                {
                    stalled.CancelAfter(TimeSpan.FromSeconds(45));
                    int count = await input.ReadAsync(buffer, stalled.Token).ConfigureAwait(false);
                    if (count == 0) break;
                    if (output.Position + count > Bytes) throw InvalidModel();
                    hash.AppendData(buffer, 0, count);
                    await output.WriteAsync(buffer.AsMemory(0, count), token).ConfigureAwait(false);
                    int percent = (int)(output.Position * 100 / Bytes);
                    if (last != percent) progress.Report(last = percent);
                }
                if (output.Position != Bytes || Convert.ToHexStringLower(hash.GetHashAndReset()) != Sha256)
                    throw InvalidModel();
            }
            // Replace only a fully verified download, on the same volume. / 仅在完整校验后同盘替换原模型。
            token.ThrowIfCancellationRequested();
            input.Dispose();
            File.Move(part, Location, overwrite: true);
        }
        finally
        {
            try { File.Delete(part); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException) { }
        }
    }

    private TranslationException InvalidModel() => new($"文件校验失败，请重新获取 {FileName}。");
}

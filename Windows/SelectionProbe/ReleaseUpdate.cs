using System;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;

namespace FastTranslate.Windows;

internal sealed record ReleasePackage(string Version, string Tag, long Size, string Digest, string Notes = "")
{
    internal string Filename => $"FastTranslate-Setup-{Version}-x64.exe";
    internal Uri Source(bool mirror) => new((mirror ? "https://gitee.com/yifeilu/" : "https://github.com/YihuiLu/") +
        $"FastTranslate-OSS/releases/download/{Tag}/{Filename}");

    private const string PublicKey = "MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEA+VpKqlQ+1p1M4gRfNWmHrtBUBERsLaPoISY7j6R+3xluZ3OgOeOBkNYJNyYH9rQ6mP4b9robCs6ei6Ta1xE81CGBEy+i1qmrXjVMhl9v88MVb8AsX+1DqQuoI+47RProjE3BkIQnP4Zb2IzAJHrfJ6+fDX9iokFa5PAuRXCt4EdS9cS62jI7ejMyYWkYTP5X25cZTdYfBTSoT21SwkCRCUBZ8yTMtqJScRZ4cF0+Xm3662xZl7/IDMVOtfTABEK6DLHbBmGqr8TKq6JxomnLEvEfJt8VXGbR47OAavPbdC5OYgOGPBIKVPZh1i2G4LgxBA9aTRpToXJwvzVoqodZeshisqlTFMPKdSBSXi+obP2ZWAZ23D/2OOZFIx5Jp9aiCnnsEtQgbXe9bXriVUwHFZCcj45/jzQ8Ysu3/ZmCsZJZ9Jc2k5ei3mLpxw/4OB65/zcFJgrKaY3h/aGxnCC2ip9CbPX59kXIzFv9IuU9DSsJTSbEHcH/umO2VTIm7I65AgMBAAE=";
    private const string Part = @"(?:0|[1-9][0-9]{0,8})";
    private const string Numeric = @"\A" + Part + @"\." + Part + @"\." + Part + @"\z";
    internal const int FeedLimit = 65536;

    private static byte[] Base64(JsonElement value)
    {
        string input = value.GetString() ?? throw new InvalidDataException();
        var bytes = Convert.FromBase64String(input);
        if (Convert.ToBase64String(bytes) != input) throw new InvalidDataException();
        return bytes;
    }

    internal static ReleasePackage Verify(ReadOnlyMemory<byte> envelope)
    {
        if (envelope.Length > FeedLimit) throw new InvalidDataException();
        var options = new JsonDocumentOptions { MaxDepth = 8, AllowDuplicateProperties = false };
        using var outer = JsonDocument.Parse(envelope, options);
        var bytes = Base64(outer.RootElement.GetProperty("payload"));
        var signature = Base64(outer.RootElement.GetProperty("signature"));
        using var rsa = RSA.Create();
        rsa.ImportSubjectPublicKeyInfo(Convert.FromBase64String(PublicKey), out _);
        if (!rsa.VerifyData(bytes, signature, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1))
            throw new InvalidDataException();

        // Parse the exact bytes only after authentication. No remote URL or command is consumed.
        // 先验签，再解析同一份字节。忽略远端提供的地址或命令。
        using var payload = JsonDocument.Parse(bytes, options);
        var root = payload.RootElement;
        var package = root.GetProperty("packages").GetProperty("windows");
        return Validate(root.GetProperty("schema").GetInt32(), root.GetProperty("version").GetString(),
            root.GetProperty("tag").GetString(), package.GetProperty("size").GetInt64(), package.GetProperty("sha256").GetString(),
            root.TryGetProperty("notes", out var notes) ? notes.GetString() : null);
    }

    internal static ReleasePackage Validate(int schema, string? version, string? tag, long size, string? digest, string? notes = null)
    {
        if (schema != 1 || size is <= 0 or > 200 * 1024 * 1024 || version == null || tag == null || digest == null ||
            !Regex.IsMatch(version, Numeric) ||
            !Regex.IsMatch(tag, @"\Av" + Regex.Escape(version) + @"(?:-beta\.[1-9][0-9]{0,8})?\z") ||
            !Regex.IsMatch(digest, @"\A[0-9a-fA-F]{64}\z")) throw new InvalidDataException();
        if (notes != null && (notes.Length > 1600 || System.Linq.Enumerable.Count(notes.EnumerateRunes()) > 800 ||
            Regex.IsMatch(notes, @"[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u202A-\u202E\u2066-\u2069]")))
            throw new InvalidDataException();
        return new(version, tag, size, digest, notes?.Trim() ?? "");
    }

    // A stable build supersedes every beta sharing its numeric version.
    // 正式版比相同数字版本的全部测试版都新。
    internal static bool IsNewer(string candidate, string installed)
    {
        static (System.Version Number, int Beta)? Read(string value)
        {
            var match = Regex.Match(value, @"\Av?(" + Part + @"\." + Part + @"\." + Part +
                @")(?:-beta\.([1-9][0-9]{0,8}))?\z");
            return match.Success ? (System.Version.Parse(match.Groups[1].Value),
                match.Groups[2].Success ? int.Parse(match.Groups[2].Value) : int.MaxValue) : null;
        }
        return Read(candidate) is { } next && Read(installed) is { } current &&
            (next.Number > current.Number || (next.Number == current.Number && next.Beta > current.Beta));
    }

    internal bool NewerThan(string current) => IsNewer(Tag, current);
}

internal sealed record UpdateState(bool Enabled, DateTimeOffset? Attempted, DateOnly? Reported, string? Version,
    string? DismissedTag = null, DateTimeOffset? RemindAfter = null)
{
    internal bool Due(DateTimeOffset now) =>
        Enabled && (Attempted == null || now - Attempted >= TimeSpan.FromHours(24)) &&
        Reported != DateOnly.FromDateTime(now.LocalDateTime);

    internal bool Suppressed(string tag, DateTimeOffset now) =>
        DismissedTag == tag && (RemindAfter == null || now < RemindAfter);

    internal string EventFor(string current) => Version == null ? "first" : Version == current ? "active" : "upgrade";

    internal static UpdateState Load(string path)
    {
        try
        {
            if (!File.Exists(path)) return new(true, null, null, null);
            using var input = File.OpenRead(path);
            if (input.Length is > 0 and <= 1024 && JsonSerializer.Deserialize<UpdateState>(input) is { } state)
                return state;
        }
        catch (Exception e) when (e is JsonException or IOException or UnauthorizedAccessException) { }
        return new(false, null, null, null);
    }

    internal void Save(string path)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temp = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            using (var output = new FileStream(temp, FileMode.CreateNew, FileAccess.Write))
                JsonSerializer.Serialize(output, this);
            File.Move(temp, path, overwrite: true);
        }
        finally { File.Delete(temp); }
    }
}

internal sealed class UpdateService(string directory, HttpClient? testClient = null)
{
    private static readonly HttpClient Network = new(new SocketsHttpHandler
    {
        UseCookies = false, AllowAutoRedirect = false, ConnectTimeout = TimeSpan.FromSeconds(6),
        Credentials = null, ActivityHeadersPropagator = null
    }) { Timeout = Timeout.InfiniteTimeSpan };
    private const string Host = "https://translate.maker3dtech.com";
    private static string StatePath(string root) => Path.Combine(root, "updates.json");
    private readonly HttpClient client = testClient ?? Network;
    private readonly string root = directory;
    private UpdateState state = UpdateState.Load(StatePath(directory));
    internal bool Enabled => state.Enabled;
    internal bool Due => state.Due(DateTimeOffset.Now);
    private static string Current => typeof(Setup).Assembly.GetName().Version!.ToString(3);

    private void Persist(UpdateState value)
    {
        value.Save(StatePath(root));
        state = value;
    }

    // Separate login sessions can share the same profile. Reserve the daily slot before any network access.
    // 多个登录会话可能共用用户配置，请求前先独占写入当日检查时间。
    private FileStream LockState()
    {
        Directory.CreateDirectory(root);
        return new FileStream(Path.Combine(root, "updates.lock"), FileMode.OpenOrCreate, FileAccess.ReadWrite,
            FileShare.None, 1, FileOptions.DeleteOnClose);
    }

    internal void Enable(bool enabled)
    {
        using var guard = LockState();
        Persist(UpdateState.Load(StatePath(root)) with { Enabled = enabled });
    }

    internal void Dismiss(string tag, bool skip)
    {
        using var guard = LockState();
        var saved = UpdateState.Load(StatePath(root));
        var now = DateTimeOffset.Now;
        Persist(saved with
        {
            DismissedTag = tag, RemindAfter = skip ? null : now.AddHours(24),
            Attempted = skip ? saved.Attempted : now
        });
    }

    internal async Task<ReleasePackage?> CheckAsync(bool automatic, CancellationToken token)
    {
        var now = DateTimeOffset.Now;
        if (automatic)
        {
            using var guard = LockState();
            state = UpdateState.Load(StatePath(root));
            if (!state.Due(now)) return null;
            Persist(state with { Attempted = now });
        }
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(token);
        deadline.CancelAfter(TimeSpan.FromSeconds(9));
        using var response = await client.GetAsync(Host + "/updates/v1.json",
            HttpCompletionOption.ResponseHeadersRead, deadline.Token);
        if (response.StatusCode != HttpStatusCode.OK || response.Content.Headers.ContentLength > ReleasePackage.FeedLimit)
            throw new InvalidDataException();
        await response.Content.LoadIntoBufferAsync(ReleasePackage.FeedLimit, deadline.Token);
        var release = ReleasePackage.Verify(await response.Content.ReadAsByteArrayAsync(deadline.Token));
        if (automatic && state.Enabled && !token.IsCancellationRequested)
        {
            try
            {
                state = UpdateState.Load(StatePath(root));
                if (!state.Enabled) return null;
                deadline.CancelAfter(TimeSpan.FromSeconds(4));
                var message = JsonSerializer.SerializeToUtf8Bytes(
                    new { platform = "windows", @event = state.EventFor(Current), version = Current });
                using var request = new HttpRequestMessage(HttpMethod.Post, Host + "/api/v1/count")
                {
                    Content = new ByteArrayContent(message)
                };
                request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json");
                using var count = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, deadline.Token);
                if (count.StatusCode == HttpStatusCode.NoContent)
                {
                    using var guard = LockState();
                    Persist(UpdateState.Load(StatePath(root)) with { Reported = DateOnly.FromDateTime(now.LocalDateTime), Version = Current });
                }
            }
            catch (Exception) { /* Reporting is optional. / 汇总失败不影响更新。 */ }
        }
        if (automatic && (token.IsCancellationRequested || !state.Enabled || state.Suppressed(release.Tag, now))) return null;
        return release.NewerThan(Setup.UpdateTag) ? release : null;
    }

    private async Task<HttpResponseMessage> InstallerResponse(Uri address, CancellationToken token)
    {
        for (int step = 0; step < 5; step++)
        {
            if (address.Scheme != Uri.UriSchemeHttps || !address.IsDefaultPort || address.UserInfo != "" ||
                address.IdnHost is not ("github.com" or "release-assets.githubusercontent.com" or "objects.githubusercontent.com"
                    or "gitee.com" or "foruda.gitee.com")) throw new InvalidDataException();
            var response = await client.GetAsync(address, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false);
            if (response.StatusCode == HttpStatusCode.OK) return response;
            using (response)
            {
                if (response.StatusCode is not (HttpStatusCode.Moved or HttpStatusCode.Redirect or HttpStatusCode.SeeOther
                    or HttpStatusCode.TemporaryRedirect or HttpStatusCode.PermanentRedirect) ||
                    response.Headers.Location is not { } target) throw new HttpRequestException();
                address = new Uri(address, target);
            }
        }
        throw new InvalidDataException();
    }

    internal async Task<string> DownloadAsync(ReleasePackage package, IProgress<int> progress, CancellationToken token)
    {
        if (!package.NewerThan(Setup.UpdateTag)) throw new InvalidDataException();
        string folder = Path.Combine(root, "Updates", Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(folder);
        string target = Path.Combine(folder, package.Filename);
        string partial = target + ".part";
        foreach (bool mirror in new[] { false, true })
        {
            token.ThrowIfCancellationRequested();
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
            limit.CancelAfter(TimeSpan.FromSeconds(18));
            try
            {
                using var response = await InstallerResponse(package.Source(mirror), limit.Token).ConfigureAwait(false);
                limit.CancelAfter(TimeSpan.FromMinutes(4));
                if (response.Content.Headers.ContentLength is long size && size != package.Size) throw new InvalidDataException();
                using var source = await response.Content.ReadAsStreamAsync(limit.Token).ConfigureAwait(false);
                using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
                await using (var file = new FileStream(partial, FileMode.CreateNew, FileAccess.Write, FileShare.None, 65536, true))
                {
                    long total = 0;
                    int percent = -1;
                    var buffer = new byte[65536];
                    while (true)
                    {
                        int n = await source.ReadAsync(buffer, limit.Token).ConfigureAwait(false);
                        if (n == 0) break;
                        total += n;
                        if (total > package.Size) throw new InvalidDataException();
                        hash.AppendData(buffer, 0, n);
                        await file.WriteAsync(buffer.AsMemory(0, n), limit.Token).ConfigureAwait(false);
                        if (percent != total * 100 / package.Size) progress.Report(percent = (int)(total * 100 / package.Size));
                    }
                    if (total != package.Size ||
                        !CryptographicOperations.FixedTimeEquals(hash.GetHashAndReset(), Convert.FromHexString(package.Digest)))
                        throw new InvalidDataException();
                }
                limit.Token.ThrowIfCancellationRequested();
                // Preserve Windows' Internet zone prompt when the user later opens this unsigned installer.
                // 用户稍后打开未签名的安装器时，保留 Windows 对互联网来源的安全提示。
                File.WriteAllText(partial + ":Zone.Identifier", "[ZoneTransfer]\r\nZoneId=3\r\n");
                File.Move(partial, target);
                return target;
            }
            catch (Exception e) when (!mirror && !token.IsCancellationRequested &&
                e is HttpRequestException or OperationCanceledException or IOException or InvalidDataException) { }
            finally { File.Delete(partial); }
        }
        throw new InvalidDataException();
    }
}

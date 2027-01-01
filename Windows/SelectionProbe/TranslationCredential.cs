using System;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace FastTranslate.Windows;

internal static class TranslationCredential
{
    internal static readonly string StoragePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "FastTranslate", "Credentials", "bailian.dpapi");
    private static readonly CredentialFile Storage = new(StoragePath);

    internal static bool IsSaved => Storage.IsSaved;
    internal static string Read() => Storage.Read();
    internal static void Save(string key) => Storage.Save(key);
    internal static void Remove() => Storage.Remove();
}

internal sealed class CredentialFile(string path, Func<string, string>? validator = null)
{
    internal bool IsSaved => File.Exists(path);

    private static bool StorageError(Exception error) => error is IOException or UnauthorizedAccessException or CryptographicException;

    private string Validate(string input) => validator == null ? TranslationService.ValidateKey(input) : validator(input);

    private string ReadProtected(string file)
    {
        if (new FileInfo(file).Length is <= 0 or > 65536) throw new CryptographicException();
        byte[] secret = ProtectedData.Unprotect(File.ReadAllBytes(file), null, DataProtectionScope.CurrentUser);
        try { return Validate(Encoding.UTF8.GetString(secret)); }
        finally { CryptographicOperations.ZeroMemory(secret); }
    }

    internal string Read()
    {
        if (!IsSaved) throw new TranslationException(validator == null ? "请先保存百炼 API Key。" : "请先保存兼容接口配置。");
        try { return ReadProtected(path); }
        catch (Exception error) when (StorageError(error))
        {
            throw new TranslationException("当前 Windows 用户无法读取密钥，请重新保存。");
        }
    }

    internal void Save(string key)
    {
        key = Validate(key);
        string staged = path + "." + Guid.NewGuid().ToString("N");
        byte[] bytes = Encoding.UTF8.GetBytes(key);
        try
        {
            // Verify the encrypted file before replacing the previous key.
            // 确认新加密文件可以回读后才替换旧密钥。
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            var encrypted = ProtectedData.Protect(bytes, null, DataProtectionScope.CurrentUser);
            File.WriteAllBytes(staged, encrypted);
            if (ReadProtected(staged) != key) throw new CryptographicException();
            File.Move(staged, path, true);
        }
        catch (Exception error) when (StorageError(error))
        {
            throw new TranslationException("无法加密或保存密钥，请检查当前用户权限。");
        }
        finally
        {
            CryptographicOperations.ZeroMemory(bytes);
            try { File.Delete(staged); }
            catch (Exception error) when (StorageError(error)) { }
        }
    }

    internal void Remove()
    {
        try { File.Delete(path); }
        catch (DirectoryNotFoundException) { }
        catch (Exception error) when (StorageError(error))
        {
            throw new TranslationException("无法删除密钥，请检查当前用户权限。");
        }
    }
}

// Persist URL and key together. Editing settings.json cannot direct a saved credential elsewhere.
// 地址和密钥在同一密文中保存，修改普通偏好不能把密钥发送到其他地址。
internal sealed class CompatibleCredential(string path)
{
    private readonly CredentialFile file = new(path, value => { _ = Decode(value); return value; });
    internal bool IsSaved => file.IsSaved;

    private static CompatibleProfile Decode(string value)
    {
        try
        {
            var fields = JsonSerializer.Deserialize<string[]>(value);
            if (fields is [not null, not null, not null])
                return new CompatibleProfile(fields[0], fields[1], fields[2]);
        }
        catch (JsonException) { }
        throw new TranslationException("本机兼容接口信息损坏，请重新配置。");
    }

    internal CompatibleProfile Read() => Decode(file.Read());

    internal CompatibleProfile Prepare(string address, string model, string key)
    {
        var endpoint = CompatibleProfile.ValidateEndpoint(address);
        if (string.IsNullOrWhiteSpace(key))
        {
            if (!IsSaved) throw new TranslationException("请输入此接口的专用密钥。");
            var current = Read();
            if (!string.Equals(current.Endpoint.AbsoluteUri, endpoint.AbsoluteUri, StringComparison.Ordinal))
                throw new TranslationException("地址已变更，请输入新地址的专用密钥。");
            key = current.Key;
        }
        return new CompatibleProfile(endpoint.AbsoluteUri, model, key);
    }

    internal void Save(CompatibleProfile profile) => file.Save(JsonSerializer.Serialize(
        new[] { profile.Endpoint.AbsoluteUri, profile.Model, profile.Key }));
    internal void Remove() => file.Remove();
}

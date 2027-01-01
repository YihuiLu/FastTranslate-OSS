using System;
using System.IO;
using System.Security.Cryptography;
using System.Text.Json;

namespace FastTranslate.Windows;

internal sealed record Draft(DateTimeOffset Edited, string Text)
{
    internal bool ValidAt(DateTimeOffset now) => Edited <= now && now - Edited < TimeSpan.FromHours(24)
        && Text is { Length: > 0 and <= 65536 };
}

// Keep the opt-out separate so older builds can still parse their strict preferences.
// 单独保存关闭状态，旧版本回退时仍可按原有严格格式读取偏好。
internal sealed class DraftStore(string folder)
{
    private static readonly byte[] Purpose = "FastTranslate.ManualDraft.v1"u8.ToArray();
    internal string FilePath { get; } = Path.Combine(folder, "draft.dpapi");
    private readonly string disabled = Path.Combine(folder, "draft.disabled");
    private string Temporary => FilePath + ".tmp";
    internal bool Enabled => !File.Exists(disabled);

    internal static bool StorageError(Exception e) => e is IOException or UnauthorizedAccessException
        or System.Security.SecurityException or CryptographicException or JsonException or ArgumentException;

    internal void SetEnabled(bool enabled)
    {
        if (enabled && Enabled) return;
        if (enabled)
        {
            Clear();
            File.Delete(disabled);
        }
        else
        {
            Directory.CreateDirectory(folder);
            File.WriteAllBytes(disabled, []);
            Clear();
        }
    }

    internal void Clear()
    {
        try
        {
            File.Delete(FilePath);
            File.Delete(Temporary);
        }
        catch (DirectoryNotFoundException) { }
    }

    internal Draft? Restore(DateTimeOffset now)
    {
        if (!Enabled) { Clear(); return null; }
        // Promote an intact encrypted write left by a process interruption before the rename.
        // 进程在重命名前中断时，优先恢复完整的加密临时文件。
        foreach (var path in new[] { Temporary, FilePath })
        {
            if (!File.Exists(path)) continue;
            Draft? item = null;
            if (new FileInfo(path).Length is > 0 and <= 524288)
            {
                try
                {
                    var bytes = ProtectedData.Unprotect(File.ReadAllBytes(path), Purpose, DataProtectionScope.CurrentUser);
                    try { item = JsonSerializer.Deserialize<Draft>(bytes); }
                    finally { CryptographicOperations.ZeroMemory(bytes); }
                }
                catch (Exception e) when (e is JsonException or CryptographicException) { }
            }
            if (item != null && item.ValidAt(now))
            {
                if (path == Temporary) File.Move(path, FilePath, true);
                return item;
            }
            File.Delete(path);
        }
        return null;
    }

    internal void Save(Draft draft, DateTimeOffset now)
    {
        if (!Enabled || !draft.ValidAt(now)) { Clear(); return; }
        var plain = JsonSerializer.SerializeToUtf8Bytes(draft);
        byte[] bytes;
        try { bytes = ProtectedData.Protect(plain, Purpose, DataProtectionScope.CurrentUser); }
        finally { CryptographicOperations.ZeroMemory(plain); }
        Directory.CreateDirectory(folder);
        using (var stream = File.Open(Temporary, FileMode.Create, FileAccess.Write, FileShare.None))
        {
            stream.Write(bytes);
            stream.Flush(flushToDisk: true);
        }
        File.Move(Temporary, FilePath, overwrite: true);
    }
}

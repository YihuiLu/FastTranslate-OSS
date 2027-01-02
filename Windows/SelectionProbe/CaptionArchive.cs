using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace FastTranslate.Windows;

// Only finalized speech enters the archive. Live drafts and audio stay in the session.
// 记录仅接收已定稿的语句，临时识别结果和音频只在会话中使用。
internal sealed record CaptionLine(DateTimeOffset Time, string Original, string Translation, string? Languages = null);
internal sealed record CaptionRecord(Guid Id, DateTimeOffset Start, string Mode, CaptionLine[] Lines);

internal sealed class CaptionArchive(string? directory = null)
{
    private const int MaxBytes = 32 * 1024 * 1024;
    private string Folder
    {
        get
        {
            if (directory != null) return directory;
            string root = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            if (!Path.IsPathFullyQualified(root)) throw new IOException();
            return Path.Combine(root, "FastTranslate", "CaptionRecords");
        }
    }

    private static bool StorageError(Exception error) => error is IOException or UnauthorizedAccessException
        or CryptographicException or JsonException or ArgumentException or NotSupportedException or System.Security.SecurityException;

    private static bool Valid(CaptionRecord record) => record.Id != Guid.Empty && record.Start != default &&
        !string.IsNullOrWhiteSpace(record.Mode) && record.Lines is { Length: > 0 } &&
        record.Lines.All(line => line != null && line.Time != default &&
            !string.IsNullOrWhiteSpace(line.Original) && line.Translation != null);

    internal void Save(CaptionRecord record)
    {
        if (record.Lines.Length == 0) return;
        string? staged = null;
        try
        {
            if (!Valid(record)) throw new InvalidDataException();
            string folder = Folder;
            Directory.CreateDirectory(folder);
            string path = Path.Combine(folder, $"{record.Id:N}.dpapi");
            staged = path + $".{Guid.NewGuid():N}.tmp";
            // Bind the ciphertext to its session ID and write only encrypted bytes to disk.
            // 将密文与会话标识绑定，磁盘上的临时文件和正式文件都只含密文。
            byte[] json = JsonSerializer.SerializeToUtf8Bytes(record);
            byte[] encrypted;
            try { encrypted = ProtectedData.Protect(json, record.Id.ToByteArray(), DataProtectionScope.CurrentUser); }
            finally { CryptographicOperations.ZeroMemory(json); }
            if (encrypted.Length > MaxBytes) throw new TranslationException("单次字幕记录过大，请导出后再开始新会话。");
            using (var stream = new FileStream(staged, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                stream.Write(encrypted);
                stream.Flush(flushToDisk: true);
            }
            File.Move(staged, path, overwrite: true);
        }
        catch (Exception error) when (StorageError(error) || error is InvalidDataException)
        {
            throw new TranslationException("无法保存字幕记录，请检查本机磁盘空间和目录权限。");
        }
        finally
        {
            if (staged != null)
            {
                try { File.Delete(staged); }
                catch (Exception error) when (StorageError(error)) { }
            }
        }
    }

    internal CaptionRecord[] Load(Guid? exclude = null)
    {
        var records = new List<CaptionRecord>();
        try
        {
            foreach (var path in Directory.EnumerateFiles(Folder, "*.dpapi"))
            {
                if (!Guid.TryParseExact(Path.GetFileNameWithoutExtension(path), "N", out Guid id) || id == exclude) continue;
                try
                {
                    using var file = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);
                    if (file.Length is <= 0 or > MaxBytes) continue;
                    byte[] data = new byte[(int)file.Length];
                    file.ReadExactly(data);
                    byte[] json = ProtectedData.Unprotect(data, id.ToByteArray(), DataProtectionScope.CurrentUser);
                    try
                    {
                        var record = JsonSerializer.Deserialize<CaptionRecord>(json);
                        if (record != null && record.Id == id && Valid(record)) records.Add(record);
                    }
                    finally { CryptographicOperations.ZeroMemory(json); }
                }
                // One unreadable record must not hide the rest of the history.
                // 单条记录损坏时，仍可查看其余历史记录。
                catch (Exception error) when (StorageError(error)) { }
            }
        }
        catch (DirectoryNotFoundException) { return []; }
        catch (Exception error) when (StorageError(error))
        {
            throw new TranslationException("无法读取字幕记录，请检查本机目录权限。");
        }
        return records.OrderByDescending(record => record.Start).ToArray();
    }

    internal void Delete(Guid id)
    {
        try { File.Delete(Path.Combine(Folder, $"{id:N}.dpapi")); }
        catch (DirectoryNotFoundException) { }
        catch (Exception error) when (StorageError(error))
        {
            throw new TranslationException("无法删除字幕记录，请稍后重试。");
        }
    }

    internal static string Text(CaptionRecord record)
    {
        var text = new StringBuilder("# FastTranslate 会议记录").AppendLine().AppendLine()
            .AppendLine($"- 时间 {record.Start.ToLocalTime():yyyy-MM-dd HH:mm:ss}")
            .AppendLine($"- 场景 {record.Mode}").AppendLine($"- 发言 {record.Lines.Length} 条").AppendLine();
        foreach (var line in record.Lines)
        {
            text.Append($"### {line.Time.ToLocalTime():HH:mm:ss}");
            if (!string.IsNullOrEmpty(line.Languages)) text.Append(" · ").Append(line.Languages);
            text.AppendLine().AppendLine()
                .AppendLine(line.Original).AppendLine();
            if (!string.IsNullOrWhiteSpace(line.Translation) && line.Translation != line.Original)
                text.Append("> ").AppendLine(line.Translation.ReplaceLineEndings(Environment.NewLine + "> ")).AppendLine();
        }
        return text.ToString();
    }
}

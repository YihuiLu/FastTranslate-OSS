using System;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace FastTranslate.Windows;

// A whitelist of choices only. Never serialize text controls, selections, or credentials.
// 只持久化列出的选项，不序列化文本框、选区或凭据。
internal sealed record ResidentSettings
{
    [JsonRequired]
    public int Version { get; init; } = 1;
    public bool UseCompatible { get; init; }
    public int TextProvider { get; init; }
    public bool HideOriginal { get; init; }
    public int Model { get; init; }
    public int Domain { get; init; }
    public int Direction { get; init; }
    public string TextFrom { get; init; } = "";
    public string TextTo { get; init; } = "";
    public string CaptionFrom { get; init; } = "";
    public string CaptionTo { get; init; } = "";
    public int Theme { get; init; }
    public bool AutoTranslate { get; init; }
    public bool Drag { get; init; }
    public bool Hotkey { get; init; }
    public bool Clipboard { get; init; }
    public bool Highlight { get; init; }
    public bool LocalRecognition { get; init; }
    public bool TranscribeOnly { get; init; }
    public bool UseCpu { get; init; }
    public int SpeechModel { get; init; }
    public int CaptionModel { get; init; }
    public int CaptionDirection { get; init; }
    public int CaptionMode { get; init; }
    public int IdleMinutes { get; init; } = 10;
    public int SubtitleOpacity { get; init; } = 92;
    public int SubtitleSize { get; init; } = 22;
    public bool SaveMeetings { get; init; }
    public bool CaptionDrafts { get; init; }
    public bool CloseToTray { get; init; } = true;

    private static readonly JsonSerializerOptions Format = new()
    {
        UnmappedMemberHandling = JsonUnmappedMemberHandling.Disallow,
        AllowDuplicateProperties = false
    };

    private ResidentSettings Normalize() => Version != 1 ? new ResidentSettings() : this with
    {
        TextFrom = Language.FromCode(TextFrom)?.Code ?? "",
        TextTo = Language.FromCode(TextTo)?.Code ?? "",
        CaptionFrom = Language.FromCode(CaptionFrom) is { Voice: true } source ? source.Code : "",
        CaptionTo = Language.FromCode(CaptionTo)?.Code ?? "",
        TextProvider = UseCompatible ? (TextProvider is >= 1 and <= 3 ? TextProvider : 1) : 0,
        CaptionDirection = CaptionDirection is >= 0 and <= 2 ? CaptionDirection : 0,
        SpeechModel = SpeechModel is >= 0 and <= 2 ? SpeechModel : 0,
        CaptionModel = CaptionModel == 1 ? 1 : 0,
        CaptionMode = CaptionMode is >= 0 and <= 2 ? CaptionMode : 0,
        IdleMinutes = IdleMinutes is 0 or 1 or 5 or 10 or 15 or 30 ? IdleMinutes : 10,
        SubtitleOpacity = Math.Clamp(SubtitleOpacity, 25, 100),
        SubtitleSize = Math.Clamp(SubtitleSize, 16, 36),
        Domain = Domain is >= 0 and <= 3 ? Domain : 0,
        Model = Model is 0 or 1 ? Model : 0,
        Direction = Direction is >= 0 and <= 2 ? Direction : 0,
        Theme = Theme is >= 0 and <= 2 ? Theme : 0,
        AutoTranslate = Drag && AutoTranslate,
        Clipboard = Hotkey && Clipboard,
        Highlight = Drag && Highlight
    };

    private static bool Invalid(Exception error) => error is IOException or UnauthorizedAccessException
        or JsonException or NotSupportedException or ArgumentException or System.Security.SecurityException;

    internal static ResidentSettings Load(string path)
    {
        try
        {
            using var stream = File.OpenRead(path);
            if (stream.Length is 0 or > 4096) return new();
            return JsonSerializer.Deserialize<ResidentSettings>(stream, Format)?.Normalize() ?? new();
        }
        catch (Exception error) when (Invalid(error)) { return new(); }
    }

    internal bool Save(string path)
    {
        string staged = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
            using (var stream = File.Open(staged, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                JsonSerializer.Serialize(stream, Normalize(), Format);
                stream.Flush(flushToDisk: true);
            }
            // Replace within the same directory so a failed write keeps the old file.
            // 在同一目录原子替换，写入失败时保留上一次配置。
            File.Move(staged, path, overwrite: true);
            return true;
        }
        catch (Exception error) when (Invalid(error)) { return false; }
        finally
        {
            try { File.Delete(staged); }
            catch (Exception error) when (Invalid(error)) { }
        }
    }
}

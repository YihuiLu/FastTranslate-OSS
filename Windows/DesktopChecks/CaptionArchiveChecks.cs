using System;
using System.IO;
using System.Linq;
using System.Text;
using FastTranslate.Windows;

internal static class CaptionArchiveChecks
{
    internal static void Run(Action<bool, string> check)
    {
        string folder = Path.Combine(Path.GetTempPath(), $"FT-Captions-{Guid.NewGuid():N}");
        var archive = new CaptionArchive(folder);
        var start = DateTimeOffset.Now;
        var line = new CaptionLine(start, "A synthetic battery sample 85%", "电量为 85%\n示例");
        var first = new CaptionRecord(Guid.NewGuid(), start, "在线会议", [line]);
        var second = new CaptionRecord(Guid.NewGuid(), start.AddMinutes(1), "面对面交流", [line]);
        try
        {
            archive.Save(first with { Lines = [] });
            check(archive.Load().Length == 0 && !Directory.Exists(folder), "silent session creates no caption archive");
            archive.Save(first);
            var path = Directory.GetFiles(folder).Single();
            byte[] bytes = File.ReadAllBytes(path);
            check(!Encoding.UTF8.GetString(bytes).Contains(line.Original), "caption archive contains no plaintext sample");
            var restored = new CaptionArchive(folder).Load().Single();
            check(restored.Id == first.Id && restored.Mode == first.Mode && restored.Start == start &&
                restored.Lines.Single() == line, "caption archive round trips both languages under the current user");
            string markdown = CaptionArchive.Text(restored);
            check(markdown.Contains(line.Original) && markdown.Contains("> 电量为 85%" + Environment.NewLine + "> 示例"),
                "caption export preserves bilingual text and quote line breaks");

            var numeric = new CaptionLine(start, "42", "42", "法语 → 日语");
            string numericText = CaptionArchive.Text(first with { Lines = [numeric] });
            check(numericText.Contains("法语 → 日语") && numericText.Contains("> 42" + Environment.NewLine),
                "identical source and translated numbers retain their own translated line and language label");

            var next = new CaptionLine(start.AddSeconds(2), "Second sentence", "");
            var revised = first with { Lines = [line, next] };
            bool blocked = false;
            using (File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                try { archive.Save(revised); }
                catch (TranslationException error) { blocked = !error.Message.Contains(folder); }
            }
            check(blocked && Directory.GetFiles(folder).Length == 1 && File.ReadAllBytes(path).SequenceEqual(bytes),
                "blocked replacement leaves the previous caption archive intact with no temporary file");

            archive.Save(revised);
            archive.Save(second);
            File.WriteAllBytes(Path.Combine(folder, $"{Guid.NewGuid():N}.dpapi"), [1, 2, 3]);
            File.Copy(path, Path.Combine(folder, $"{Guid.NewGuid():N}.dpapi"));
            var saved = archive.Load();
            check(saved.Length == 2 && saved[0].Id == second.Id && saved[1].Lines.SequenceEqual(revised.Lines),
                "caption history updates in place, sorts newest first and skips corrupt or renamed files");
            var longLines = Enumerable.Range(1, 7200).Select(i =>
                new CaptionLine(start.AddSeconds(i), $"Sample {i}", $"样例 {i}")).ToArray();
            archive.Save(first with { Lines = longLines });
            var full = archive.Load().Single(item => item.Id == first.Id);
            string longExport = CaptionArchive.Text(full);
            check(full.Lines.SequenceEqual(longLines) && longExport.Contains("> 样例 1" + Environment.NewLine) &&
                longExport.Contains("> 样例 7200"), "7200 synthetic timestamps covering two hours survive encrypted reload and export");
            archive.Delete(first.Id);
            archive.Delete(first.Id);
            check(archive.Load().Single().Id == second.Id, "caption deletion removes only the selected session");
        }
        finally
        {
            if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true);
        }
    }
}

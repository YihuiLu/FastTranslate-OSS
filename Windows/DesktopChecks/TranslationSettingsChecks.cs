using System;
using System.IO;
using System.Text;
using FastTranslate.Windows;

internal static partial class Program
{
    private static void CheckTranslationSettings()
    {
        var folder = Directory.CreateTempSubdirectory("FT-terminology-");
        try
        {
            string settings = Path.Combine(folder.FullName, "settings.json");
            string terms = Path.Combine(folder.FullName, "glossary.dpapi");
            Check(new ResidentSettings().Save(settings), "prepare isolated glossary preferences");
            const string line = "photodiode = 光电二极管";
            using (var window = new Probe(true, settings))
            {
                window.ShowMainWindow();
                var view = window.View;
                view.Glossary.Text = line;
                Press(view.SaveGlossary);
                Check(view.ActiveGlossary?.Count == 1 && File.Exists(terms)
                    && !Encoding.UTF8.GetString(File.ReadAllBytes(terms)).Contains("photodiode"), "encrypted glossary save");
                view.Glossary.Text = "invalid";
                Press(view.SaveGlossary);
                Check(view.ActiveGlossary?.Text == line && view.GlossaryStatus.Text.Contains("第 1 行"),
                    "invalid edits do not replace active glossary");
                view.SourceText.Text = "import ctypes as c";
                Press(view.Translate);
                Check(view.ResultText.Text.Contains("导入 ctypes 模块") && view.ResultText.Text.Contains("c 作为")
                    && view.CopyResult.IsEnabled && view.Message.Text.Contains("未发送"), "manual code translation without credentials");
                window.ExitApplication();
            }
            using var restored = new Probe(true, settings);
            restored.ShowMainWindow();
            Check(restored.View.Glossary.Text == line && restored.View.ActiveGlossary?.Count == 1
                && !File.ReadAllText(settings).Contains("photodiode"), "encrypted terminology survives restart");
            restored.View.Glossary.Clear();
            Press(restored.View.SaveGlossary);
            Check(!File.Exists(terms) && restored.View.ActiveGlossary == null, "clearing removes persisted terminology");
            restored.ExitApplication();
        }
        finally { folder.Delete(true); }
    }
}

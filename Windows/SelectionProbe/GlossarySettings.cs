using System.IO;

namespace FastTranslate.Windows;

internal partial class MainSurface
{
    internal TranslationGlossary? ActiveGlossary { get; set; }
}

internal sealed partial class Probe
{
    private void InitializeGlossary()
    {
        // Store terminology outside the plain preferences. Running sessions hold the previous immutable snapshot.
        // 术语单独加密保存，进行中的同传继续使用启动时的术语快照。
        CredentialFile? file = residentPath == null ? null :
            new CredentialFile(Path.Combine(Path.GetDirectoryName(Path.GetFullPath(residentPath))!, "glossary.dpapi"),
                text => TranslationGlossary.Parse(text).Text);
        View.Glossary.MaxLength = 4096;
        try
        {
            if (file?.IsSaved == true)
            {
                View.ActiveGlossary = TranslationGlossary.Parse(file.Read());
                View.Glossary.Text = View.ActiveGlossary.Text;
                View.GlossaryStatus.Text = $"已加载 {View.ActiveGlossary.Count} 对术语。";
            }
            else View.GlossaryStatus.Text = "保存后用于文本、划词和新同传。";
        }
        catch (TranslationException)
        {
            View.GlossaryStatus.Text = "无法读取本机术语，现有文件未改动。";
        }
        View.Glossary.TextChanged += (_, _) => View.GlossaryStatus.Text = "尚未保存，仍使用原术语。";
        View.SaveGlossary.Click += (_, _) =>
        {
            TranslationGlossary updated;
            try { updated = TranslationGlossary.Parse(View.Glossary.Text); }
            catch (TranslationException e) { View.GlossaryStatus.Text = e.Message; return; }
            try
            {
                if (updated.Count == 0) file?.Remove();
                else file?.Save(updated.Text);
            }
            catch (TranslationException)
            {
                View.GlossaryStatus.Text = "未能保存术语，仍使用原有配置。";
                return;
            }
            View.ActiveGlossary = updated.Count == 0 ? null : updated;
            View.Glossary.Text = updated.Text;
            View.GlossaryStatus.Text = (updated.Count == 0 ? "已清空术语。" :
                file == null ? "仅本次生效。" : $"已在本机加密保存 {updated.Count} 对术语。") +
                (captions?.Running == true ? "本场同传继续使用原术语。" : "");
        };
    }
}

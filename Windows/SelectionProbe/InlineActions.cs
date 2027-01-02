using System;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int key);

    private async void PerformInline(TextAction action)
    {
        if (!preview.Visible || inline != null || SelectionPaused) return;
        if (!preview.Pinned && !PreviewCurrent(Native.GetForegroundWindow())) { CancelPreview(); return; }
        string input = preview.SourceText;
        if (action is TextAction.Copy or TextAction.Speak)
        {
            string text = preview.OutputText.Length > 0 ? preview.OutputText : input;
            if (action == TextAction.Copy)
            {
                bool copied = copyText(text);
                if (copied && previewRevision.HasValue) previewRevision = lastClipboardRevision = ClipboardPreview.GetClipboardSequenceNumber();
                preview.Feedback(copied ? "已复制" : "剪贴板繁忙");
                if (preview.ToolbarVisible && copied) dismissAt = Environment.TickCount64 + 900;
                return;
            }
            bool wasSpeaking = preview.Speaking;
            var language = preview.HasTranslation ? TextRoute(input).Target :
                preview.OutputText.Length == 0 ? LanguagePicker.Value(View.TextSource) : null;
            bool playing = speakText(text, language);
            preview.SetSpeaking(playing);
            if (!playing && !wasSpeaking) preview.Feedback("朗读不可用");
            return;
        }
        voice.Stop();
        int ticket = generation;
        using var request = new CancellationTokenSource();
        inline = request;
        preview.Start(action);
        bool Current() => !request.IsCancellationRequested && inline == request && generation == ticket &&
            preview.Visible && (preview.Pinned || PreviewCurrent(Native.GetForegroundWindow()));
        try
        {
            string result;
            if (inlineRequest != null) result = await inlineRequest(action, input, request.Token);
            else
            {
                var route = TextRoute(input);
                bool local = action == TextAction.Translate && !TranslationService.NeedsNetwork(input, route);
                var profile = local ? null : SelectedProfile();
                var key = local || profile != null ? string.Empty : TranslationCredential.Read();
                result = action == TextAction.Translate
                    ? await TranslationService.TranslateAsync(input, key, Model, route, request.Token, profile, Domain, View.ActiveGlossary)
                    : await AssistantService.RunAsync(action, input, key, request.Token, profile);
            }
            if (Current()) preview.Complete(result, action == TextAction.Translate && selectedDocument != null);
        }
        catch (Exception error)
        {
            if (Current()) preview.Fail(error is TranslationException ? error.Message : "服务暂时不可用，请稍后重试。");
        }
        finally
        {
            if (inline == request)
            {
                if (!Current()) CancelPreview();
                else inline = null;
            }
        }
    }

    private async void ReplaceSelection()
    {
        if (selectedDocument is not { } document || !PreviewCurrent(Native.GetForegroundWindow()))
        {
            preview.Feedback("选区已变化");
            return;
        }
        var owner = previewOwner;
        string input = preview.SourceText, output = preview.OutputText;
        int ticket = generation;
        selectedDocument = null;
        bool replaced = false;
        try { replaced = await Task.Run(() => DocumentSelection.TryReplace(owner, document, input, output)); }
        catch (Exception) { }
        if (ticket != generation) return;
        if (replaced) CancelPreview();
        else preview.Feedback("请复制译文");
    }
}

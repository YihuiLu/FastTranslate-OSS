using System;
using System.IO;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using FastTranslate.Windows;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    private static void Press(Button button)
    {
        if (!button.IsEnabled) throw new InvalidOperationException("Disabled " + button.Name);
        // Dispatch as a real WPF click. A direct call under DoEvents can lose the UI context.
        // 使用 WPF 调度器模拟真实点击，避免 DoEvents 下直接调用丢失 UI 上下文。
        button.Dispatcher.Invoke(() => button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent)));
        Forms.Application.DoEvents();
    }

    private static void CheckProduct()
    {
        var folder = Directory.CreateTempSubdirectory("FT-settings-");
        try
        {
            string keyPath = Path.Combine(folder.FullName, "compatible.dpapi");
            var profileStore = new CompatibleCredential(keyPath);
            const string api = "https://example.org/v1/chat/completions";
            const string token = "dedicated-fake-test-value";
            profileStore.Save(profileStore.Prepare(api, "test-model", token));
            var read = profileStore.Read();
            string encrypted = Encoding.UTF8.GetString(File.ReadAllBytes(keyPath));
            Check(!encrypted.Contains(token) && !encrypted.Contains(api)
                && read.Key == token && read.Endpoint.AbsoluteUri == api, "compatible key and URL encrypted together");
            Check(profileStore.Prepare(api, "changed", "").Key == token, "compatible token bound to same endpoint");
            foreach (string endpoint in new[] { "https://example.org/different/chat/completions", "https://other.org/v1/chat/completions" })
            {
                try
                {
                    profileStore.Prepare(endpoint, "test-model", "");
                    throw new InvalidOperationException("Changed URL inherited saved token");
                }
                catch (TranslationException) { Check(true, "changed URL requires new key"); }
            }
            string settings = Path.Combine(folder.FullName, "settings.json");
            new ResidentSettings { UseCompatible = true }.Save(settings);
            new CaptionArchive(Path.Combine(folder.FullName, "CaptionRecords")).Save(new CaptionRecord(Guid.NewGuid(),
                DateTimeOffset.Now, "测试", [new CaptionLine(DateTimeOffset.Now, "The battery", "电池")]));
            using var form = new Probe(true, settings);
            form.ShowMainWindow();
            var view = form.View;
            view.SourceText.Text = "my unsent text";
            view.Domain.SelectedIndex = 2;
            Press(view.OpenSettings);
            Check(view.SettingsPage.IsVisible && view.Provider.SelectedIndex == 1 && view.Address.Text == api &&
                  view.CustomKey.Password.Length == 0 && view.CustomFields.IsVisible, "saved compatible configuration never reveals the key");
            view.CustomKey.Password = "new-fake-test";
            view.Address.Text = "https://example.org/another/chat/completions";
            Check(view.CustomKey.Password.Length == 0, "address edits clear pending credential");
            Press(view.OpenCost);
            var cost = (CostSurface)view.Costs.Content;
            Check(cost.Scope.Text.Contains("另计") && cost.Total.Text.EndsWith("1.22", StringComparison.Ordinal),
                "calculator discloses compatible costs excluded");
            cost.Plan.SelectedIndex = 1;
            Check(cost.Total.Text.EndsWith("1.27", StringComparison.Ordinal), "calculator reflects model changes");
            cost.Inputs.Text = "-1";
            Check(cost.Total.Text.Contains("整数") && cost.Translation.Text == "—", "invalid usage cannot show stale amount");
            Press(cost.Short);
            Check(cost.Inputs.Text == "2000" && cost.Outputs.Text == "2000", "calculator duration resets examples");
            Press(view.OpenHistory);
            Check(view.RecordBody.Text.Contains("电池") && view.RecordList.Items.Count == 1, "history text shown from isolated fixture");
            view.SearchRecords.Text = "absent";
            Check(!view.ExportRecord.IsEnabled && view.RecordList.Items.Count == 0, "history search empty state");
            view.SearchRecords.Text = "battery";
            Check(view.RecordList.Items.Count == 1 && view.ExportRecord.IsEnabled, "history search across both languages");
            Press(view.OpenCaptions);
            var live = form.Captions!;
            Check(live.CustomModel.Text.Contains("example.org") && !live.Engine.IsVisible && !live.Running,
                "caption setup identifies custom text destination before listening");
            Check(live.Domain.SelectedIndex == 2, "domain preferences synchronized to captions");
            live.Domain.SelectedIndex = 1;
            Check(view.Domain.SelectedIndex == 1 && ResidentSettings.Load(settings).Domain == 1, "shared domain survives navigation");
            Press(live.Float);
            Press(live.Overlay.Minimal);
            Press(live.Overlay.SourceToggle);
            Check(!live.Overlay.Sizing.IsVisible && !live.Overlay.Original.IsVisible &&
                  live.Overlay.Toggle.IsVisible && !form.Visible, "minimal captions retain session controls");
            Press(live.Overlay.Expand);
            Press(view.OpenText);
            Check(view.Viewport.IsVisible && view.SourceText.Text == "my unsent text" && view.ResultText.Text == "" &&
                view.CustomLabel.Text.Contains("example.org"), "navigation preserves draft without sending it");
            Press(view.OpenSettings);
            Press(view.AppearanceTab);
            Press(view.ShowWelcome);
            Press(view.Demo);
            Check(view.DemoBlock.IsVisible && view.DemoTarget.Text.Length > 0 && !live.Running, "offline onboarding examples");
            form.ExitApplication();
            Check(ResidentSettings.Load(settings).HideOriginal && !File.ReadAllText(settings).Contains(token),
                "display preference survives without plain credentials");
            profileStore.Remove();
            Check(!profileStore.IsSaved, "compatible profile removed");
        }
        finally { folder.Delete(true); }
    }
}

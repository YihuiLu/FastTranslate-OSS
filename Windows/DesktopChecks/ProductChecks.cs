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
            Check(view.Services.IsVisible && view.LocalRecognition.IsChecked != true && !view.Support.IsEnabled, "cloud default with inactive sponsorship");
            Press(view.ModelsTab);
            var controls = form.Captions!;
            Check(view.Models.IsVisible && controls.LocalPanel.IsVisible && view.ModelHost.Content == controls.LocalPanel
                && view.LocalRecognition.IsChecked != true && !controls.Running && !ResidentSettings.Load(settings).LocalRecognition,
                "model management opens without changing recognition or starting capture");
            controls.Device.SelectedIndex = 1;
            controls.SpeechModel.SelectedIndex = 1;
            Check(ResidentSettings.Load(settings) is { UseCpu: true, SpeechModel: 1 }
                && view.LocalSummary.Text.Contains("Small"), "settings model picker and CPU persist and update");
            Press(view.ServicesTab);
            Check(view.ModelHost.Content == null && !controls.LocalPanel.IsVisible, "model control returns to captions");
            Press(view.UseHybrid);
            Check(view.LocalRecognition.IsChecked == true && controls.LocalMode.IsChecked == true &&
                ResidentSettings.Load(settings) is { LocalRecognition: true, UseCompatible: true },
                "hybrid preserves active text provider and prepares local captions");
            Press(view.ModelsTab);
            view.OnlyText.IsChecked = true;
            Check(controls.TranscribeOnly && ResidentSettings.Load(settings).TranscribeOnly, "offline setting shares caption state");
            view.OnlyText.IsChecked = false;
            view.LocalRecognition.IsChecked = false;
            Press(view.AudioTab);
            view.AudioIdle.SelectedIndex = 1;
            view.AudioSave.IsChecked = true;
            view.AudioDrafts.IsChecked = true;
            Check(controls.Idle.SelectedIndex == 1 && controls.Drafts.IsChecked == true && controls.Archive.IsChecked == true
                && ResidentSettings.Load(settings) is { IdleMinutes: 1, SaveMeetings: true, CaptionDrafts: true },
                "caption preferences bound across audio page");
            Press(view.SelectionTab);
            view.EditTrigger.SelectedIndex = 1;
            Check(view.ToolbarMode.IsChecked == true && ResidentSettings.Load(settings).Drag, "trigger editable without leaving settings");
            view.EditTrigger.SelectedIndex = 0;
            Press(view.ProfilesTab);
            view.Scenario.SelectedIndex = 1;
            Check(view.Domain.SelectedIndex == 1 && controls.Domain.SelectedIndex == 1 && view.Glossary.IsVisible,
                "shared translation domain and glossary page");
            view.Scenario.SelectedIndex = 2;
            Press(view.ServicesTab);
            Press(view.PlanSetup);
            Check(view.SettingsPage.IsVisible && view.Provider.SelectedIndex == 1 && view.Address.Text == api &&
                  view.CustomKey.Password.Length == 0 && view.CustomFields.IsVisible, "saved compatible configuration never reveals the key");
            Check(view.CheckText.IsEnabled, "saved active endpoint can be tested");
            view.CustomKey.Password = "new-fake-test";
            Check(!view.CheckText.IsEnabled, "pending credential cannot run a test with old credentials");
            view.Address.Text = "https://example.org/another/chat/completions";
            Check(view.CustomKey.Password.Length == 0 && !view.CheckText.IsEnabled, "address edits clear pending credential and suspend testing");
            view.CustomKey.Password = "test-only";
            view.Provider.SelectedIndex = 2;
            Check(view.Address.IsReadOnly && view.Address.Text == CompatibleProfile.DeepSeek &&
                view.ApiModel.Text == CompatibleProfile.DeepSeekModel && view.CustomKey.Password.Length == 0,
                "DeepSeek preset never inherits compatible secrets");
            view.Provider.SelectedIndex = 3;
            Check(view.ApiModel.Text == CompatibleProfile.SiliconFlowModel && view.Address.Text == CompatibleProfile.SiliconFlow,
                "SiliconFlow preset isolated");
            Press(view.VoiceTab);
            Check(view.VoicePane.IsVisible && !view.KeyPane.IsVisible && view.CustomKey.Password.Length == 0, "speech pane clears secrets");
            Press(view.TasksTab);
            Check(view.TasksPane.IsVisible && view.TasksHeader.Text.Contains("example.org")
                && view.SpeechEngine.Visibility == Visibility.Collapsed, "task settings reflect saved endpoint only");
            Press(view.BailianTab);
            Check(view.BailianAccount.IsVisible && !view.CustomFields.IsVisible && view.Provider.SelectedIndex == 0 && !view.CheckText.IsEnabled,
                "inspect Bailian settings without switching providers");
            Press(view.CompareTab);
            Check(view.SampleCount.Text == "1 / 12" && !view.PrevSample.IsEnabled && view.CompareSource.Text.StartsWith("API"),
                "shared benchmark sample set loads offline");
            var original = view.CompareSource.Text;
            Press(view.NextSample);
            Check(view.SampleCount.Text == "2 / 12" && view.CompareSource.Text != original &&
                view.SampleReference.Text.Contains(original), "sample preview switches translation direction");
            Press(view.PrevSample);
            Check(view.CompareInfo.Text.Contains("example.org") && view.ResultB.Text == "test-model", "unsaved preset does not redirect test");
            Press(view.OpenCost);
            var cost = (CostSurface)view.Costs.Content;
            Check(view.SettingsPage.IsVisible && view.Estimate.IsVisible && cost.IsVisible, "cost estimate keeps settings sidebar");
            Check(cost.Scope.Text.Contains("另计") && cost.Total.Text.EndsWith("1.19", StringComparison.Ordinal) && cost.Translation.Text == "另计",
                "calculator discloses compatible costs excluded");
            Press(view.OpenSettings);
            view.LocalRecognition.IsChecked = true;
            Press(view.PlanCost);
            Check(cost.Recognition.SelectedIndex == 1 && cost.Total.Text.EndsWith("0.00", StringComparison.Ordinal) &&
                ResidentSettings.Load(settings).LocalRecognition, "local speech cost, saved immediately");
            cost.Plan.SelectedIndex = 0;
            Check(cost.Total.Text.EndsWith("0.03", StringComparison.Ordinal), "local and Flash estimate");
            Press(view.OpenSettings);
            view.LocalRecognition.IsChecked = false;
            Press(view.PlanCost);
            cost.Plan.SelectedIndex = 0;
            Check(cost.Total.Text.EndsWith("1.22", StringComparison.Ordinal), "cloud and Flash estimate");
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
            live.LocalMode.IsChecked = true;
            live.OfflineOnly.IsChecked = true;
            Press(view.OpenCost);
            Check(cost.Recognition.SelectedIndex == 2 && cost.Total.Text == "¥0.00" && !cost.Plan.IsEnabled,
                "transcription needs no paid text path");
            Press(view.OpenSettings);
            Check(view.SchemeTitle.Text.Contains("仅本地转写") && view.LocalRecognition.IsChecked == true,
                "transcription status matches caption setup");
            view.LocalRecognition.IsChecked = false;
            Press(view.OpenCaptions);
            Check(!live.TranscribeOnly && live.LocalMode.IsChecked == false, "cloud mode unsets effective transcription-only");
            live.OfflineOnly.IsChecked = false;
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
            Press(view.AboutTab);
            Check(view.SourceLink.IsVisible && !view.Support.IsEnabled, "project links and donations placeholder");
            Press(view.AppearanceTab);
            Press(view.ShowWelcome);
            Press(view.Demo);
            Check(view.DemoBlock.IsVisible && view.DemoTarget.Text.Length > 0 && !live.Running, "offline onboarding examples");
            form.ExitApplication();
            Check(ResidentSettings.Load(settings).HideOriginal && !File.ReadAllText(settings).Contains(token),
                "display preference survives without plain credentials");
            string cloudSettings = Path.Combine(folder.FullName, "cloud.json");
            using var cloud = new Probe(true, cloudSettings);
            cloud.ShowMainWindow();
            Press(cloud.View.OpenSettings);
            Press(cloud.View.PlanTasks);
            cloud.View.TextEngine.SelectedIndex = 1;
            Check(cloud.View.Model.SelectedIndex == 1 && cloud.Captions!.Engine.SelectedIndex == 0,
                "text model controls independent of caption model");
            cloud.View.SpeechEngine.SelectedIndex = 1;
            Check(ResidentSettings.Load(cloudSettings) is { CaptionModel: 1, Model: 1 }, "task-specific model persisted");
            Press(cloud.View.ServicesTab);
            Check(cloud.View.PlanText.Text.Contains("Plus"), "plan shows the current caption model");
            cloud.ExitApplication();
            profileStore.Remove();
            Check(!profileStore.IsSaved, "compatible profile removed");
        }
        finally { folder.Delete(true); }
    }
}

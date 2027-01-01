using System;
using System.IO;
using System.Linq;
using FastTranslate.Windows;
using System.Threading.Tasks;

internal static partial class Program
{
    private static void CheckResident()
    {
        var sandbox = Directory.CreateTempSubdirectory("FastTranslate-resident-");
        try
        {
            CheckSettingsFile(sandbox.FullName);
            CheckRecovery(sandbox.CreateSubdirectory("recovery").FullName);
            CheckSetup(sandbox.CreateSubdirectory("setup").FullName);
            CheckResidentWindow(Path.Combine(sandbox.FullName, "window.json"));
        }
        finally { sandbox.Delete(true); }
    }

    private static void CheckSettingsFile(string directory)
    {
        string path = Path.Combine(directory, "preferences.json");
        var defaults = new ResidentSettings();
        Check(defaults is { Model: 0, Direction: 0, Drag: false, Hotkey: false, Clipboard: false,
            Highlight: false, CloseToTray: true, AutoTranslate: false, Theme: 0 } && ResidentSettings.Load(path) == defaults,
            "missing settings keep all capture methods off and close to tray on");

        File.WriteAllText(path, """{"Version":1,"Drag":true,"Model":1}""");
        Check(ResidentSettings.Load(path) is { Drag: true, AutoTranslate: false, Model: 1 },
            "legacy drag preference migrates to the toolbar without automatic uploads");

        // Never give this hotkey-enabled fixture to a live form.
        // 含快捷键的样例只用于文件回读，绝不交给实际窗体。
        var enabled = new ResidentSettings
        {
            Model = 1, Direction = 2, Theme = 2, Drag = true, Highlight = true, AutoTranslate = true,
            Hotkey = true, Clipboard = true, CloseToTray = false
        };
        Check(enabled.Save(path) && ResidentSettings.Load(path) == enabled, "all preference values round trip");
        var invalid = new ResidentSettings
        {
            Model = -1, Direction = 999, Theme = -1, Clipboard = true, Highlight = true, AutoTranslate = true
        };
        Check(invalid.Save(path) && ResidentSettings.Load(path) == defaults,
            "invalid choices and dependent options without their parent reset safely");
        void Reject(string payload, string reason)
        {
            File.WriteAllText(path, payload);
            Check(ResidentSettings.Load(path) == defaults, reason);
        }
        Reject("""{"Version":1,"Drag":true""", "truncated settings do not enable capture");
        Reject("""{"Drag":true}""", "missing settings version rejected");
        Reject("""{"Version":999,"Drag":true}""", "unknown settings version rejected");
        Reject("""{"Version":1,"Drag":true,"Other":true}""", "unknown settings field rejected");
        Reject("""{"Version":1,"Drag":false,"Drag":true}""", "duplicate settings field rejected");
        Reject("""{"Version":1,"Drag":true}""" + new string(' ', 4096), "oversized settings rejected");
        Check(defaults.Save(path) && ResidentSettings.Load(path) == defaults, "replace damaged settings");
        string original = File.ReadAllText(path);
        Check(!enabled.Save(Path.Combine(path, "child.json")) && File.ReadAllText(path) == original &&
            !Directory.EnumerateFiles(directory, "*.tmp").Any(), "failed save reports failure and leaves no temporary file");
    }

    private static void CheckResidentWindow(string path)
    {
        const string draft = "FT_DRAFT_ENCRYPTED_042";
        int requests = 0;
        Probe Open() => new(resident: true, settingsPath: path, inlineRequest: (_, _, _) =>
        {
            requests++;
            return Task.FromResult("unexpected request");
        });

        uint sequence = GetClipboardSequenceNumber();
        using (var form = Open())
        {
            form.ShowMainWindow();
            var view = form.View;
            Check(form.Visible && view.CloseToTray.IsChecked == true && view.ManualMode.IsChecked == true &&
                view.ToolbarMode.IsChecked == false && view.AutoMode.IsChecked == false &&
                view.HotkeyPreview.IsChecked == false && view.HighlightPreview.IsChecked == false &&
                !view.HighlightPreview.IsEnabled && view.ClipboardPreview.IsChecked == false &&
                !view.ClipboardPreview.IsEnabled, "resident window starts with safe defaults");
            view.SourceText.Text = draft;
            view.Model.SelectedIndex = 1;
            view.Direction.SelectedIndex = 2;
            view.Theme.SelectedIndex = 1;
            Check(!view.Dark, "day theme applied");
            view.Theme.SelectedIndex = 2;
            Check(view.Dark, "night theme applied");
            view.ToolbarMode.IsChecked = true;
            Check(view.HighlightPreview.IsEnabled && view.HighlightPreview.IsChecked == false,
                "highlight requires separate consent after enabling drag");
            view.HighlightPreview.IsChecked = true;
            var saved = ResidentSettings.Load(path);
            Check(saved is { Model: 1, Direction: 2, Theme: 2, Drag: true, AutoTranslate: false,
                Highlight: true, Hotkey: false, Clipboard: false, CloseToTray: true },
                "resident changes persist without enabling the hotkey or automatic translation");

            form.PauseSelection(true);
            Check(form.SelectionPaused && !view.ManualMode.IsEnabled && !view.ToolbarMode.IsEnabled &&
                !view.AutoMode.IsEnabled && !view.HotkeyPreview.IsEnabled && !view.HighlightPreview.IsEnabled &&
                !view.ClipboardPreview.IsEnabled && view.ToolbarMode.IsChecked == true &&
                view.HighlightPreview.IsChecked == true, "pause suspends capture while keeping preferences");
            form.Close();
            Check(!form.Visible && !form.IsDisposed, "closing to tray hides the main window");
            form.ShowMainWindow();
            Check(form.Visible && form.SelectionPaused && view.SourceText.Text == draft,
                "reopening restores the in-memory draft and keeps the session paused");
            Check(ResidentSettings.Load(path) == saved && !File.ReadAllText(path).Contains(draft, StringComparison.Ordinal),
                "no draft or pause stored in plain settings");
            form.PauseSelection(false);
            Check(!form.SelectionPaused && view.ManualMode.IsEnabled && view.ToolbarMode.IsEnabled &&
                view.AutoMode.IsEnabled && view.HotkeyPreview.IsEnabled && view.HotkeyPreview.IsChecked == false &&
                view.HighlightPreview.IsEnabled && view.HighlightPreview.IsChecked == true &&
                !view.ClipboardPreview.IsEnabled, "resume restores opted-in controls without registering a shortcut");
            form.Close();
            form.ExitApplication();
            Check(form.IsDisposed, "explicit exit disposes the hidden window");
        }

        using (var restored = Open())
        {
            restored.ShowMainWindow();
            var view = restored.View;
            Check(!restored.SelectionPaused && view.ToolbarMode.IsChecked == true && view.AutoMode.IsChecked == false &&
                view.HighlightPreview.IsChecked == true && view.Model.SelectedIndex == 1 && view.Direction.SelectedIndex == 2 &&
                view.Theme.SelectedIndex == 2 && view.Dark &&
                view.SourceText.Text == draft && view.ResultText.Text.Length == 0,
                "fresh launch restores choices and unsent draft without translation");
            view.AutoMode.IsChecked = true;
            Check(ResidentSettings.Load(path) is { Drag: true, AutoTranslate: true },
                "explicit automatic mode is saved independently of the toolbar");
            view.ManualMode.IsChecked = true;
            Check(!view.HighlightPreview.IsEnabled && view.HighlightPreview.IsChecked == false,
                "turning off drag also disables highlight");
            view.CloseToTray.IsChecked = false;
            restored.Close();
            Check(restored.IsDisposed && ResidentSettings.Load(path) is
                { CloseToTray: false, Drag: false, AutoTranslate: false, Highlight: false },
                "disabling close to tray restores normal exit");
        }
        Check(requests == 0, "mode changes and window lifecycle never translate the draft");
        Check(GetClipboardSequenceNumber() == sequence, "resident actions leave clipboard sequence unchanged");
    }
}

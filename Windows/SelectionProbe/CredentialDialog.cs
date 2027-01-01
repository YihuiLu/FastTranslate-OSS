using System;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using Forms = System.Windows.Forms;

namespace FastTranslate.Windows;

internal sealed class CredentialDialog : Window
{
    private readonly TextBlock note = new() { TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 10, 0, 14) };
    private readonly PasswordBox key = new() { FontSize = 16, Padding = new Thickness(9, 7, 9, 7), BorderThickness = new Thickness(0) };

    internal CredentialDialog(nint owner, int theme)
    {
        var view = (Forms.Control.FromHandle(owner) as Probe)?.View;
        var interop = new WindowInteropHelper(this) { Owner = owner };
        Title = "百炼 API Key";
        ShowInTaskbar = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ResizeMode = ResizeMode.NoResize;
        Width = 486;
        SizeToContent = SizeToContent.Height;
        FontFamily = new FontFamily("Segoe UI Variable Text, Microsoft YaHei UI, Segoe UI");
        FontSize = 13;
        SetResourceReference(BackgroundProperty, "Panel");
        SetResourceReference(ForegroundProperty, "Ink");
        void UpdateColors()
        {
            bool dark = view?.Dark ?? SurfaceTheme.IsDark(theme);
            SurfaceTheme.Apply(Resources, dark);
            if (interop.Handle != 0) SurfaceTheme.TitleBar(interop.Handle, dark);
        }
        UpdateColors();
        SourceInitialized += (_, _) => UpdateColors();
        Loaded += (_, _) =>
        {
            if (view != null) view.ThemeChanged += UpdateColors;
            key.Focus();
        };
        Closed += (_, _) =>
        {
            if (view != null) view.ThemeChanged -= UpdateColors;
            key.Clear();
        };

        var body = new StackPanel { Margin = new Thickness(24, 20, 24, 22) };
        body.Children.Add(new TextBlock
        {
            Text = "阿里云百炼  ·  北京地域", FontSize = 19, FontWeight = FontWeights.SemiBold
        });
        var hint = new TextBlock
        {
            Text = "密钥由当前 Windows 用户加密保存。此密钥仅用于 dashscope.aliyuncs.com 的百炼识别及已选择的百炼文本服务。",
            TextWrapping = TextWrapping.Wrap, LineHeight = 21, Margin = new Thickness(0, 8, 0, 16)
        };
        hint.SetResourceReference(TextBlock.ForegroundProperty, "Muted");
        body.Children.Add(hint);
        AutomationProperties.SetAutomationId(key, "NewKey");
        AutomationProperties.SetName(key, "百炼 API Key");
        key.SetResourceReference(BackgroundProperty, "Canvas");
        key.SetResourceReference(ForegroundProperty, "Ink");
        key.SetResourceReference(PasswordBox.CaretBrushProperty, "Accent");
        var field = new Border
        {
            Child = key, CornerRadius = new CornerRadius(7), BorderThickness = new Thickness(1), Padding = new Thickness(3)
        };
        field.SetResourceReference(Border.BackgroundProperty, "Canvas");
        field.SetResourceReference(Border.BorderBrushProperty, "Line");
        key.IsKeyboardFocusedChanged += (_, _) =>
            field.SetResourceReference(Border.BorderBrushProperty, key.IsKeyboardFocused ? "Accent" : "Line");
        body.Children.Add(field);
        note.SetResourceReference(TextBlock.ForegroundProperty, "Muted");
        AutomationProperties.SetLiveSetting(note, AutomationLiveSetting.Polite);
        body.Children.Add(note);

        Button ActionButton(string name, string title, string style)
        {
            var button = new Button { Content = title, MinWidth = 75, Margin = new Thickness(0, 0, 4, 0) };
            AutomationProperties.SetAutomationId(button, name);
            if (view?.Resources[style] is Style template) button.Style = template;
            return button;
        }
        var remove = ActionButton("RemoveKey", "移除密钥", "ActionButton");
        remove.SetResourceReference(ForegroundProperty, "Danger");
        remove.IsEnabled = TranslationCredential.IsSaved;
        note.Text = remove.IsEnabled ? "已有本机密钥。输入新密钥后保存即可替换。" : "请输入百炼 API Key。保存时不会发起翻译。";
        var cancel = ActionButton("Cancel", "取消", "ActionButton");
        cancel.IsCancel = true;
        var save = ActionButton("SaveKey", "保存", "PrimaryButton");
        save.IsDefault = true;
        save.IsEnabled = false;
        var actions = new DockPanel();
        DockPanel.SetDock(remove, Dock.Left);
        actions.Children.Add(remove);
        actions.Children.Add(new StackPanel
        {
            Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Children = { cancel, save }
        });
        body.Children.Add(actions);
        Content = body;
        key.PasswordChanged += (_, _) =>
        {
            using var value = key.SecurePassword;
            save.IsEnabled = value.Length != 0;
        };
        save.Click += (_, _) => Apply(() => TranslationCredential.Save(key.Password.Trim()));
        remove.Click += (_, _) =>
        {
            if (MessageBox.Show(this, "移除这台电脑上保存的百炼密钥？", "移除本机密钥",
                MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes)
                Apply(TranslationCredential.Remove);
        };
    }

    private void Apply(Action action)
    {
        try
        {
            action();
            key.Clear();
            DialogResult = true;
        }
        catch (TranslationException error)
        {
            note.Text = error.Message;
            note.SetResourceReference(TextBlock.ForegroundProperty, "Warning");
        }
    }
}

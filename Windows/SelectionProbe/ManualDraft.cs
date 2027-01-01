using System;
using System.IO;
using System.Windows.Forms;

namespace FastTranslate.Windows;

internal sealed partial class Probe
{
    private DraftStore? draftStore;
    private DateTimeOffset? lastEdit;
    private bool draftPending;
    private bool changingDraftSetting;
    private readonly Timer draftTimer = new();

    private void InitializeDraft()
    {
        if (residentPath == null) return;
        draftStore = new DraftStore(Path.GetDirectoryName(Path.GetFullPath(residentPath))!);
        View.KeepDraft.IsChecked = draftStore.Enabled;
        draftTimer.Tick += (_, _) => FlushDraft();
        Deactivate += (_, _) => FlushDraft();
        Disposed += (_, _) => draftTimer.Dispose();
        try
        {
            if (draftStore.Restore(DateTimeOffset.UtcNow) is { } saved)
            {
                lastEdit = saved.Edited;
                View.SourceText.Text = saved.Text;
                View.SourceText.CaretIndex = saved.Text.Length;
                DraftStatus("已恢复 · 未发送");
                ScheduleDraft(60_000);
            }
        }
        catch (Exception e) when (DraftStore.StorageError(e)) { DraftStatus("读取草稿失败", true); }
        View.KeepDraft.Checked += (_, _) => ChangeDraftSetting();
        View.KeepDraft.Unchecked += (_, _) => ChangeDraftSetting();
        View.SourceText.TextChanged += (_, _) =>
        {
            bool empty = View.SourceText.Text.Length == 0;
            lastEdit = empty ? null : DateTimeOffset.UtcNow;
            if (View.KeepDraft.IsChecked != true) return;
            draftPending = true;
            if (empty) FlushDraft();
            else
            {
                DraftStatus("正在保存…");
                ScheduleDraft(300);
            }
        };
    }

    private void DraftStatus(string message, bool warning = false)
    {
        View.DraftStatus.Text = message;
        View.DraftStatus.SetResourceReference(System.Windows.Controls.TextBlock.ForegroundProperty, warning ? "Warning" : "Muted");
        View.DraftWarning.Text = warning ? message + "。请检查本机目录权限和磁盘空间。" : "";
    }

    private void ScheduleDraft(int interval)
    {
        draftTimer.Stop();
        draftTimer.Interval = interval;
        draftTimer.Start();
    }

    private void ChangeDraftSetting()
    {
        if (draftStore == null || changingDraftSetting) return;
        changingDraftSetting = true;
        draftTimer.Stop();
        try
        {
            draftStore.SetEnabled(View.KeepDraft.IsChecked == true);
            draftPending = draftStore.Enabled && lastEdit.HasValue;
            DraftStatus("");
            FlushDraft();
        }
        catch (Exception e) when (DraftStore.StorageError(e))
        {
            View.KeepDraft.IsChecked = draftStore.Enabled;
            DraftStatus("草稿设置或清理失败", true);
        }
        finally { changingDraftSetting = false; }
    }

    private void FlushDraft()
    {
        if (draftStore == null || View.KeepDraft.IsChecked != true) return;
        draftTimer.Stop();
        try
        {
            var now = DateTimeOffset.UtcNow;
            if (lastEdit is { } edited)
            {
                var draft = new Draft(edited, View.SourceText.Text);
                if (!draft.ValidAt(now))
                {
                    draftStore.Clear();
                    if (draft.Text.Length > 65536) DraftStatus("超长，未保存", true);
                    else DraftStatus("已到期，仅本次保留");
                }
                else
                {
                    if (draftPending)
                    {
                        draftStore.Save(draft, now);
                        DraftStatus("已加密保存");
                    }
                    ScheduleDraft(60_000);
                }
            }
            else if (draftPending)
            {
                draftStore.Clear();
                DraftStatus("");
            }
            draftPending = false;
        }
        catch (Exception e) when (DraftStore.StorageError(e))
        {
            DraftStatus("草稿未同步", true);
            ScheduleDraft(5000);
        }
    }

    private void DraftSubmitted(string text)
    {
        if (View.SourceText.Text != text) return;
        lastEdit = null;
        draftPending = true;
        FlushDraft();
    }
}

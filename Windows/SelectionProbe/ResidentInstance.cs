using System;
using System.Security.Principal;
using System.Threading;
using System.Windows.Forms;

namespace FastTranslate.Windows;

internal static class ResidentInstance
{
    internal static void Run()
    {
        using var identity = WindowsIdentity.GetCurrent();
        string name = @"Local\FastTranslate." + identity.User!.Value;
        // The second launch can request a window, but it passes no text, path or command.
        // 再次启动只请求显示窗口，不传递文字、路径或命令。
        using var wake = new EventWaitHandle(false, EventResetMode.AutoReset, name + ".show");
        using var owner = new Mutex(false, name + ".owner");
        bool first;
        try { first = owner.WaitOne(0); }
        catch (AbandonedMutexException) { first = true; }
        if (!first)
        {
            wake.Set();
            return;
        }
        try
        {
            using var window = new Probe(resident: true);
            _ = window.Handle;
            window.InitializeUpdates();
            var listener = ThreadPool.RegisterWaitForSingleObject(wake, (_, _) =>
            {
                try { window.BeginInvoke((Action)window.ShowMainWindow); }
                catch (InvalidOperationException) when (window.Disposing || window.IsDisposed || !window.IsHandleCreated) { }
            }, null, Timeout.Infinite, false);
            try { Application.Run(window); }
            finally { listener.Unregister(null); }
        }
        finally { owner.ReleaseMutex(); }
    }
}

using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using Whisper.net.LibraryLoader;

namespace FastTranslate.Windows;

// Exercise the packaged executable, embedded licenses and installer without opening any real profile.
// 只用临时目录检查成品程序、内嵌许可和安装器，不读取实际用户数据。
internal static class PackageCheck
{
    internal static int Run(string source, bool install)
    {
        try
        {
            var app = typeof(Setup).Assembly;
            if (app.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion != Setup.Version ||
                app.GetCustomAttributes<AssemblyMetadataAttribute>().Any(a => a.Key == "RepositoryUrl" && !string.IsNullOrEmpty(a.Value)))
                return 4;
            using var stream = app.GetManifestResourceStream("FastTranslate.Windows.Notices.txt");
            if (stream == null) return 4;
            using var reader = new StreamReader(stream);
            var notices = reader.ReadToEnd();
            foreach (var library in new[] { RuntimeLibrary.Vulkan, RuntimeLibrary.Cpu, RuntimeLibrary.CpuNoAvx })
                _ = LocalSpeechWorker.RuntimeRoot(library);
            string[] required = ["Whisper.net.Runtime.Vulkan", "OpenAI Whisper", "The ggml authors", "Apache License", "FastTranslate contributors", "NAudio.Core", "Mark Heath",
                "Microsoft.Windows.SDK.NET.dll", "WinRT.Runtime.dll", "https://aka.ms/WinSDKLicenseURL",
                "Microsoft.NETCore.App.Runtime.win-x64", "Microsoft.WindowsDesktop.App.Runtime.win-x64"];
            if (required.Any(s => !notices.Contains(s, StringComparison.Ordinal))) return 4;
            var sandbox = Directory.CreateTempSubdirectory("FastTranslate-Package-");
            try
            {
                if (install) return Exercise(source, stream, sandbox.FullName);
                using var window = new Probe(true, Path.Combine(sandbox.FullName, "settings.json"));
                window.ShowMainWindow();
                var surface = window.View;
                bool loaded = surface.ProductVersion.Text == "FastTranslate " + Setup.InstallVersion && surface.BrandIcon.Source != null;
                window.ExitApplication();
                return loaded ? 0 : 5;
            }
            finally { sandbox.Delete(true); }
        }
        catch (Exception) { return 1; }
    }

    private static int Exercise(string source, Stream notices, string root)
    {
        var settings = Path.Combine(root, "FastTranslate", "settings.json");
        var saved = new ResidentSettings { Highlight = true, Drag = true, Theme = 2, SaveMeetings = true };
        if (!saved.Save(settings)) return 6;
        string[] folders = [Path.Combine(root, "Desktop"), Path.Combine(root, "Start Menu")];
        string Install(string version)
        {
            notices.Position = 0;
            return Setup.Install(source, notices, Path.Combine(root, "Programs", "FastTranslate", version), folders);
        }
        string previous = Install("previous");
        string link = Path.Combine(folders[0], "FastTranslate.lnk");
        var oldLink = File.ReadAllBytes(link);
        string destination = Path.Combine(root, "Programs", "FastTranslate", Setup.InstallVersion);
        bool failed = false;
        notices.Position = 0;
        try { Setup.Install(source, notices, destination, [folders[0], previous]); }
        catch (IOException) { failed = true; }
        if (!failed || !File.ReadAllBytes(link).SequenceEqual(oldLink)) return 6;
        string target = Install(Setup.InstallVersion);
        if (Install(Setup.InstallVersion) != target || !File.Exists(previous) || ResidentSettings.Load(settings) != saved)
            return 6;
        dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true)!)!;
        foreach (var folder in folders)
        {
            string shortcut = (string)shell.CreateShortcut(Path.Combine(folder, "FastTranslate.lnk")).TargetPath;
            if (!string.Equals(shortcut, target, StringComparison.OrdinalIgnoreCase)) return 7;
        }
        using var child = Process.Start(new ProcessStartInfo(target, "--check-startup")
            { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(target)! })!;
        if (child.WaitForExit(60_000)) return child.ExitCode;
        child.Kill();
        child.WaitForExit();
        return 8;
    }
}

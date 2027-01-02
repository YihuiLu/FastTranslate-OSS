using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using FastTranslate.Windows;

internal static partial class Program
{
    // Run two preverified release artifacts in a disposable installation, without touching the user's shortcuts.
    // 在临时安装目录运行两份预先核验的发行包，不更改当前用户的快捷方式。
    private static int CheckReleaseUpgrade(string previous, string fromDigest, string candidate, string toDigest)
    {
        static bool Matches(string path, string digest)
        {
            using var file = File.OpenRead(path);
            return Convert.ToHexString(SHA256.HashData(file)).Equals(digest, StringComparison.OrdinalIgnoreCase);
        }
        static void Start(string path)
        {
            using var process = Process.Start(new ProcessStartInfo(path, "--check-startup")
                { UseShellExecute = true, WorkingDirectory = Path.GetDirectoryName(path)! });
            if (process == null || !process.WaitForExit(60_000) || process.ExitCode != 0)
                throw new InvalidOperationException();
        }

        string? prior = FileVersionInfo.GetVersionInfo(previous).ProductVersion;
        if (prior == null || !ReleasePackage.IsNewer(Setup.UpdateTag, prior) ||
            FileVersionInfo.GetVersionInfo(candidate).ProductVersion != Setup.Version ||
            !Matches(previous, fromDigest) || !Matches(candidate, toDigest)) return 2;
        var sandbox = Directory.CreateTempSubdirectory("FT-Upgrade-");
        try
        {
            var root = sandbox.FullName;
            string[] folders = [Path.Combine(root, "Desktop"), Path.Combine(root, "Start Menu")];
            string Install(string source, string digest, string version, Action<string> boot)
            {
                using var notices = File.OpenRead(Path.Combine(Path.GetDirectoryName(source)!, "ThirdPartyNotices.txt"));
                return Setup.Install(source, notices, Path.Combine(root, "Programs", "FastTranslate", version), folders,
                    path =>
                    {
                        if (!Matches(path, digest)) throw new InvalidDataException();
                        boot(path);
                    });
            }
            string old = Install(previous, fromDigest, prior, Start);
            Check(File.Exists(old), "previous package installed and startup check passed: " + prior);
            string profile = Path.Combine(root, "profile");
            string settingsPath = Path.Combine(profile, "settings.json");
            var settings = new ResidentSettings { Theme = 2, Drag = true, Highlight = true, LocalRecognition = true };
            var draft = new DraftStore(profile);
            var now = DateTimeOffset.UtcNow;
            draft.Save(new Draft(now, RestartSample), now);
            Check(settings.Save(settingsPath), "isolated preferences and encrypted draft prepared");
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true)!)!;
            bool PointsTo(string expected) => folders.All(f =>
                (string)shell.CreateShortcut(Path.Combine(f, "FastTranslate.lnk")).TargetPath == expected);
            bool failed = false;
            try { Install(candidate, toDigest, Setup.InstallVersion, _ => throw new IOException()); }
            catch (IOException) { failed = true; }
            Check(failed && PointsTo(old) && Matches(old, fromDigest),
                "simulated launch failure rolled back both shortcuts and retained the old package");
            Start(old);
            string next = Install(candidate, toDigest, Setup.InstallVersion, Start);
            Check(PointsTo(next) && Matches(old, fromDigest) && Matches(next, toDigest),
                "candidate started and both shortcuts switched after retry: " + Setup.InstallVersion);
            Check(ResidentSettings.Load(settingsPath) == settings && draft.Restore(DateTimeOffset.UtcNow)?.Text == RestartSample,
                "isolated preferences and encrypted draft survived both transactions");
            return 0;
        }
        finally { sandbox.Delete(true); }
    }
}

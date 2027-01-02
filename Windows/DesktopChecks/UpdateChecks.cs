using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using FastTranslate.Windows;
using Forms = System.Windows.Forms;

internal static partial class Program
{
    private sealed class UpdatesFixture : HttpMessageHandler
    {
        internal List<Uri> Calls { get; } = [];
        internal byte[] Feed = [];
        internal byte[] Installer = [];
        internal string? Event;
        internal bool BlockMirror, RedirectFeed, FailCount;

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            var url = request.RequestUri!;
            Calls.Add(url);
            if (request.Headers.Authorization != null || request.Headers.Contains("Cookie") || request.Headers.Any())
                throw new InvalidOperationException();
            static HttpResponseMessage Redirect(string address) => new(HttpStatusCode.Redirect)
                { Headers = { Location = new Uri(address) } };
            if (url.AbsoluteUri == "https://translate.maker3dtech.com/updates/v1.json" && request.Method == HttpMethod.Get)
                return RedirectFeed ? Redirect("https://example.org/update") :
                    new(HttpStatusCode.OK) { Content = new ByteArrayContent(Feed) };
            if (url.AbsoluteUri == "https://translate.maker3dtech.com/api/v1/count" && request.Method == HttpMethod.Post &&
                request.Content?.Headers.ContentType?.MediaType == "application/json")
            {
                using var json = JsonDocument.Parse(await request.Content.ReadAsByteArrayAsync(token));
                var item = json.RootElement;
                if (item.EnumerateObject().Count() != 3 || item.GetProperty("platform").GetString() != "windows"
                    || item.GetProperty("version").GetString() != Setup.Version) throw new InvalidOperationException();
                Event = item.GetProperty("event").GetString();
                return new(FailCount ? HttpStatusCode.ServiceUnavailable : HttpStatusCode.NoContent);
            }
            if (url.Host == "github.com") return Redirect("http://github.com/unsigned");
            if (url.Host == "gitee.com")
                return Redirect(BlockMirror ? "https://unknown.example.org/file" : "https://foruda.gitee.com/fixture");
            if (url.Host == "foruda.gitee.com") return new(HttpStatusCode.OK) { Content = new ByteArrayContent(Installer) };
            throw new InvalidOperationException();
        }
    }

    private static async Task CheckUpdates()
    {
        var directory = Directory.CreateTempSubdirectory("FT-updates-");
        const string digest = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef";
        try
        {
            var example = ReleasePackage.Validate(1, "2.10.0", "v2.10.0-beta.2", 200, digest);
            Check(example.NewerThan("2.9.10") && !example.NewerThan("2.10.0") && !example.NewerThan("3.0.0"),
                "numeric versions never offer a downgrade or reinstall");
            Check(example.NewerThan("v2.10.0-beta.1") && !example.NewerThan("v2.10.0-beta.2") &&
                !example.NewerThan("v2.10.0-beta.10") &&
                ReleasePackage.IsNewer("v2.10.0-beta.10", "2.10.0-beta.2") &&
                ReleasePackage.IsNewer("v2.10.0", "2.10.0-beta.999") &&
                !ReleasePackage.IsNewer("v2.10.0-beta.10", "2.10.0") &&
                !ReleasePackage.IsNewer("v2.10.0-beta.02", "v2.10.0-beta.1"),
                "ordered beta sequence and stable precedence, no beta rollback");
            Check(Setup.UpdateTag == "v" + Setup.InstallVersion && Setup.UpdateTag.StartsWith("v" + Setup.Version),
                "build tag matches the installed release directory");
            foreach (string badNotes in new[] { "hidden\u202E", new string('x', 801) })
            {
                try { ReleasePackage.Validate(1, "2.10.0", example.Tag, 200, digest, badNotes); throw new InvalidOperationException(); }
                catch (InvalidDataException) { }
            }
            foreach (string invalid in new[] { "v2.10.0-beta.0", "v2.10.0/other", "v2.10.0-beta.2\n", "v2.9.1" })
            {
                try { ReleasePackage.Validate(1, "2.10.0", invalid, 32, digest); throw new InvalidOperationException(); }
                catch (InvalidDataException) { }
            }
            Check(example.Source(false).AbsoluteUri == "https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v2.10.0-beta.2/FastTranslate-Setup-2.10.0-x64.exe" &&
                example.Source(true).Host == "gitee.com", "only fixed release paths and strict version tags");
            var clock = DateTimeOffset.Now;
            var state = new UpdateState(true, clock, null, null);
            Check(!state.Due(clock.AddHours(23.9)) && state.Due(clock.AddHours(25)) &&
                state.EventFor("1.0.0") == "first" && (state with { Version = "1.0.0" }).EventFor("1.0.0") == "active" &&
                (state with { Version = "1.0.0" }).EventFor("1.1.0") == "upgrade",
                "daily gate and aggregate event selection");
            var snoozed = state with { DismissedTag = example.Tag, RemindAfter = clock.AddDays(1) };
            Check(snoozed.Suppressed(example.Tag, clock) && !snoozed.Suppressed(example.Tag, clock.AddDays(1)) &&
                !snoozed.Suppressed("v2.10.0", clock), "reminders expire and cannot hide a newer release");
            var fake = new UpdatesFixture();
            using var client = new HttpClient(fake);
            var service = new UpdateService(directory.FullName, client);
            service.Enable(false);
            Check(await service.CheckAsync(true, default) == null && fake.Calls.Count == 0 &&
                !new UpdateService(directory.FullName, client).Enabled, "opt-out persists and sends nothing");
            service.Enable(true);
            fake.Feed = JsonSerializer.SerializeToUtf8Bytes(new
            {
                payload = Convert.ToBase64String("not a document"u8), signature = Convert.ToBase64String(new byte[384])
            });
            try { await service.CheckAsync(true, default); throw new InvalidOperationException(); }
            catch (InvalidDataException) { }
            service = new UpdateService(directory.FullName, client);
            Check(await service.CheckAsync(true, default) == null && fake.Calls.Count == 1 &&
                fake.Event == null, "signature checked before parsing and failed attempt throttled across restarts");
            fake.RedirectFeed = true;
            try { await service.CheckAsync(false, default); throw new InvalidOperationException(); }
            catch (InvalidDataException) { }
            fake.RedirectFeed = false;
            fake.Feed = new byte[ReleasePackage.FeedLimit + 1];
            try { await service.CheckAsync(false, default); throw new InvalidOperationException(); }
            catch (InvalidDataException) { }
            Check(fake.Calls.Count == 3 && fake.Event == null, "manual checks bypass schedule but reject redirects and huge envelopes");
            if (Environment.GetEnvironmentVariable("FT_SIGNED_UPDATE_FIXTURES") is not { } folder) return;

            // Read release-team fixtures only from the explicit test folder. Never ship a signed future feed.
            // 仅从指定测试目录读取发布团队提供的样本，未来版本的签名清单不随代码分发。
            string path = Path.Combine(directory.FullName, "updates.json");
            fake.Feed = File.ReadAllBytes(Path.Combine(folder, "feed.json"));
            Check(await service.CheckAsync(false, default) == null && fake.Event == null,
                "valid current signed version, manual check sends no counts");
            fake.Feed = File.ReadAllBytes(Path.Combine(folder, "future.json"));
            fake.Installer = File.ReadAllBytes(Path.Combine(folder, "fixture.txt"));
            var release = await service.CheckAsync(false, default) ?? throw new InvalidOperationException();
            Check(fake.Event == null, "new signed version detected without installation or reporting");
            service.Dismiss(release.Tag, true);
            Check(UpdateState.Load(path).Suppressed(release.Tag, clock.AddMonths(1)) &&
                await service.CheckAsync(false, default) == release && fake.Event == null,
                "skipping persists but manual checks still offer that exact release without reporting");
            new UpdateState(true, null, null, null, release.Tag).Save(path);
            service = new UpdateService(directory.FullName, client);
            Check(await service.CheckAsync(true, default) == null, "skip suppresses only automatic offers");
            foreach (var pair in new[] { ((string?)null, "first"), (Setup.Version, "active"), ("0.0.0", "upgrade") })
            {
                new UpdateState(true, null, null, pair.Item1).Save(path);
                service = new UpdateService(directory.FullName, client);
                fake.Event = null;
                Check(await service.CheckAsync(true, default) == release && fake.Event == pair.Item2 &&
                    !UpdateState.Load(path).Due(clock) && UpdateState.Load(path).Version == Setup.Version,
                    "one aggregate event and only three fields: " + pair.Item2);
            }
            new UpdateState(true, null, null, null).Save(path);
            service = new UpdateService(directory.FullName, client);
            fake.FailCount = true;
            Check(await service.CheckAsync(true, default) == release && UpdateState.Load(path).Version == null,
                "reporting failure does not block the update or mark the event accepted");
            using var original = JsonDocument.Parse(fake.Feed);
            var changed = Convert.FromBase64String(original.RootElement.GetProperty("payload").GetString()!);
            changed[^1] ^= 1;
            fake.Feed = JsonSerializer.SerializeToUtf8Bytes(new
            {
                payload = Convert.ToBase64String(changed), signature = original.RootElement.GetProperty("signature")
            });
            try { await service.CheckAsync(false, default); throw new InvalidOperationException(); }
            catch (InvalidDataException) { Check(true, "signature rejects tampered signed bytes"); }
            var progress = new Progress<int>();
            fake.BlockMirror = true;
            try { await service.DownloadAsync(release, progress, default); throw new InvalidOperationException(); }
            catch (InvalidDataException) { }
            Check(fake.Calls.All(uri => uri.Scheme == "https" && uri.Host != "unknown.example.org"),
                "installer blocks non-HTTPS and unknown redirect targets");
            fake.BlockMirror = false;
            fake.Installer[0] ^= 1;
            try { await service.DownloadAsync(release, progress, default); throw new InvalidOperationException(); }
            catch (InvalidDataException) { }
            Check(directory.GetFiles("*", SearchOption.AllDirectories).All(file => file.Name == "updates.json"),
                "wrong package hash leaves no installer or partial file");
            fake.Installer[0] ^= 1;
            var saved = await service.DownloadAsync(release, progress, default);
            Check(File.ReadAllBytes(saved).SequenceEqual(fake.Installer) &&
                File.ReadAllText(saved + ":Zone.Identifier").Contains("ZoneId=3"),
                "verified fallback download preserves Internet security zone without running an installer");
        }
        finally { directory.Delete(true); }
    }

    private static void CheckUpdateWindow()
    {
        var directory = Directory.CreateTempSubdirectory("FT-update-ui-");
        try
        {
            var fake = new UpdatesFixture();
            using var client = new HttpClient(fake);
            var service = new UpdateService(directory.FullName, client);
            service.Enable(false);
            using var form = new Probe(true, Path.Combine(directory.FullName, "settings.json"));
            form.InitializeUpdates(service);
            form.ShowMainWindow();
            var view = form.View;
            Press(view.OpenSettings);
            Press(view.AboutTab);
            Check(view.AutomaticUpdates.IsChecked == false && view.CheckUpdate.IsVisible && fake.Calls.Count == 0,
                "disabled update switch restores without a network request");
            if (Environment.GetEnvironmentVariable("FT_SIGNED_UPDATE_FIXTURES") is { } folder)
            {
                fake.Feed = File.ReadAllBytes(Path.Combine(folder, "future.json"));
                Press(view.CheckUpdate);
                var timeout = Stopwatch.StartNew();
                while (!view.CheckUpdate.IsEnabled && timeout.ElapsedMilliseconds < 2000) Forms.Application.DoEvents();
                Check(view.DownloadUpdate.IsVisible && fake.Calls.Count == 1 && fake.Event == null,
                    "manual update reveals a user-controlled download with no reporting");
                Press(view.SnoozeUpdate);
                Check(!view.DownloadUpdate.IsVisible && UpdateState.Load(Path.Combine(directory.FullName, "updates.json")).RemindAfter > DateTimeOffset.Now,
                    "later hides the current offer until the next day");
                Press(view.CheckUpdate);
                timeout.Restart();
                while (!view.CheckUpdate.IsEnabled && timeout.ElapsedMilliseconds < 2000) Forms.Application.DoEvents();
                Press(view.OpenText);
                Check(view.UpdateBar.IsVisible, "home notice makes the available update discoverable");
                Press(view.ViewUpdate);
                Check(view.About.IsVisible && view.DownloadUpdate.IsVisible && view.ReleaseNotes.Text.Length != 0,
                    "notice opens the verified release notes and update action");
                if (Environment.GetEnvironmentVariable("FT_CAPTURE_TEST_VIEWS") == "1")
                {
                    form.ClientSize = form.LogicalToDeviceUnits(new System.Drawing.Size(1080, 800));
                    Forms.Application.DoEvents();
                    view.UpdateLayout();
                    var image = new RenderTargetBitmap((int)view.ActualWidth, (int)view.ActualHeight, 96, 96, PixelFormats.Pbgra32);
                    image.Render(view);
                    var png = new PngBitmapEncoder();
                    png.Frames.Add(BitmapFrame.Create(image));
                    using var output = File.Create("windows-update-fixture.png");
                    png.Save(output);
                }
            }
            view.SourceText.Text = "Private unsent text";
            Check(form.CanRestartForUpdate() && new DraftStore(directory.FullName).Restore(DateTimeOffset.UtcNow)?.Text == view.SourceText.Text,
                "update restart verifies an encrypted draft can be restored");
            view.KeepDraft.IsChecked = false;
            Check(!form.CanRestartForUpdate(), "unsaved plaintext blocks automatic restart");
            view.SourceText.Clear();
            view.Glossary.Text = "new text";
            Check(!form.CanRestartForUpdate(), "unsaved terminology blocks automatic restart");
            view.Glossary.Clear();
            var captions = form.EnsureCaptions();
            bool blocked = false;
            var options = new CaptionOptions(-1, true, "系统声音", 1, TranslationModel.Flash, TranslationDirection.Auto,
                false, false, TranslationDomain.General, new LocalSpeechOptions(LocalSpeechModel.Models[0], false), true);
            captions.BeginSession(options, "", null, (_, _) =>
            {
                blocked = !form.CanRestartForUpdate() && !view.UpdateBar.IsVisible;
                captions.StartOrStop();
                return Task.CompletedTask;
            });
            Check(blocked && !captions.Running, "an active meeting blocks both update prompts and application restarts");
            form.ExitApplication();
        }
        finally { directory.Delete(true); }
    }
}

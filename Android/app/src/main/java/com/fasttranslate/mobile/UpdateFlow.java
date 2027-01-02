package com.fasttranslate.mobile;

import android.app.ActivityManager;
import android.app.AlertDialog;
import android.app.DownloadManager;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.provider.Settings;
import android.view.View;
import android.widget.TextView;
import java.util.Locale;

final class UpdateFlow {
    static final int INSTALL_SOURCE = 25;
    private final MainActivity app;
    private final TextView badge;
    private final DraftStore drafts;
    private final SharedPreferences prefs;
    private boolean checking, permissionResult;

    UpdateFlow(MainActivity app, TextView badge, DraftStore drafts) {
        this.app = app;
        this.badge = badge;
        this.drafts = drafts;
        prefs = Prefs.get(app);
    }

    void returnedFromSettings() { permissionResult = true; }

    void resume(Intent intent) {
        render();
        boolean returning = permissionResult;
        permissionResult = false;
        AppUpdates.restore(prefs, release -> app.runOnUiThread(() -> {
            if (!app.canUpdate()) return;
            render();
            if (returning && release != null && AppUpdates.hasDownload(prefs, release)) {
                if (app.getPackageManager().canRequestPackageInstalls()) start(release);
                else fallback("没有授予安装权限，应用不会自行安装。");
            }
        }));
        if (!returning && !BuildConfig.DEBUG && Intent.ACTION_MAIN.equals(intent.getAction())
                && intent.hasCategory(Intent.CATEGORY_LAUNCHER)
                && !ActivityManager.isRunningInUserTestHarness() && !ActivityManager.isUserAMonkey()
                && app.canUpdate() && prefs.getBoolean(AppUpdates.ENABLED, true)) {
            AppUpdates.check(prefs, true, ignored -> app.runOnUiThread(this::render));
        }
    }

    void render() {
        var release = AppUpdates.available;
        boolean visible = app.canUpdate() && AppUpdates.visible(prefs, release);
        badge.setVisibility(visible ? View.VISIBLE : View.GONE);
        if (!visible) return;
        badge.setText(AppUpdates.isDownloading() ? "校验中…" :
                AppUpdates.hasDownload(prefs, release) ? "安装新版" : "有新版");
        badge.setContentDescription("更新到 " + release.tag());
    }

    void check() {
        if (!app.canUpdate()) { app.toast("请先结束当前同传"); return; }
        if (checking || AppUpdates.isDownloading()) { app.toast("更新任务正在进行"); return; }
        checking = true;
        app.toast("正在检查更新…");
        AppUpdates.check(prefs, false, message -> app.runOnUiThread(() -> {
            checking = false;
            if (!app.canUpdate()) return;
            render();
            if (message.isEmpty()) offer();
            else app.toast(message);
        }));
    }

    void offer() {
        var release = AppUpdates.available;
        if (release == null || !app.canUpdate() || AppUpdates.isDownloading()) return;
        String notes = release.notes().trim();
        String details = notes.isEmpty() ? "" : notes + "\n\n";
        if (!drafts.enabled()) details += "草稿保护已关闭，请先另存未翻译的文字。\n";
        details += AppUpdates.hasDownload(prefs, release) ? "将重新校验已下载的安装包。" :
                String.format(Locale.ROOT, "安装包 %.1f MB，优先从 GitHub 下载，失败时尝试 Gitee。", release.size() / 1048576.0);
        new AlertDialog.Builder(app).setTitle("更新到 " + release.tag())
                .setMessage(details + "校验通过后由你在系统中确认安装。")
                .setNeutralButton("跳过此版", (dialog, which) -> defer(release, true))
                .setNegativeButton("明天提醒", (dialog, which) -> defer(release, false))
                .setPositiveButton("立即更新", (dialog, which) -> start(release)).show();
    }

    private void defer(AndroidRelease release, boolean skip) {
        AppUpdates.defer(prefs, release, skip);
        render();
        app.toast(skip ? "已跳过此版，仍可在设置中手动检查" : "将在 24 小时后再次提醒");
    }

    private void start(AndroidRelease release) {
        if (!app.canUpdate() || !release.equals(AppUpdates.available)) return;
        AppUpdates.accept(prefs);
        boolean started = AppUpdates.download(app.getContentResolver(), prefs, release,
                uri -> app.runOnUiThread(() -> {
                    if (!app.canUpdate() || !release.equals(AppUpdates.available)) return;
                    render();
                    if (uri == null) { app.toast("下载或校验失败，请稍后重试"); return; }
                    drafts.beforeUpdate(saved -> {
                        if (!app.canUpdate() || !release.equals(AppUpdates.available)) return;
                        if (!saved) { app.toast("草稿尚未保存，请先保存或复制原文"); return; }
                        install(uri);
                    });
                }));
        render();
        if (started) app.toast(AppUpdates.hasDownload(prefs, release) ? "正在校验安装包…" : "正在下载并校验安装包…");
    }

    private void install(Uri uri) {
        if (!app.getPackageManager().canRequestPackageInstalls()) {
            new AlertDialog.Builder(app).setTitle("允许安装本次更新")
                    .setMessage("请为 FastTranslate 开启「允许来自此来源的应用」，返回后确认更新。安装完成后可关闭该权限。也可以改用文件管理器安装。")
                    .setNegativeButton("稍后", null)
                    .setNeutralButton("打开下载目录", (dialog, which) -> downloads())
                    .setPositiveButton("去授权", (dialog, which) -> {
                        if (!app.canUpdate()) return;
                        try {
                            app.startActivityForResult(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:" + app.getPackageName())), INSTALL_SOURCE);
                        } catch (RuntimeException unavailable) {
                            fallback("此设备无法打开应用安装权限设置。");
                        }
                    }).show();
            return;
        }
        try {
            app.startActivity(new Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
        } catch (RuntimeException unavailable) {
            fallback("系统安装程序暂不可用。");
        }
    }

    private void fallback(String reason) {
        new AlertDialog.Builder(app).setTitle("安装包已校验")
                .setMessage(reason + "可在系统「下载」中打开此版本的 FastTranslate 安装包，选择「更新」。请勿卸载旧版。")
                .setNegativeButton("稍后", null)
                .setPositiveButton("打开下载目录", (dialog, which) -> downloads()).show();
    }

    private void downloads() {
        if (!app.canUpdate()) return;
        try { app.startActivity(new Intent(DownloadManager.ACTION_VIEW_DOWNLOADS)); }
        catch (RuntimeException unavailable) { app.toast("请在文件管理器中打开「下载」目录"); }
    }
}

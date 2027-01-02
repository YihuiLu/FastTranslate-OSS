package com.fasttranslate.mobile;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.media.projection.MediaProjectionManager;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import java.util.*;
import static com.fasttranslate.mobile.Ui.*;

public final class MainActivity extends Activity implements Session.Observer {
    private static final int AUDIO = 21, SCREEN = 22, FLOAT = 23, EXPORT = 24;
    private final Session session = Session.instance;
    private final Handler main = new Handler(Looper.getMainLooper());
    private SharedPreferences prefs;
    private Ui ui;
    private Panels panels;
    private LinearLayout root, page, panel, bottom, empty, serviceBar;
    private TextView language, source, status, clock, start, title, hint, timer, service, cost, setup;
    private ImageView overlay, speaker;
    private Ui.Wave hero, meter;
    private Transcript transcript;
    private boolean pendingOverlay, starting, moveOnOverlay, resumed, manualUpdate;
    private TextView update;
    private long exportId;
    private int renderedAction = -1;
    private final Runnable tick = new Runnable() {
        public void run() {
            clock.setText(Session.clock(session.elapsed()));
            main.postDelayed(this, 500);
        }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        prefs = Prefs.get(this);
        pendingOverlay = state != null && state.getBoolean("overlay");
        boolean night = (getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
        int theme = prefs.getInt("theme", 0);
        if (theme != 0) night = theme == 2;
        if (night) setTheme(android.R.style.Theme_Material_NoActionBar);
        ui = new Ui(this, night);
        exportId = state == null ? 0 : state.getLong("export");
        panels = new Panels(this, ui);
        root = ui.box(true);
        root.setBackgroundColor(ui.page);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                var safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                v.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return insets;
            });
            getWindow().getDecorView();
            var controller = getWindow().getInsetsController();
            int light = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            if (controller != null) controller.setSystemBarsAppearance(night ? 0 : light, light);
        }
        boolean compact = getResources().getConfiguration().screenHeightDp < 560;
        page = ui.add(root, ui.box(true), MATCH, MATCH, 0);
        ui.pad(page, 16, compact ? 3 : 12);
        LinearLayout header = ui.add(page, ui.box(false), MATCH, compact ? 40 : 52, 0);
        ImageView logo = ui.add(header, new ImageView(this), 32, 32, 0);
        logo.setImageResource(R.drawable.ft_brand);
        logo.setBackground(ui.shape(ui.card, 9));
        logo.setClipToOutline(true);
        ui.gap(header, 10);
        TextView brand = ui.add(header, ui.label("FastTranslate", 21, ui.ink, true), 0, WRAP, 1);
        brand.setLetterSpacing(-.035f);
        brand.setTypeface(Typeface.DEFAULT_BOLD);
        update = ui.add(header, ui.button("有新版", 0, ui.accent, ui.tint, this::offerUpdate), WRAP, 38, 0);
        update.setTextSize(13);
        ui.pad(update, 8, 0);
        update.setVisibility(View.GONE);
        ui.add(header, ui.tool(R.drawable.history, "翻译记录", ui.ink, 0, panels::history), 46, 46, 0);
        ui.add(header, ui.tool(R.drawable.sliders, "设置", ui.ink, 0, panels::settings), 46, 46, 0);
        ui.gap(page, compact ? 3 : 14);
        panel = ui.add(page, ui.box(true), MATCH, 0, 1);
        var border = ui.shape(ui.card, 26);
        border.setStroke(ui.dp(1), ui.line);
        panel.setBackground(border);
        panel.setClipToOutline(true);
        LinearLayout tools = ui.add(panel, ui.box(false), MATCH, compact ? 48 : 70, 0);
        ui.pad(tools, 12, 0);
        language = ui.add(tools, ui.button("", 0, ui.ink, 0, () -> whenIdle(panels::language)), 0, MATCH, 1);
        language.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        language.setMaxLines(2);
        language.setAutoSizeTextTypeUniformWithConfiguration(12, 17, 1, android.util.TypedValue.COMPLEX_UNIT_SP);
        language.setCompoundDrawables(null, null, ui.icon(R.drawable.down, ui.muted, 16), null);
        language.setCompoundDrawablePadding(ui.dp(6));

        speaker = ui.add(tools, ui.tool(R.drawable.voice, "语音播报", ui.muted, 0, panels::speech), 44, 44, 0);
        ui.add(tools, ui.tool(R.drawable.display, "字幕显示", ui.ink, 0, panels::display), 44, 44, 0);
        ScrollView idle = ui.add(panel, new ScrollView(this), MATCH, 0, 1);
        idle.setFillViewport(true);
        empty = ui.box(true);
        idle.addView(empty);
        empty.setGravity(Gravity.CENTER);
        TextView tag = ui.add(empty, ui.label("AI 同传", 14, ui.accent, true), WRAP, WRAP, 0);
        tag.setBackground(ui.shape(ui.tint, 16));
        ui.pad(tag, 14, 5);
        if (compact) tag.setVisibility(View.GONE);
        ui.gap(empty, compact ? 0 : 19);
        hero = ui.add(empty, new Ui.Wave(this), 225, compact ? 34 : 100, 0);
        ui.gap(empty, compact ? 2 : 20);
        title = ui.add(empty, ui.label("", 21, ui.ink, true), MATCH, WRAP, 0);
        title.setGravity(Gravity.CENTER);
        hint = ui.add(empty, ui.label("", 14, ui.muted, false), MATCH, WRAP, 0);
        hint.setGravity(Gravity.CENTER);
        ui.pad(hint, 12, 8);
        setup = ui.add(empty, ui.button("先体验离线示例", 0, ui.accent, ui.tint, panels::demo), WRAP, 44, 0);
        ui.pad(setup, 18, 0);
        transcript = new Transcript(ui);
        ui.add(panel, transcript.root, MATCH, 0, 1);
        ui.divider(panel);
        serviceBar = ui.add(panel, ui.box(false), MATCH, compact ? 38 : 57, 0);
        ui.pad(serviceBar, 10, 0);
        service = ui.add(serviceBar, ui.button("", 0, ui.dark ? 0xff66e4b6 : 0xff06795f, 0, panels.services::open), 0, MATCH, 1);
        service.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
        service.setTextSize(13);
        service.setSingleLine();
        service.setEllipsize(android.text.TextUtils.TruncateAt.END);
        cost = ui.add(serviceBar, ui.button("费用估算  ›", 0, ui.accent, 0, panels.services::pricing), WRAP, MATCH, 0);
        cost.setTextSize(13);
        LinearLayout footer = ui.add(panel, ui.box(false), MATCH, compact ? 36 : 54, 0);
        ui.pad(footer, 18, 0);
        meter = ui.add(footer, new Ui.Wave(this), 54, 23, 0);
        ui.gap(footer, 10);
        status = ui.add(footer, ui.label("", 13, ui.muted, false), 0, MATCH, 1);
        status.setMaxLines(2);
        clock = ui.add(footer, ui.label("00:00:00", 14, ui.ink, true), WRAP, MATCH, 0);
        clock.setTypeface(Typeface.MONOSPACE);
        bottom = ui.add(page, ui.box(false), MATCH, compact ? 40 : 66, 0);
        source = ui.add(bottom, ui.button("", 0, ui.ink, 0, () -> whenIdle(panels::input)), WRAP, 44, 0);
        ui.add(bottom, new Space(this), 0, 1, 1);
        timer = ui.add(bottom, ui.button("", R.drawable.timer, ui.muted, 0, () -> whenIdle(panels::timer)), WRAP, 44, 0);
        LinearLayout actions = ui.add(page, ui.box(false), MATCH, compact ? 48 : 62, 0);
        ui.add(actions, ui.tool(R.drawable.keyboard, "输入文本翻译", ui.ink, ui.card, () -> whenIdle(panels::manual)), 56, 56, 0);
        ui.gap(actions, 12);
        start = ui.add(actions, ui.button("", 0, WHITE, PRIMARY, this::toggle), 0, MATCH, 1);
        start.setTextSize(18);
        start.setMaxLines(1);
        start.setAutoSizeTextTypeUniformWithConfiguration(13, 18, 1, android.util.TypedValue.COMPLEX_UNIT_SP);
        start.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol) alignStart();
        });
        status.setOnClickListener(v -> new AlertDialog.Builder(this).setTitle("同传状态")
                .setMessage(status.getText()).setPositiveButton("知道了", null).show());
        ui.gap(actions, 12);
        overlay = ui.add(actions, ui.tool(R.drawable.floatwin, "悬浮字幕", ui.ink, ui.card, this::floating), 56, 56, 0);
        setContentView(root);
    }

    private void whenIdle(Runnable action) {
        if (session.active || starting) toast("请先结束当前同传");
        else action.run();
    }

    @Override public void onStart() {
        super.onStart();
        session.watch(this);
        changed();
        tick.run();
    }

    @Override protected void onResume() {
        super.onResume();
        resumed = true;
        showUpdate();
        if (session.overlay && !moveOnOverlay) command(LiveService.RETURN);
        if (!BuildConfig.DEBUG && Intent.ACTION_MAIN.equals(getIntent().getAction())
                && getIntent().hasCategory(Intent.CATEGORY_LAUNCHER)
                && !ActivityManager.isRunningInUserTestHarness() && !ActivityManager.isUserAMonkey()
                && canUpdate() && prefs.getBoolean(AppUpdates.ENABLED, true)) {
            AppUpdates.check(prefs, true, ignored -> main.post(this::showUpdate));
        }
    }

    @Override protected void onPause() {
        resumed = false;
        super.onPause();
    }

    private boolean canUpdate() {
        return resumed && !isFinishing() && !isDestroyed() && !session.active && !session.finishing && !starting;
    }

    private void showUpdate() {
        update.setVisibility(canUpdate() && AppUpdates.available != null ? View.VISIBLE : View.GONE);
    }

    void checkUpdate() {
        if (!canUpdate()) { toast("请先结束当前同传"); return; }
        if (manualUpdate) return;
        manualUpdate = true;
        toast("正在检查更新…");
        AppUpdates.check(prefs, false, message -> main.post(() -> {
            manualUpdate = false;
            if (!canUpdate()) return;
            showUpdate();
            if (message.isEmpty()) offerUpdate();
            else toast(message);
        }));
    }

    private void offerUpdate() {
        var release = AppUpdates.available;
        if (!canUpdate() || release == null) return;
        new AlertDialog.Builder(this).setTitle("发现新版 " + release.tag())
                .setMessage("从 GitHub 或 Gitee 下载到系统「下载」目录。核对签名清单和安装包后，由你手动确认安装。")
                .setNegativeButton("稍后", null)
                .setPositiveButton("下载更新", (dialog, which) -> {
                    if (!canUpdate()) return;
                    boolean started = AppUpdates.download(getContentResolver(), release,
                            saved -> main.post(() -> downloaded(release, saved)));
                    toast(started ? "正在下载并校验安装包…" : "正在下载更新");
                }).show();
    }

    private void downloaded(AndroidRelease release, boolean saved) {
        if (!canUpdate()) return;
        if (!saved) { toast("下载或校验失败，请稍后重试"); return; }
        new AlertDialog.Builder(this).setTitle("安装包已校验")
                .setMessage("请先保存工作。在系统「下载」目录中打开 " + release.name() + "，选择更新。请保留旧版应用和数据。")
                .setNegativeButton("稍后", null)
                .setPositiveButton("打开下载目录", (dialog, which) -> {
                    try { startActivity(new Intent(DownloadManager.ACTION_VIEW_DOWNLOADS)); }
                    catch (ActivityNotFoundException missing) { toast("请在文件管理器中打开「下载」目录"); }
                }).show();
    }

    @Override public void onStop() {
        panels.drafts.flush();
        session.remove(this);
        root.setKeepScreenOn(false);
        main.removeCallbacks(tick);
        super.onStop();
    }
    @Override protected void onSaveInstanceState(Bundle state) {
        state.putBoolean("overlay", pendingOverlay);
        state.putLong("export", exportId);
        super.onSaveInstanceState(state);
    }

    @Override public void onDestroy() {
        panels.close();
        super.onDestroy();
    }

    @Override public void changed() {
        root.setKeepScreenOn(session.keepScreenOn(prefs.getBoolean(Prefs.KEEP_SCREEN_ON, true)));
        if (session.active || !session.status.isEmpty()) starting = false;
        LanguagePlan plan = Prefs.plan(prefs, true);
        language.setText(plan.title());
        showUpdate();
        int input = prefs.getInt("input", 0);
        source.setText(Panels.sources[input]);
        source.setCompoundDrawables(ui.icon(input == 2 ? R.drawable.phone : R.drawable.mic, ui.accent, 20),
                null, ui.icon(R.drawable.down, ui.muted, 17), null);
        source.setCompoundDrawablePadding(ui.dp(7));
        int minutes = prefs.getInt("timer", 0);
        timer.setText(minutes == 0 ? "定时" : minutes + " 分钟");
        boolean speaking = input != 2 && (plan.bidirectional() && prefs.getBoolean("speak_" + plan.first().code, false)
                || prefs.getBoolean("speak_" + plan.second().code, false));
        speaker.setImageDrawable(ui.icon(speaking ? R.drawable.voice : R.drawable.mute, speaking ? ui.accent : ui.muted, 22));
        boolean active = session.active;
        boolean blank = session.lines.isEmpty();
        ((View) empty.getParent()).setVisibility(blank ? View.VISIBLE : View.GONE);
        transcript.root.setVisibility(blank ? View.GONE : View.VISIBLE);
        title.setText(active ? (session.finishing ? "正在收尾" : session.status) : "准备好，开始对话");
        hint.setText(active && input == 2 ? "请播放允许录制的媒体" : plan.hint());
        boolean configured = Prefs.credentials(this).configured();
        if (!active && !configured) {
            title.setText("开始你的第一次同传");
            hint.setText("请自行申请百炼密钥，按量付费，软件不加价。");
        }
        setup.setVisibility(!configured && blank && !active ? View.VISIBLE : View.GONE);
        serviceBar.setVisibility(active ? View.GONE : View.VISIBLE);
        String provider = !configured ? "配置 API 密钥  ›" : Prefs.custom(prefs)
                ? "百炼识别 · " + Prefs.providerName(prefs) + "  ›"
                : "● 百炼直连 · " + (prefs.getBoolean("plus", false) ? "MT Plus" : "MT Flash") + "  ›";
        service.setText(provider);
        if (!blank) transcript.render(session.meeting, session.lines, session.times, prefs);
        clock.setText(Session.clock(session.elapsed()));
        boolean showStatus = active || !session.status.isEmpty();
        ((View) status.getParent()).setVisibility(showStatus ? View.VISIBLE : View.GONE);
        status.setText(session.idleStatus.isEmpty() ? session.status : session.idleStatus);
        status.setTextColor(active ? ui.dark ? 0xff66e4b6 : 0xff06795f : ui.muted);
        if (moveOnOverlay && session.overlay) {
            moveOnOverlay = false;
            if (!moveTaskToBack(true)) command(LiveService.RETURN);
        } else if (!active) moveOnOverlay = false;
        start.setEnabled(!session.finishing && !starting);
        int nextAction = session.finishing ? 2 : active ? 1 : 0;
        if (renderedAction != nextAction) {
            renderedAction = nextAction;
            start.setText(session.finishing ? "正在结束…" : active ? "结束同传" : "开始同传");
            start.setCompoundDrawables(ui.icon(active ? R.drawable.stop : R.drawable.mic, WHITE, 24), null, null, null);
            start.setCompoundDrawablePadding(ui.dp(9));
            alignStart();
            ui.action(start, active ? 0xffd3374c : PRIMARY, 32, this::toggle);
        }
        if (!active) meter(0);
    }

    private void alignStart() {
        int content = Math.round(start.getPaint().measureText(start.getText().toString())) + ui.dp(35);
        int inset = Math.max(ui.dp(6), (start.getWidth() - content) / 2);
        start.setPadding(inset, 0, inset, 0);
    }
    @Override public void meter(float level) {
        hero.update(session.active, level);
        meter.update(true, level);
    }

    void toast(String text) { Toast.makeText(this, text, Toast.LENGTH_SHORT).show(); }

    private void toggle() {
        if (session.active) command(LiveService.STOP);
        else requestStart(false);
    }
    private void command(String action) { startService(new Intent(this, LiveService.class).setAction(action)); }

    private void floating() {
        if (!Settings.canDrawOverlays(this)) {
            new AlertDialog.Builder(this).setTitle("允许悬浮字幕")
                    .setMessage("允许 FastTranslate 显示在其他应用上层。授权后返回即可切换，主界面会自动退到后台。")
                    .setPositiveButton("去授权", (d, i) -> startActivityForResult(new Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + getPackageName())), FLOAT))
                    .setNegativeButton("取消", null).show();
        } else if (session.active) {
            moveOnOverlay = true;
            command(LiveService.OVERLAY);
        }
        else new AlertDialog.Builder(this).setTitle("悬浮字幕")
                .setMessage("开始同传并显示可拖动的双语字幕窗。")
                .setPositiveButton("开始同传", (d, i) -> requestStart(true)).setNegativeButton("取消", null).show();
    }

    private void requestStart(boolean floating) {
        if (starting || session.active) return;
        pendingOverlay = floating;
        try {
            if (Prefs.credentials(this).read().isEmpty()) { panels.services.open(); return; }
            Prefs.route(prefs);
        } catch (Exception e) { toast("请检查服务配置与密钥"); panels.services.open(); return; }
        if (!prefs.getBoolean("confirmed", false)) {
            new AlertDialog.Builder(this).setTitle("开始 AI 同传")
                    .setMessage("所选声音发送至阿里云百炼识别。文字和相关术语发送至 " + Prefs.textHost(prefs)
                            + " 翻译，按服务商实际用量计费。退出界面后仍会收音，请点「结束同传」停止。双语文字记录保存在本机。")
                    .setPositiveButton("继续", (d, i) -> {
                        prefs.edit().putBoolean("confirmed", true).apply();
                        permissions();
                    }).setNegativeButton("取消", null).show();
        } else permissions();
    }

    private void permissions() {
        ArrayList<String> needed = new ArrayList<>();
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED)
            needed.add(Manifest.permission.RECORD_AUDIO);
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                && !prefs.getBoolean("notifAsked", false)) {
            needed.add(Manifest.permission.POST_NOTIFICATIONS);
            prefs.edit().putBoolean("notifAsked", true).apply();
        }
        if (needed.isEmpty()) capture();
        else requestPermissions(needed.toArray(new String[0]), AUDIO);
    }

    @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] grants) {
        super.onRequestPermissionsResult(code, permissions, grants);
        if (code != AUDIO) return;
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) capture();
        else toast("需要录音权限，请在应用权限中允许录音");
    }

    private void capture() {
        if (prefs.getInt("input", 0) == 2) {
            startActivityForResult(getSystemService(MediaProjectionManager.class).createScreenCaptureIntent(), SCREEN);
        } else launch(null);
    }
    void export(long id) {
        exportId = id;
        Intent create = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                .setType("text/plain").putExtra(Intent.EXTRA_TITLE, "FastTranslate-" + id + ".txt");
        try { startActivityForResult(create, EXPORT); }
        catch (ActivityNotFoundException error) { toast("当前设备不支持文件导出"); }
    }

    @Override protected void onActivityResult(int code, int result, Intent data) {
        super.onActivityResult(code, result, data);
        if (code == SCREEN && result == RESULT_OK && data != null) launch(data);
        if (code == FLOAT && Settings.canDrawOverlays(this)) floating();
        if (code == EXPORT && result == RESULT_OK && data != null && data.getData() != null && exportId != 0) {
            long id = exportId;
            exportId = 0;
            new Thread(() -> {
                try (var output = getContentResolver().openOutputStream(data.getData())) {
                    if (output == null) throw new java.io.IOException();
                    output.write(Records.get(this).text(id).getBytes(java.nio.charset.StandardCharsets.UTF_8));
                    main.post(() -> toast("双语记录已导出"));
                } catch (Exception failure) { main.post(() -> toast("导出失败，请检查存储权限")); }
            }).start();
        }
    }

    private void launch(Intent projection) {
        starting = true;
        moveOnOverlay = pendingOverlay;
        start.setEnabled(false);
        try {
            startForegroundService(new Intent(this, LiveService.class).putExtra("capture", projection)
                    .putExtra(LiveService.OVERLAY, pendingOverlay));
        } catch (RuntimeException e) {
            starting = false;
            start.setEnabled(true);
            toast("无法启动，请在前台重新尝试");
        }
    }
}

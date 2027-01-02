package com.fasttranslate.mobile;

import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.content.Intent;
import android.net.Uri;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import static com.fasttranslate.mobile.Ui.*;
import static com.fasttranslate.mobile.TextProvider.*;

final class ServicePanels {
    private final Panels host;
    private final MainActivity app;
    private final SharedPreferences prefs;
    private final Ui ui;
    private QwenConnection probe;
    private TextView probeState;
    private final Runnable timeout = () -> complete("识别连接超时，请检查网络");

    ServicePanels(Panels host) {
        this.host = host;
        this.ui = host.ui;
        this.app = host.app;
        this.prefs = host.prefs;
    }

    private EditText secret(boolean saved) {
        host.current.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        EditText input = host.field(saved ? "留空沿用该地址的密钥" : "API Key", "", 1);
        input.setSingleLine(true);
        input.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        input.setSaveEnabled(false);
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        return input;
    }

    private void testText(TranslationRoute route, TextView state) {
        state.setText(app.getString(R.string.checking_text, route.endpoint.host()));
        host.translate(route, "Good morning.", ConversationLanguage.ENGLISH, ConversationLanguage.CHINESE,
                null, line -> state.setText(line.translation().isEmpty() ? line.heading() : "翻译可用 · " + route.endpoint.host()));
    }

    void cancelProbe() {
        host.main.removeCallbacks(timeout);
        if (probe != null) probe.close();
        probe = null;
        probeState = null;
    }

    private void complete(String message) {
        if (probeState != null) probeState.setText(message);
        cancelProbe();
    }

    private void testSpeech(String key, TextView state) {
        host.cancelRequest();
        if (!Prefs.validKey(key)) { state.setText("请先配置有效的百炼密钥"); return; }
        probeState = state;
        state.setText("正在检测实时语音识别…");
        probe = new QwenConnection(host.main, key, ConversationLanguage.ENGLISH,
                TranslationRoute.official(key, Prefs.model(prefs)), null, false, new QwenConnection.Listener() {
            public void onCloudReady() { complete("语音识别会话已建立 · 未收音"); }
            public void onLine(String id, Line line) { }
            public void onCloudFinished() { complete("识别会话已结束"); }
            public void onCloudError(String message) { complete(message); }
        });
        host.main.postDelayed(timeout, 12000);
    }

    void open() {
        if (Session.instance.active) { app.toast("请先结束同传再修改服务"); return; }
        host.sheet("翻译方案");
        TextProvider current = Prefs.provider(prefs);
        boolean saved = !host.keyValue().isEmpty();
        LinearLayout card = ui.add(host.body, ui.box(true), MATCH, WRAP, 0);
        card.setBackground(ui.shape(0xff102447, 20));
        ui.pad(card, 18, 16);
        ui.add(card, ui.label(saved ? "云端同传  ·  直连服务商" : "首次使用  ·  推荐百炼", 14, 0xff9bedd9, true), MATCH, WRAP, 0);
        ui.gap(card, 9);
        ui.add(card, ui.label("百炼识别  →  " + Prefs.providerName(prefs) + "翻译", 19, WHITE, true), MATCH, WRAP, 0);
        ui.gap(card, 9);
        ui.add(card, ui.label(!saved ? "请自行申请百炼北京区密钥，语音和文字可共用。"
                : "声音只发往百炼，文字和相关术语发往 " + Prefs.textHost(prefs) + "。", 14, 0xffd7e2fb, false), MATCH, WRAP, 0);
        if (!saved) {
            ui.gap(card, 14);
            ui.add(card, ui.button("配置百炼密钥", 0, WHITE, PRIMARY, () -> official(false)), MATCH, 46, 0);
        }
        heading("语音识别", "云端");
        option("百炼北京区", "Qwen3-ASR Flash Realtime", saved ? "已配置" : "待配置", false, () -> official(false));
        heading("文字翻译", "可随时切换");
        for (TextProvider provider : TextProvider.values()) {
            boolean active = current == provider;
            String subtitle = provider.model(prefs);
            if (provider == BAILIAN) subtitle = prefs.getBoolean("plus", false) ? "Qwen-MT Plus" : "Qwen-MT Flash";
            if (subtitle.isEmpty()) subtitle = "兼容 Chat Completions";
            boolean configured = provider.credentials(prefs).configured();
            String status = active ? (configured ? "使用中" : "待配置") : (configured ? "切换" : "配置");
            option(provider.title + (provider == BAILIAN ? " · 推荐" : ""), subtitle, status, active, () -> {
                if (provider == BAILIAN) official(true); else compatible(provider);
            });
        }
        ui.gap(host.body, 8);
        LinearLayout actions = ui.add(host.body, ui.box(false), MATCH, 48, 0);
        ui.add(actions, ui.button("费用估算", 0, ui.accent, ui.tint, this::pricing), 0, MATCH, 1);
        ui.gap(actions, 10);
        ui.add(actions, ui.button("试译对比", 0, ui.accent, ui.tint, this::compare), 0, MATCH, 1);
        host.note("密钥由 Android Keystore 分别加密保存在本机。服务商按量计费，FastTranslate 不加价。");
    }

    private void heading(String title, String hint) {
        ui.gap(host.body, 8);
        LinearLayout line = ui.add(host.body, ui.box(false), MATCH, 42, 0);
        ui.add(line, ui.label(title, 17, ui.ink, true), 0, MATCH, 1);
        ui.add(line, ui.label(hint, 13, ui.muted, false), WRAP, MATCH, 0);
    }

    private void option(String title, String detail, String action, boolean active, Runnable click) {
        LinearLayout row = ui.add(host.body, ui.box(false), MATCH, WRAP, 0);
        ui.pad(row, 14, 11);
        ui.action(row, active ? ui.tint : ui.subtle, 15, click);
        LinearLayout text = ui.add(row, ui.box(true), 0, WRAP, 1);
        ui.add(text, ui.label(title, 16, active ? ui.accent : ui.ink, true), MATCH, WRAP, 0);
        ui.gap(text, 3);
        ui.add(text, ui.label(detail, 13, ui.muted, false), MATCH, WRAP, 0);
        ui.gap(row, 10);
        ui.add(row, ui.label(action + "  ›", 14, ui.accent, true), WRAP, WRAP, 0);
        ui.gap(host.body, 6);
    }

    private void guide(TextProvider provider) {
        if (provider.guide.isEmpty()) return;
        host.row("如何申请密钥", "打开官方指南  ↗", () -> {
            try { app.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(provider.guide))); }
            catch (android.content.ActivityNotFoundException unavailable) { app.toast("请安装支持 HTTPS 的浏览器"); }
        });
    }

    private boolean distinct(TextProvider provider, String key, TextView state) {
        try {
            if (!Prefs.reusedKey(prefs, provider, key)) return true;
            state.setText("请使用该服务商自己的密钥，不能复用其他服务的密钥。");
        } catch (Exception invalid) { state.setText("无法核对已有密钥，请检查手机密钥库。"); }
        return false;
    }

    private void official(boolean select) {
        host.sheet("阿里云百炼", this::open);
        boolean saved = !host.keyValue().isEmpty();
        boolean keepOther = !select && Prefs.custom(prefs);
        host.note("1  在百炼北京区创建 API Key。\n2  粘贴密钥，" +
                (keepOther ? "检测识别。" : "分别检测识别和翻译。") + "\n3  保存后即可使用。");
        guide(BAILIAN);
        host.note("北京区  ·  dashscope.aliyuncs.com");
        EditText input = secret(saved);
        Switch plus = ui.add(host.body, new Switch(app), MATCH, 52, 0);
        plus.setChecked(prefs.getBoolean("plus", false));
        plus.setTextColor(ui.ink);
        plus.setText(R.string.use_plus);
        plus.setVisibility(keepOther ? View.GONE : View.VISIBLE);
        host.note(keepOther ? "保留当前文字翻译服务，本次只配置百炼识别。" :
                "默认使用 MT Flash。选择 MT Plus 会提高翻译单价。");
        host.note("检测识别只建立会话，不收音。" + (keepOther ? "" : "检测翻译发送一句英文示例，可能产生少量费用。"));
        TextView state = host.note("");
        Runnable clear = () -> { host.cancelRequest(); state.setText(""); };
        input.addTextChangedListener(Ui.onEdit(clear));
        plus.setOnCheckedChangeListener((view, checked) -> clear.run());
        LinearLayout tests = ui.add(host.body, ui.box(false), MATCH, 48, 0);
        ui.add(tests, ui.button("检测识别", 0, ui.accent, ui.tint, () -> {
            String key = value(input);
            if (Prefs.validKey(key) && !distinct(BAILIAN, key, state)) return;
            testSpeech(key, state);
        }), 0, MATCH, 1);
        if (!keepOther) {
            ui.gap(tests, 10);
            ui.add(tests, ui.button("检测翻译", 0, ui.accent, ui.tint, () -> {
                String key = value(input);
                if (!Prefs.validKey(key)) { input.setError("请填写有效的百炼密钥"); return; }
                if (!distinct(BAILIAN, key, state)) return;
                testText(TranslationRoute.official(key, plus.isChecked() ? "qwen-mt-plus" : "qwen-mt-flash"), state);
            }), 0, MATCH, 1);
        }
        host.primary(keepOther ? "保存百炼识别密钥" : "保存并使用百炼", () -> {
            String key = value(input);
            if (!Prefs.validKey(key)) { input.setError("请填写有效的百炼密钥"); return; }
            if (!distinct(BAILIAN, key, state)) return;
            try {
                SharedPreferences.Editor changes = keepOther ? prefs.edit().remove("confirmed")
                        : Prefs.activate(prefs, BAILIAN).putBoolean("plus", plus.isChecked());
                synchronized (CredentialStore.class) { Prefs.credentials(app).save(key, changes); }
                input.setText("");
                app.changed();
                open();
            } catch (Exception failure) { state.setText("无法保存，请检查手机密钥库"); }
        });
        if (BAILIAN.credentials(prefs).configured()) remove(BAILIAN, state);
    }

    private String value(EditText field) {
        String secret = field.getText().toString().trim();
        return secret.isEmpty() ? host.keyValue() : secret;
    }

    private void remove(TextProvider provider, TextView state) {
        boolean active = Prefs.provider(prefs) == provider;
        host.row("移除本机密钥", "›", () -> new AlertDialog.Builder(app)
                .setTitle("移除" + provider.title + "密钥？")
                .setMessage(provider == BAILIAN ? "语音识别和百炼翻译需要重新配置。"
                        : active ? "移除后文字翻译切换到百炼。" : "将删除这个服务的配置，当前方案不变。")
                .setNegativeButton("取消", null).setPositiveButton("移除", (d, i) -> {
                    try {
                        Prefs.remove(prefs, provider);
                        app.changed();
                        open();
                    } catch (Exception e) { state.setText("移除失败"); }
                }).show());
    }

    private void compatible(TextProvider provider) {
        host.sheet(provider.title, this::open);
        String previous = provider.address(prefs);
        boolean saved = provider.credentials(prefs).configured();
        boolean custom = provider == CUSTOM;
        host.note("只用于文字翻译。识别仍由百炼完成，翻译文字、预译和相关术语会发送到下方地址。");
        guide(provider);
        host.note(custom ? "可信服务商的完整 HTTPS 地址" : previous);
        EditText address = custom ? host.field("https://example.com/v1/chat/completions", previous, 1) : null;
        host.note("模型名称  ·  按服务商提供的名称填写");
        EditText model = host.field("填写模型名称", provider.model(prefs), 1);
        model.setSingleLine();
        host.note(custom ? "独立 API 密钥  ·  更换地址需重新输入" : "独立 API 密钥  ·  请向该服务商申请");
        EditText input = secret(saved);
        host.note("检测时只发送一句英文示例，可能产生少量费用。");
        TextView state = host.note("");
        Runnable clear = () -> { host.cancelRequest(); state.setText(""); };
        if (address != null) {
            address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
            address.setSingleLine();
            address.addTextChangedListener(Ui.onEdit(() -> {
                clear.run();
                input.setText("");
                input.setHint(saved && address.getText().toString().trim().equals(previous)
                        ? "留空沿用该地址的密钥" : "API Key");
            }));
        }
        model.addTextChangedListener(Ui.onEdit(clear));
        input.addTextChangedListener(Ui.onEdit(clear));
        java.util.function.Consumer<Boolean> submit = save -> {
            try {
                String url = address == null ? previous : TranslationRoute.compatibleUrl(address.getText().toString().trim()).toString();
                String name = model.getText().toString().trim();
                String key = input.getText().toString().trim();
                CredentialStore store = custom ? new CredentialStore(prefs, url) : provider.credentials(prefs);
                if (key.isEmpty() && url.equals(previous)) key = store.read();
                TranslationRoute route = TranslationRoute.compatible(url, key, name);
                if (!distinct(provider, key, state)) return;
                if (!save) { testText(route, state); return; }
                SharedPreferences.Editor changes = Prefs.activate(prefs, provider).putString(provider.modelKey(), name);
                if (custom) changes.putString(Prefs.URL, url);
                store.save(key, changes);
                input.setText("");
                app.changed();
                open();
            } catch (IllegalArgumentException invalid) { state.setText(invalid.getMessage()); }
            catch (Exception invalid) { state.setText("请重新输入密钥或检查手机密钥库"); }
        };
        ui.add(host.body, ui.button("检测翻译", 0, ui.accent, ui.tint, () -> submit.accept(false)), MATCH, 48, 0);
        host.primary("保存并使用" + provider.title, () -> submit.accept(true));
        if (saved) remove(provider, state);
    }

    void pricing() { new PlanPanels(host).pricing(); }
    void compare() { new PlanPanels(host).compare(); }
}

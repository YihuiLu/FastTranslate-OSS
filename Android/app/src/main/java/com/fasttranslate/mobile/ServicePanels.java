package com.fasttranslate.mobile;

import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.text.InputFilter;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import static com.fasttranslate.mobile.Ui.*;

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

    void open() {
        if (Session.instance.active) { app.toast("请先结束同传再修改服务"); return; }
        host.sheet("服务与模型");
        boolean custom = Prefs.custom(prefs);
        boolean saved = !host.keyValue().isEmpty();
        host.note("使用自己的 API 密钥直连服务商，FastTranslate 不加价。密钥由 Android Keystore 分开加密保存。");
        host.row("百炼北京区", saved ? "已配置  ›" : "配置密钥  ›", this::official);
        host.row("语音识别", "Qwen3-ASR Flash Realtime", this::official);
        host.row("翻译服务", custom ? "兼容 API  ›" : "阿里云百炼  ›", this::choose);
        host.row("兼容文本接口", prefs.contains(Prefs.URL) ? "管理  ›" : "配置  ›", this::compatible);
        if (!custom) {
            host.row("翻译模型", prefs.getBoolean("plus", false) ? "MT Plus  ›" : "MT Flash  ›", () -> {
                host.sheet("百炼翻译模型");
                for (boolean plus : new boolean[]{false, true}) {
                    host.row(plus ? "Qwen-MT Plus" : "Qwen-MT Flash", prefs.getBoolean("plus", false) == plus ? "✓" : "", () -> {
                        prefs.edit().putBoolean("plus", plus).apply();
                        app.changed();
                        open();
                    });
                }
                host.note("仅影响百炼文字翻译。用量和价格可在费用估算中对比。");
            });
        }
        host.row("费用估算", "查看百炼单价  ›", this::pricing);
        host.note("声音发往百炼。文字发往 " + Prefs.textHost(prefs) + "。检测翻译发送英文测试句，可能产生少量费用。检测识别只建立会话，不收音。");
        TextView status = host.note("");
        LinearLayout checks = ui.add(host.body, ui.box(false), MATCH, 50, 0);
        ui.add(checks, ui.button("检测翻译", 0, ui.accent, ui.tint, () -> {
            try { testText(Prefs.route(prefs), status); }
            catch (Exception invalid) { status.setText("请先配置当前翻译服务及密钥"); }
        }), 0, MATCH, 1);
        ui.gap(checks, 10);
        ui.add(checks, ui.button("检测识别", 0, ui.accent, ui.tint, () -> testSpeech(host.keyValue(), status)), 0, MATCH, 1);
    }

    private void choose() {
        host.sheet("翻译服务");
        host.row("阿里云百炼", Prefs.custom(prefs) ? "切换" : "✓", () -> {
            prefs.edit().putBoolean(Prefs.CUSTOM, false).putBoolean("confirmed", false).apply();
            app.changed();
            open();
        });
        host.row("兼容 API", Prefs.custom(prefs) ? "已选择  ›" : "配置  ›", this::compatible);
        host.note("语音识别始终使用百炼。自定义服务只接收翻译内容和相关术语，不会收到百炼密钥。");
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

    private void official() {
        host.sheet("百炼密钥");
        boolean saved = !host.keyValue().isEmpty();
        host.note("北京地域 · dashscope.aliyuncs.com\n用于语音识别和内置翻译。分项检测使用测试句和识别握手，不开启麦克风，可能产生少量费用。");
        EditText input = secret(saved);
        TextView state = host.note("");
        input.addTextChangedListener(Ui.onEdit(() -> { host.cancelRequest(); state.setText(""); }));
        LinearLayout tests = ui.add(host.body, ui.box(false), MATCH, 48, 0);
        ui.add(tests, ui.button("检测翻译", 0, ui.accent, ui.tint, () -> {
            String key = value(input);
            if (!Prefs.validKey(key)) { input.setError("请填写有效的百炼密钥"); return; }
            testText(TranslationRoute.official(key, Prefs.model(prefs)), state);
        }), 0, MATCH, 1);
        ui.gap(tests, 10);
        ui.add(tests, ui.button("检测识别", 0, ui.accent, ui.tint, () -> testSpeech(value(input), state)), 0, MATCH, 1);
        host.primary("保存百炼密钥", () -> {
            String key = value(input);
            if (!Prefs.validKey(key)) { input.setError("请填写有效的百炼密钥"); return; }
            try {
                synchronized (CredentialStore.class) { Prefs.credentials(app).save(key); }
                input.setText("");
                app.changed();
                open();
            } catch (Exception failure) { state.setText("无法保存，请检查手机密钥库"); }
        });
        if (saved) remove(false, state);
    }

    private String value(EditText field) {
        String secret = field.getText().toString().trim();
        return secret.isEmpty() ? host.keyValue() : secret;
    }

    private void remove(boolean custom, TextView state) {
        host.row("移除本机密钥", "›", () -> new AlertDialog.Builder(app)
                .setTitle(custom ? "移除兼容接口及密钥？" : "移除百炼密钥？")
                .setMessage(custom ? "之后使用内置百炼翻译。" : "语音识别和内置翻译需要重新配置。")
                .setNegativeButton("取消", null).setPositiveButton("移除", (d, i) -> {
                    try {
                        if (custom) {
                            new CredentialStore(prefs, prefs.getString(Prefs.URL, "")).clear(
                                    prefs.edit().remove(Prefs.URL).remove(Prefs.MODEL).remove(Prefs.CUSTOM).remove("confirmed"));
                        } else Prefs.credentials(app).clear();
                        app.changed();
                        open();
                    } catch (Exception e) { state.setText("移除失败"); }
                }).show());
    }

    private void compatible() {
        host.sheet("兼容文本接口");
        String previous = prefs.getString(Prefs.URL, "");
        host.note("仅用于翻译。识别后的文字、预译和相关术语将发送到下方地址。请使用可信服务商的独立密钥，费用由该服务商决定。");
        host.note("完整 HTTPS 地址");
        EditText address = host.field("https://example.com/v1/chat/completions", previous, 1);
        address.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        address.setSingleLine();
        host.note("模型名称");
        EditText model = host.field("填写服务商提供的模型名称", prefs.getString(Prefs.MODEL, ""), 1);
        model.setSingleLine();
        host.note("独立 API 密钥 · 更换地址需重新输入");
        EditText input = secret(!previous.isEmpty());
        TextView state = host.note("检测时将发送英文测试句，可能产生少量费用。");
        Runnable clear = () -> { host.cancelRequest(); state.setText(""); };
        address.addTextChangedListener(Ui.onEdit(() -> {
            clear.run();
            input.setText("");
            input.setHint(address.getText().toString().trim().equals(previous) && !previous.isEmpty() ? "留空沿用该地址的密钥" : "API Key");
        }));
        model.addTextChangedListener(Ui.onEdit(clear));
        input.addTextChangedListener(Ui.onEdit(clear));
        java.util.function.Consumer<Boolean> submit = save -> {
            try {
                String url = TranslationRoute.compatibleUrl(address.getText().toString().trim()).toString();
                String name = model.getText().toString().trim();
                String key = input.getText().toString().trim();
                CredentialStore store = new CredentialStore(prefs, url);
                if (key.isEmpty() && url.equals(previous)) key = store.read();
                TranslationRoute route = TranslationRoute.compatible(url, key, name);
                if (key.equals(host.keyValue())) { state.setText("请使用该接口独立的密钥，不能复用已保存的百炼密钥"); return; }
                if (!save) { testText(route, state); return; }
                store.save(key, prefs.edit().putString(Prefs.URL, url).putString(Prefs.MODEL, name)
                        .putBoolean(Prefs.CUSTOM, true).putBoolean("confirmed", false));
                input.setText("");
                app.changed();
                open();
            } catch (IllegalArgumentException invalid) { state.setText(invalid.getMessage()); }
            catch (Exception invalid) { state.setText("请重新输入密钥或检查手机密钥库"); }
        };
        ui.add(host.body, ui.button("检测翻译", 0, ui.accent, ui.tint, () -> submit.accept(false)), MATCH, 48, 0);
        host.primary("保存并使用兼容接口", () -> submit.accept(true));
        if (!previous.isEmpty()) remove(true, state);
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

    void pricing() {
        host.sheet("费用估算");
        host.note(Prefs.custom(prefs) ? "以下为百炼北京区参考价格，不包含当前兼容接口的实际费用。" :
                "百炼北京区 · Qwen3-ASR Flash Realtime\n按你的账户用量计费，FastTranslate 不加价。");
        LinearLayout summary = ui.add(host.body, ui.box(true), MATCH, WRAP, 0);
        summary.setBackground(ui.shape(0xff102447, 20));
        ui.pad(summary, 19, 18);
        TextView total = ui.add(summary, ui.label("", 27, WHITE, true), MATCH, WRAP, 0);
        total.setTypeface(Typeface.DEFAULT_BOLD);
        ui.gap(summary, 9);
        TextView detail = ui.add(summary, ui.label("", 13, 0xff9bedd9, false), MATCH, WRAP, 0);
        TextView duration = host.note("");
        SeekBar minutes = ui.add(host.body, new SeekBar(app), MATCH, 40, 0);
        minutes.setMin(1);
        minutes.setMax(240);
        minutes.setProgress(60);
        minutes.setContentDescription("收音时长（分钟）");
        LinearLayout durations = ui.add(host.body, ui.box(false), MATCH, 44, 0);
        for (int n : new int[]{10, 30, 60, 120, 240}) {
            ui.add(durations, ui.button(String.valueOf(n), 0, ui.accent, ui.tint, () -> minutes.setProgress(n)), 0, MATCH, 1);
            if (n != 240) ui.gap(durations, 5);
        }
        Switch plus = ui.add(host.body, new Switch(app), MATCH, 56, 0);
        plus.setTextSize(16);
        plus.setTextColor(ui.ink);
        plus.setChecked(prefs.getBoolean("plus", false));
        LinearLayout numbers = ui.add(host.body, ui.box(false), MATCH, WRAP, 0);
        EditText input = tokenField(numbers, "输入 Token");
        ui.gap(numbers, 12);
        EditText output = tokenField(numbers, "输出 Token");
        TextView rates = host.note("");
        Runnable update = () -> {
            boolean premium = plus.isChecked();
            int n = minutes.getProgress();
            duration.setText(app.getString(R.string.estimate_minutes, n));
            plus.setText(app.getString(R.string.estimate_model, premium ? "MT Plus" : "MT Flash"));
            rates.setText(app.getString(R.string.estimate_rate, premium ? "¥1.8、¥5.4" : "¥0.70、¥1.95"));
            if (input.length() == 0 || output.length() == 0) {
                total.setText("请补全用量");
                detail.setText("输入和输出都可填写 0");
                return;
            }
            CostEstimate estimate = CostEstimate.calculate(n, Integer.parseInt(input.getText().toString()),
                    Integer.parseInt(output.getText().toString()), premium);
            total.setText(app.getString(R.string.estimate_total, estimate.total()));
            detail.setText(estimate.detail());
        };
        input.addTextChangedListener(Ui.onEdit(update));
        output.addTextChangedListener(Ui.onEdit(update));
        plus.setOnCheckedChangeListener((button, on) -> update.run());
        minutes.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            public void onStartTrackingTouch(SeekBar bar) { }
            public void onStopTrackingTouch(SeekBar bar) { }
            public void onProgressChanged(SeekBar bar, int value, boolean user) {
                input.setText(String.valueOf(value * 200));
                output.setText(String.valueOf(value * 200));
            }
        });
        update.run();
        host.note("调整时长后，输入和输出均按每分钟 200 Token 重算，可手动修改。长句预译和重试可能增加用量。估算不改变翻译设置，不含优惠，以实际账单为准。\n价格参考日 2027-01-01。");
    }

    private EditText tokenField(LinearLayout parent, String label) {
        LinearLayout column = ui.add(parent, ui.box(true), 0, WRAP, 1);
        ui.add(column, ui.label(label, 13, ui.muted, false), MATCH, WRAP, 0);
        ui.gap(column, 6);
        EditText value = ui.add(column, new EditText(app), MATCH, 48, 0);
        value.setSingleLine();
        value.setInputType(InputType.TYPE_CLASS_NUMBER);
        value.setKeyListener(android.text.method.DigitsKeyListener.getInstance("0123456789"));
        value.setContentDescription(label);
        value.setFilters(new InputFilter[]{new InputFilter.LengthFilter(9)});
        value.setText(String.valueOf(60 * 200));
        value.setTextColor(ui.ink);
        value.setBackground(ui.shape(ui.subtle, 12));
        ui.pad(value, 12, 0);
        return value;
    }
}

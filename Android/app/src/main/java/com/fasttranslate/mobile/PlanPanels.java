package com.fasttranslate.mobile;

import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.text.InputFilter;
import android.text.InputType;
import android.view.View;
import android.widget.*;
import java.util.ArrayList;
import static com.fasttranslate.mobile.Ui.*;
import static com.fasttranslate.mobile.TextProvider.BAILIAN;

final class PlanPanels {
    private final Panels host;
    private final MainActivity app;
    private final SharedPreferences prefs;
    private final Ui ui;

    PlanPanels(Panels host) {
        this.host = host;
        ui = host.ui;
        app = host.app;
        prefs = host.prefs;
    }

    private LinearLayout card(String title) {
        LinearLayout card = ui.add(host.body, ui.box(true), MATCH, WRAP, 0);
        card.setBackground(ui.shape(0xff102447, 20));
        ui.pad(card, 18, 18);
        ui.add(card, ui.label(title, 14, 0xff9bedd9, true), MATCH, WRAP, 0);
        ui.gap(card, 10);
        return card;
    }

    void pricing() {
        host.sheet("费用估算");
        boolean other = Prefs.custom(prefs);
        boolean plus = prefs.getBoolean("plus", false);
        String model = plus ? "MT Plus" : "MT Flash";
        LinearLayout summary = card("当前方案  ·  百炼识别 + " + (other ? Prefs.providerName(prefs) : model));
        TextView total = ui.add(summary, ui.label("", 30, WHITE, true), MATCH, WRAP, 0);
        ui.gap(summary, 10);
        TextView detail = ui.add(summary, ui.label("", 14, 0xffd7e2fb, false), MATCH, WRAP, 0);
        TextView duration = host.note("");
        SeekBar minutes = ui.add(host.body, new SeekBar(app), MATCH, 42, 0);
        minutes.setMin(1);
        minutes.setMax(240);
        minutes.setProgress(60);
        minutes.setContentDescription("收音时长（分钟）");
        LinearLayout durations = ui.add(host.body, ui.box(false), MATCH, 46, 0);
        TextView[] buttons = new TextView[4];
        int[] presets = {15, 30, 60, 120};
        for (int i = 0; i < presets.length; i++) {
            int n = presets[i];
            if (i > 0) ui.gap(durations, 6);
            buttons[i] = ui.add(durations, ui.button(n + " 分", 0, ui.accent, ui.tint, () -> minutes.setProgress(n)), 0, MATCH, 1);
        }
        ui.gap(host.body, 10);
        if (other) {
            host.note("仅含百炼语音识别费用，按 ¥0.00033 / 秒估算。文字翻译由 " + Prefs.textHost(prefs)
                    + " 另行计费，请查服务商账单。");
        } else {
            host.note("按正常语速预估，每分钟输入和输出各 200 Token。长句预译和重试可能增加费用。");
        }
        TextView expand = other ? null : host.row("用量与单价", "展开  ▾", () -> {});
        LinearLayout extra = ui.add(host.body, ui.box(true), MATCH, WRAP, 0);
        extra.setVisibility(View.GONE);
        if (expand != null) {
            ui.action((View) expand.getParent(), 0, 12, () -> {
                boolean open = extra.getVisibility() == View.GONE;
                extra.setVisibility(open ? View.VISIBLE : View.GONE);
                expand.setText(open ? "收起  ▴" : "展开  ▾");
            });
        }
        ui.gap(extra, 10);
        LinearLayout numbers = ui.add(extra, ui.box(false), MATCH, WRAP, 0);
        EditText input = tokenField(numbers, "输入 Token");
        ui.gap(numbers, 12);
        EditText output = tokenField(numbers, "输出 Token");
        ui.gap(extra, 10);
        ui.add(extra, ui.label(app.getString(R.string.estimate_rate, plus ? "¥1.8、¥5.4" : "¥0.70、¥1.95")
                + " 调整时长后按默认用量重算。", 14, ui.muted, false), MATCH, WRAP, 0);
        TextView alternate = ui.add(extra, ui.label("", 14, ui.accent, true), MATCH, WRAP, 0);
        ui.pad(alternate, 0, 10);
        Runnable update = () -> {
            int n = minutes.getProgress();
            duration.setText(app.getString(R.string.estimate_minutes, n));
            for (int i = 0; i < presets.length; i++) {
                int preset = presets[i];
                buttons[i].setTextColor(n == preset ? WHITE : ui.accent);
                buttons[i].setSelected(n == preset);
                ui.action(buttons[i], n == preset ? PRIMARY : ui.tint, 14, () -> minutes.setProgress(preset));
            }
            if (input.length() == 0 || output.length() == 0) {
                total.setText("请补全用量");
                detail.setText("输入和输出都可填写 0");
                alternate.setText("");
                return;
            }
            int in = Integer.parseInt(input.getText().toString()), out = Integer.parseInt(output.getText().toString());
            CostEstimate estimate = CostEstimate.calculate(n, in, out, plus);
            if (other) {
                total.setText(app.getString(R.string.estimate_speech, estimate.speechOnly()));
                detail.setText("文字翻译费用另计");
            } else {
                total.setText(app.getString(R.string.estimate_total, estimate.total()));
                detail.setText(estimate.detail());
                alternate.setText(app.getString(R.string.estimate_alternative, plus ? "MT Flash" : "MT Plus",
                        CostEstimate.calculate(n, in, out, !plus).total()));
            }
        };
        input.addTextChangedListener(Ui.onEdit(update));
        output.addTextChangedListener(Ui.onEdit(update));
        minutes.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            public void onStartTrackingTouch(SeekBar bar) { }
            public void onStopTrackingTouch(SeekBar bar) { }
            public void onProgressChanged(SeekBar bar, int value, boolean user) {
                input.setText(String.valueOf(value * 200));
                output.setText(String.valueOf(value * 200));
            }
        });
        update.run();
        if (!Session.instance.active) host.row("切换翻译方案", "›", host.services::open);
        host.note("按百炼北京区 2027-01-01 参考单价估算，不含折扣。以服务商账单为准。");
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

    private record Option(TextProvider provider, String model, String name) {}

    void compare() {
        host.sheet("试译对比");
        ArrayList<Option> options = new ArrayList<>();
        for (TextProvider provider : TextProvider.values()) {
            if (!provider.credentials(prefs).configured()) continue;
            if (provider == TextProvider.CUSTOM) {
                try { TranslationRoute.compatibleUrl(provider.address(prefs)); }
                catch (IllegalArgumentException invalid) { continue; }
            }
            if (provider == BAILIAN) {
                options.add(new Option(provider, "qwen-mt-flash", "百炼 · MT Flash"));
                options.add(new Option(provider, "qwen-mt-plus", "百炼 · MT Plus"));
            } else {
                options.add(new Option(provider, provider.model(prefs), provider.title + " · " + provider.model(prefs)));
            }
        }
        String sample = "Please ship the first 42 units by Friday.";
        LinearLayout sampleCard = card("样例  ·  英语 → 中文");
        ui.add(sampleCard, ui.label(sample, 19, WHITE, true), MATCH, WRAP, 0);
        ui.gap(sampleCard, 9);
        ui.add(sampleCard, ui.label("留意数量、日期和语气是否准确。", 14, 0xffd7e2fb, false), MATCH, WRAP, 0);
        host.note("最多选两个模型，依次发送上面的例句。可能产生少量费用，不使用你的记录或术语，不切换当前方案。");
        if (options.isEmpty()) {
            host.note("先配置一个服务即可开始试译。百炼的一把密钥可对比 MT Flash 和 MT Plus。");
            host.primary("去配置翻译方案", host.services::open);
            return;
        }
        int[] selected = {0, 1};
        for (int i = 0; i < options.size(); i++) {
            Option item = options.get(i);
            if (item.provider == Prefs.provider(prefs) && item.model.equals(item.provider.model(prefs))) {
                selected[0] = i;
                selected[1] = i == 0 ? 1 : 0;
            }
        }
        int count = Math.min(2, options.size());
        TextView[] results = new TextView[count];
        for (int i = 0; i < count; i++) {
            int index = i;
            LinearLayout box = ui.add(host.body, ui.box(true), MATCH, WRAP, 0);
            ui.pad(box, 15, 14);
            box.setBackground(ui.shape(ui.subtle, 16));
            TextView title = ui.add(box, ui.label("", 15, ui.accent, true), MATCH, WRAP, 0);
            TextView endpoint = ui.add(box, ui.label("", 13, ui.muted, false), MATCH, WRAP, 0);
            ui.gap(box, 10);
            results[i] = ui.add(box, ui.label("等待试译", 16, ui.ink, false), MATCH, WRAP, 0);
            ui.gap(host.body, 10);
            Runnable display = () -> {
                Option choice = options.get(selected[index]);
                title.setText(app.getString(R.string.comparison_model, choice.name, options.size() > 2 ? "  ▾" : ""));
                endpoint.setText(choice.provider == BAILIAN ? "dashscope.aliyuncs.com"
                        : TranslationRoute.compatibleUrl(choice.provider.address(prefs)).host());
            };
            display.run();
            if (options.size() > 2) ui.action(box, ui.subtle, 16, () -> {
                String[] labels = options.stream().map(Option::name).toArray(String[]::new);
                new AlertDialog.Builder(app).setTitle("选择试译模型").setItems(labels, (d, position) -> {
                    if (selected[1 - index] == position) { app.toast("请选择两个不同的模型"); return; }
                    host.cancelRequest();
                    selected[index] = position;
                    display.run();
                    for (TextView view : results) view.setText("等待试译");
                }).show();
            });
        }
        host.primary(count == 2 ? "开始对比" : "开始试译", () -> {
            host.cancelRequest();
            for (TextView view : results) view.setText("等待试译");
            test(options, selected, results, 0, sample);
        });
        host.note("耗时包含网络等待，仅代表本次试译。");
        if (!Session.instance.active) host.row("管理翻译服务", "›", host.services::open);
    }

    private void test(ArrayList<Option> options, int[] selected, TextView[] results, int i, String sample) {
        if (i >= results.length) return;
        Option option = options.get(selected[i]);
        results[i].setText("正在试译…");
        try {
            TranslationRoute route = Prefs.route(prefs, option.provider, option.model);
            long start = SystemClock.elapsedRealtime();
            host.translate(route, sample, ConversationLanguage.ENGLISH, ConversationLanguage.CHINESE, null, line -> {
                results[i].setText(line.translation().isEmpty() ? line.heading() :
                        app.getString(R.string.comparison_text, line.translation(), SystemClock.elapsedRealtime() - start));
                test(options, selected, results, i + 1, sample);
            });
        } catch (Exception invalid) {
            results[i].setText("请检查模型名称和密钥");
            test(options, selected, results, i + 1, sample);
        }
    }
}

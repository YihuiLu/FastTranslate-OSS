package com.fasttranslate.mobile;

import android.app.*;
import android.content.*;
import android.graphics.drawable.ColorDrawable;
import android.os.*;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.view.*;
import android.widget.*;
import java.text.SimpleDateFormat;
import java.util.*;
import okhttp3.Call;
import static com.fasttranslate.mobile.Ui.*;

final class Panels {
    static final String[] sources = {"系统麦克风", "手机麦克风", "内部声音"};
    final MainActivity app;
    final SharedPreferences prefs;
    final Ui ui;
    private final LanguagePicker picker;
    final Handler main = new Handler(Looper.getMainLooper());
    private final Session session = Session.instance;
    Dialog current;
    final ServicePanels services;
    final DraftStore drafts;
    LinearLayout body;
    private Call request;

    Panels(MainActivity app, Ui ui) {
        this.app = app;
        this.ui = ui;
        picker = new LanguagePicker(ui);
        prefs = Prefs.get(app);
        services = new ServicePanels(this);
        drafts = DraftStore.get(app.getApplication());
    }

    void cancelRequest() {
        services.cancelProbe();
        if (request != null) request.cancel();
        request = null;
    }

    void close() {
        picker.close();
        drafts.flush();
        cancelRequest();
        if (current != null) current.dismiss();
        current = null;
        body = null;
    }

    void sheet(String name) { sheet(name, null); }

    void sheet(String name, Runnable back) {
        close();
        current = new Dialog(app, ui.dark ? android.R.style.Theme_Material_Dialog_NoActionBar
                : android.R.style.Theme_Material_Light_Dialog_NoActionBar);
        Window window = current.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(0));
        window.setGravity(Gravity.BOTTOM);
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        window.setDimAmount(.33f);
        ScrollView scroll = new ScrollView(app);
        body = ui.box(true);
        ui.pad(body, 22, 20);
        scroll.setBackground(ui.shape(ui.card, 28));
        scroll.addView(body);
        LinearLayout row = ui.add(body, ui.box(false), MATCH, 48, 0);
        if (back != null) {
            TextView previous = ui.add(row, ui.button("‹", 0, ui.accent, ui.tint, back), 42, 42, 0);
            previous.setTextSize(28);
            previous.setContentDescription("返回");
            ui.gap(row, 12);
        }
        ui.add(row, ui.label(name, 22, ui.ink, true), 0, MATCH, 1);
        ui.add(row, ui.tool(R.drawable.close, "关闭", ui.ink, ui.subtle, this::close), 42, 42, 0);
        ui.gap(body, 12);
        current.setContentView(scroll);
        current.setOnCancelListener(dialog -> {
            if (dialog != current) return;
            if (back != null) back.run(); else close();
        });
        current.show();
        window.setLayout(Math.min(ui.dp(560), app.getResources().getDisplayMetrics().widthPixels), WRAP);
    }

    TextView note(String text) {
        TextView view = ui.add(body, ui.label(text, 14, ui.muted, false), MATCH, WRAP, 0);
        view.setLineSpacing(ui.dp(3), 1);
        ui.pad(view, 0, 10);
        return view;
    }

    TextView row(String text, String trailing, Runnable click) {
        LinearLayout group = ui.add(body, ui.box(false), MATCH, 56, 0);
        ui.action(group, 0, 12, click);
        ui.add(group, ui.label(text, 16, ui.ink, false), 0, MATCH, 1);
        TextView end = ui.add(group, ui.label(trailing, 14, ui.accent, true), WRAP, MATCH, 0);
        ui.divider(body);
        return end;
    }

    TextView primary(String title, Runnable click) {
        ui.gap(body, 14);
        return ui.add(body, ui.button(title, 0, WHITE, PRIMARY, click), MATCH, 52, 0);
    }

    private void toggle(String title, String key, boolean fallback) {
        toggle(title, prefs.getBoolean(key, fallback), checked -> {
            prefs.edit().putBoolean(key, checked).apply();
            session.publish();
        });
    }

    private void toggle(String title, boolean value, java.util.function.Consumer<Boolean> save) {
        Switch button = ui.add(body, new Switch(app), MATCH, 54, 0);
        button.setText(title);
        button.setTextColor(ui.ink);
        button.setTextSize(16);
        button.setChecked(value);
        button.setOnCheckedChangeListener((view, checked) -> save.accept(checked));
    }

    private void slider(String label, String key, int min, int max, int fallback, String unit) {
        TextView title = note(label + "    " + prefs.getInt(key, fallback) + unit);
        SeekBar bar = ui.add(body, new SeekBar(app), MATCH, 40, 0);
        bar.setContentDescription(label);
        bar.setMin(min);
        bar.setMax(max);
        bar.setProgress(prefs.getInt(key, fallback));
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            public void onStartTrackingTouch(SeekBar view) { }
            public void onStopTrackingTouch(SeekBar view) { app.changed(); }
            public void onProgressChanged(SeekBar view, int value, boolean user) {
                title.setText(app.getString(R.string.slider_value, label, value, unit));
                prefs.edit().putInt(key, value).apply();
            }
        });
    }

    EditText field(String hint, String text, int lines) {
        EditText field = ui.add(body, new EditText(app), MATCH, WRAP, 0);
        field.setMinLines(lines);
        field.setMaxLines(Math.max(4, lines));
        field.setHint(hint);
        field.setText(text);
        field.setTextSize(16);
        field.setTextColor(ui.ink);
        field.setHintTextColor(ui.muted);
        field.setGravity(Gravity.TOP);
        field.setBackground(ui.shape(ui.subtle, 14));
        ui.pad(field, 14, 14);
        return field;
    }

    private void choose(String key, int value) {
        prefs.edit().putInt(key, value).apply();
        close();
        app.changed();
    }

    void input() {
        sheet("声音来源");
        for (int i = 0; i < sources.length; i++) {
            int index = i;
            row(sources[i], prefs.getInt("input", 0) == i ? "✓" : "", () -> choose("input", index));
        }
        note("系统麦克风跟随当前音频设备。内部声音需要系统授权，仅支持允许采集的媒体和游戏，使用时自动暂停语音播报。");
    }

    private TextView endpoint(LinearLayout row) {
        TextView button = ui.add(row, ui.button("", 0, ui.accent, ui.tint, () -> {}), 0, MATCH, 1);
        button.setMaxLines(2);
        button.setAutoSizeTextTypeUniformWithConfiguration(11, 16, 1, android.util.TypedValue.COMPLEX_UNIT_SP);
        button.setCompoundDrawables(null, null, ui.icon(R.drawable.down, ui.accent, 14), null);
        return button;
    }

    void language() {
        sheet("同传语言");
        var modes = ui.add(body, ui.box(false), MATCH, 48, 0);
        TextView[] options = new TextView[3];
        String[] labels = {"双向对话", "单向翻译", "多语会议"};
        for (int i = 0; i < options.length; i++) {
            if (i > 0) ui.gap(modes, 5);
            options[i] = ui.add(modes, ui.button(labels[i], 0, ui.ink, ui.subtle, () -> {}), 0, MATCH, 1);
            options[i].setTextSize(14);
            ui.pad(options[i], 2, 0);
        }
        ui.gap(body, 18);
        var languages = ui.add(body, ui.box(false), MATCH, 62, 0);
        TextView first = endpoint(languages);
        TextView swap = ui.add(languages, ui.button("⇄", 0, ui.ink, 0, () -> {}), 52, MATCH, 0);
        swap.setTextSize(22);
        TextView second = endpoint(languages);
        TextView tip = note("");
        ui.divider(body);
        note("双向支持 26 种语言，粤语另列。单向和多语会议可译为 92 个语种。核心优先验证，扩展建议试译，实验请核对原文。");
        LanguagePlan[] plan = {Prefs.plan(prefs, true)};
        ConversationLanguage[] previousSource = {plan[0].first()};
        Runnable render = () -> {
            LanguagePlan value = plan[0];
            int mode = value.meeting() ? 2 : value.bidirectional() ? 0 : 1;
            for (int i = 0; i < options.length; i++) {
                boolean selected = i == mode;
                options[i].setSelected(selected);
                options[i].setTextColor(selected ? WHITE : ui.ink);
                options[i].setBackground(ui.shape(selected ? PRIMARY : ui.subtle, 14));
            }
            first.setText(value.first().label);
            first.setEnabled(!value.meeting());
            first.setCompoundDrawables(null, null, value.meeting() ? null : ui.icon(R.drawable.down, ui.accent, 14), null);
            second.setText(value.second().label);
            swap.setEnabled(!value.meeting() && value.second().spoken());
            swap.setAlpha(swap.isEnabled() ? 1 : .4f);
            swap.setText(value.bidirectional() ? "⇄" : "→");
            swap.setContentDescription(value.meeting() ? "译为" : "交换语种");
            String quality = value.meeting() ? value.second().grade()
                    : value.first().grade() + " · " + value.second().grade();
            tip.setText(app.getString(R.string.language_hint, value.hint(), quality));
        };
        for (int i = 0; i < options.length; i++) {
            int index = i;
            options[i].setOnClickListener(v -> {
                if (index == 0 && !plan[0].second().spoken()) {
                    picker.open(true, false, plan[0].second(), choice -> {
                        ConversationLanguage other = plan[0].first();
                        if (other == ConversationLanguage.AUTO || other == choice) other = choice == ConversationLanguage.CHINESE
                                ? ConversationLanguage.ENGLISH : ConversationLanguage.CHINESE;
                        plan[0] = new LanguagePlan(other, choice, true);
                        render.run();
                    });
                    return;
                }
                if (!plan[0].meeting()) previousSource[0] = plan[0].first();
                plan[0] = plan[0].mode(index == 2, index == 0);
                if (index != 2 && previousSource[0] != ConversationLanguage.AUTO && previousSource[0] != plan[0].second())
                    plan[0] = plan[0].choose(true, previousSource[0]);
                render.run();
            });
        }
        first.setOnClickListener(v -> picker.open(true, true, plan[0].first(), selected -> {
            plan[0] = plan[0].chooseVoice(true, selected);
            render.run();
        }));
        second.setOnClickListener(v -> picker.open(plan[0].bidirectional(), false, plan[0].second(), selected -> {
            LanguagePlan next = plan[0].chooseVoice(false, selected);
            if (next.second() != selected) app.toast("源语言与目标语言不能相同，请选择其他目标语言");
            plan[0] = next;
            render.run();
        }));
        swap.setOnClickListener(v -> { plan[0] = plan[0].reverse(); render.run(); });
        primary("使用此方案", () -> {
            Prefs.savePlan(prefs, true, plan[0]);
            close();
            app.changed();
        });
        render.run();
    }

    void timer() {
        sheet("定时与静音结束");
        row("静音自动结束", prefs.getInt("idle", 10) == 0 ? "已关闭  ›" : prefs.getInt("idle", 10) + " 分钟  ›", () -> {
            sheet("静音自动结束");
            note("连续未识别到有效语音时结束同传，避免长时间空转。最后 30 秒显示倒计时。设置在下次同传生效。");
            for (int n : new int[]{0, 1, 5, 10, 15, 30})
                row(n == 0 ? "关闭" : n + " 分钟", prefs.getInt("idle", 10) == n ? "✓" : "", () -> choose("idle", n));
        });
        note("定时结束会在设定的总时长后停止，与静音自动结束独立生效。");
        for (int n : new int[]{0, 5, 15, 30, 60, 90, 120})
            row(n == 0 ? "不定时" : n + " 分钟", prefs.getInt("timer", 0) == n ? "✓" : "", () -> choose("timer", n));
    }

    void display() {
        sheet("字幕显示");
        toggle("同传时保持亮屏", Prefs.KEEP_SCREEN_ON, true);
        note("同传页面或悬浮字幕可见时生效。仍可手动锁屏。");
        ui.divider(body);
        String[] names = {"原文和译文交替", "仅原文", "仅译文", "上下分屏"};
        for (int i = 0; i < names.length; i++) {
            int index = i;
            row(names[i], prefs.getInt("mode", 0) == i ? "✓" : "", () -> choose("mode", index));
        }
        toggle("分屏时翻转上半屏", "flip", false);
        slider("字幕字号", "size", 15, 34, 19, " sp");
        slider("悬浮背景不透明度", "opacity", 35, 100, 92, "%");
    }

    void speech() {
        sheet("语音播报");
        if (prefs.getInt("input", 0) == 2) {
            note("内部声音模式下已暂停播报。切换到麦克风后可开启。");
            return;
        }
        LanguagePlan plan = Prefs.plan(prefs, true);
        if (plan.bidirectional()) toggle("播报" + plan.first().label + "译文", "speak_" + plan.first().code, false);
        toggle("播报" + plan.second().label + "译文", "speak_" + plan.second().code, false);
        slider("音量", "volume", 0, 100, 85, "%");
        slider("语速", "rate", 60, 160, 100, "%");
        slider("音调", "pitch", 65, 145, 100, "%");
        slider("播报延迟", "delay", 0, 3000, 0, " ms");
        note("使用手机系统语音引擎，播报时暂停收音。");
    }

    String keyValue() {
        try { return Prefs.credentials(app).read(); }
        catch (Exception e) { return ""; }
    }

    void demo() {
        sheet("AI 同传 · 离线示例");
        note("仅演示双语字幕，不收音、不联网、不保存记录。");
        Transcript preview = new Transcript(ui);
        ui.add(body, preview.root, MATCH, 330, 0);
        var lines = new LinkedHashMap<String, Line>();
        var times = new HashMap<String, Long>();
        Line[] samples = {
                new Line("英语 → 中文", "Can we run the test again before Friday?", "周五之前能再测一次吗？", true),
                new Line("中文 → 英语", "可以，明早我再检查一次。", "Yes, I’ll check again tomorrow morning.", true),
                new Line("英语 → 中文", "What about the battery life?", "电池续航怎么样？", true),
                new Line("英语 → 中文", "We can get up to eight hours on a single charge.", "充一次电，最长可以用八小时。", true)
        };
        Runnable next = () -> {
            if (lines.size() == samples.length) { lines.clear(); times.clear(); }
            int i = lines.size();
            lines.put(String.valueOf(i), samples[i]);
            times.put(String.valueOf(i), i * 6000L);
            preview.render(1, lines, times, prefs);
        };
        next.run();
        next.run();
        ui.add(body, ui.button("下一句", 0, ui.accent, ui.tint, next), MATCH, 46, 0);
        primary("配置我的服务", services::open);
    }

    void settings() {
        sheet("设置");
        row("翻译方案", Prefs.providerName(prefs) + "  ›", services::open);
        row("费用估算", "按时长查看  ›", services::pricing);
        row("试译对比", "译文和耗时  ›", services::compare);
        row("离线示例", "体验同传  ›", this::demo);
        row("检查更新", "当前 " + BuildConfig.VERSION_NAME + "  ›", app::checkUpdate);
        toggle("自动检查更新", AppUpdates.ENABLED, true);
        note("每天最多自动检查一次。成功后仅统计平台、版本和首次启动、升级或活跃，不含内容或设备标识。关闭后停止统计，手动检查不上报。");
        row("行业与术语", "›", this::terms);
        row("字幕显示", "›", this::display);
        row("语音播报", "›", this::speech);
        row("定时与静音结束", "›", this::timer);
        row("翻译记录", "›", this::history);
        row("外观", switch (prefs.getInt("theme", 0)) { case 1 -> "浅色"; case 2 -> "深色"; default -> "跟随系统"; } + "  ›", this::theme);
        toggle("在本机加密保留原文草稿", drafts.enabled(), drafts::enable);
        note("只保留最后一份未译原文，24 小时后过期。翻译成功、清空原文或关闭此项会删除草稿。");
        toggle("长句实时预译", "preview", true);
        note("先预译，定稿后校正。开启会增加翻译用量。模型、术语和预译从下次同传生效。");
        TextView support = ui.add(body, ui.label("支持项目  ·  打赏暂未开放", 14, ui.muted, true), MATCH, 48, 0);
        support.setEnabled(false);
        note("FastTranslate " + BuildConfig.VERSION_NAME + "   ·   公开测试版 · Apache-2.0\n使用自己的密钥直连服务商，FastTranslate 不加价。语音发送到百炼，文字发送到所选翻译服务。");
    }

    private void theme() {
        sheet("外观");
        String[] options = {"跟随系统", "浅色", "深色"};
        for (int i = 0; i < options.length; i++) {
            int index = i;
            row(options[i], prefs.getInt("theme", 0) == i ? "✓" : "", () -> {
                prefs.edit().putInt("theme", index).apply();
                close();
                app.recreate();
            });
        }
    }

    private void terms() {
        sheet("行业与术语");
        note("行业背景（英文）");
        EditText domain = field("例如 Astronomy and mechanical engineering", prefs.getString("domain", ""), 2);
        note("中英术语，每行一组。相同译法可保留专名。");
        EditText terms = field("focal length=焦距\nFastTranslate=FastTranslate", prefs.getString("terms", ""), 5);
        primary("保存", () -> {
            String value = terms.getText().toString().trim();
            for (String entry : value.split("\\R")) {
                if (entry.trim().isEmpty()) continue;
                String[] pair = entry.split("=", 2);
                if (pair.length < 2 || pair[0].trim().isEmpty() || pair[1].trim().isEmpty()
                        || pair[0].length() > 128 || pair[1].length() > 128) {
                    terms.setError("请按 English=中文 填写，每项最多 128 字");
                    return;
                }
            }
            prefs.edit().putString("domain", domain.getText().toString().trim()).putString("terms", value).apply();
            close();
        });
    }

    void translate(TranslationRoute route, String text, ConversationLanguage source, ConversationLanguage target,
                   TechnicalGlossary glossary, java.util.function.Consumer<Line> reply) {
        cancelRequest();
        request = TextTranslation.start(main, route, glossary, text, source, target, (call, line, overdue) -> {
            if (request != call) return;
            request = null;
            reply.accept(line);
        });
    }

    void manual() {
        sheet("文本翻译");
        TechnicalGlossary glossary = Prefs.glossary(prefs);
        ManualTranslation draft = new ManualTranslation(Prefs.plan(prefs, false), glossary);
        TranslationRoute selected;
        try { selected = Prefs.route(prefs); }
        catch (Exception invalid) { selected = null; }
        final TranslationRoute route = selected;
        boolean configured = route != null;
        if (!configured) row("配置翻译服务", "前往设置  ›", services::open);

        LinearLayout languages = ui.add(body, ui.box(false), MATCH, 56, 0);
        TextView from = endpoint(languages);
        ImageView swap = ui.add(languages, ui.tool(R.drawable.swap, "交换翻译方向", ui.accent, 0, () -> {}), 48, MATCH, 0);
        TextView to = endpoint(languages);
        TextView auto = ui.add(body, ui.button("", 0, ui.muted, 0, () -> {}), MATCH, 40, 0);
        auto.setTextSize(13);
        LinearLayout inputHeading = ui.add(body, ui.box(false), MATCH, 44, 0);
        ui.add(inputHeading, ui.label("原文", 14, ui.muted, true), 0, MATCH, 1);
        TextView clear = ui.add(inputHeading, ui.button("清空", 0, ui.accent, 0, () -> {}), WRAP, MATCH, 0);
        EditText original = field("输入或粘贴文字", "", 3);
        original.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        original.setSaveEnabled(false);
        clear.setOnClickListener(v -> original.setText(""));
        Dialog sheet = current;
        boolean[] restoring = {false};
        String retention = drafts.enabled() ? "未译原文在本机加密保留 24 小时" : "未开启草稿保护";
        TextView draftHint = note(retention);

        ui.gap(body, 12);
        LinearLayout output = ui.add(body, ui.box(true), MATCH, WRAP, 0);
        output.setBackground(ui.shape(ui.tint, 16));
        ui.pad(output, 16, 14);
        LinearLayout outputHeading = ui.add(output, ui.box(false), MATCH, WRAP, 0);
        ui.add(outputHeading, ui.label("译文", 14, ui.accent, true), 0, WRAP, 1);
        String model = configured ? route.label() : "待配置";
        TextView engine = ui.add(outputHeading, ui.label(model, 12, ui.muted, false), WRAP, WRAP, 0);
        engine.setMaxWidth(ui.dp(180));
        engine.setSingleLine(true);
        engine.setEllipsize(android.text.TextUtils.TruncateAt.END);
        ui.gap(output, 9);
        TextView result = ui.add(output, ui.label("", 19, ui.ink, false), MATCH, WRAP, 0);
        result.setTextIsSelectable(true);
        result.setLineSpacing(ui.dp(3), 1);
        TextView status = ui.add(output, ui.label("", 14, ui.muted, false), MATCH, WRAP, 0);
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        status.setMinHeight(ui.dp(34));
        ui.gap(body, 16);
        LinearLayout actions = ui.add(body, ui.box(false), MATCH, 52, 0);
        TextView submit = ui.add(actions, ui.button("翻译", 0, WHITE, PRIMARY, () -> {}), 0, MATCH, 1);
        ui.gap(actions, 10);
        TextView copyButton = ui.add(actions, ui.button("复制译文", R.drawable.copy, ui.accent, ui.subtle, () -> {
            if (draft.canCopy()) copy(draft.translation());
        }), 0, MATCH, 1);
        note("可选 92 个语种，左侧可设为自动识别。正文提交至 " + Prefs.textHost(prefs) + "，纯表情仅在本机处理。");

        Runnable render = () -> {
            boolean blank = original.getText().toString().trim().isEmpty();
            boolean ready = draft.canCopy();
            boolean failed = !draft.error().isEmpty();
            from.setText(draft.source().label);
            to.setText(draft.target().label);
            boolean unknown = draft.source() == ConversationLanguage.AUTO;
            swap.setEnabled(!unknown);
            swap.setAlpha(unknown ? .35f : 1f);
            String grade = (unknown ? "" : draft.source().grade() + " → ") + draft.target().grade();
            auto.setText(app.getString(R.string.text_grades, draft.automatic() ? "✓ 两语互译" : "跟随同传语言  ›", grade));
            auto.setTextColor(draft.automatic() ? ui.accent : ui.muted);
            auto.setSelected(draft.automatic());
            clear.setVisibility(blank ? View.INVISIBLE : View.VISIBLE);
            result.setText(draft.translation());
            result.setVisibility(ready ? View.VISIBLE : View.GONE);
            engine.setText(draft.localOnly() ? "本机保留" : model);
            status.setVisibility(ready ? View.GONE : View.VISIBLE);
            status.setTextColor(failed ? ui.error : ui.muted);
            status.setText(failed ? draft.error() : draft.pending() ? "正在翻译…"
                    : draft.localOnly() ? "原样保留表情，无需联网"
                    : !configured ? "先配置密钥，再翻译文字" : "译文将显示在这里");
            submit.setText(draft.pending() ? "翻译中…" : failed ? "重试" : draft.localOnly() ? "保留表情" : "翻译");
            submit.setEnabled(!blank && !draft.pending() && (draft.localOnly() || configured));
            submit.setAlpha(submit.isEnabled() ? 1f : .50f);
            copyButton.setEnabled(ready);
            copyButton.setAlpha(ready ? 1f : .45f);
        };

        submit.setOnClickListener(v -> {
            if (draft.pending()) return;
            String text = original.getText().toString();
            long stamp = drafts.submitted();
            int revision = draft.begin();
            render.run();
            if (!draft.pending()) {
                if (draft.canCopy()) {
                    drafts.translated(stamp);
                    draftHint.setVisibility(View.GONE);
                }
                return;
            }
            translate(route, text, draft.source(), draft.target(), glossary, line -> {
                if (!draft.finish(revision, line)) return;
                render.run();
                if (draft.canCopy()) {
                    drafts.translated(stamp);
                    draftHint.setVisibility(View.GONE);
                }
                if (draft.canCopy() && !session.active && !session.finishing) {
                    session.begin("文本翻译 · " + line.heading(), false);
                    session.update(app, "text", line);
                }
            });
        });
        java.util.function.Consumer<LanguagePlan> select = plan -> {
            cancelRequest();
            Prefs.savePlan(prefs, false, plan);
            draft.select(plan);
            render.run();
        };
        from.setOnClickListener(v -> picker.open(false, true, draft.source(), choice ->
                select.accept(new LanguagePlan(draft.source(), draft.target(), false).choose(true, choice))));
        to.setOnClickListener(v -> picker.open(false, false, draft.target(), choice ->
                select.accept(new LanguagePlan(draft.source(), draft.target(), false).choose(false, choice))));
        swap.setOnClickListener(v -> select.accept(new LanguagePlan(draft.target(), draft.source(), false)));
        auto.setOnClickListener(v -> select.accept(Prefs.plan(prefs, true)));
        original.addTextChangedListener(new TextWatcher() {
            public void afterTextChanged(Editable text) {
                cancelRequest();
                if (!restoring[0]) {
                    drafts.edit(text.toString());
                    draftHint.setVisibility(View.VISIBLE);
                    draftHint.setText(retention);
                }
                draft.edit(text.toString());
                render.run();
            }
            public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            public void onTextChanged(CharSequence s, int start, int before, int count) {}
        });
        render.run();
        if (drafts.enabled()) drafts.read(value -> {
            if (current != sheet || original.length() != 0) return;
            restoring[0] = true;
            original.setText(value);
            original.setSelection(value.length());
            restoring[0] = false;
            draftHint.setText("已恢复本机草稿，点击翻译后才会发送");
        });
    }

    void history() {
        sheet("翻译记录");
        note("仅保存在本机 · 只保存定稿文字，不保存录音");
        var records = Records.get(app).list();
        if (records.isEmpty()) note("还没有记录。完成翻译后可在这里回看双语内容。");
        SimpleDateFormat format = new SimpleDateFormat("MM-dd  HH:mm", Locale.getDefault());
        if (records.isEmpty()) return;
        EditText query = field("搜索日期、语言或原文和译文", "", 1);
        query.setSingleLine(true);
        int offset = body.getChildCount();
        Runnable refresh = () -> {
            body.removeViews(offset, body.getChildCount() - offset);
            String filter = query.getText().toString().trim().toLowerCase(Locale.ROOT);
            var matches = filter.isEmpty() ? java.util.Collections.<Long>emptySet() : Records.get(app).matching(filter);
            for (var meeting : records) {
                String title = format.format(new Date(meeting.id())) + "   " + meeting.label();
                if (filter.isEmpty() || title.toLowerCase(Locale.ROOT).contains(filter) || matches.contains(meeting.id())) {
                    row(title, meeting.count() + " 句  ›", () -> detail(meeting.id()));
                }
            }
            if (body.getChildCount() == offset) note("没有匹配的记录");
        };
        query.addTextChangedListener(Ui.onEdit(refresh));
        refresh.run();
    }

    private void detail(long meeting) {
        sheet("双语记录");
        String text = Records.get(app).text(meeting);
        row("复制全部", "›", () -> copy(text));
        row("导出文字", "›", () -> app.export(meeting));
        if (!session.active || meeting != session.meeting) {
            row("删除这条记录", "›", () -> new AlertDialog.Builder(app).setTitle("删除这条翻译记录？")
                    .setNegativeButton("取消", null).setPositiveButton("删除", (d, i) -> {
                        Records.get(app).delete(meeting);
                        if (session.meeting == meeting) { session.clearLines(); session.publish(); }
                        history();
                    }).show());
        }
        TextView content = note(text);
        content.setTextSize(18);
        content.setTextColor(ui.ink);
        content.setTextIsSelectable(true);
    }

    private void copy(String value) {
        app.getSystemService(ClipboardManager.class).setPrimaryClip(ClipData.newPlainText("FastTranslate", value));
        if (Build.VERSION.SDK_INT < 33) app.toast("已复制");
    }
}

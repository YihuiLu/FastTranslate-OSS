package com.fasttranslate.mobile;

import android.app.Dialog;
import android.graphics.drawable.ColorDrawable;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.function.Consumer;

import static com.fasttranslate.mobile.Ui.*;

// A separate dialog keeps the underlying editor, pending draft and cursor intact.
// 独立弹窗让底层编辑器、未译草稿和光标位置保持不变。
final class LanguagePicker {
    private final Ui ui;
    private Dialog dialog;

    LanguagePicker(Ui ui) { this.ui = ui; }

    void close() {
        if (dialog != null) dialog.dismiss();
        dialog = null;
    }

    void open(boolean voice, boolean source, ConversationLanguage selection,
              Consumer<ConversationLanguage> choose) {
        close();
        dialog = new Dialog(ui.context, ui.dark ? android.R.style.Theme_Material_Dialog_NoActionBar
                : android.R.style.Theme_Material_Light_Dialog_NoActionBar);
        Window window = dialog.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(0));
        window.setGravity(Gravity.BOTTOM);
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        var root = ui.box(true);
        root.setBackground(ui.shape(ui.card, 24));
        ui.pad(root, 18, 14);
        var header = ui.add(root, ui.box(false), MATCH, 48, 0);
        String title = source ? "选择源语言" : "选择目标语言";
        ui.add(header, ui.label(title, 20, ui.ink, true), 0, MATCH, 1);
        ui.add(header, ui.tool(R.drawable.close, "关闭语种列表", ui.ink, ui.subtle, this::close), 42, 42, 0);
        ui.gap(root, 8);
        EditText search = ui.add(root, new EditText(ui.context), MATCH, 50, 0);
        search.setSingleLine();
        search.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        search.setTextSize(15);
        search.setHint("搜索中文名、英文名或语言代码");
        search.setHintTextColor(ui.muted);
        search.setTextColor(ui.ink);
        search.setBackground(ui.shape(ui.subtle, 12));
        ui.pad(search, 12, 0);
        search.setSaveEnabled(false);
        TextView info = ui.add(root, ui.label("", 13, ui.muted, false), MATCH, WRAP, 0);
        ui.pad(info, 4, 10);
        ListView list = ui.add(root, new ListView(ui.context), MATCH, 0, 1);
        list.setDividerHeight(0);
        List<ConversationLanguage> options = new ArrayList<>();
        if (source && !voice) options.add(ConversationLanguage.AUTO);
        for (var lang : ConversationLanguage.values()) if (!voice || lang.spoken()) options.add(lang);
        List<ConversationLanguage> shown = new ArrayList<>();
        BaseAdapter adapter = new BaseAdapter() {
            @Override public int getCount() { return shown.size(); }
            @Override public ConversationLanguage getItem(int position) { return shown.get(position); }
            @Override public long getItemId(int position) { return position; }
            @Override public View getView(int position, View recycled, ViewGroup parent) {
                var lang = getItem(position);
                boolean selected = lang == selection;
                var row = ui.box(false);
                ui.pad(row, 12, 10);
                row.setMinimumHeight(ui.dp(58));
                if (selected) row.setBackground(ui.shape(ui.tint, 12));
                LinearLayout names = ui.add(row, ui.box(true), 0, WRAP, 1);
                ui.add(names, ui.label(lang.label, 16, selected ? ui.accent : ui.ink, true), MATCH, WRAP, 0);
                String detail = lang == ConversationLanguage.AUTO ? "由服务商判断原文语言"
                        : lang.apiName + "  ·  " + (voice ? lang.asr : lang.code);
                ui.add(names, ui.label(detail, 13, ui.muted, false), MATCH, WRAP, 0);
                ui.add(row, ui.label((selected ? "✓  " : "") + lang.grade(), 14,
                        selected ? ui.accent : ui.muted, selected), WRAP, WRAP, 0);
                return row;
            }
        };
        list.setAdapter(adapter);
        list.setOnItemClickListener((parent, view, position, id) -> {
            var selected = shown.get(position);
            close();
            choose.accept(selected);
        });
        Runnable refresh = () -> {
            String query = search.getText().toString().trim().toLowerCase(Locale.ROOT);
            shown.clear();
            for (var option : options) {
                String keys = String.join(" ", option.label, option.apiName, option.code, option.asr);
                if (keys.toLowerCase(Locale.ROOT).contains(query)) shown.add(option);
            }
            adapter.notifyDataSetChanged();
            list.setSelection(0);
            String help = voice ? "26 种语言，粤语另列  ·  分级代表验证优先级" : "92 个语种  ·  兼容接口的范围取决于模型";
            info.setText(shown.isEmpty() ? "没有匹配语种，请换个关键词" : help);
        };
        search.addTextChangedListener(Ui.onEdit(refresh));
        refresh.run();
        dialog.setContentView(root);
        dialog.show();
        var size = ui.context.getResources().getDisplayMetrics();
        window.setLayout(Math.min(ui.dp(560), size.widthPixels), (int)(size.heightPixels * .83));
    }
}

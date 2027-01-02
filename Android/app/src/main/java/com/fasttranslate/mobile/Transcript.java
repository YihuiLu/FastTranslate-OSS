package com.fasttranslate.mobile;

import android.content.SharedPreferences;
import android.view.Gravity;
import android.view.View;
import android.widget.*;
import java.util.*;
import static com.fasttranslate.mobile.Ui.*;

final class Transcript {
    final LinearLayout root;
    private final Ui ui;
    private final ScrollView[] scroll = new ScrollView[2];
    private final LinearLayout[] columns = new LinearLayout[2];
    private final Map<String, Row> rows = new LinkedHashMap<>();
    private int previousMode = -1;
    private long previousMeeting;

    private final class Row {
        final LinearLayout card;
        final TextView language, heading, time, original, translated;
        boolean highlighted;
        Line last;
        int lastSize;

        Row(boolean dual, long stamp) {
            card = ui.add(columns[0], ui.box(true), MATCH, WRAP, 0);
            ui.pad(card, 11, 10);
            LinearLayout header = ui.add(card, ui.box(false), MATCH, 24, 0);
            language = ui.add(header, ui.label("", 11, ui.accent, true), WRAP, 21, 0);
            language.setGravity(Gravity.CENTER);
            ui.pad(language, 7, 0);
            ui.gap(header, 8);
            heading = ui.add(header, ui.label("", 12, ui.muted, false), 0, MATCH, 1);
            heading.setSingleLine();
            heading.setEllipsize(android.text.TextUtils.TruncateAt.END);
            time = ui.add(header, ui.label(Session.clock(stamp), 12, ui.muted, false), WRAP, MATCH, 0);
            ui.gap(card, 4);
            original = ui.add(card, ui.label("", 15, ui.muted, false), MATCH, WRAP, 0);
            translated = ui.add(dual ? columns[1] : card, ui.label("", 19, ui.ink, true), MATCH, WRAP, 0);
            ui.pad(translated, dual ? 11 : 0, dual ? 11 : 3);
            for (TextView text : new TextView[]{original, translated}) {
                text.setTextIsSelectable(true);
                text.setLineSpacing(ui.dp(3), 1);
            }
            ((LinearLayout.LayoutParams) card.getLayoutParams()).bottomMargin = ui.dp(5);
        }

        void update(Line item, int mode, int size, boolean latest) {
            if (last == item && lastSize == size && highlighted == latest) return;
            last = item;
            lastSize = size;
            if (highlighted != latest) {
                highlighted = latest;
                card.setBackground(latest ? ui.shape(ui.subtle, 15) : null);
            }
            ConversationLanguage source = null;
            for (var option : ConversationLanguage.values()) {
                if (item.heading().startsWith(option.label + " ") || (option == ConversationLanguage.CHINESE && item.heading().startsWith("中文 "))) { source = option; break; }
            }
            if (source != null) {
                boolean zh = source == ConversationLanguage.CHINESE;
                language.setText(zh ? "中" : source.code.toUpperCase(Locale.ROOT));
                language.setBackground(ui.shape(zh ? 0x2415bf9e : ui.tint, 6));
                language.setTextColor(zh ? ui.dark ? 0xff66e4b6 : 0xff06795f : ui.accent);
            }
            language.setVisibility(source == null ? View.GONE : View.VISIBLE);
            heading.setText(ui.context.getString(R.string.translation_heading, item.heading(),
                    item.complete() ? "" : item.translation().isEmpty() ? "  ·  识别中" : "  ·  预译"));
            original.setVisibility(mode == 2 ? View.GONE : View.VISIBLE);
            translated.setVisibility(mode == 1 ? View.GONE : View.VISIBLE);
            original.setTextSize(mode == 0 ? size * .82f : size);
            original.setTextColor(mode == 0 ? ui.muted : ui.ink);
            translated.setTextSize(size);
            translated.setTextColor(latest ? ui.accent : ui.ink);
            String result = item.translation().isEmpty() ? (item.complete() ? item.heading() : "…") : item.translation();
            if (!item.original().contentEquals(original.getText())) original.setText(item.original());
            if (!result.contentEquals(translated.getText())) translated.setText(result);
            translated.setAlpha(item.complete() ? 1 : .70f);
        }
    }

    Transcript(Ui ui) {
        this.ui = ui;
        root = ui.box(true);
        for (int i = 0; i < 2; i++) {
            scroll[i] = ui.add(root, new ScrollView(ui.context), MATCH, 0, 1);
            columns[i] = ui.box(true);
            ui.pad(columns[i], 10, 6);
            scroll[i].addView(columns[i]);
        }
    }

    void render(long meeting, Map<String, Line> lines, Map<String, Long> times, SharedPreferences prefs) {
        int size = prefs.getInt("size", 19);
        int mode = prefs.getInt("mode", 0);
        boolean dual = mode == 3;
        boolean[] follow = {atEnd(0), atEnd(1)};
        if (previousMeeting != meeting || previousMode != mode) {
            Arrays.fill(follow, true);
            for (var column : columns) column.removeAllViews();
            rows.clear();
            previousMode = mode;
            previousMeeting = meeting;
        } else {
            // Evict only departed rows, retaining scroll position and text selection in the live window.
            // 仅移除已离开字幕窗口的行，保留其余行的滚动位置与选区。
            for (var iterator = rows.entrySet().iterator(); iterator.hasNext();) {
                var entry = iterator.next();
                if (lines.containsKey(entry.getKey())) continue;
                removeView(0, entry.getValue().card, follow[0]);
                if (dual) removeView(1, entry.getValue().translated, follow[1]);
                iterator.remove();
            }
        }
        scroll[1].setVisibility(dual ? View.VISIBLE : View.GONE);
        scroll[0].setRotation(dual && prefs.getBoolean("flip", false) ? 180 : 0);
        int remaining = lines.size();
        for (var entry : lines.entrySet()) {
            Row row = rows.computeIfAbsent(entry.getKey(), id -> new Row(dual, times.getOrDefault(id, 0L)));
            row.update(entry.getValue(), mode, size, --remaining == 0);
        }
        for (int i = 0; i < 2; i++) {
            ScrollView view = scroll[i];
            if (follow[i]) view.post(() -> view.scrollTo(0, view.getChildAt(0).getHeight()));
        }
    }

    private void removeView(int index, View child, boolean follow) {
        ScrollView view = scroll[index];
        int height = child.getHeight() + ((LinearLayout.LayoutParams) child.getLayoutParams()).bottomMargin;
        if (!follow && view.getScrollY() > child.getTop()) view.scrollBy(0, -height);
        columns[index].removeView(child);
    }

    private boolean atEnd(int index) {
        return columns[index].getHeight() - scroll[index].getScrollY() <= scroll[index].getHeight() + ui.dp(45);
    }
}

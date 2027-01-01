package com.fasttranslate.mobile;

import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class EmojiProtection {
    // Match only known labels. Keep bracketed prose, numbers, # and * in the text.
    // 仅匹配已知表情名，保留方括号正文、数字、井号和星号。
    private static final String LABEL = "\\[(?:" + (
            "微笑 撇嘴 色 发呆 得意 流泪 害羞 闭嘴 睡 大哭 尴尬 发怒 调皮 呲牙 龇牙 惊讶"
            + " 难过 囧 抓狂 吐 偷笑 愉快 可爱 白眼 傲慢 困 惊恐 流汗 憨笑 悠闲 大兵 奋斗"
            + " 咒骂 疑问 嘘 晕 衰 骷髅 敲打 再见 擦汗 抠鼻 鼓掌 糗大了 坏笑 左哼哼 右哼哼"
            + " 哼 哈欠 鄙视 委屈 快哭了 快哭 阴险 亲亲 可怜 菜刀 西瓜 啤酒 篮球 乒乓 咖啡"
            + " 饭 猪头 玫瑰 凋谢 嘴唇 爱心 心碎 蛋糕 闪电 炸弹 刀 足球 瓢虫 便便 月亮 太阳"
            + " 礼物 拥抱 强 弱 握手 胜利 抱拳 勾引 拳头 差劲 爱你 NO OK 合十"
            + " 捂脸 奸笑 机智 皱眉 耶 嘿哈 吃瓜 加油 汗 天啊 Emm 社会社会 旺柴"
            + " 好的 哇 打脸 翻白眼 666 让我看看 叹气 苦涩 裂开 破涕为笑 笑脸 生病"
            + " 脸红 恐惧 失望 无语 笑哭 破涕為笑"
            + " 福 红包 發 发抖 跳跳 转圈 磕头 回头 跳绳 右太极 左太极 激动 乱舞"
            + " 献吻 左推 右推 庆祝 烟花 爆竹"
    ).replace(' ', '|') + ")\\]";

    // Match the Mac emoji presentation and modifier-base ranges, including full joined sequences.
    // 对齐 Mac 表情呈现和肤色修饰基字符范围，整组保留连接符序列。
    private static final String DEFAULT_EMOJI = "⌚⌛⏩-⏬⏰⏳◽◾☔☕☝☹☺♈-♓♥♿⚓⚡⚪⚫⚽⚾⛄⛅⛎⛔⛪⛲⛳⛵⛹⛺⛽✅✊-✍✨❌❎❓-❕❗❤"
            + "➕-➗➰➿⬛⬜⭐⭕🀄🃏🆎🆑-🆚🇦-🇿🈁🈚🈯🈲-🈶🈸-🈺🉐🉑🌀-🌠🌭-🌵🌷-🍼🍾-🎓🎠-🏌🏏-🏓🏠"
            + "-🏰🏴🏸-🐾👀👂-📼📿-🔽🕋-🕎🕐-🕧🕴🕵🕺🖐🖕🖖🖤🗻-🙏🚀-🛅🛌🛐-🛒🛕-🛘🛜-🛟🛫🛬🛴-🛼🟠"
            + "-🟫🟰🤌-🤺🤼-🥅🥇-🧿🩰-🩼🪀-🪊🪎-🫆🫈🫍-🫜🫟-🫪🫯-🫸";
    private static final String VARIANT_EMOJI = "©®‼⁉™ℹ↔-↙↩↪⌨⏏⏭-⏯⏱⏲⏸-⏺Ⓜ▪▫▶◀◻◼☀-☄☎☑☘☠☢☣☦☪☮☯☸♀♂♟♠♣♦"
            + "♨♻♾⚒⚔-⚗⚙⚛⚜⚠⚧⚰⚱⛈⛏⛑⛓⛩⛰⛱⛴⛷⛸✂✈✉✏✒✔✖✝✡✳✴❄❇❣➡⤴⤵⬅-⬇〰〽㊗㊙"
            + "🅰🅱🅾🅿🈂🈷🌡🌤-🌬🌶🍽🎖🎗🎙-🎛🎞🎟🏍🏎🏔-🏟🏳🏵🏷🐿👁📽🕉🕊🕯🕰🕳🕶-🕹🖇🖊-🖍🖥🖨🖱🖲🖼🗂"
            + "-🗄🗑-🗓🗜-🗞🗡🗣🗨🗯🗳🗺🛋🛍-🛏🛠-🛥🛩🛰🛳";
    private static final String BASE = "(?:[" + DEFAULT_EMOJI + "](?!\uFE0E)\uFE0F?"
            + "|[" + VARIANT_EMOJI + "]\uFE0F)[🏻-🏿]?";
    private static final Pattern PATTERN = Pattern.compile(LABEL + "|[0-9#*]\uFE0F?\u20E3|"
            + BASE + "(?:\u200D" + BASE + ")*+[\\x{E0020}-\\x{E007F}]*+");
    private static final Pattern HAS_TEXT = Pattern.compile("[^\\p{P}\\p{Z}\\s]");

    private final String original;
    private final List<String> parts = new ArrayList<>();
    private final List<String> gaps = new ArrayList<>();
    private final String markerPrefix;
    private final boolean protectedText;

    EmojiProtection(String text) {
        original = text;
        Matcher emoji = PATTERN.matcher(text);
        protectedText = emoji.find();
        String prefix = "⟦E";
        while (protectedText && text.contains(prefix)) prefix += "X";
        markerPrefix = prefix;
        if (!protectedText) return;

        int previous = 0;
        int end = 0;
        do {
            end = add(previous, emoji.start(), end);
            previous = emoji.end();
        } while (emoji.find());
        end = add(previous, text.length(), end);
        gaps.add(text.substring(end));
    }

    private int add(int start, int stop, int last) {
        while (start < stop && Character.isWhitespace(original.charAt(start))) start++;
        while (start < stop && Character.isWhitespace(original.charAt(stop - 1))) stop--;
        String section = original.substring(start, stop);
        if (!HAS_TEXT.matcher(section).find()) return last;
        gaps.add(original.substring(last, start));
        parts.add(section);
        return stop;
    }

    boolean localOnly() { return protectedText && parts.isEmpty(); }
    String languageText() { return protectedText ? String.join(" ", parts) : original; }
    String marker(int index) { return markerPrefix + index + "⟧"; }
    int boundaries() { return Math.max(0, parts.size() - 1); }

    String payload() {
        if (!protectedText) return original;
        StringBuilder result = new StringBuilder();
        for (int i = 0; i < parts.size(); i++) {
            if (i != 0) result.append('\n').append(marker(i)).append('\n');
            result.append(parts.get(i));
        }
        return result.toString();
    }

    String restore(String translated) {
        if (!protectedText) return translated;
        if (localOnly()) return original;
        StringBuilder result = new StringBuilder();
        int start = 0;
        for (int i = 0; i < parts.size(); i++) {
            String marker = marker(i + 1);
            int end = i == parts.size() - 1 ? translated.length() : translated.indexOf(marker, start);
            if (end < start) return null;
            String part = PATTERN.matcher(translated.substring(start, end)).replaceAll("").trim();
            if (!HAS_TEXT.matcher(part).find() || part.contains(markerPrefix)
                    || ((part.contains("⟦") || part.contains("⟧")) && !parts.get(i).contains("⟦"))) return null;
            result.append(gaps.get(i)).append(part);
            start = end + marker.length();
        }
        return result.append(gaps.get(parts.size())).toString();
    }
}

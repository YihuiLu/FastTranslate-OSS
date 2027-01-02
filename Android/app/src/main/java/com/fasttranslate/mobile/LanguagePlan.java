package com.fasttranslate.mobile;

import static com.fasttranslate.mobile.ConversationLanguage.*;

// Freeze both endpoints per meeting. AUTO is a source only and has no reverse direction.
// 每场会议固定两个端点。自动识别只用作源语言，不做反向翻译。
record LanguagePlan(ConversationLanguage first, ConversationLanguage second, boolean bidirectional) {
    LanguagePlan {
        if (first == null || second == null || first == second || second == AUTO || (bidirectional && first == AUTO))
            throw new IllegalArgumentException("请选择不同的语言");
    }

    static LanguagePlan legacy(ConversationLanguage partner) {
        return new LanguagePlan(CHINESE, partner == null || partner == CHINESE || !partner.spoken() ? ENGLISH : partner, true);
    }

    static LanguagePlan restore(String source, String target, boolean twoWay, LanguagePlan fallback, boolean voice) {
        ConversationLanguage a = "auto".equals(source) ? AUTO : fromCode(source);
        ConversationLanguage b = fromCode(target);
        if (a == null || b == null || a == b) return fallback;
        if (voice && a != AUTO && (!a.spoken() || (twoWay && !b.spoken()))) return fallback;
        return new LanguagePlan(a, b, a != AUTO && twoWay);
    }

    String title() {
        return first.label + (bidirectional ? " ⇄ " : " → ") + second.label;
    }

    String hint() {
        if (first == AUTO) return "识别多种语言，统一译为" + second.label;
        return bidirectional ? "说" + first.label + "或" + second.label + "，自动识别并互译"
                : "说" + first.label + "，译为" + second.label;
    }

    boolean meeting() { return first == AUTO; }

    LanguagePlan reverse() {
        return meeting() ? this : new LanguagePlan(second, first, bidirectional);
    }

    LanguagePlan choose(boolean source, ConversationLanguage selected) {
        if (selected == (source ? second : first)) return reverse();
        return new LanguagePlan(source ? selected : first, source ? second : selected, selected != AUTO && bidirectional);
    }

    LanguagePlan chooseVoice(boolean source, ConversationLanguage selected) {
        LanguagePlan next = choose(source, selected);
        if ((!next.meeting() && !next.first.spoken()) || (next.bidirectional && !next.second.spoken())) return this;
        return next;
    }

    LanguagePlan mode(boolean automatic, boolean twoWay) {
        ConversationLanguage source = first == AUTO ? (second == CHINESE ? ENGLISH : CHINESE) : first;
        return new LanguagePlan(automatic ? AUTO : source, second, !automatic && twoWay);
    }

    ConversationLanguage targetFor(ConversationLanguage source) {
        if (source == null) return null;
        if (source == first || (meeting() && source.spoken())) return second;
        if (bidirectional && source == second) return first;
        return null;
    }

    ConversationLanguage hear(String code, String text, TechnicalGlossary glossary) {
        if (text.isEmpty()) return null;
        if (!meeting() && !bidirectional) return first;
        ConversationLanguage reported = recognition(code);
        if (meeting()) return reported == null ? AUTO : reported;
        if (reported == null) {
            if (code != null && !code.trim().isEmpty() && !code.equals("auto")) return null;
            boolean a = first.fits(text), b = second.fits(text);
            if (a == b) return null;
            reported = a ? first : second;
        }
        if (targetFor(reported) == null) {
            if (reported.code.equals("yue") && (first == CHINESE || second == CHINESE)) reported = CHINESE;
            else if (reported == CHINESE && first.code.equals("yue")) reported = first;
            else if (reported == CHINESE && second.code.equals("yue")) reported = second;
            else return null;
        }
        if (bidirectional && ((first == CHINESE && second == ENGLISH) || (first == ENGLISH && second == CHINESE)))
            return resolveEnglishChinese(reported, text, glossary);
        return reported;
    }
}

package com.fasttranslate.mobile;

import java.util.regex.Pattern;
import static com.fasttranslate.mobile.ConversationLanguage.*;

final class ManualTranslation {
    private static final Pattern CONTACT = Pattern.compile(
            "(?i)(?:https?://|www\\.)[^\\s\\p{IsHan}]+|(?<![a-z0-9.+_-])[a-z0-9.+_-]+@[a-z0-9._-]+");
    private static final Pattern WORD = Pattern.compile("[\\p{IsLatin}0-9]+(?:[._'-][\\p{IsLatin}0-9]+)*");
    private LanguagePlan plan;
    private final TechnicalGlossary glossary;
    private ConversationLanguage override;
    private ConversationLanguage detected;
    private String input = "";
    private String translation = "";
    private String error = "";
    private int revision;
    private boolean pending;
    private boolean localOnly;

    ManualTranslation(ConversationLanguage partner, TechnicalGlossary glossary) {
        this(LanguagePlan.legacy(partner), glossary);
    }

    ManualTranslation(LanguagePlan plan, TechnicalGlossary glossary) {
        this.glossary = glossary;
        select(plan);
    }

    void select(LanguagePlan languages) {
        plan = languages;
        override = null;
        edit(input);
    }

    void edit(String text) {
        input = text;
        EmojiProtection emoji = new EmojiProtection(text);
        localOnly = emoji.localOnly();
        detected = detect(emoji.languageText());
        clearResult();
    }

    private ConversationLanguage detect(String text) {
        if (!plan.bidirectional()) return plan.first();
        String body = CONTACT.matcher(text).replaceAll(" ");
        if (body.trim().isEmpty()) return plan.first();
        if (plan.first() != CHINESE && plan.second() != CHINESE) {
            // When scripts coincide, keep the displayed order and offer explicit reversal.
            // 文字体系相同的语言沿用所示顺序，允许用户手动反向。
            return plan.second().fits(body) && !plan.first().fits(body) ? plan.second() : plan.first();
        }
        ConversationLanguage partner = plan.targetFor(CHINESE);
        if (glossary != null && partner == ENGLISH) body = glossary.languageEvidence(body);
        long han = body.codePoints().filter(cp -> Character.UnicodeScript.of(cp) == Character.UnicodeScript.HAN).count();
        if (partner == JAPANESE && body.codePoints().anyMatch(cp -> {
            var script = Character.UnicodeScript.of(cp);
            return script == Character.UnicodeScript.HIRAGANA || script == Character.UnicodeScript.KATAKANA;
        })) return partner;
        if (partner == KOREAN && KOREAN.fits(body)) return partner;
        if (han == 0) return text.trim().isEmpty() ? CHINESE : partner;
        int words = 0;
        var word = WORD.matcher(body);
        while (word.find()) if (word.group().codePoints().anyMatch(Character::isLetter)) words++;
        return words > 1 && words > han ? partner : CHINESE;
    }

    boolean automatic() { return plan.bidirectional() && override == null; }
    ConversationLanguage source() { return override == null ? detected : override; }
    ConversationLanguage target() { return plan.targetFor(source()); }
    void reverse() {
        if (plan.meeting()) return;
        if (plan.bidirectional()) override = target();
        else { plan = plan.reverse(); detected = plan.first(); }
        clearResult();
    }
    void resetDirection() { override = null; clearResult(); }

    // Only the current revision can publish a complete translation to the clipboard action.
    // 只有当前输入和方向对应的完整译文才能交给复制按钮。
    private void clearResult() {
        revision++;
        translation = "";
        error = "";
        pending = false;
    }

    int begin() {
        clearResult();
        if (localOnly) translation = input;
        else pending = !input.trim().isEmpty();
        return revision;
    }

    boolean finish(int id, Line line) {
        if (revision != id || !pending) return false;
        pending = false;
        if (!line.complete() || line.translation().trim().isEmpty()) error = line.heading();
        else translation = line.translation();
        return true;
    }

    boolean pending() { return pending; }
    boolean localOnly() { return localOnly; }
    String translation() { return translation; }
    String error() { return error; }
    boolean canCopy() { return !translation.isEmpty() && !pending; }
}

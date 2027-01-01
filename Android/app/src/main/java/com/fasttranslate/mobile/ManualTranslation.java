package com.fasttranslate.mobile;

import java.util.regex.Pattern;
import static com.fasttranslate.mobile.ConversationLanguage.*;

final class ManualTranslation {
    private static final Pattern CONTACT = Pattern.compile(
            "(?i)(?:https?://|www\\.)[^\\s\\p{IsHan}]+|(?<![a-z0-9.+_-])[a-z0-9.+_-]+@[a-z0-9._-]+");
    private static final Pattern WORD = Pattern.compile("[\\p{IsLatin}0-9]+(?:[._'-][\\p{IsLatin}0-9]+)*");
    private final ConversationLanguage partner;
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
        this.partner = partner;
        this.glossary = glossary;
        detected = CHINESE;
    }

    void edit(String text) {
        input = text;
        EmojiProtection emoji = new EmojiProtection(text);
        localOnly = emoji.localOnly();
        detected = detect(emoji.languageText());
        clearResult();
    }

    private ConversationLanguage detect(String text) {
        String body = CONTACT.matcher(text).replaceAll(" ");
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

    boolean automatic() { return override == null; }
    ConversationLanguage source() { return automatic() ? detected : override; }
    ConversationLanguage target() { return partner.targetFor(source()); }
    void reverse() { override = target(); clearResult(); }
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

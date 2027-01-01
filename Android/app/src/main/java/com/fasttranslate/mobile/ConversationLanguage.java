package com.fasttranslate.mobile;

import java.util.Locale;

enum ConversationLanguage {
    CHINESE("zh", "Chinese", "中文"),
    ENGLISH("en", "English", "英语"),
    JAPANESE("ja", "Japanese", "日语"),
    KOREAN("ko", "Korean", "韩语"),
    SPANISH("es", "Spanish", "西语"),
    FRENCH("fr", "French", "法语"),
    GERMAN("de", "German", "德语");

    final String code;
    final String apiName;
    final String label;

    ConversationLanguage(String code, String apiName, String label) {
        this.code = code;
        this.apiName = apiName;
        this.label = label;
    }

    static ConversationLanguage fromCode(String value) {
        String code = value.toLowerCase(Locale.ROOT).split("[-_]", 2)[0];
        if (code.equals("yue")) return CHINESE;
        for (ConversationLanguage language : values()) {
            if (language.code.equals(code) || language.apiName.equalsIgnoreCase(value)) return language;
        }
        return null;
    }

    ConversationLanguage targetFor(ConversationLanguage source) {
        if (source == CHINESE) return this;
        if (source == this) return CHINESE;
        return null;
    }

    private static final java.util.regex.Pattern SCIENCE = java.util.regex.Pattern.compile(
            "(?i)(?:[µμ]m|[µμ]s|[µμ]A|[µμ]V|[µμ]F|H[αβ]|[αβδλθσΔΩ](?![\\p{IsGreek}]))");

    boolean fits(String text) {
        text = SCIENCE.matcher(text).replaceAll(" ");
        boolean latin = false, han = false, kana = false, hangul = false, other = false;
        int hanCount = 0, latinWords = 0;
        boolean previousLatin = false;
        for (int offset = 0; offset < text.length();) {
            int cp = text.codePointAt(offset);
            offset += Character.charCount(cp);
            boolean currentLatin = Character.isLetter(cp) && Character.UnicodeScript.of(cp) == Character.UnicodeScript.LATIN;
            if (currentLatin && !previousLatin) latinWords++;
            previousLatin = currentLatin;
            if (!Character.isLetter(cp)) continue;
            switch (Character.UnicodeScript.of(cp)) {
                case LATIN -> latin = true;
                case HAN -> { han = true; hanCount++; }
                case HIRAGANA, KATAKANA -> kana = true;
                case HANGUL -> hangul = true;
                case COMMON, INHERITED -> { }
                default -> other = true;
            }
        }
        return switch (this) {
            case CHINESE -> han && hanCount * 2 >= latinWords && !kana && !hangul && !other;
            case JAPANESE -> (han || kana) && !hangul && !other;
            case KOREAN -> hangul && !kana && !other;
            default -> latin && (hanCount == 0 || latinWords > hanCount) && !kana && !hangul && !other;
        };
    }

    static ConversationLanguage resolve(ConversationLanguage reported, ConversationLanguage partner,
                                        String text, TechnicalGlossary glossary) {
        if (partner.targetFor(reported) == null) return null;
        if (glossary == null || partner != ENGLISH || text.codePoints().noneMatch(
                cp -> Character.UnicodeScript.of(cp) == Character.UnicodeScript.HAN))
            return reported.fits(text) ? reported : null;
        String evidence = glossary.languageEvidence(text);
        if (reported.fits(evidence)) return reported;
        if (reported == ENGLISH && !text.equals(evidence) && CHINESE.fits(evidence)
                && evidence.codePoints().noneMatch(cp -> Character.UnicodeScript.of(cp) == Character.UnicodeScript.LATIN)
                && evidence.codePoints().filter(
                cp -> Character.UnicodeScript.of(cp) == Character.UnicodeScript.HAN).count() >= 2)
            return CHINESE;
        return reported.fits(text) ? reported : null;
    }

    boolean acceptsTranslation(String original, String translation) {
        return acceptsTranslation(original, translation, null);
    }

    boolean acceptsTranslation(String original, String translation, TechnicalGlossary glossary) {
        boolean matches = fits(translation) || (this == CHINESE && glossary != null
                && fits(glossary.languageEvidence(translation)));
        return matches && !translation.replaceAll("[\\p{P}\\p{Z}\\s]+", "")
                .equalsIgnoreCase(original.replaceAll("[\\p{P}\\p{Z}\\s]+", ""));
    }
}

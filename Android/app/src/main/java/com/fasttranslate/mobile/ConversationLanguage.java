package com.fasttranslate.mobile;

import java.util.Locale;

final class ConversationLanguage {
    private static final ConversationLanguage[] ALL = LanguageTable.create();
    static final ConversationLanguage AUTO = new ConversationLanguage("auto", "auto", "自动识别", "", "");
    static final ConversationLanguage CHINESE = fromCode("zh"), ENGLISH = fromCode("en"),
            JAPANESE = fromCode("ja"), KOREAN = fromCode("ko");
    final String code;
    final String apiName;
    final String label;
    final String asr;
    final String tier;

    ConversationLanguage(String code, String apiName, String label, String asr, String tier) {
        this.code = code;
        this.apiName = apiName;
        this.label = label;
        this.asr = asr;
        this.tier = tier;
    }

    static ConversationLanguage[] values() { return ALL.clone(); }

    String grade() {
        return switch (tier) {
            case "core" -> "核心";
            case "extended" -> "扩展";
            default -> "实验";
        };
    }

    boolean spoken() { return !asr.isEmpty(); }

    static ConversationLanguage fromCode(String value) {
        if (value == null || value.trim().isEmpty()) return null;
        String code = value.trim().toLowerCase(Locale.ROOT).replace('-', '_');
        for (var language : ALL) {
            if (language.code.equals(code) || language.apiName.equalsIgnoreCase(value)) return language;
        }
        String base = code.split("_", 2)[0];
        for (var language : ALL) {
            if (language.code.equals(base) || (language.spoken() && language.asr.equals(base))) return language;
        }
        return null;
    }

    static ConversationLanguage recognition(String value) {
        ConversationLanguage language = fromCode(value);
        if (language != null && language.code.equals("zh_tw")) return CHINESE;
        return language != null && language.spoken() ? language : null;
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
        return switch (code) {
            case "zh", "zh_tw", "yue" -> han && hanCount * 2 >= latinWords && !kana && !hangul && !other;
            case "ja" -> (han || kana) && !hangul && !other;
            case "ko" -> hangul && !kana && !other;
            case "ru", "be", "uk", "bg", "mk" -> hasScript(text, Character.UnicodeScript.CYRILLIC);
            case "sr", "kk", "uz", "az" -> latin || hasScript(text, Character.UnicodeScript.CYRILLIC);
            case "ar", "fa", "ur", "arz", "ary", "ars", "acm", "acq", "apc", "ajp", "aeb" ->
                    hasScript(text, Character.UnicodeScript.ARABIC);
            case "hi", "mai", "mr", "ne" -> hasScript(text, Character.UnicodeScript.DEVANAGARI);
            case "sd" -> hasScript(text, Character.UnicodeScript.ARABIC) || hasScript(text, Character.UnicodeScript.DEVANAGARI);
            case "bn", "as" -> hasScript(text, Character.UnicodeScript.BENGALI);
            case "th" -> hasScript(text, Character.UnicodeScript.THAI);
            case "ta" -> hasScript(text, Character.UnicodeScript.TAMIL);
            case "te" -> hasScript(text, Character.UnicodeScript.TELUGU);
            case "gu" -> hasScript(text, Character.UnicodeScript.GUJARATI);
            case "kn" -> hasScript(text, Character.UnicodeScript.KANNADA);
            case "or" -> hasScript(text, Character.UnicodeScript.ORIYA);
            case "si" -> hasScript(text, Character.UnicodeScript.SINHALA);
            case "my" -> hasScript(text, Character.UnicodeScript.MYANMAR);
            case "km" -> hasScript(text, Character.UnicodeScript.KHMER);
            case "lo" -> hasScript(text, Character.UnicodeScript.LAO);
            case "ka" -> hasScript(text, Character.UnicodeScript.GEORGIAN);
            case "hy" -> hasScript(text, Character.UnicodeScript.ARMENIAN);
            case "el" -> hasScript(text, Character.UnicodeScript.GREEK);
            case "he" -> hasScript(text, Character.UnicodeScript.HEBREW);
            default -> latin && (hanCount == 0 || latinWords > hanCount) && !kana && !hangul && !other;
        };
    }

    private static boolean hasScript(String text, Character.UnicodeScript script) {
        return text.codePoints().anyMatch(cp -> Character.isLetter(cp) && Character.UnicodeScript.of(cp) == script);
    }

    static ConversationLanguage resolveEnglishChinese(ConversationLanguage reported, String text, TechnicalGlossary glossary) {
        if (glossary == null || text.codePoints().noneMatch(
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

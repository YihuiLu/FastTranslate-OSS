package com.fasttranslate.mobile;

record Line(String heading, String original, String translation, boolean complete, ConversationLanguage target) {
    Line(String heading, String original, String translation, boolean complete) {
        this(heading, original, translation, complete, null);
    }
    static Line name(String value) { return new Line("专名", value, value, true); }
}

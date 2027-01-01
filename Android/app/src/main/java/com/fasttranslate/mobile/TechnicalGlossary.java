package com.fasttranslate.mobile;

import org.json.JSONArray;
import org.json.JSONObject;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class TechnicalGlossary {
    record Term(String source, String target) {}
    private record Entry(String english, String chinese, Pattern spellings) {}
    private record Hit(int start, int end, Term term) {}
    private final List<Entry> entries = new ArrayList<>();

    private String domain;
    static TechnicalGlossary load(String domain, String additions) {
        if (domain.trim().isEmpty() && additions.trim().isEmpty()) return null;
        TechnicalGlossary glossary = new TechnicalGlossary();
        glossary.domain = domain;
        for (String line : additions.split("\\R")) {
            String[] pair = line.split("=", 2);
            if (pair.length == 2) glossary.add(pair[0], pair[1], "");
        }
        return glossary;
    }

    void add(String english, String chinese, String aliases) {
        english = english.trim();
        chinese = chinese.trim();
        if (english.isEmpty() || chinese.isEmpty() || english.length() > 128 || chinese.length() > 128) return;
        var names = new ArrayList<>(java.util.Arrays.asList(english, chinese));
        for (String name : aliases.split("\\|")) if (!name.trim().isEmpty()) names.add(name.trim());
        names.sort(Comparator.comparingInt(String::length).reversed());
        var alternatives = new ArrayList<String>();
        for (String name : names) {
            String left = isLatinWord(name.charAt(0)) ? "(?<![\\p{IsLatin}0-9])" : "";
            String right = isLatinWord(name.charAt(name.length()-1)) ? "(?![\\p{IsLatin}0-9])" : "";
            alternatives.add(left + Pattern.quote(name) + right);
        }
        entries.add(new Entry(english, chinese, Pattern.compile(String.join("|", alternatives),
                Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE)));
    }

    private static boolean isLatinWord(char ch) {
        return Character.UnicodeScript.of(ch) == Character.UnicodeScript.LATIN || Character.isDigit(ch);
    }

    private static final Pattern EDGE_PUNCTUATION = Pattern.compile("^[\\p{P}\\s]+|[\\p{P}\\s]+$");

    String standaloneName(String text) {
        String name = EDGE_PUNCTUATION.matcher(text).replaceAll("");
        for (Entry entry : entries) {
            if (entry.english.equals(entry.chinese) && entry.spellings.matcher(name).matches())
                return entry.english;
        }
        return null;
    }

    String languageEvidence(String sentence) {
        StringBuilder evidence = new StringBuilder(sentence);
        for (Entry entry : entries) {
            Matcher matcher = entry.spellings.matcher(sentence);
            while (matcher.find()) {
                if (!isLatinWord(sentence.charAt(matcher.start())))
                    continue;
                for (int i = matcher.start(); i < matcher.end(); i++) evidence.setCharAt(i, ' ');
            }
        }
        return evidence.toString();
    }

    List<Term> match(String text, ConversationLanguage target) {
        var hits = new ArrayList<Hit>();
        for (Entry entry : entries) {
            String translation = switch (target) {
                case CHINESE -> entry.chinese;
                case ENGLISH -> entry.english;
                default -> entry.english.equals(entry.chinese) ? entry.english : null;
            };
            if (translation == null) continue;
            Matcher matcher = entry.spellings.matcher(text);
            while (matcher.find()) hits.add(new Hit(matcher.start(), matcher.end(), new Term(matcher.group(), translation)));
        }
        hits.sort(Comparator.comparingInt(Hit::start).thenComparing(Comparator.comparingInt(Hit::end).reversed()));
        List<Term> terms = new ArrayList<>();
        int end = 0;
        for (Hit hit : hits) {
            if (hit.start < end) continue;
            end = hit.end;
            if (!terms.contains(hit.term)) terms.add(hit.term);
            if (terms.size() == 16) break;
        }
        return terms;
    }

    void configure(JSONObject options, String text, ConversationLanguage target) throws org.json.JSONException {
        if (!domain.trim().isEmpty()) options.put("domains", domain);
        var terms = new JSONArray();
        for (Term term : match(text, target))
            terms.put(new JSONObject().put("source", term.source).put("target", term.target));
        if (terms.length() != 0) options.put("terms", terms);
    }
}

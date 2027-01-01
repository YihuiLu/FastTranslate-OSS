package com.fasttranslate.mobile;

import com.google.gson.Gson;
import com.google.gson.annotations.SerializedName;
import org.junit.Test;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Objects;
import static org.junit.Assert.*;
import static com.fasttranslate.mobile.ConversationLanguage.*;

public class QualityCorpusTest {
    private record Term(String en, String zh) {}
    private record Example(String id, String source, String target, String reference,
                           Term[] glossary, @SerializedName("protected") String[] keep, String[] emoji) {}
    private record Corpus(int version, Example[] text, String[] local, String[] failures) {}

    private static Corpus corpus() throws Exception {
        try (var stream = Objects.requireNonNull(QualityCorpusTest.class.getResourceAsStream("/cases.json"));
             var reader = new InputStreamReader(stream, StandardCharsets.UTF_8)) {
            return new Gson().fromJson(reader, Corpus.class);
        }
    }

    @Test public void verifySharedDirectionsTermsAndProtectedPayloads() throws Exception {
        var corpus = corpus();
        assertEquals(1, corpus.version);
        assertTrue(corpus.text.length >= 200);
        var ids = new HashSet<String>();
        for (var row : corpus.text) {
            assertTrue(row.id, ids.add(row.id));
            var glossary = new TechnicalGlossary();
            for (var term : row.glossary) glossary.add(term.en, term.zh, "");
            var draft = new ManualTranslation(ENGLISH, glossary);
            draft.edit(row.source);
            assertFalse(row.id, draft.localOnly());
            assertEquals(row.id, row.target, draft.target().code);
            var emoji = new EmojiProtection(row.source);
            for (var literal : row.keep) assertTrue(row.id, emoji.payload().contains(literal));
            for (var label : row.emoji) assertFalse(row.id, emoji.payload().contains(label));
            assertEquals(row.id, row.source, emoji.restore(emoji.payload()));
            var terms = glossary.match(emoji.payload(), draft.target());
            for (var term : row.glossary) {
                String expected = draft.target() == CHINESE ? term.zh : term.en;
                assertTrue(row.id, terms.stream().anyMatch(t -> t.target().equals(expected)));
            }
            String output = new EmojiProtection(row.reference).languageText();
            assertTrue(row.id, draft.target().acceptsTranslation(emoji.languageText(), output, glossary));
        }
    }

    @Test public void pureEmojiBypassesNetworkAndSurvivesUnchanged() throws Exception {
        var draft = new ManualTranslation(ENGLISH, null);
        for (var original : corpus().local) {
            draft.edit(original);
            draft.begin();
            assertTrue(original, draft.localOnly());
            assertFalse(original, draft.pending());
            assertTrue(original, draft.canCopy());
            assertEquals(original, original, draft.translation());
        }
    }

    @Test public void latePartialAndFailedResponsesCannotBeCopied() throws Exception {
        var corpus = corpus();
        assertTrue(Arrays.asList(corpus.failures).containsAll(
                Arrays.asList("cancel", "truncated", "rateLimit", "offline")));
        for (var failure : corpus.failures) {
            var draft = new ManualTranslation(ENGLISH, null);
            draft.edit("Ready");
            int id = draft.begin();
            switch (failure) {
                case "cancel" -> {
                    draft.edit("New input");
                    assertFalse(draft.finish(id, new Line("", "Ready", "就绪", true)));
                }
                case "truncated" -> draft.finish(id, new Line("译文不完整", "Ready", "就", false));
                case "rateLimit" -> {
                    String message = CloudProblem.describe(429, "");
                    assertEquals(CloudProblem.BUSY, message);
                    draft.finish(id, new Line(message, "Ready", "", true));
                }
                case "offline" -> draft.finish(id, new Line("网络中断或超时", "Ready", "", true));
                default -> fail(failure);
            }
            assertFalse(failure, draft.pending());
            assertFalse(failure, draft.canCopy());
            assertEquals(failure, "", draft.translation());
        }
    }
}

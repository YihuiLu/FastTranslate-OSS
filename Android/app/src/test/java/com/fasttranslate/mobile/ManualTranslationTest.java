package com.fasttranslate.mobile;

import org.junit.Test;
import static org.junit.Assert.*;
import static com.fasttranslate.mobile.ConversationLanguage.*;

public class ManualTranslationTest {
    private final ManualTranslation draft = new ManualTranslation(ENGLISH, null);
    private static final Line GOOD = new Line("英语 → 中文", "Thanks", "谢谢", true, CHINESE);

    @Test public void onlyCompleteTranslationCanBeCopied() {
        draft.edit("Thanks");
        assertFalse(draft.canCopy());
        int revision = draft.begin();
        assertTrue(draft.pending());
        assertTrue(draft.finish(revision, GOOD));
        assertTrue(draft.canCopy());
        assertEquals("谢谢", draft.translation());
        assertFalse(draft.finish(revision, GOOD));
        int retry = draft.begin();
        assertFalse(draft.canCopy());
        assertEquals("", draft.translation());
        assertTrue(draft.finish(retry, new Line("网络中断", "Thanks", "", true)));
        assertFalse(draft.canCopy());
        assertEquals("", draft.translation());
        assertEquals("网络中断", draft.error());
        assertTrue(draft.finish(draft.begin(), new Line("未完成", "Thanks", "谢", false)));
        assertFalse(draft.canCopy());
    }

    @Test public void editsDiscardOldResultsIncludingLateReplies() {
        draft.edit("Thanks");
        int revision = draft.begin();
        draft.edit("今天见");
        int next = draft.begin();
        assertFalse(draft.finish(revision, GOOD));
        assertTrue(draft.pending());
        assertTrue(draft.finish(next, new Line("中文 → 英语", "今天见", "See you today", true)));
        assertTrue(draft.canCopy());
        draft.edit("   ");
        draft.begin();
        assertFalse(draft.pending());
        assertFalse(draft.canCopy());
        assertEquals("", draft.translation());
    }

    @Test public void changingDirectionDiscardsResultsAndResetRespectsCurrentText() {
        draft.edit("Thanks");
        assertEquals(ENGLISH, draft.source());
        int previous = draft.begin();
        draft.reverse();
        assertFalse(draft.finish(previous, GOOD));
        assertEquals(CHINESE, draft.source());
        assertEquals(ENGLISH, draft.target());
        assertFalse(draft.automatic());
        draft.edit("Good morning");
        assertEquals(CHINESE, draft.source());
        draft.resetDirection();
        assertTrue(draft.automatic());
        assertEquals(ENGLISH, draft.source());
        assertTrue(draft.finish(draft.begin(), new Line("英语 → 中文", "Good morning", "早上好", true)));
        draft.reverse();
        assertFalse(draft.canCopy());
    }

    @Test public void detectBodyWithoutLabelsOrTechnicalPrefix() {
        for (String sentence : new String[]{"Thanks[微笑]", "[捂脸]OK", "See you[握手][握手]",
                "Please check 设备 before tomorrow"}) {
            draft.edit(sentence);
            assertEquals(sentence, ENGLISH, draft.source());
            assertEquals(CHINESE, draft.target());
        }
        for (String sentence : new String[]{"FastTranslate 今天测试一下", "Qwen3-ASR 什么时候上线？",
                "https://example.com/x 现在开会", "a.b@team.example 好", "OK 确认[握手]"}) {
            draft.edit(sentence);
            assertEquals(sentence, CHINESE, draft.source());
            assertEquals(ENGLISH, draft.target());
        }
    }

    @Test public void partnerAndGlossaryStayInEffect() {
        var japanese = new ManualTranslation(JAPANESE, null);
        japanese.edit("明日は雨です[微笑]");
        assertEquals(JAPANESE, japanese.source());
        japanese.edit("晚上好");
        assertEquals(JAPANESE, japanese.target());
        var korean = new ManualTranslation(KOREAN, null);
        korean.edit("안녕하세요");
        assertEquals(KOREAN, korean.source());
        var industry = new ManualTranslation(ENGLISH, TechnicalGlossary.load("", "Open Source Project=开源项目"));
        industry.edit("Open Source Project 更新");
        assertEquals(CHINESE, industry.source());
    }

    @Test public void localEmojiDoesNotStartNetworkRequest() {
        for (String text : new String[]{"[微笑]🙂\n👩🏽‍💻 [握手][握手]！！！",
                "👨‍👩‍👧‍👦🇨🇳🏳️‍🌈👩🏼‍💻✌🏾1️⃣#️⃣*️⃣❤️", " [旺柴][捂脸] ", "ℹ️↩️⛳"}) {
            draft.edit(text);
            assertTrue(text, draft.localOnly());
            draft.begin();
            assertFalse(draft.pending());
            assertTrue(draft.canCopy());
            assertEquals(text, draft.translation());
        }
    }

    @Test public void bracketedProseAndNonEmojiSymbolsStayTranslatable() {
        String sentence = "[重要通知] [Project A] 2026 # * ™ ❤︎";
        EmojiProtection emoji = new EmojiProtection(sentence);
        assertFalse(emoji.localOnly());
        assertEquals(sentence, emoji.payload());
        assertEquals(sentence, emoji.languageText());
    }

    @Test public void restoreInlineEmojiInOriginalPosition() {
        var emoji = new EmojiProtection(" [旺柴] Thanks 👍🏽 see you tomorrow 👩🏼‍💻");
        assertEquals("Thanks\n⟦E1⟧\nsee you tomorrow", emoji.payload());
        assertEquals("Thanks see you tomorrow", emoji.languageText());
        assertEquals(" [旺柴] 谢谢 👍🏽 明天见 👩🏼‍💻", emoji.restore("谢谢\n⟦E1⟧\n明天见"));
    }

    @Test public void preserveLiteralMarkersAndStripInventedEmoji() {
        var emoji = new EmojiProtection("Keep ⟦E1⟧🙂thanks");
        assertEquals("Keep ⟦E1⟧" + "\n⟦EX1⟧\nthanks", emoji.payload());
        assertEquals("保留 ⟦E1⟧🙂谢谢", emoji.restore("保留 ⟦E1⟧⟦EX1⟧谢谢[微笑]😭"));
    }

    @Test public void reorderedMissingDuplicatedAndEmptyBoundariesAreRejected() {
        var emoji = new EmojiProtection("Hi🙂thanks[握手]bye");
        assertNull(emoji.restore("你好 谢谢 再见"));
        assertNull(emoji.restore("你好⟦E2⟧谢谢⟦E1⟧再见"));
        assertNull(emoji.restore("你好⟦E1⟧谢谢⟦E1⟧再见⟦E2⟧再见"));
        assertNull(emoji.restore("你好⟦E1⟧⟦E2⟧再见"));
        assertEquals("你好🙂谢谢[握手]再见", emoji.restore("你好⟦E1⟧谢谢⟦E2⟧再见"));
    }
}

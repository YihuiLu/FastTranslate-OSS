package com.fasttranslate.mobile;

import org.junit.Test;
import static org.junit.Assert.*;
import static com.fasttranslate.mobile.ConversationLanguage.*;

public class TranslationTest {
    @Test public void routeOnlySelectedPair() {
        assertEquals(CHINESE, LanguagePlan.legacy(JAPANESE).targetFor(fromCode("ja-JP")));
        assertEquals(JAPANESE, LanguagePlan.legacy(JAPANESE).targetFor(fromCode("zh_CN")));
        assertNull(LanguagePlan.legacy(JAPANESE).targetFor(ENGLISH));
        assertNull(LanguagePlan.legacy(ENGLISH).targetFor(fromCode("xx")));
    }

    @Test public void keepScientificUnits() {
        assertTrue(ENGLISH.fits("Use a 3.75 μm pixel and an Hα filter."));
        assertTrue(CHINESE.fits("Hα 滤镜的厚度为 500 µm。"));
        assertFalse(CHINESE.fits("明日は雨です。"));
    }

    @Test public void rejectEchoesAndEmptyResponses() {
        assertFalse(ENGLISH.acceptsTranslation("Good afternoon!", "Good afternoon."));
        assertFalse(ENGLISH.acceptsTranslation("下午好", ""));
        assertTrue(ENGLISH.acceptsTranslation("下午好", "Good afternoon!"));
    }

    @Test public void preferLongestTermInBothDirections() {
        TechnicalGlossary terms = TechnicalGlossary.load("", "focal=焦点\nfocal length=焦距\nAI=人工智能");
        var hits = terms.match("The focal length of this rail", CHINESE);
        assertEquals(1, hits.size());
        assertEquals("焦距", hits.get(0).target());
        assertEquals("focal length", terms.match("调整焦距", ENGLISH).get(0).target());
        assertTrue(terms.match("调整焦距", JAPANESE).isEmpty());
    }

    @Test public void preserveLongMeetingTime() {
        assertEquals("00:00:00", Session.clock(999));
        assertEquals("25:01:02", Session.clock(90062000));
    }
}

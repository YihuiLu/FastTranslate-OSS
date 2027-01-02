package com.fasttranslate.mobile;

import java.util.Arrays;
import java.util.HashSet;
import org.junit.Test;
import static org.junit.Assert.*;
import static com.fasttranslate.mobile.ConversationLanguage.*;

public class LanguagePlanTest {
    @Test public void cataloguePreservesProviderCodesAndQualityTiers() {
        var languages = values();
        var codes = new HashSet<String>();
        var asr = new HashSet<String>();
        for (var language : languages) {
            assertTrue(codes.add(language.code));
            assertSame(language, fromCode(language.code));
            assertSame(language, fromCode(language.apiName));
            if (language.spoken()) {
                assertTrue(asr.add(language.asr));
                assertSame(language, recognition(language.asr));
            }
        }
        assertEquals(92, codes.size());
        assertEquals(27, asr.size());
        assertEquals(2, Arrays.stream(languages).filter(l -> l.grade().equals("核心")).count());
        assertEquals(22, Arrays.stream(languages).filter(l -> l.grade().equals("扩展")).count());
        assertEquals(68, Arrays.stream(languages).filter(l -> l.grade().equals("实验")).count());
        assertSame(fromCode("tl"), recognition("fil-PH"));
        assertSame(fromCode("nb"), recognition("no"));
        assertSame(fromCode("yue"), recognition("yue-HK"));
        assertNotSame(CHINESE, recognition("yue"));
        assertNotSame(CHINESE, fromCode("zh-TW"));
        assertSame(CHINESE, recognition("zh-TW"));
        assertNull(recognition("he"));
        assertNull(recognition("xx"));
    }

    @Test public void everyTextDirectionCanBeSelectedAndReversed() {
        var fallback = LanguagePlan.legacy(ENGLISH);
        int count = 0;
        for (var b : values()) {
            var automatic = LanguagePlan.restore("auto", b.code, false, fallback, false);
            assertSame(b, automatic.targetFor(AUTO));
            assertSame(automatic, automatic.reverse());
            for (var a : values()) {
                if (a == b) continue;
                var plan = LanguagePlan.restore(a.code, b.code, false, fallback, false);
                assertFalse(plan.bidirectional());
                var draft = new ManualTranslation(plan, null);
                draft.edit("Sample 42");
                assertSame(a, draft.source());
                assertSame(b, draft.target());
                int previous = draft.begin();
                draft.reverse();
                assertSame(b, draft.source());
                assertSame(a, draft.target());
                assertFalse(draft.finish(previous, new Line("", "", "stale", true)));
                count++;
            }
        }
        assertEquals(8372, count);
    }

    @Test public void audioSourceCapabilitiesAndTargetsAreIndependent() {
        var fallback = LanguagePlan.legacy(ENGLISH);
        int dual = 0;
        for (var b : values()) {
            var meeting = LanguagePlan.restore("auto", b.code, false, fallback, true);
            assertTrue(meeting.meeting());
            assertSame(AUTO, meeting.hear("", "Hi", null));
            for (var a : values()) {
                if (!a.spoken()) continue;
                assertSame(b, meeting.targetFor(a));
                if (a == b) continue;
                var fixed = LanguagePlan.restore(a.code, b.code, false, fallback, true);
                assertSame(a, fixed.hear("", "Sample", null));
                assertSame(b, fixed.targetFor(a));
                assertNull(fixed.targetFor(b));
                var pair = LanguagePlan.restore(a.code, b.code, true, fallback, true);
                if (!b.spoken()) {
                    assertSame(fallback, pair);
                    continue;
                }
                assertSame(a, pair.targetFor(b));
                assertSame(b, pair.targetFor(a));
                assertNull(pair.hear("xx", "Test", null));
                dual++;
            }
        }
        assertEquals(702, dual);
        assertSame(fallback, LanguagePlan.restore("he", "fr", false, fallback, true));
        assertSame(fallback, LanguagePlan.restore("ja", "ja", true, fallback, true));
        assertSame(fallback, LanguagePlan.restore("auto", "auto", false, fallback, false));
    }

    @Test public void voiceDirectionRemainsValidOnCollisionAndProviderAliases() {
        var french = fromCode("fr");
        var persian = fromCode("fa");
        var cantonese = fromCode("yue");
        var fixed = new LanguagePlan(french, persian, false);
        assertSame(fixed, fixed.chooseVoice(false, french));
        assertSame(french, fixed.hear("de", "Bonjour", null));
        assertSame(AUTO, new LanguagePlan(AUTO, persian, false).hear("xx", "Hello", null));
        assertSame(CHINESE, new LanguagePlan(french, CHINESE, true).hear("yue", "你好", null));
        assertSame(cantonese, new LanguagePlan(cantonese, french, true).hear("zh", "你好", null));
        assertSame(cantonese, new LanguagePlan(cantonese, CHINESE, true).hear("yue", "你好", null));
    }

    @Test public void unrelatedSpeechIsNeverRelabeledAsChineseOrEnglish() {
        var french = fromCode("fr");
        var pair = new LanguagePlan(JAPANESE, french, true);
        assertSame(JAPANESE, pair.hear("", "おはようございます", null));
        assertSame(french, pair.hear("fr-FR", "Bonjour", null));
        assertNull(pair.hear("en", "Good morning", null));
        assertNull(pair.hear("", "42", null));
        assertNull(new LanguagePlan(french, fromCode("de"), true).hear("", "Bonjour", null));
        assertTrue(fromCode("ar").fits("صباح الخير"));
        assertTrue(fromCode("el").fits("Καλημέρα"));
        assertTrue(fromCode("th").fits("สวัสดี"));
        assertTrue(fromCode("hi").fits("नमस्ते"));
        assertTrue(fromCode("ru").fits("Добрый день"));
        assertFalse(JAPANESE.fits("Good morning"));
    }
}

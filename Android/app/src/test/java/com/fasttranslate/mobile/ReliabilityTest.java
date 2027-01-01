package com.fasttranslate.mobile;

import org.junit.Test;
import static org.junit.Assert.*;

public class ReliabilityTest {
    @Test public void draftPreservesExactInputButReadingDoesNotRenewIt() {
        long now = 1_800_000_000_000L;
        SavedDraft original = new SavedDraft(now, "  Battery 42\n电量 17% [微笑]🔋\n");
        SavedDraft restored = SavedDraft.decode(original.encode(), now + SavedDraft.LIFETIME - 1);
        assertEquals(original, restored);
        assertNull(SavedDraft.decode(restored.encode(), now + SavedDraft.LIFETIME));
    }

    @Test public void malformedFutureAndEmptyDraftsAreRejected() {
        for (String value : new String[]{"", "broken", "0\nempty", "now\ninvalid", "101\nfuture", "12\n   \n"})
            assertNull(SavedDraft.decode(value, 100));
    }

    @Test public void repeatedShortHandshakesCannotRestartForever() {
        var retry = new ReconnectPolicy();
        long now = 0;
        for (long expected : new long[]{1000, 2000, 4000, 8000, 15000, 15000}) {
            retry.ready(now);
            now += 20_000;
            assertEquals(expected, retry.nextDelay(now));
            now += expected;
        }
        retry.ready(now);
        assertEquals(-1, retry.nextDelay(now + 1));
        assertEquals(ReconnectPolicy.LIMIT, retry.attempts());
    }

    @Test public void aStableStreamRestoresTheFullRetryBudget() {
        var retry = new ReconnectPolicy();
        assertEquals(1000, retry.nextDelay(8_000));
        assertEquals(2000, retry.nextDelay(16_000));
        retry.ready(20_000);
        assertEquals(1000, retry.nextDelay(50_000));
        assertEquals(2000, retry.nextDelay(100_000));
    }

    @Test public void fourHoursOfSyntheticPartialsKeepOnlyTheLiveWindow() {
        Session session = new Session();
        for (int i = 0; i < 14_400; i++) {
            session.duration = i * 1000L;
            session.update(null, "turn" + i, new Line("test", "" + i, "", false));
            session.update(null, "turn" + i, new Line("test", "" + i, "preview", false));
            assertTrue(session.lines.size() <= 80);
            assertEquals(session.lines.keySet(), session.times.keySet());
        }
        assertEquals(80, session.lines.size());
        assertEquals("turn14320", session.lines.keySet().iterator().next());
        assertEquals("14399", session.lines.get("turn14399").original());
        session.clearLines();
        assertTrue(session.lines.isEmpty());
        assertTrue(session.times.isEmpty());
    }

    @Test public void aLatePreviewDoesNotPushRecentCaptionsOffscreen() {
        Session session = new Session();
        for (int n = 0; n < 120; ++n)
            session.update(null, "t" + n, new Line("test", "sample", "", false));
        session.update(null, "t0", new Line("test", "sample", "late preview", false));
        assertEquals(80, session.lines.size());
        assertEquals("t40", session.lines.keySet().iterator().next());
        assertFalse(session.times.containsKey("t0"));
        session.clearLines();
        session.update(null, "t0", new Line("test", "new meeting", "", false));
        assertEquals("new meeting", session.lines.get("t0").original());
    }
}

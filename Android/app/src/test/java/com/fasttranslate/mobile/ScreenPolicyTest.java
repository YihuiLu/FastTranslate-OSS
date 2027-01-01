package com.fasttranslate.mobile;

import org.junit.Test;
import static org.junit.Assert.*;

public class ScreenPolicyTest {
    @Test public void idleAndTextTranslationDoNotKeepScreenOn() {
        Session session = new Session();
        assertFalse(session.keepScreenOn(true));
        session.lines.put("text", new Line("文本翻译", "你好", "Hello", true));
        assertFalse(session.keepScreenOn(true));
    }

    @Test public void liveSessionRespectsSwitchAndReleasesDuringFinalization() {
        Session session = new Session();
        session.active = true;
        assertTrue(session.keepScreenOn(true));
        assertFalse(session.keepScreenOn(false));
        session.finishing = true;
        assertFalse(session.keepScreenOn(true));
    }
}

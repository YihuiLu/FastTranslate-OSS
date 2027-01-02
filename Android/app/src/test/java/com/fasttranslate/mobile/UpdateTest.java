package com.fasttranslate.mobile;

import org.junit.Test;
import java.io.*;
import java.security.GeneralSecurityException;
import static org.junit.Assert.*;

public class UpdateTest {
    private static final String HASH = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
    private static final AndroidRelease RELEASE = new AndroidRelease("1.10.1", "v1.10.1-beta.2", 3, HASH);

    @Test public void acceptsOnlyStrictlyNewerVersionsAndMatchingTags() {
        assertTrue(RELEASE.newerThan("1.9.99"));
        assertTrue(RELEASE.newerThan("1.10.0"));
        assertFalse(RELEASE.newerThan("1.10.1"));
        assertFalse(RELEASE.newerThan("2.0.0"));
        assertFalse(RELEASE.newerThan("invalid"));
        for (var version : new String[]{"1.2", "01.2.3", "1.2.3-rc", "1.0.0\n", "1.2.3/other"})
            assertThrows(IllegalArgumentException.class, () -> new AndroidRelease(version, "v" + version, 3, HASH));
        for (var tag : new String[]{"v1.0.1", "v1.0.0-beta.0", "v1.0.0-beta.1/path", "v1.0.0+build"})
            assertThrows(IllegalArgumentException.class, () -> new AndroidRelease("1.0.0", tag, 3, HASH));
        assertThrows(IllegalArgumentException.class, () -> new AndroidRelease("1.0.0", "v1.0.0", 209715201, HASH));
        assertThrows(IllegalArgumentException.class, () -> new AndroidRelease("1.0.0", "v1.0.0", 3, "bad"));
        assertEquals("https://github.com/YihuiLu/FastTranslate-OSS/releases/download/v1.10.1-beta.2/FastTranslate-Android-1.10.1.apk",
                RELEASE.url(false));
        assertTrue(RELEASE.url(true).startsWith("https://gitee.com/yifeilu/FastTranslate-OSS/releases/download/"));
    }

    @Test public void betaSerialAndStableOrder() {
        assertTrue(BuildConfig.RELEASE_TAG.startsWith("v" + BuildConfig.VERSION_NAME));
        assertTrue(RELEASE.newerThan("v1.10.1-beta.1"));
        assertFalse(RELEASE.newerThan("v1.10.1-beta.2"));
        assertFalse(RELEASE.newerThan("v1.10.1-beta.10"));
        assertFalse(RELEASE.newerThan("v1.10.1"));
        assertFalse(RELEASE.newerThan("v1.10.1-beta.01"));
        assertFalse(RELEASE.newerThan("v1.10.1-beta.99999999999"));
        assertTrue(new AndroidRelease("1.10.1", "v1.10.1-beta.10", 3, HASH).newerThan(RELEASE.tag()));
        var stable = new AndroidRelease("1.10.1", "v1.10.1", 3, HASH);
        assertTrue(stable.newerThan("v1.10.1-beta.999999999"));
        assertFalse(stable.newerThan("v1.10.1"));
        assertFalse(stable.newerThan("v1.10.2-beta.1"));
        assertTrue(RELEASE.newerThan("v1.10.0"));
    }

    @Test public void notesAndReminderLimits() {
        var notes = "译".repeat(799) + "🌐";
        assertEquals(notes, new AndroidRelease("1.10.1", "v1.10.1", 3, HASH, notes).notes());
        assertThrows(IllegalArgumentException.class,
                () -> new AndroidRelease("1.10.1", "v1.10.1", 3, HASH, notes + "升"));
        assertFalse(AppUpdates.shouldRemind(RELEASE.tag(), RELEASE.tag(), 125, 124));
        assertTrue(AppUpdates.shouldRemind(RELEASE.tag(), RELEASE.tag(), 125, 125));
        assertFalse(AppUpdates.shouldRemind(RELEASE.tag(), RELEASE.tag(), Long.MAX_VALUE, 125));
        assertTrue(AppUpdates.shouldRemind("v1.10.1", RELEASE.tag(), Long.MAX_VALUE, 125));
        assertTrue(AppUpdates.shouldRemind("v1.10.1-beta.3", RELEASE.tag(), Long.MAX_VALUE, 125));
    }

    @Test public void rejectsForgedUpdatesAndChangedPackages() throws Exception {
        assertThrows(IOException.class, () -> AndroidRelease.read(new byte[65537]));
        assertThrows(GeneralSecurityException.class, () -> AndroidRelease.authenticate(new byte[]{1}, new byte[384]));
        var output = new ByteArrayOutputStream();
        RELEASE.copyVerified(new ByteArrayInputStream("abc".getBytes()), output);
        assertArrayEquals("abc".getBytes(), output.toByteArray());
        RELEASE.copyVerified(new ByteArrayInputStream("abc".getBytes()), null);
        assertThrows(GeneralSecurityException.class, () ->
                RELEASE.copyVerified(new ByteArrayInputStream("abd".getBytes()), null));
        assertThrows(GeneralSecurityException.class, () ->
                RELEASE.copyVerified(new ByteArrayInputStream("abd".getBytes()), output));
        assertThrows(IOException.class, () -> RELEASE.copyVerified(new ByteArrayInputStream("ab".getBytes()), output));
        assertThrows(IOException.class, () -> RELEASE.copyVerified(new ByteArrayInputStream("abcd".getBytes()), output));
    }

    @Test public void automaticChecksWaitAFullDayAndManualChecksNeverCount() {
        assertFalse(AppUpdates.due(false, 0, 86400001));
        assertTrue(AppUpdates.due(true, 0, 1234));
        assertFalse(AppUpdates.due(true, 1, 86400000));
        assertTrue(AppUpdates.due(true, 1, 86400001));
        assertEquals("", AppUpdates.event(false, true, "", "", "today"));
        assertEquals("", AppUpdates.event(true, false, "", "", "today"));
        assertEquals("", AppUpdates.event(true, true, "", "today", "today"));
        assertEquals("first", AppUpdates.event(true, true, "", "", "today"));
        assertEquals("upgrade", AppUpdates.event(true, true, "1.2.0", "yesterday", "today"));
        assertEquals("active", AppUpdates.event(true, true, BuildConfig.VERSION_NAME, "yesterday", "today"));
    }
}

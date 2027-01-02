package com.fasttranslate.mobile;

import org.junit.Test;

import okhttp3.MediaType;
import okhttp3.RequestBody;

import static org.junit.Assert.*;

public class ServiceConfigurationTest {
    @Test public void roundOnlyAfterAddingSpeechAndText() {
        CostEstimate flash = CostEstimate.calculate(60, 12000, 12000, false);
        assertEquals("1.22", flash.total());
        assertEquals("语音识别 ¥1.188   ·   翻译 ¥0.0318", flash.detail());
        assertEquals("1.27", CostEstimate.calculate(60, 12000, 12000, true).total());
        assertEquals("0.20", CostEstimate.calculate(10, 2000, 2000, false).total());
        assertEquals("0.02", CostEstimate.calculate(1, 0, 0, false).total());
        assertEquals("4.88", CostEstimate.calculate(240, 48000, 48000, false).total());
        assertEquals("7204.75", CostEstimate.calculate(240, 999999999, 999999999, true).total());
        assertThrows(IllegalArgumentException.class, () -> CostEstimate.calculate(0, 0, 0, false));
        assertThrows(IllegalArgumentException.class, () -> CostEstimate.calculate(241, 0, 0, false));
        assertThrows(IllegalArgumentException.class, () -> CostEstimate.calculate(30, -2, 400, false));
    }

    @Test public void requireUnambiguousHttpsCompletionUrls() {
        String url = "https://models.example.org:8443/text/v1/chat/completions";
        assertEquals(url, TranslationRoute.compatibleUrl(url).toString());
        for (String invalid : new String[]{
                "http://test.example.org/chat/completions", "https://me@test.example.org/chat/completions",
                "https://test.example.org/chat/completions#view", "https://test.example.org/v1/chat/completions?token=x",
                "https://test.example.org/chat", "https://test.example.org/chat/completions/",
                "https://test.example.org/../chat/completions", "https://test.example.org/%2e%2e/chat/completions",
                "https:///chat/completions", "not a url"
        }) assertThrows(IllegalArgumentException.class, () -> TranslationRoute.compatibleUrl(invalid));
        assertThrows(IllegalArgumentException.class, () -> TranslationRoute.compatible(url, "", "chat"));
        assertThrows(IllegalArgumentException.class, () -> TranslationRoute.compatible(url, "a\nb", "chat"));
        assertThrows(IllegalArgumentException.class, () -> TranslationRoute.compatible(url, "sample", ""));
    }

    @Test public void eachRouteUsesOnlyItsOwnAuthorizationAndNoRedirects() {
        var json = RequestBody.create("{}", MediaType.get("application/json"));
        String url = "https://models.example.org:8443/v1/chat/completions";
        String fake = "sk-" + java.util.UUID.randomUUID();
        String isolated = java.util.UUID.randomUUID().toString();
        var official = TranslationRoute.official(fake, "qwen-mt-flash");
        var extra = TranslationRoute.compatible(url, isolated, "test/chat");
        assertFalse(official.compatible);
        assertTrue(extra.compatible);
        assertEquals("dashscope.aliyuncs.com", official.request(json).url().host());
        assertEquals("Bearer " + fake, official.request(json).header("Authorization"));
        assertEquals(url, extra.request(json).url().toString());
        assertEquals("Bearer " + isolated, extra.request(json).header("Authorization"));
        assertFalse(QwenConnection.CLIENT.followRedirects());
        assertFalse(QwenConnection.CLIENT.followSslRedirects());
        assertFalse(extra.toString().contains(isolated));
        assertTrue(CloudProblem.compatible(307).contains("重定向"));
        assertTrue(CloudProblem.compatible(401).contains("独立密钥"));
    }

    @Test public void providerMigrationAndSelectionAreExplicit() {
        assertSame(TextProvider.BAILIAN, TextProvider.fromPreferences("", false));
        assertSame(TextProvider.CUSTOM, TextProvider.fromPreferences("", true));
        assertEquals("compatible_model", TextProvider.CUSTOM.modelKey());
        for (TextProvider provider : TextProvider.values()) {
            assertSame(provider, TextProvider.fromPreferences(provider.id, true));
        }
        assertThrows(IllegalArgumentException.class, () -> TextProvider.fromPreferences("unknown", false));
        for (TextProvider provider : new TextProvider[]{TextProvider.DEEPSEEK, TextProvider.SILICONFLOW}) {
            TranslationRoute route = TranslationRoute.compatible(provider.endpoint, "dummy", provider.defaultModel);
            assertEquals(provider.endpoint, route.endpoint.toString());
            assertTrue(route.compatible);
        }
    }

    @Test public void thirdPartyTranslationDoesNotInheritBailianPricing() {
        assertEquals("1.19", CostEstimate.calculate(60, 12000, 12000, false).speechOnly());
        assertEquals("1.19", CostEstimate.calculate(60, 1000000, 1000000, true).speechOnly());
        assertEquals("0.30", CostEstimate.calculate(15, 0, 0, false).speechOnly());
    }

    @Test public void silenceUsesElapsedTime() {
        assertEquals(60, LiveService.idleRemaining(1, -10));
        assertEquals(30, LiveService.idleRemaining(10, 570000));
        assertEquals(1, LiveService.idleRemaining(1, 59999));
        assertEquals(0, LiveService.idleRemaining(1, 60000));
    }
}

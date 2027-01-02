package com.fasttranslate.mobile;

import java.math.BigDecimal;
import java.math.RoundingMode;

record CostEstimate(BigDecimal audio, BigDecimal text) {
    static CostEstimate calculate(int minutes, int input, int output, boolean plus) {
        if (minutes < 1 || minutes > 240 || input < 0 || output < 0) throw new IllegalArgumentException();
        BigDecimal audio = BigDecimal.valueOf(60L * minutes * 33, 5);
        BigDecimal text = BigDecimal.valueOf(input * (plus ? 180L : 70L) + output * (plus ? 540L : 195L), 8);
        return new CostEstimate(audio, text);
    }

    String total() {
        return audio.add(text).setScale(2, RoundingMode.HALF_UP).toPlainString();
    }

    String speechOnly() {
        return audio.setScale(2, RoundingMode.HALF_UP).toPlainString();
    }

    String detail() {
        return "语音识别 ¥" + audio.stripTrailingZeros().toPlainString()
                + "   ·   翻译 ¥" + text.stripTrailingZeros().toPlainString();
    }
}

package com.fasttranslate.mobile;

// A successful handshake alone does not reset the consecutive failure limit.
// 单次握手成功不重置连续失败次数，防止反复短连。
final class ReconnectPolicy {
    static final int LIMIT = 6;
    private static final long STABLE_MILLIS = 30_000;
    private long readySince = -1;
    private int attempts;

    void ready(long now) { readySince = now; }
    int attempts() { return attempts; }

    long nextDelay(long now) {
        if (readySince >= 0 && now - readySince >= STABLE_MILLIS) attempts = 0;
        readySince = -1;
        if (attempts >= LIMIT) return -1;
        return Math.min(15_000L, 1000L << attempts++);
    }
}

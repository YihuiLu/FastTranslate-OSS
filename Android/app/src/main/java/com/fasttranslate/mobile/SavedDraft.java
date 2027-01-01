package com.fasttranslate.mobile;

record SavedDraft(long editedAt, String original) {
    static final long LIFETIME = 24 * 60 * 60 * 1000L;

    String encode() {
        return editedAt + "\n" + original;
    }

    static SavedDraft decode(String payload, long now) {
        int split = payload.indexOf('\n');
        if (split <= 0) return null;
        try {
            long editedAt = Long.parseLong(payload.substring(0, split));
            String original = payload.substring(split + 1);
            if (editedAt <= 0 || editedAt > now || now - editedAt >= LIFETIME || original.trim().isEmpty()) return null;
            return new SavedDraft(editedAt, original);
        } catch (NumberFormatException invalid) {
            return null;
        }
    }
}

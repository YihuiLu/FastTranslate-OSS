package com.fasttranslate.mobile;

import org.json.JSONObject;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.security.spec.X509EncodedKeySpec;
import java.util.Base64;
import java.util.regex.Pattern;

// Only authenticated metadata may supply a version, size and SHA-256. URLs stay in the app.
// 只接受已验签的版本、大小与 SHA-256，下载地址由应用构建。
record AndroidRelease(String version, String tag, long size, String sha256, String notes) {
    AndroidRelease(String version, String tag, long size, String sha256) {
        this(version, tag, size, sha256, "");
    }
    static final int MAX_FEED = 64 * 1024;
    private static final String KEY =
            "MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEA+VpKqlQ+1p1M4gRfNWmHrtBUBERsLaPoISY7j6R+3xluZ3Og"
            + "OeOBkNYJNyYH9rQ6mP4b9robCs6ei6Ta1xE81CGBEy+i1qmrXjVMhl9v88MVb8AsX+1DqQuoI+47RProjE3BkIQnP4Zb"
            + "2IzAJHrfJ6+fDX9iokFa5PAuRXCt4EdS9cS62jI7ejMyYWkYTP5X25cZTdYfBTSoT21SwkCRCUBZ8yTMtqJScRZ4cF0+"
            + "Xm3662xZl7/IDMVOtfTABEK6DLHbBmGqr8TKq6JxomnLEvEfJt8VXGbR47OAavPbdC5OYgOGPBIKVPZh1i2G4LgxBA9a"
            + "TRpToXJwvzVoqodZeshisqlTFMPKdSBSXi+obP2ZWAZ23D/2OOZFIx5Jp9aiCnnsEtQgbXe9bXriVUwHFZCcj45/jzQ8"
            + "Ysu3/ZmCsZJZ9Jc2k5ei3mLpxw/4OB65/zcFJgrKaY3h/aGxnCC2ip9CbPX59kXIzFv9IuU9DSsJTSbEHcH/umO2VTIm"
            + "7I65AgMBAAE=";
    private static final String NUMBER = "(?:0|[1-9][0-9]{0,8})";
    private static final String VERSION = NUMBER + "\\." + NUMBER + "\\." + NUMBER;

    private static final String BETA = "(?:-beta\\.[1-9][0-9]{0,8})?";

    AndroidRelease {
        if (!version.matches(VERSION) || !tag.matches("v" + Pattern.quote(version) + BETA)
                || notes == null || notes.codePointCount(0, notes.length()) > 800
                || size <= 0 || size > 200L * 1024 * 1024 || !sha256.matches("[0-9a-fA-F]{64}"))
            throw new IllegalArgumentException("无效的更新信息");
    }

    static AndroidRelease read(byte[] bytes) throws Exception {
        if (bytes.length > MAX_FEED) throw new IOException();
        var outer = json(bytes);
        byte[] payload = Base64.getDecoder().decode((String) outer.get("payload"));
        byte[] signature = Base64.getDecoder().decode((String) outer.get("signature"));
        authenticate(payload, signature);
        var release = json(payload);
        if (!Integer.valueOf(1).equals(release.get("schema"))) throw new IOException();
        var apk = release.getJSONObject("packages").getJSONObject("android");
        Object length = apk.get("size");
        if (!(length instanceof Integer || length instanceof Long)) throw new IOException();
        return new AndroidRelease((String) release.get("version"), (String) release.get("tag"),
                ((Number) length).longValue(), (String) apk.get("sha256"),
                release.has("notes") ? (String) release.get("notes") : "");
    }

    private static JSONObject json(byte[] bytes) throws Exception {
        return new JSONObject(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString());
    }

    static void authenticate(byte[] payload, byte[] signature) throws GeneralSecurityException {
        var spec = new X509EncodedKeySpec(Base64.getDecoder().decode(KEY));
        var verifier = Signature.getInstance("SHA256withRSA");
        verifier.initVerify(KeyFactory.getInstance("RSA").generatePublic(spec));
        verifier.update(payload);
        if (!verifier.verify(signature)) throw new SignatureException();
    }

    boolean newerThan(String installed) {
        if (installed.matches(VERSION)) installed = "v" + installed;
        if (!installed.matches("v" + VERSION + BETA)) return false;
        String[] candidate = version.split("\\.");
        String[] current = installed.substring(1).split("-", 2)[0].split("\\.");
        for (int i = 0; i < 3; i++) {
            int comparison = Integer.compare(Integer.parseInt(candidate[i]), Integer.parseInt(current[i]));
            if (comparison != 0) return comparison > 0;
        }
        return betaOrder(tag) > betaOrder(installed);
    }

    // Stable follows every beta with the same three-part version. / 相同三段版本号时，正式版排在所有测试版之后。
    private static int betaOrder(String tag) {
        return tag.contains("-beta.") ? Integer.parseInt(tag.substring(tag.lastIndexOf('.') + 1)) : Integer.MAX_VALUE;
    }

    String name() { return "FastTranslate-Android-" + version + ".apk"; }

    String url(boolean mirror) {
        return (mirror ? "https://gitee.com/yifeilu/" : "https://github.com/YihuiLu/")
                + "FastTranslate-OSS/releases/download/" + tag + "/" + name();
    }

    void copyVerified(InputStream input, OutputStream output) throws IOException, GeneralSecurityException {
        var digest = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[16384];
        long remaining = size;
        for (int count; (count = input.read(buffer)) >= 0;) {
            if (count > remaining) throw new IOException();
            remaining -= count;
            digest.update(buffer, 0, count);
            if (output != null) output.write(buffer, 0, count);
        }
        if (remaining != 0) throw new IOException();
        var actual = new StringBuilder();
        for (byte value : digest.digest()) actual.append(Integer.toHexString(256 + (value & 255)).substring(1));
        if (!sha256.equalsIgnoreCase(actual.toString())) throw new SignatureException();
    }
}

package com.fasttranslate.mobile;

import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.util.Base64;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

final class CredentialStore {
    private static final String PROVIDER = "AndroidKeyStore";
    private final String alias;
    private final String associatedEndpoint;
    private final String preference;
    private static final String ALGORITHM = "AES/GCM/NoPadding";
    private final SharedPreferences preferences;

    CredentialStore(SharedPreferences preferences) {
        this(preferences, null);
    }

    CredentialStore(SharedPreferences preferences, String endpoint) {
        this(preferences, endpoint, endpoint == null ? "fasttranslate-bailian-v1" : "fasttranslate-compatible-v1",
                endpoint == null ? "encrypted_bailian_key" : "encrypted_compatible_key");
    }

    static CredentialStore preset(SharedPreferences preferences, TextProvider provider) {
        if (provider.endpoint.isEmpty()) throw new IllegalArgumentException();
        return new CredentialStore(preferences, provider.endpoint, "fasttranslate-" + provider.id + "-v1",
                "encrypted_" + provider.id + "_key");
    }

    static CredentialStore forDraft(SharedPreferences preferences) {
        return new CredentialStore(preferences, "manual-input-v1", "fasttranslate-draft-v1", "encrypted_draft");
    }

    private CredentialStore(SharedPreferences preferences, String endpoint, String alias, String preference) {
        this.preferences = preferences;
        this.associatedEndpoint = endpoint;
        this.alias = alias;
        this.preference = preference;
    }

    boolean configured() { return preferences.contains(preference); }

    String read() throws GeneralSecurityException, IOException {
        String encoded = preferences.getString(preference, "");
        if (encoded.isEmpty()) {
            return "";
        }
        try {
            ByteBuffer data = ByteBuffer.wrap(Base64.getDecoder().decode(encoded));
            int ivLength = Byte.toUnsignedInt(data.get());
            if (ivLength != 12 || data.remaining() <= ivLength + 16) {
                throw new GeneralSecurityException("Invalid credential ciphertext");
            }
            byte[] iv = new byte[ivLength];
            byte[] ciphertext = new byte[data.remaining() - ivLength];
            data.get(iv).get(ciphertext);
            Cipher cipher = Cipher.getInstance(ALGORITHM);
            cipher.init(Cipher.DECRYPT_MODE, key(false), new GCMParameterSpec(128, iv));
            bind(cipher);
            return new String(cipher.doFinal(ciphertext), StandardCharsets.UTF_8);
        } catch (IllegalArgumentException | java.nio.BufferUnderflowException invalid) {
            throw new GeneralSecurityException("Invalid credential ciphertext", invalid);
        }
    }

    private void bind(Cipher cipher) {
        if (associatedEndpoint != null) cipher.updateAAD(associatedEndpoint.getBytes(StandardCharsets.UTF_8));
    }

    void save(String secret) throws GeneralSecurityException, IOException {
        save(secret, preferences.edit());
    }

    void save(String secret, SharedPreferences.Editor changes) throws GeneralSecurityException, IOException {
        Cipher cipher = Cipher.getInstance(ALGORITHM);
        cipher.init(Cipher.ENCRYPT_MODE, key(true));
        bind(cipher);
        byte[] ciphertext = cipher.doFinal(secret.getBytes(StandardCharsets.UTF_8));
        byte[] iv = cipher.getIV();
        byte[] data = ByteBuffer.allocate(1 + iv.length + ciphertext.length)
                .put((byte) iv.length).put(iv).put(ciphertext).array();
        write(changes.putString(preference, Base64.getEncoder().encodeToString(data)));
    }

    void clear() throws IOException {
        clear(preferences.edit());
    }

    void clear(SharedPreferences.Editor changes) throws IOException {
        write(changes.remove(preference));
    }

    private void write(SharedPreferences.Editor editor) throws IOException {
        if (!editor.commit()) {
            throw new IOException("Credential preference write failed");
        }
    }

    private SecretKey key(boolean create) throws GeneralSecurityException, IOException {
        KeyStore store = KeyStore.getInstance(PROVIDER);
        store.load(null);
        if (store.getKey(alias, null) instanceof SecretKey existing) {
            return existing;
        }
        if (!create) {
            throw new GeneralSecurityException("Credential key is unavailable");
        }
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER);
        generator.init(new KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build());
        return generator.generateKey();
    }
}

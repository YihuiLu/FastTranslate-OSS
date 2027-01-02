package com.fasttranslate.mobile;

import android.content.*;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.Binder;
import android.os.ParcelFileDescriptor;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.Executors;

public final class SetupProvider extends ContentProvider {
    private final java.util.concurrent.ExecutorService writer = Executors.newSingleThreadExecutor();
    private volatile String state = "empty";

    @Override public boolean onCreate() { return true; }

    private void checkCaller(Uri uri) {
        if (Binder.getCallingUid() != 2000 || !"/initial".equals(uri.getPath()))
            throw new SecurityException("USB setup only");
    }

    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        checkCaller(uri);
        if (!"w".equals(mode)) throw new FileNotFoundException();
        try {
            var pipe = ParcelFileDescriptor.createPipe();
            state = "pending";
            writer.execute(() -> {
                try (var input = new ParcelFileDescriptor.AutoCloseInputStream(pipe[0])) {
                    byte[] bytes = new byte[2100];
                    int count = 0;
                    while (count < bytes.length) {
                        int n = input.read(bytes, count, bytes.length - count);
                        if (n < 0) break;
                        count += n;
                    }
                    String key = new String(bytes, 0, count, StandardCharsets.US_ASCII).trim();
                    var store = Prefs.credentials(getContext());
                    synchronized (CredentialStore.class) {
                        if (!Prefs.validKey(key) || count == bytes.length) state = "invalid";
                        else if (!store.read().isEmpty()) state = "already-set";
                        else if (Prefs.reusedKey(Prefs.get(getContext()), TextProvider.BAILIAN, key)) state = "invalid";
                        else {
                            store.save(key);
                            state = key.equals(store.read()) ? "configured" : "error";
                        }
                    }
                } catch (Exception e) {
                    state = "error";
                }
            });
            return pipe[1];
        } catch (IOException e) {
            throw new FileNotFoundException();
        }
    }

    @Override public Cursor query(Uri uri, String[] fields, String where, String[] args, String sort) {
        checkCaller(uri);
        MatrixCursor result = new MatrixCursor(new String[]{"status"});
        String value = state;
        if ("empty".equals(value)) {
            try { if (!Prefs.credentials(getContext()).read().isEmpty()) value = "configured"; }
            catch (Exception e) { value = "error"; }
        }
        result.addRow(new Object[]{value});
        return result;
    }
    @Override public String getType(Uri uri) { return null; }
    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String where, String[] args) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String where, String[] args) { throw new UnsupportedOperationException(); }
}

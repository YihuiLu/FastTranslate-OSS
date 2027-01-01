package com.fasttranslate.mobile;

import android.content.ContentValues;
import android.content.Context;
import android.database.sqlite.*;
import java.util.ArrayList;
import java.util.List;

final class Records extends SQLiteOpenHelper {
    record Meeting(long id, String label, int count) {}
    private static Records instance;

    static synchronized Records get(Context context) {
        if (instance == null) instance = new Records(context.getApplicationContext());
        return instance;
    }
    private Records(Context context) { super(context, "history.db", null, 1); }
    @Override public void onCreate(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE captions (meeting INTEGER, item TEXT, label TEXT, heading TEXT, original TEXT, translation TEXT, PRIMARY KEY(meeting,item))");
    }
    @Override public void onUpgrade(SQLiteDatabase db, int from, int to) { }

    // Store first-seen order in the existing item key so older installs can still read the database.
    // 沿用原有键记录首次出现的顺序，让旧版仍可读取同一数据库。
    void put(long meeting, long position, String label, Line line) {
        String id = "seq:" + position;
        ContentValues values = new ContentValues();
        values.put("meeting", meeting);
        values.put("item", id);
        values.put("label", label);
        values.put("heading", line.heading());
        values.put("original", line.original());
        values.put("translation", line.translation());
        SQLiteDatabase db = getWritableDatabase();
        db.insertWithOnConflict("captions", null, values, SQLiteDatabase.CONFLICT_REPLACE);
    }

    List<Meeting> list() {
        List<Meeting> result = new ArrayList<>();
        try (var rows = getReadableDatabase().rawQuery(
                "SELECT meeting,label,count(*) FROM captions GROUP BY meeting ORDER BY meeting DESC", null)) {
            while (rows.moveToNext()) result.add(new Meeting(rows.getLong(0), rows.getString(1), rows.getInt(2)));
        }
        return result;
    }

    java.util.Set<Long> matching(String query) {
        java.util.Set<Long> result = new java.util.HashSet<>();
        try (var rows = getReadableDatabase().rawQuery(
                "SELECT DISTINCT meeting FROM captions WHERE instr(lower(original),?) > 0 OR instr(lower(translation),?) > 0",
                new String[]{query, query})) {
            while (rows.moveToNext()) result.add(rows.getLong(0));
        }
        return result;
    }

    String text(long meeting) {
        StringBuilder result = new StringBuilder();
        try (var rows = getReadableDatabase().rawQuery(
                "SELECT original,translation FROM captions WHERE meeting=? ORDER BY " +
                        "CASE WHEN item GLOB 'seq:[0-9]*' THEN CAST(substr(item,5) AS INTEGER) ELSE rowid END, rowid",
                new String[]{String.valueOf(meeting)})) {
            while (rows.moveToNext()) {
                result.append(rows.getString(0)).append("\n").append(rows.getString(1)).append("\n\n");
            }
        }
        return result.toString().trim();
    }

    void delete(long meeting) {
        getWritableDatabase().delete("captions", "meeting=?", new String[]{String.valueOf(meeting)});
    }
}

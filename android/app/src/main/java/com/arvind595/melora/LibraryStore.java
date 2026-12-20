package com.arvind595.melora;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;

import org.json.JSONArray;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.UUID;

final class LibraryStore extends SQLiteOpenHelper {
    record Mix(String id, String name, String category, String description, int color, int count) {}

    LibraryStore(Context context) { super(context, "melora-collection.db", null, 1); }

    @Override public void onConfigure(SQLiteDatabase db) { db.setForeignKeyConstraintsEnabled(true); }

    @Override public void onCreate(SQLiteDatabase db) {
        db.execSQL("""
                CREATE TABLE music (key TEXT PRIMARY KEY, kind TEXT NOT NULL, id TEXT NOT NULL,
                title TEXT NOT NULL, artist TEXT NOT NULL, album TEXT NOT NULL,
                cover TEXT NOT NULL, airdate TEXT NOT NULL, duration INTEGER NOT NULL,
                manual INTEGER NOT NULL, added INTEGER NOT NULL, tags TEXT NOT NULL,
                notes TEXT NOT NULL, link TEXT NOT NULL, rating INTEGER NOT NULL)
                """);
        db.execSQL("""
                CREATE TABLE mixes (id TEXT PRIMARY KEY, name TEXT NOT NULL,
                category TEXT NOT NULL, description TEXT NOT NULL, color INTEGER NOT NULL)
                """);
        db.execSQL("""
                CREATE TABLE membership (mix TEXT NOT NULL REFERENCES mixes ON DELETE CASCADE,
                music TEXT NOT NULL REFERENCES music ON DELETE CASCADE, position INTEGER NOT NULL,
                PRIMARY KEY(mix,music))
                """);
        db.execSQL("CREATE INDEX mix_order ON membership(mix,position)");
        db.execSQL("CREATE INDEX music_added ON music(added)");
    }

    @Override public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        throw new IllegalStateException("Unsupported library schema upgrade");
    }

    Music find(String key) {
        try (Cursor cursor = getReadableDatabase().query("music", null, "key=?", new String[]{key}, null, null, null)) {
            return cursor.moveToFirst() ? read(cursor) : null;
        }
    }

    List<Music> music() { return readAll("SELECT * FROM music ORDER BY added DESC, key", null); }

    List<Music> music(String mixId) {
        return readAll("SELECT music.* FROM membership JOIN music ON music.key=membership.music "
                + "WHERE membership.mix=? ORDER BY membership.position,membership.rowid", new String[]{mixId});
    }

    private List<Music> readAll(String query, String[] args) {
        ArrayList<Music> entries = new ArrayList<>();
        try (Cursor cursor = getReadableDatabase().rawQuery(query, args)) {
            while (cursor.moveToNext()) entries.add(read(cursor));
        }
        return entries;
    }

    private Music read(Cursor c) {
        Music item = new Music(Music.Kind.from(c.getString(1)), c.getString(2), c.getString(3),
                c.getString(4), c.getString(5), c.getString(6), c.getString(7), c.getLong(8), c.getInt(9) != 0);
        item.added = c.getLong(10);
        try {
            JSONArray array = new JSONArray(c.getString(11));
            for (int i = 0; i < array.length(); i++) item.tags.add(array.getString(i));
        } catch (org.json.JSONException error) {
            android.util.Log.w("Melora", "Could not read stored tags", error);
        }
        item.notes = c.getString(12);
        item.link = c.getString(13);
        item.rating = c.getInt(14);
        return item;
    }

    void save(Music item) {
        ContentValues values = new ContentValues();
        values.put("key", item.key());
        values.put("kind", item.kind.endpoint);
        values.put("id", item.id);
        values.put("title", item.title);
        values.put("artist", item.artist);
        values.put("album", item.album);
        values.put("cover", item.coverGroup);
        values.put("airdate", item.date);
        values.put("duration", item.duration);
        values.put("manual", item.manual ? 1 : 0);
        values.put("added", item.added);
        values.put("tags", new JSONArray(item.tags).toString());
        values.put("notes", item.notes);
        values.put("link", item.link);
        values.put("rating", item.rating);
        SQLiteDatabase db = getWritableDatabase();
        if (db.update("music", values, "key=?", new String[]{item.key()}) == 0) {
            db.insertOrThrow("music", null, values);
        }
    }

    void remove(Music item) {
        getWritableDatabase().delete("music", "key=?", new String[]{item.key()});
    }

    List<Mix> mixes() {
        ArrayList<Mix> mixes = new ArrayList<>();
        try (Cursor cursor = getReadableDatabase().rawQuery("""
                SELECT m.id,m.name,m.category,m.description,m.color,COUNT(x.music)
                FROM mixes m LEFT JOIN membership x ON x.mix=m.id GROUP BY m.id
                ORDER BY m.rowid
                """, null)) {
            while (cursor.moveToNext()) mixes.add(new Mix(cursor.getString(0), cursor.getString(1),
                    cursor.getString(2), cursor.getString(3), cursor.getInt(4), cursor.getInt(5)));
        }
        return mixes;
    }

    Mix saveMix(String id, String name, String category, String description, int color) {
        Mix mix = new Mix(id == null ? UUID.randomUUID().toString() : id, name, category, description, color, 0);
        ContentValues values = new ContentValues();
        values.put("id", mix.id());
        values.put("name", name);
        values.put("category", category);
        values.put("description", description);
        values.put("color", color);
        SQLiteDatabase db = getWritableDatabase();
        if (db.update("mixes", values, "id=?", new String[]{mix.id()}) == 0) db.insertOrThrow("mixes", null, values);
        return mix;
    }

    void removeMix(String id) {
        getWritableDatabase().delete("mixes", "id=?", new String[]{id});
    }

    Set<String> memberships(String key) {
        Set<String> result = new LinkedHashSet<>();
        try (Cursor c = getReadableDatabase().query("membership", new String[]{"mix"}, "music=?",
                new String[]{key}, null, null, null)) {
            while (c.moveToNext()) result.add(c.getString(0));
        }
        return result;
    }

    void include(String mix, String key) {
        getWritableDatabase().execSQL("""
                INSERT OR IGNORE INTO membership (mix,music,position)
                SELECT ?,?,COALESCE(MAX(position), -1) + 1 FROM membership WHERE mix=?
                """, new String[]{mix, key, mix});
    }

    void assign(Music item, Set<String> desired) {
        SQLiteDatabase db = getWritableDatabase();
        db.beginTransaction();
        try {
            if (find(item.key()) == null) save(item);
            for (String previous : memberships(item.key())) {
                if (!desired.contains(previous)) db.delete("membership", "mix=? AND music=?",
                        new String[]{previous, item.key()});
            }
            for (String mix : desired) include(mix, item.key());
            db.setTransactionSuccessful();
        } finally {
            db.endTransaction();
        }
    }

    void removeFromMix(String id, Music item) {
        getWritableDatabase().delete("membership", "mix=? AND music=?", new String[]{id, item.key()});
    }

    static List<String> parseTags(String input) {
        Set<String> unique = new LinkedHashSet<>();
        for (String text : input.split("[,\n]")) {
            String tag = text.trim().toLowerCase(Locale.ROOT);
            if (!tag.isEmpty()) unique.add(tag);
        }
        return new ArrayList<>(unique);
    }
}

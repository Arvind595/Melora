package com.arvind595.melora;

import android.database.sqlite.SQLiteDatabase;
import android.graphics.Color;
import android.net.Uri;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

final class Transfer {
    private static final String FORMAT = "melora-native";
    record Export(String filename, String mime, String text) {}

    enum Type {
        LINKS("Player links", ".txt", "text/plain"),
        TEXT("Titles and artists", ".txt", "text/plain"),
        CSV("CSV spreadsheet", ".csv", "text/csv"),
        M3U("M3U8 playlist", ".m3u8", "audio/x-mpegurl"),
        XSPF("XSPF playlist", ".xspf", "application/xspf+xml"),
        BACKUP("Melora JSON backup", ".json", "application/json");
        final String label, extension, mime;
        Type(String label, String extension, String mime) {
            this.label = label;
            this.extension = extension;
            this.mime = mime;
        }
    }

    static Export create(Type type, LibraryStore store, LibraryStore.Mix mix, Player player) throws JSONException {
        List<Music> entries = mix == null ? store.music() : store.music(mix.id());
        String title = mix == null ? "Melora Library" : mix.name();
        String file = title.replaceAll("[^\\p{L}\\p{N} _-]", "").trim();
        if (file.isEmpty()) file = "Melora";
        String text = switch (type) {
            case BACKUP -> backup(store, mix, entries).toString(2);
            case TEXT, CSV, LINKS, M3U, XSPF -> writeList(type, entries, player, title);
        };
        return new Export(file + type.extension, type.mime, text);
    }

    private static String writeList(Type type, List<Music> entries, Player player, String name) {
        StringBuilder out = new StringBuilder();
        if (type == Type.CSV) out.append("Title,Artist,Album,Type,Tags,Rating,Notes,Player URL\r\n");
        if (type == Type.M3U) out.append("#EXTM3U\n");
        if (type == Type.XSPF) out.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
                .append("<playlist version=\"1\" xmlns=\"http://xspf.org/ns/0/\"><title>")
                .append(xml(name)).append("</title><trackList>\n");
        for (Music item : entries) {
            String label = oneLine(item.artist.isEmpty() ? item.title : item.artist + " - " + item.title);
            String url = item.link.isEmpty() ? player.url(item) : item.link;
            switch (type) {
                case LINKS -> out.append(label).append('\n').append(url).append("\n\n");
                case TEXT -> out.append(label).append('\n');
                case CSV -> out.append(String.join(",", csv(item.title), csv(item.artist), csv(item.album),
                        csv(item.kind.label), csv(String.join(", ", item.tags)), String.valueOf(item.rating),
                        csv(item.notes), csv(url))).append("\r\n");
                case M3U -> {
                    if (item.kind == Music.Kind.SONG) out.append("#EXTINF:")
                            .append(item.duration > 0 ? item.duration / 1000 : -1)
                            .append(',').append(label).append('\n').append(url).append('\n');
                }
                case XSPF -> {
                    if (item.kind == Music.Kind.SONG) out.append("<track><title>").append(xml(item.title))
                            .append("</title><creator>").append(xml(item.artist)).append("</creator><album>")
                            .append(xml(item.album)).append("</album><location>").append(xml(url))
                            .append("</location></track>\n");
                }
                default -> throw new IllegalArgumentException("Unsupported playlist format");
            }
        }
        if (type == Type.XSPF) out.append("</trackList></playlist>\n");
        return out.toString();
    }

    private static JSONObject backup(LibraryStore store, LibraryStore.Mix mix, List<Music> entries) throws JSONException {
        JSONArray songs = new JSONArray();
        for (Music item : entries) {
            songs.put(new JSONObject().put("mbid", item.id).put("key", item.key())
                    .put("type", item.kind.endpoint).put("title", item.title).put("artistCredit", item.artist)
                    .put("album", item.album).put("albumMbid", item.coverGroup).put("date", item.date)
                    .put("lengthMs", item.duration).put("tags", new JSONArray(item.tags)).put("notes", item.notes)
                    .put("link", item.link).put("rating", item.rating).put("manual", item.manual).put("addedAt", item.added));
        }

        JSONArray sets = new JSONArray();
        List<LibraryStore.Mix> selected = mix == null ? store.mixes() : java.util.Collections.singletonList(mix);
        for (LibraryStore.Mix entry : selected) {
            JSONArray keys = new JSONArray();
            for (Music item : store.music(entry.id())) keys.put(item.key());
            sets.put(new JSONObject().put("id", entry.id()).put("name", entry.name()).put("group", entry.category())
                    .put("description", entry.description()).put("color", entry.color()).put("itemKeys", keys));
        }
        return new JSONObject().put("format", FORMAT).put("version", 1).put("items", songs).put("lists", sets);
    }

    static int restore(LibraryStore store, String text) throws JSONException {
        JSONObject json = new JSONObject(text);
        String format = json.optString("format");
        if (!(FORMAT.equals(format) || "melora-backup".equals(format) || "melodex-backup".equals(format))
                || json.optInt("version") != 1) {
            throw new JSONException("This file is not a supported Melora backup.");
        }
        JSONArray items = json.getJSONArray("items");
        JSONArray mixes = json.getJSONArray("lists");
        Map<String, String> keys = new HashMap<>();
        SQLiteDatabase db = store.getWritableDatabase();
        db.beginTransaction();
        try {
            for (int i = 0; i < items.length(); i++) {
                JSONObject raw = items.getJSONObject(i);
                Music item = readMusic(raw);
                keys.put(raw.optString("key", item.key()), item.key());
                if (store.find(item.key()) == null) store.save(item);
            }
            Map<String, LibraryStore.Mix> existing = new HashMap<>();
            for (LibraryStore.Mix mix : store.mixes()) existing.put(mix.id(), mix);
            for (int i = 0; i < mixes.length(); i++) {
                JSONObject raw = mixes.getJSONObject(i);
                String id = raw.getString("id");
                if (!existing.containsKey(id)) store.saveMix(id, raw.getString("name"),
                        raw.optString("group"), raw.optString("description"), readColor(raw));
                JSONArray members = raw.getJSONArray("itemKeys");
                for (int j = 0; j < members.length(); j++) {
                    String key = keys.get(members.getString(j));
                    if (key != null) store.include(id, key);
                }
            }
            db.setTransactionSuccessful();
            return keys.size();
        } finally {
            db.endTransaction();
        }
    }

    private static Music readMusic(JSONObject data) throws JSONException {
        Music.Kind kind = Music.Kind.from(data.getString("type"));
        String id = data.getString("mbid");
        if (!id.matches("(?i)[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")) throw new JSONException("Invalid music ID.");
        String title = data.getString("title").trim();
        if (title.isEmpty()) throw new JSONException("A saved item has no title.");
        String cover = data.optString("albumMbid", kind == Music.Kind.ALBUM ? id : "");
        Music item = new Music(kind, id, title, data.optString("artistCredit"), data.optString("album"),
                cover, data.optString("date"), data.optLong("lengthMs"), data.optBoolean("manual"));
        item.added = data.optLong("addedAt", item.added);
        item.notes = data.optString("notes");
        item.rating = Math.max(0, Math.min(5, data.optInt("rating")));
        String link = data.optString("link");
        JSONArray oldLinks = data.optJSONArray("customLinks");
        if (link.isEmpty() && oldLinks != null && oldLinks.optJSONObject(0) != null) {
            link = oldLinks.getJSONObject(0).optString("url");
        }
        item.link = isWebLink(link) ? link : "";
        JSONArray tags = data.optJSONArray("tags");
        if (tags != null) {
            List<String> values = new ArrayList<>();
            for (int i = 0; i < tags.length(); i++) values.add(tags.optString(i));
            item.tags.addAll(LibraryStore.parseTags(String.join(",", values)));
        }
        return item;
    }

    private static int readColor(JSONObject data) {
        Object raw = data.opt("color");
        if (raw instanceof Number number) return number.intValue() | 0xff000000;
        try { return Color.parseColor(String.valueOf(raw)); }
        catch (IllegalArgumentException error) { return 0xffb6a1ff; }
    }

    static boolean isWebLink(String candidate) {
        Uri uri = Uri.parse(candidate);
        return ("https".equalsIgnoreCase(uri.getScheme()) || "http".equalsIgnoreCase(uri.getScheme()))
                && uri.getHost() != null && candidate.indexOf('\n') < 0 && candidate.indexOf('\r') < 0;
    }

    private static String csv(String value) {
        String clean = value.trim();
        if (!clean.isEmpty() && "=+-@".indexOf(clean.charAt(0)) >= 0) value = "'" + value;
        return "\"" + value.replace("\"", "\"\"") + "\"";
    }

    private static String xml(String value) {
        return value.replaceAll("[\\x00-\\x08\\x0b\\x0c\\x0e-\\x1f]", "")
                .replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;");
    }

    private static String oneLine(String value) { return value.replace('\r', ' ').replace('\n', ' '); }

    static String readText(InputStream stream, int limit) throws IOException {
        if (stream == null) throw new IOException("The file could not be opened.");
        ByteArrayOutputStream data = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int read;
        while ((read = stream.read(buffer)) != -1) {
            if (data.size() + read > limit) throw new IOException("The file is too large.");
            data.write(buffer, 0, read);
        }
        return new String(data.toByteArray(), StandardCharsets.UTF_8);
    }
}

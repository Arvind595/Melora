package com.arvind595.melora;

import android.net.Uri;
import android.os.SystemClock;
import android.util.LruCache;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

final class Catalog {
    static final String USER_AGENT = "Melora/0.2.0 (https://github.com/Arvind595/Melora)";
    private static final int PAGE_SIZE = 30;
    private static final long EXPIRY = 10 * 60 * 1000;
    record Page(List<Music> items, int nextOffset, boolean hasMore, long fetched) {}
    private final LruCache<String, Page> cache = new LruCache<>(24);
    private long lastCall;

    // Calls are serialized on the catalog executor.
    Page search(String term, Music.Kind kind, int offset) throws Exception {
        String key = kind.endpoint + ":" + term.toLowerCase(Locale.ROOT) + ":" + offset;
        Page existing = cache.get(key);
        if (existing != null && SystemClock.elapsedRealtime() - existing.fetched() < EXPIRY) return existing;

        long delay = 1100 - (SystemClock.elapsedRealtime() - lastCall);
        if (lastCall != 0 && delay > 0) Thread.sleep(delay);
        if (Thread.interrupted()) throw new InterruptedException();
        lastCall = SystemClock.elapsedRealtime();

        String link = new Uri.Builder().scheme("https").authority("musicbrainz.org")
                .appendPath("ws").appendPath("2").appendPath(kind.endpoint)
                .appendQueryParameter("query", query(term, kind))
                .appendQueryParameter("fmt", "json")
                .appendQueryParameter("limit", String.valueOf(PAGE_SIZE))
                .appendQueryParameter("offset", String.valueOf(offset)).build().toString();
        HttpURLConnection connection = (HttpURLConnection) new URL(link).openConnection();
        connection.setConnectTimeout(7500);
        connection.setReadTimeout(7500);
        connection.setRequestProperty("User-Agent", USER_AGENT);
        connection.setRequestProperty("Accept", "application/json");
        try {
            int status = connection.getResponseCode();
            if (status == 429 || status == 503) throw new IOException("MusicBrainz is busy. Try again in a moment.");
            if (status != 200) throw new IOException("The catalog returned an error (" + status + ").");
            try (InputStream stream = connection.getInputStream()) {
                JSONObject json = new JSONObject(Transfer.readText(stream, 2_000_000));
                JSONArray results = json.optJSONArray(kind.results);
                int size = results == null ? 0 : results.length();
                List<Music> items = new ArrayList<>(size);
                for (int i = 0; i < size; i++) {
                    Music item = parse(results.getJSONObject(i), kind);
                    if (item != null) items.add(item);
                }
                int next = offset + size;
                Page page = new Page(items, next, size > 0 && next < json.optInt("count"), SystemClock.elapsedRealtime());
                cache.put(key, page);
                return page;
            }
        } finally {
            connection.disconnect();
        }
    }

    static String query(String term, Music.Kind kind) {
        String clean = term.trim();
        int split = clean.indexOf(" - ");
        if (split >= 0 && split + 3 < clean.length() && kind != Music.Kind.ARTIST) {
            return "artist:" + phrase(clean.substring(0, split)) + " AND "
                    + kind.searchField + ":" + phrase(clean.substring(split + 3));
        }
        if (kind == Music.Kind.ARTIST) return kind.searchField + ":" + phrase(clean);
        return kind.searchField + ":" + phrase(clean) + " OR artist:" + phrase(clean);
    }

    private static String phrase(String value) {
        return "\"" + value.trim().replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
    }

    private static Music parse(JSONObject entry, Music.Kind kind) {
        String id = entry.optString("id");
        String title = entry.optString(kind == Music.Kind.ARTIST ? "name" : "title");
        if (id.isEmpty() || title.isEmpty()) return null;

        StringBuilder artist = new StringBuilder();
        JSONArray credits = entry.optJSONArray("artist-credit");
        if (credits != null) {
            for (int i = 0; i < credits.length(); i++) {
                JSONObject credit = credits.optJSONObject(i);
                if (credit != null) artist.append(credit.optString("name")).append(credit.optString("joinphrase"));
            }
        }

        String group = kind == Music.Kind.ALBUM ? id : "";
        String album = "";
        String date = entry.optString("first-release-date");
        if (kind == Music.Kind.SONG) {
            JSONArray releases = entry.optJSONArray("releases");
            if (releases != null && releases.length() > 0) {
                JSONObject release = releases.optJSONObject(0);
                if (release != null) {
                    album = release.optString("title");
                    JSONObject parent = release.optJSONObject("release-group");
                    if (parent != null) group = parent.optString("id");
                    if (date.isEmpty()) date = release.optString("date");
                }
            }
        }
        return new Music(kind, id, title, artist.toString(), album, group, date, entry.optLong("length"), false);
    }
}

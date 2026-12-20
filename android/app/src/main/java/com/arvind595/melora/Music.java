package com.arvind595.melora;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

final class Music {
    enum Kind {
        SONG("recording", "recordings", "Songs", "recording", "Song"),
        ALBUM("release-group", "release-groups", "Albums", "releasegroup", "Album"),
        ARTIST("artist", "artists", "Artists", "artist", "Artist");

        final String endpoint, results, plural, searchField, label;

        Kind(String endpoint, String results, String plural, String searchField, String label) {
            this.endpoint = endpoint;
            this.results = results;
            this.plural = plural;
            this.searchField = searchField;
            this.label = label;
        }

        static Kind from(String value) {
            for (Kind kind : values()) if (kind.endpoint.equals(value)) return kind;
            throw new IllegalArgumentException("Unknown music type");
        }
    }

    final Kind kind;
    final String id;
    final String title;
    final String artist;
    final String album;
    final String coverGroup;
    final String date;
    final long duration;
    final boolean manual;
    long added = System.currentTimeMillis();
    final List<String> tags = new ArrayList<>();
    String notes = "";
    String link = "";
    int rating;

    Music(Kind kind, String id, String title, String artist, String album,
          String coverGroup, String date, long duration, boolean manual) {
        this.kind = kind;
        this.id = id;
        this.title = title;
        this.artist = artist;
        this.album = album;
        this.coverGroup = coverGroup;
        this.date = date;
        this.duration = duration;
        this.manual = manual;
    }

    static Music manual(String title, String artist, String album) {
        return new Music(Kind.SONG, UUID.randomUUID().toString(), title, artist, album, "", "", 0, true);
    }

    String key() { return kind.endpoint + ":" + id; }

    String subtitle() {
        List<String> parts = new ArrayList<>();
        if (!artist.isEmpty()) parts.add(artist);
        if (!album.isEmpty()) parts.add(album);
        if (date.length() >= 4) parts.add(date.substring(0, 4));
        else if (kind == Kind.ARTIST) parts.add(kind.label);
        return String.join("  ·  ", parts);
    }

    String query() { return (title + " " + artist).trim(); }

    String durationLabel() {
        long seconds = duration / 1000;
        return seconds <= 0 ? "" : String.format(Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60);
    }
}

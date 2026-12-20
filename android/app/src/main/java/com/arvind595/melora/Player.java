package com.arvind595.melora;

import android.net.Uri;

enum Player {
    SPOTIFY("Spotify", "com.spotify.music", 0xff48dd8d),
    YOUTUBE("YouTube Music", "com.google.android.apps.youtube.music", 0xffff757c),
    APPLE("Apple Music", "com.apple.android.music", 0xffff87ad),
    JIOSAAVN("JioSaavn", "com.jio.media.jiobeats", 0xff5ee3ce),
    AMAZON("Amazon Music", "com.amazon.mp3", 0xff72d8fa),
    SOUNDCLOUD("SoundCloud", "com.soundcloud.android", 0xffffa567),
    DEEZER("Deezer", "deezer.android.app", 0xffc6a8ff),
    TIDAL("TIDAL", "com.aspiro.tidal", 0xffc2e6f0);

    final String label, app;
    final int tint;

    Player(String label, String app, int tint) {
        this.label = label;
        this.app = app;
        this.tint = tint;
    }

    String url(Music item) {
        String query = Uri.encode(item.query());
        return switch (this) {
            case SPOTIFY -> "https://open.spotify.com/search/" + query;
            case YOUTUBE -> "https://music.youtube.com/search?q=" + query;
            case APPLE -> "https://music.apple.com/search?term=" + query;
            case JIOSAAVN -> "https://www.jiosaavn.com/search/" + query;
            case AMAZON -> "https://music.amazon.in/search/" + query;
            case SOUNDCLOUD -> "https://soundcloud.com/search?q=" + query;
            case DEEZER -> "https://www.deezer.com/search/" + query;
            case TIDAL -> "https://tidal.com/search?q=" + query;
        };
    }
}

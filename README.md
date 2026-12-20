# Melora

Melora for Android is a native music catalog and personal collection. It uses Android views, SQLite, and Android's document picker. Search for songs, albums, and artists, save music offline, sort it into custom sets, and open it in your chosen player.

## Build and run Android

1. Open the `android` directory in Android Studio and sync Gradle.
2. Select the bundled JDK and make sure Android SDK Platform 37.0 is installed.
3. Choose **Run** to launch the app on a connected phone or emulator. Choose **Build → Generate App Bundles or APKs → Generate APKs** for a directly installable debug APK.

The native Android build supports Android 8.0 and later, and has no Node.js or browser dependency. On Windows, `pwsh -File scripts/build-android.ps1` can build and verify the APK using the local SDK Build Tools 36.0.0 and Android Studio's JDK. Pass `-Sdk` and `-Studio` for installations elsewhere. The output is `artifacts/Melora-0.2.0-debug.apk`.

## Bring your library from an earlier build

If you saved music in the earlier Melora app, export a JSON backup from its settings before updating. Install the new APK over the existing app, then open **Settings → Import a backup**. The native app accepts its own JSON backups plus compatible Melora and Melodex v1 backups. Import merges items and set membership, keeping saved details already in the native library.

## Use Melora

- Search MusicBrainz directly, or add a song manually when offline.
- Save songs, albums, and artists. Add tags, notes, a rating, and an optional exact player link. Filter the library by search, tag, or minimum rating.
- Create sets and categorize them by mood or activity. Each item can belong to several sets.
- Choose a default player. The app supports Spotify, YouTube Music, Apple Music, JioSaavn, Amazon Music, SoundCloud, Deezer, and TIDAL. Provider search links open the chosen music service. A manually saved link opens the exact URL.
- Export the library or a set as JSON, CSV, M3U8, XSPF, titles and artists, or a text file of links. Playlist files include songs and can be used with a playlist-transfer tool that supports the selected format. Streaming services may require authentication and imported links may point to their search pages.

Saved music is stored on the device. Catalog search, cover art, and music player links need an internet connection.

## Legacy web build

The earlier build in `web/` can be started with [Start-Melora.cmd](Start-Melora.cmd). Its portable HTML file is available in `artifacts/`. It has its own local data and can export a JSON backup for the native app.

## Music databases

| Provider | Role |
| --- | --- |
| [MusicBrainz](https://musicbrainz.org/doc/MusicBrainz_API) | Primary catalog. No API key for read-only search, stable recording IDs and rich album, artist and link metadata. Melora caches searches and spaces requests at least 1.1 seconds apart. |
| [Apple iTunes Search](https://performance-partners.apple.com/search-api) | Candidate fallback for fast track lookup in a particular storefront. Apple documents roughly 20 calls per minute. |
| [Spotify Web API](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide) | A possible future authenticated playlist integration. Spotify Development Mode requires Premium for the app owner and limits new apps to five authorized users. Melora uses Spotify links today. |

## GitHub Pages

For a future deployment, select **GitHub Actions** in the repository's Pages settings, then run the included **Deploy Melora to GitHub Pages** workflow. The app uses relative assets and hash-based routes so it can run at a project subpath. Deploying creates a new browser storage origin. Export a JSON backup from localhost and import it on the hosted site to bring over your collection.

## Project layout

- `web/` holds the earlier React, TypeScript, and IndexedDB web app.
- `android/` holds the native Java Android Studio project.
- `melora/` is the original Flutter scaffold retained in the repository.

The native Android app takes workflow inspiration from Melodex. The legacy web implementation was adapted from its MIT-licensed source. See [the web license](web/LICENSE). Native catalog data and artwork come from MusicBrainz and the Cover Art Archive.

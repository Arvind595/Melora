# Melora

Melora keeps the songs, albums and artists you love in one library, on Android and Windows, and opens them in the player you already use. Look music up, bring your playlists over from other apps, sort them into sets, and pass them on as a code that another phone scans.

![A playlist in Melora on Windows](site/shots/set.webp)

## What it does

- **Find.** Search [MusicBrainz](https://musicbrainz.org/) for songs, albums and artists, with track lists, credits, popular songs and short summaries. Anything missing can be added by hand.
- **Keep.** Rate, tag and write notes. Sort music into sets for a mood, a trip or a person. See the library as a grid, a list or a shelf of records.
- **Bring over.** Share a song or playlist from Spotify, Apple Music, YouTube, SoundCloud, TIDAL and others to Melora, paste a link or a list, or open an exported file (CSV, text, M3U, PLS, XSPF, iTunes XML, Spotify's data export). In playlist mode, shared songs go straight into a set.
- **Open.** One press plays a song in Spotify, YouTube Music, Apple Music, JioSaavn, Gaana and more, or in a service you add.
- **Pass on.** Songs, sets and whole libraries become QR codes. Melora scans them with the camera, along with codes that hold a link to another music app. Nothing is uploaded: sets and libraries are inside the code.
- **Sync.** Sign in with Google and the phone and the PC show the same library, through a hidden folder in your own Google Drive. See [Google sync](docs/google-sync.md).
- **Glance.** Widgets for the Android home screen: a record to rediscover each day, a shelf of what you saved last, and search with a scanner. On Windows, `Ctrl M` turns the window into a small one that stays on top.
- **Look the way you like.** Solid, Mica, Acrylic, Glass or Liquid Glass, light or dark. Pages about a record can take on its cover's colours.
- **Stay current.** The app looks for new versions once a day, on a stable or a beta channel. See [Releases](docs/releases.md).

Your library is on your device and works offline. There are no ads and no Melora account. A new install starts with an example playlist, which one press removes.

## Build it

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer.

```powershell
cd melora
```

For Windows, with Visual Studio's C++ tools:

```powershell
flutter build windows --release
```

For Android, with the Android SDK:

```powershell
flutter build apk --release --target-platform android-arm64
```

[melora/README.md](melora/README.md) explains how the project is laid out and how to test it. Signing in with Google needs a one-time setup, described in [Google sync](docs/google-sync.md).

## Coming from an earlier Melora

The new Android app has the same name and key as the native one before it (0.2.0), so it installs over it and brings the library along. From the web version, export a backup and choose **Settings → Restore a backup**.

## In this repository

| Folder | What is in it |
| --- | --- |
| `melora/` | The app for Android and Windows, in Flutter |
| `site/` | The download page, which also shows shared sets |
| `docs/` | How to set up Google sync, and how to publish releases |
| `android/` | The earlier native Android app, in Java. Kept for reference |
| `web/` | The earlier web app, in React. Start it with [Start-Melora.cmd](Start-Melora.cmd) |
| `scripts/` | Helpers for the two earlier apps |

## Where the music data comes from

| Source | For |
| --- | --- |
| [MusicBrainz](https://musicbrainz.org/doc/MusicBrainz_API) | Songs, albums, artists and links. Melora sends at most one request a second and keeps the answers |
| [Cover Art Archive](https://coverartarchive.org/) | Covers. Where there is none, Melora prints a sleeve of its own |
| [ListenBrainz](https://listenbrainz.org/) | Play counts and popular songs |
| [Wikipedia](https://www.wikipedia.org/) | Summaries and artist photos |

Links to playlists are read from the public page of the service. Spotify shows the first 100 songs there. For a longer playlist, open it in Spotify on a PC, press `Ctrl A` and `Ctrl C`, then `Ctrl V` in Melora.

Service names belong to their owners. The web app was adapted from Melodex, see [its license](web/LICENSE).

# Melora

Melora keeps the songs, albums and artists you love in one library, on Android and Windows, and opens them in the player you already use. Your movies and TV shows have a place there too. Look things up, bring your playlists over from other apps, sort them into sets, and pass them on as a code that another phone scans.

![A playlist in Melora on Windows](site/shots/set.webp)

## What it does

- **Find.** Search [MusicBrainz](https://musicbrainz.org/) for songs, albums and artists, with track lists, credits, popular songs and short summaries. Anything missing can be added by hand.
- **Watch.** Movies and TV shows are in the same library, with their cast, seasons and episodes. Mark them as **Want to watch** or **Watched**, tick off episodes as you go, and look up on JustWatch where to stream them. This needs no account and no key. [Free keys of your own](#keys-for-tmdb-and-omdb) add more titles, posters and scores.
- **Keep.** Rate, tag and write notes. Sort what you keep into sets for a mood, a trip or a person. See the library as a grid, a list or a shelf of records.
- **Bring over.** Share a song or playlist from Spotify, Apple Music, YouTube, SoundCloud, TIDAL and others to Melora, paste a link or a list, or open an exported file (CSV, text, M3U, PLS, XSPF, iTunes XML, Spotify's data export). Links to movies and TV shows at IMDb, TMDB and TVmaze work too, and so do lists of titles, such as one exported from IMDb. In playlist mode, shared songs go straight into a set.
- **Open.** One press plays a song in Spotify, YouTube Music, Apple Music, JioSaavn, Gaana and more, or in a service you add.
- **Pass on.** Songs, movies, sets and whole libraries become QR codes. Melora scans them with the camera, along with codes that hold a link to another music app. Nothing is uploaded: sets and libraries are inside the code. Melora 1.0 can't read the code of a set or library with movies or TV shows in it, so both devices need a newer version for those.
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

## Where the data comes from

| Source | For |
| --- | --- |
| [MusicBrainz](https://musicbrainz.org/doc/MusicBrainz_API) | Songs, albums, artists and links. Melora sends at most one request a second and keeps the answers |
| [Cover Art Archive](https://coverartarchive.org/) | Covers. Where there is none, Melora prints a sleeve of its own |
| [ListenBrainz](https://listenbrainz.org/) | Play counts and popular songs |
| [Wikipedia](https://www.wikipedia.org/) and [Wikidata](https://www.wikidata.org/) | Summaries and artist photos. Movies, and TV shows that the others don't know. The text is under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), the data under [CC0](https://creativecommons.org/publicdomain/zero/1.0/) |
| [TVmaze](https://www.tvmaze.com/api) | TV shows, with their episodes, cast and posters. Under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) |
| [TMDB](https://www.themoviedb.org/) | Movies and TV shows, with posters and cast. Only with a key of your own |
| [OMDb](https://www.omdbapi.com/) | Movies and TV shows, with scores from IMDb, Rotten Tomatoes and Metacritic. Only with a key of your own. Under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/) |

This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB.

Melora asks one after the other until it has an answer: TVmaze, TMDB, OMDb and Wikipedia for a TV show, and TMDB, OMDb and Wikipedia for a movie. An IMDb number can be either, so TVmaze is asked last about a movie that has one. Melora leaves out databases you have no key for, and those that can't be reached.

Links to playlists are read from the public page of the service. Spotify shows the first 100 songs there. For a longer playlist, open it in Spotify on a PC, press `Ctrl A` and `Ctrl C`, then `Ctrl V` in Melora.

### Keys for TMDB and OMDb

Both are free, and Melora works without them. Paste each key into **Settings → Movies and TV shows** and press **Save key**.

- **TMDB:** make an account at [themoviedb.org](https://www.themoviedb.org/signup), then open [API in its settings](https://www.themoviedb.org/settings/api) and ask for a key. Do this on a PC, because the form isn't made for phones. The API key and the access token both work.
- **OMDb:** open [its key page](https://www.omdbapi.com/apikey.aspx), choose **FREE** (1,000 requests a day) and enter your e-mail address. The key comes by mail, with a link to press before it works.

A key stays on the device: it is not synced and not in backups, so enter it on each one.

Service names belong to their owners. The web app was adapted from Melodex, see [its license](web/LICENSE).

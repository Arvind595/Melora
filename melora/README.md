# The Melora app

One Flutter project for Android and Windows. The [main README](../README.md) says what the app does.

## Run it

```powershell
flutter run -d windows
```

```powershell
flutter run -d <phone>
```

Windows needs no plugins with native parts, so Developer Mode can stay off. What the app needs from Windows is C++ in `windows/runner`, and what it needs from Android is Kotlin in `android/app/src/main/kotlin`. Both answer the same channel, `lib/platform/bridge.dart`.

## Layout

| Folder | What is in it |
| --- | --- |
| `lib/data` | The library: records with a time stamp per field in SQLite, settings, backups |
| `lib/catalog` | MusicBrainz and its neighbours, and the databases of movies and TV shows, with queues that keep to their limits |
| `lib/sync` | Signing in with Google, the folder in Drive, and merging |
| `lib/import` | Reading links, files and lists, and matching them with the catalog |
| `lib/share` | Codes: packing sets and libraries, and reading them from a picture |
| `lib/players` | The music services, JustWatch and others for movies and TV shows, and their links |
| `lib/update` | Looking for new versions and fetching them |
| `lib/ui` | Pages, panels, widgets and the materials in `theme` |
| `shaders` | The moving background and Liquid Glass |

## Test it

```powershell
flutter test test
```

This draws every page for desktop and phone into `build/shots`, to look at them without starting the app. Give it a backup file to fill them.

```powershell
flutter test tool/shots --dart-define=LIBRARY=C:\path\to\backup.json
```

To try things without touching your own library, start a debug build with a folder of its own. `--google` replaces Google with the stand-in from `tool/fake_google.dart`, so two copies can sync with each other.

```powershell
dart run tool/fake_google.dart 5599
```

```powershell
build\windows\x64\runner\Debug\melora.exe --data-dir=C:\Temp\one --google=http://127.0.0.1:5599 --device=One
```

`tool/drive.dart` is the app with a remote control over HTTP, for scripts.

The tests bring their own answers. To see what the databases of movies and TV shows really say, ask them. The file explains how to look up other titles and use your keys.

```powershell
flutter test tool/titles_test.dart
```

## Things to know

- The database keeps one row per song, set or setting, with a stamp for each field. Merging two libraries takes the newer value of every field, and doing it twice changes nothing.
- The link in a set's code has `#M1` before the data, and the frames of a moving code begin with `MELORA:`. Older apps have to be able to tell what they can read, so change the letters when the format changes. Movies and TV shows came without that: Melora 1.0 turns down a whole code that has one, because it doesn't know their kind.
- The id of a movie or show is its number in one of the databases, in the shape of a MusicBrainz id: `lib/models/title_ids.dart`. These ids are in libraries and codes, and the website reads them too, so new databases go to the end of the list.
- The colours of drawn sleeves come from the id of the record, with the same rule as in the web app and on the website.
- The example playlist is `assets/starter/must_have.json`. `tool/starter_test.dart` makes it from a link.

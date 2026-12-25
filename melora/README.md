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
| `lib/catalog` | MusicBrainz and its neighbours, with a queue that keeps to their limits |
| `lib/sync` | Signing in with Google, the folder in Drive, and merging |
| `lib/import` | Reading links, files and lists, and matching them with the catalog |
| `lib/share` | Codes: packing sets and libraries, and reading them from a picture |
| `lib/players` | The music services and their links |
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

## Things to know

- The database keeps one row per song, set or setting, with a stamp for each field. Merging two libraries takes the newer value of every field, and doing it twice changes nothing.
- The link in a set's code has `#M1` before the data, and the frames of a moving code begin with `MELORA:`. Older apps have to be able to tell what they can read, so change the letters when the format changes.
- The colours of drawn sleeves come from the id of the record, with the same rule as in the web app and on the website.
- The example playlist is `assets/starter/must_have.json`. `tool/starter_test.dart` makes it from a link.

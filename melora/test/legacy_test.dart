import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/legacy_android.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:sqlite3/sqlite3.dart';

/// The tables of the earlier native Android app, word for word from its source.
List<String> _oldTables() {
  final java = File('../android/app/src/main/java/com/arvind595/melora/LibraryStore.java').readAsStringSync();
  return [
    for (final m in RegExp(r'execSQL\("""(.*?)"""\)', dotAll: true).allMatches(java)) m[1]!,
    for (final m in RegExp(r'execSQL\("(CREATE [^"]+)"\)').allMatches(java)) m[1]!,
  ];
}

void main() {
  late Directory folder;
  late String path;
  late Library library;
  late SettingsStore settings;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('melora-old');
    path = '${folder.path}/melora-collection.db';
    final tables = _oldTables();
    expect(tables, hasLength(5));
    final old = sqlite3.open(path);
    tables.forEach(old.execute);
    void music(List<Object?> row) =>
        old.execute('INSERT INTO music VALUES (${List.filled(row.length, '?').join(',')})', row);
    const song = '8f3471b5-7e6a-48da-86a9-c1c07a0f47ae', album = 'b1392450-e666-3926-a536-22c65f834433';
    music([
      'recording:$song', 'recording', song, 'Everything in Its Right Place', 'Radiohead', 'Kid A', //
      album, '2000-10-02', 251000, 0, 1700000000000, '["Late night","focus"]', 'First song', //
      'https://open.spotify.com/track/2kRFrWaLWiKq48YYVdGcm8', 5,
    ]);
    music([
      'release-group:$album', 'release-group', album, 'Kid A', 'Radiohead', '', album, '2000', 0, 0, //
      1700000001000, '[]', '', '', 0,
    ]);
    music([
      'recording:9c1f6f0e-3b0c-4c39-9d6c-0d5a8f1c1111', 'recording', '9c1f6f0e-3b0c-4c39-9d6c-0d5a8f1c1111', //
      'A demo tape', 'My band', '', '', '', 0, 1, 1700000002000, 'not json', '', 'not a link', 3,
    ]);
    old
      ..execute('INSERT INTO mixes VALUES (?,?,?,?,?)', [
        'mix-1',
        'Night drive',
        'Mood',
        'For the road',
        0xff7048e8 - (1 << 32),
      ])
      ..execute('INSERT INTO mixes VALUES (?,?,?,?,?)', ['mix-2', 'Empty', '', '', 0])
      ..execute('INSERT INTO membership VALUES (?,?,?)', ['mix-1', 'release-group:$album', 2])
      ..execute('INSERT INTO membership VALUES (?,?,?)', ['mix-1', 'recording:$song', 1])
      ..close();
    final db = MeloraDatabase.memory(), records = RecordStore(db);
    library = Library(records);
    settings = SettingsStore(db, records);
    addTearDown(() => folder.deleteSync(recursive: true));
  });

  test('the library of the native app comes over whole', () {
    expect(LegacyAndroid.importLibrary(path, library), 3);
    // Newest first, as before.
    expect([for (final i in library.items) i.title], ['A demo tape', 'Kid A', 'Everything in Its Right Place']);
    final song = library.items.last, demo = library.items.first;
    expect(song.entity, isA<Song>());
    expect((song.entity as Song).album, 'Kid A');
    expect((song.entity as Song).lengthMs, 251000);
    expect(song.entity.credit, 'Radiohead');
    expect(song.entity.year, 2000);
    expect(song.tags, unorderedEquals(['late night', 'focus']));
    expect(song.notes, 'First song');
    expect(song.rating, 5);
    expect(song.addedAt, 1700000000000);
    expect(song.customLinks.single.url, 'https://open.spotify.com/track/2kRFrWaLWiKq48YYVdGcm8');
    expect(library.items[1].entity, isA<Album>());
    expect(demo.entity.manual, isTrue);
    expect((demo.entity as Song).album, isNull);
    expect((demo.entity as Song).lengthMs, isNull);
    expect(demo.tags, isEmpty);
    expect(demo.customLinks, isEmpty);

    expect([for (final s in library.sets) s.name], ['Night drive', 'Empty']);
    final drive = library.sets.first;
    expect(drive.group, 'Mood');
    expect(drive.description, 'For the road');
    expect(drive.color, 0xff7048e8);
    // In the user's order, not that of saving.
    expect([for (final i in library.itemsIn(drive)) i.title], ['Everything in Its Right Place', 'Kid A']);
  });

  test('importing again changes nothing', () {
    LegacyAndroid.importLibrary(path, library);
    library.rate(library.items.last.key, 2);
    LegacyAndroid.importLibrary(path, library);
    expect(library.length, 3);
    expect(library.sets, hasLength(2));
    expect(library.items.last.rating, 2);
  });

  test('the old settings carry over', () {
    LegacyAndroid.importSettings({'player': 'JIOSAAVN', 'prefer_apps': false, 'motion': true}, settings);
    expect(settings.value.links.defaultService, 'jiosaavn');
    expect(settings.value.preferApps, isFalse);
    LegacyAndroid.importSettings({'player': 'SOMETHING ELSE'}, settings);
    expect(settings.value.links.defaultService, 'jiosaavn');
  });
}

// Builds a realistic library through the app's own catalog code and writes it
// as a backup, for tool/shots and for trying the app with something in it.
//
//   flutter test tool/sample_library_test.dart --dart-define=OUT=build/sample.json
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/data/database.dart';
import 'package:melora/import/matcher.dart';
import 'package:melora/models/described.dart';
import 'package:melora/models/music.dart';

const _out = String.fromEnvironment('OUT', defaultValue: 'build/sample.json');

const _wanted = [
  (ItemType.song, 'Bohemian Rhapsody', 'Queen'),
  (ItemType.album, 'Kind of Blue', 'Miles Davis'),
  (ItemType.song, 'Kesariya', 'Arijit Singh'),
  (ItemType.song, 'Dreams', 'Fleetwood Mac'),
  (ItemType.album, 'The Dark Side of the Moon', 'Pink Floyd'),
  (ItemType.song, 'Get Lucky', 'Daft Punk'),
  (ItemType.artist, 'Queen', null),
  (ItemType.song, 'Teardrop', 'Massive Attack'),
  (ItemType.album, 'Dummy', 'Portishead'),
  (ItemType.song, 'Superstition', 'Stevie Wonder'),
  (ItemType.album, 'Currents', 'Tame Impala'),
  (ItemType.song, 'Weird Fishes/Arpeggi', 'Radiohead'),
  (ItemType.artist, 'A.R. Rahman', null),
  (ItemType.album, 'Blue Train', 'John Coltrane'),
  (ItemType.song, 'Jai Ho', 'A.R. Rahman'),
  (ItemType.album, 'What\'s Going On', 'Marvin Gaye'),
  (ItemType.song, 'Yellow', 'Coldplay'),
  (ItemType.album, 'The Miseducation of Lauryn Hill', 'Lauryn Hill'),
  (ItemType.song, 'Once in a Lifetime', 'Talking Heads'),
  (ItemType.album, 'OK Computer', 'Radiohead'),
  (ItemType.song, 'Feeling Good', 'Nina Simone'),
  (ItemType.album, 'Abbey Road', 'The Beatles'),
  (ItemType.song, 'Alright', 'Kendrick Lamar'),
  (ItemType.album, 'Blue', 'Joni Mitchell'),
  (ItemType.song, 'Don\'t Know Why', 'Norah Jones'),
  (ItemType.album, 'Roja', 'A.R. Rahman'),
  (ItemType.song, 'Jóga', 'Björk'),
  (ItemType.artist, 'Radiohead', null),
  (ItemType.movie, '3 Idiots', null),
  (ItemType.show, 'Breaking Bad', null),
  (ItemType.movie, 'Spirited Away', null),
  (ItemType.show, 'Planet Earth', null),
  (ItemType.movie, 'Interstellar', null),
  (ItemType.show, 'Sacred Games', null),
];
const _tags = [
  ['road trip'],
  ['late night'],
  ['focus', 'jazz'],
  ['rain'],
  ['rock', 'classic'],
  ['party'],
  <String>[],
];
const _notes = {
  'Bohemian Rhapsody': 'First heard this in the back of my uncle’s car.',
  'Kind of Blue': 'Sunday mornings, coffee, rain.',
  'Teardrop': 'That heartbeat at the start.',
};

void main() => test('sample library', () async {
  HttpOverrides.global = null;
  final db = MeloraDatabase.memory();
  final catalog = Catalog(ApiClient(db));
  final now = DateTime.now().millisecondsSinceEpoch;
  final items = <LibraryItem>[];
  for (final (i, (type, title, artist)) in _wanted.indexed) {
    try {
      final found = await MusicMatcher(catalog).find(Described(type: type, title: title, artists: [?artist]));
      if (found.isEmpty) continue;
      items.add(
        LibraryItem(
          entity: found.first.entity,
          addedAt: now - i * 86400000 * 3,
          updatedAt: now - i * 86400000 * 2,
          tags: type == ItemType.artist ? const [] : _tags[i % _tags.length],
          rating: const [5, 4, 0, 5, 3, 0, 4][i % 7],
          notes: _notes[title] ?? '',
          watch: switch (title) {
            '3 Idiots' || 'Planet Earth' => const Watch(on: '2026-11-02'),
            'Breaking Bad' => const Watch(episodes: {'1x1': true, '1x2': true}),
            'Interstellar' || 'Sacred Games' => const Watch(wanted: true),
            _ => const Watch(),
          },
        ),
      );
    } on CatalogException catch (error) {
      stdout.writeln('$title: $error');
    }
  }
  final keys = [
    for (final item in items)
      if (item.type != ItemType.artist) item.key,
  ];
  MusicSet set(int n, String name, String group, int color, int from, int to, [String about = '']) => MusicSet(
    id: 'sample-$n',
    name: name,
    group: group,
    color: color,
    description: about,
    itemKeys: keys.sublist(from.clamp(0, keys.length), to.clamp(0, keys.length)),
    createdAt: now - 900000000 + n,
    updatedAt: now,
  );
  final sets = [
    set(1, 'Late-night drive', 'Mood', 0xffb59cff, 0, 9, 'Windows down, volume up.'),
    set(2, 'Sunday morning', 'Mood', 0xfff4bf6a, 4, 12),
    set(3, 'Deep focus', 'Activity', 0xff6fd9c4, 8, 15),
    set(4, 'Rain', 'Mood', 0xff8fb8ff, 12, 17),
    set(5, 'Dance floor', 'Activity', 0xffff8fbf, 2, 7),
    set(6, 'For Amma', '', 0xffff9d73, 15, 20),
  ];
  File(_out)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(Backup.write(items, sets));
  stdout.writeln('${items.length} items');
  catalog.close();
  db.close();
}, timeout: const Timeout(Duration(minutes: 3)));

// Turns a playlist into the set that new installs of Melora start with.
//
//   flutter test tool/starter_test.dart --dart-define=LINK=https://open.spotify.com/playlist/...
//
// Writes assets/starter/<name>.json. Raise Starter.version afterwards.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/core/text.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/data/database.dart';
import 'package:melora/import/link_reader.dart';
import 'package:melora/import/matcher.dart';
import 'package:melora/models/music.dart';

const _link = String.fromEnvironment('LINK');

void main() => test('starter', () async {
  HttpOverrides.global = null;
  final db = MeloraDatabase.memory();
  final catalog = Catalog(ApiClient(db));
  final matcher = MusicMatcher(catalog);
  final list = await LinkReader().read(_link);
  final name = list.title ?? 'Starter', file = normalize(name).replaceAll(' ', '_');
  final now = DateTime.now().millisecondsSinceEpoch;
  final known = await matcher.recognise(list.items);
  final items = <LibraryItem>[];
  for (final (i, one) in list.items.indexed) {
    var entity = known[one];
    if (entity == null) {
      final found = await matcher.find(one);
      final good = found.isNotEmpty && found.first.confidence >= MusicMatcher.sure;
      entity = good ? found.first.entity : one.asEntity();
    }
    if (!entity.manual) entity = entity.enrichedBy(await catalog.enrich(entity, 'en'));
    stdout.writeln(
      '${entity.manual ? 'as written' : 'found     '}  ${entity.fullName}  ${entity.links.keys.join(' ')}',
    );
    items.add(LibraryItem(entity: entity, addedAt: now - i * 1000, updatedAt: now, enriched: true));
  }
  final set = MusicSet(
    id: 'starter-$file',
    name: name,
    group: 'Playlist',
    color: 0xffb59cff,
    link: list.url,
    itemKeys: [for (final item in items) item.key],
    createdAt: now,
    updatedAt: now,
  );
  File('assets/starter/$file.json')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('${Backup.write(items, [set])}\n');
  catalog.close();
  db.close();
}, timeout: const Timeout(Duration(minutes: 4)));

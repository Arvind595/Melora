import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:melora/app_services.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';
import 'package:melora/sync/sync_service.dart';

import 'support/device.dart';
import 'support/fake_google.dart';

ScreenTitle _title(int n, String name, {ItemType type = ItemType.movie, String? checked, bool manual = false}) =>
    ScreenTitle(type: type, mbid: TitleDb.imdb.idFor(n), title: name, checked: checked, manual: manual);
final _dune = _title(1160419, 'Dune'), _dark = _title(5753856, 'Dark', type: ItemType.show);

void main() {
  test('a show that was watched stands for what was out by then', () {
    final watch = const Watch(wanted: true).tick(['2x9'], seen: true).watched('2026-06-30');
    expect(watch.wanted, isFalse, reason: 'it is off the list then');
    expect(watch.saw('1x1', '2026-06-30'), isTrue);
    expect(watch.saw('1x2', null), isTrue);
    expect(watch.saw('2x1', '2026-07-01'), isFalse, reason: 'it came out later');
    expect(watch.saw('2x9', '2026-08-01'), isTrue, reason: 'it was ticked');
    expect(const Watch().saw('1x1', '2020-01-01'), isFalse);

    // One that is unticked stays so, until the whole show is watched again.
    final without = watch.tick(['1x1'], seen: false);
    expect(without.saw('1x1', '2026-06-30'), isFalse);
    expect(without.watched('2026-12-31').saw('1x1', '2026-06-30'), isTrue);
    expect(without.notWatched().toJson(), {
      'episodes': {'1x1': false, '2x9': true},
    });
  });

  group('on two devices', () {
    late FakeGoogle google;
    late Device phone, pc;
    setUp(() async {
      google = await FakeGoogle.start();
      final clock = TestClock();
      phone = Device('Pixel', google, clock);
      pc = Device('Desk', google, clock);
    });
    tearDown(() async {
      phone.dispose();
      pc.dispose();
      await google.close();
    });

    Future<void> settle() async {
      for (final d in [phone, pc, phone, pc]) {
        await d.sync.syncNow();
        expect(d.sync.status, SyncStatus.idle, reason: d.sync.message);
      }
    }

    void change(Device d, ScreenTitle title, Watch Function(Watch watch) how) =>
        d.library.setWatch(title.key, how(d.library.item(title.key)!.watch));
    void expectBoth(ScreenTitle title, Map<String, Object?> watch) {
      for (final d in [phone, pc]) {
        expect(d.library.item(title.key)?.watch.toJson(), watch, reason: d.name);
      }
    }

    test('marks and ticks add up', () async {
      phone.library.saveAll([_dune, _dark]);
      await phone.signIn();
      await pc.signIn();
      change(phone, _dark, (w) => w.tick(['1x1', '1x2'], seen: true));
      change(pc, _dark, (w) => w.want(wanted: true).tick(['1x3'], seen: true));
      change(phone, _dune, (w) => w.want(wanted: true));
      change(pc, _dune, (w) => w.watched('2026-12-01'));
      await settle();
      expectBoth(_dark, {
        'wantToWatch': true,
        'episodes': {'1x1': true, '1x2': true, '1x3': true},
      });
      expectBoth(_dune, {'wantToWatch': true, 'watchedOn': '2026-12-01'});

      // Of two words on the same thing the later one counts.
      change(phone, _dark, (w) => w.watched('2026-12-02'));
      change(pc, _dark, (w) => w.tick(['1x1'], seen: false).tick(['2x1'], seen: true));
      change(phone, _dune, (w) => w.notWatched());
      change(pc, _dune, (w) => w.watched('2026-12-03'));
      await settle();
      expectBoth(_dark, {
        'watchedOn': '2026-12-02',
        'episodes': {'1x1': false, '1x2': true, '1x3': true, '2x1': true},
      });
      expectBoth(_dune, {'watchedOn': '2026-12-03'});
    });

    test('nothing is lost when the second one joins', () async {
      for (final (d, episode) in [(phone, '1x1'), (pc, '1x2')]) {
        d.library.save(_dark);
        change(d, _dark, (w) => w.tick([episode], seen: true));
      }
      change(phone, _dark, (w) => w.want(wanted: true));
      await phone.signIn();
      await pc.signIn();
      await settle();
      expectBoth(_dark, {
        'wantToWatch': true,
        'episodes': {'1x1': true, '1x2': true},
      });
    });

    test('undoing a removal brings the marks back', () async {
      phone.library.saveAll([_dune, _dark]);
      final set = phone.library.createSet('Weekend', itemKeys: [_dark.key, _dune.key]);
      change(phone, _dark, (w) => w.watched('2026-12-01').tick(['1x1'], seen: false));
      final before = phone.library.item(_dark.key)!.watch.toJson();
      await phone.signIn();
      await pc.signIn();
      final removal = phone.library.remove([_dark.key]);
      await settle();
      expect(
        [
          for (final d in [phone, pc]) d.library.length,
        ],
        [1, 1],
      );
      phone.library.restore(removal);
      await settle();
      expectBoth(_dark, before);
      expect(pc.library.set(set.id)!.itemKeys, [_dark.key, _dune.key]);
    });
  });

  group('a backup', () {
    late Library library;
    setUp(() => library = Library(RecordStore(MeloraDatabase.memory()))..save(_dark));
    Map<String, Object?> now() => library.item(_dark.key)!.watch.toJson();
    LibraryItem copy(Watch watch, {int after = 0}) {
      final LibraryItem(:addedAt, :updatedAt) = library.item(_dark.key)!;
      return LibraryItem(entity: _dark, addedAt: addedAt, updatedAt: updatedAt + after, watch: watch);
    }

    const some = Watch(wanted: true, on: '2026-06-30', episodes: {'1x1': true, '1x2': false});

    test('holds the marks', () {
      library
        ..setWatch(_dark.key, some)
        ..save(_dune);
      final backup = Backup.parse(Backup.ofLibrary(library));
      final other = Library(RecordStore(MeloraDatabase.memory()))..importAll(backup.items, backup.sets);
      expect(other.item(_dark.key)!.watch.toJson(), some.toJson());
      expect(other.item(_dune.key)!.watch.isEmpty, isTrue);
    });

    test('with nonsense in it brings only what makes sense', () {
      final backup = Backup.parse(
        jsonEncode({
          'format': 'melora-backup',
          'version': 1,
          'lists': <Object>[],
          'items': [
            {
              ..._dark.toJson(),
              'wantToWatch': 'yes',
              'watchedOn': 'yesterday',
              'episodes': {'1x1': true, '1x2': 'seen', 'pilot': true, '1x3': false},
            },
          ],
        }),
      );
      expect(backup.items.single.watch.toJson(), {
        'episodes': {'1x1': true, '1x3': false},
      });
    });

    test('adds to what is there when it is newer', () {
      library.setWatch(_dark.key, some);
      const other = Watch(episodes: {'1x2': true, '2x1': true});
      expect(library.importAll([copy(other, after: -1)], const []).unchanged, 1);
      expect(now(), some.toJson());
      expect(library.importAll([copy(const Watch(), after: 1000)], const []).unchanged, 1);
      expect(now(), some.toJson());
      library.importAll([copy(other, after: 1000)], const []);
      expect(now(), {
        'watchedOn': '2026-06-30',
        'episodes': {'1x1': true, '1x2': true, '2x1': true},
      });
    });

    test('takes the place of what is there when asked to', () {
      library.setWatch(_dark.key, some);
      library.importAll(
        [
          copy(const Watch(episodes: {'3x1': true}), after: -1),
        ],
        const [],
        replace: true,
      );
      expect(now(), {
        'episodes': {'3x1': true},
      });
      library.importAll([copy(const Watch())], const [], replace: true);
      expect(now(), isEmpty);
    });
  });

  group('what a database said', () {
    test('counts for 150 days', () {
      final title = _title(1, 'Dune', checked: '2026-01-01');
      expect(title.isStale(DateTime(2026, 5, 31)), isFalse);
      expect(title.isStale(DateTime(2026, 6, 2)), isTrue);
      expect(_title(1, 'Dune').isStale(DateTime(2026)), isTrue);
      expect(_title(1, 'Dune', manual: true).isStale(DateTime(2099)), isFalse);
      expect(song(1).isStale(DateTime(2099)), isFalse);
    });

    test('is asked again then, even when saving looks nothing up', () async {
      final db = MeloraDatabase.memory(), records = RecordStore(db), library = Library(records);
      final settings = SettingsStore(db, records)..update((s) => s.copyWith(enrichOnSave: false));
      final asked = <Uri>[];
      final catalog = Catalog(
        ApiClient(
          db,
          client: MockClient((request) async {
            asked.add(request.url);
            return switch (request.url.path) {
              '/lookup/shows' => http.Response('{"id": 17861}', 200),
              '/shows/17861' => http.Response(
                jsonEncode({
                  'id': 17861,
                  'name': 'Dark',
                  'premiered': '2017-12-01',
                  'externals': {'imdb': 'tt5753856'},
                }),
                200,
              ),
              _ => http.Response('{}', 200),
            };
          }),
        ),
      );
      final today = dayOf(DateTime.now());
      final old = _title(5753856, 'Dark', type: ItemType.show, checked: '2020-01-01');
      final fresh = _title(2, 'Pi', checked: today);
      final keys = library.saveAll([old, fresh, song(1)]);
      library
        ..rate(old.key, 5)
        ..setWatch(old.key, const Watch(wanted: true, episodes: {'1x1': true}))
        ..enrich(old.key, old);
      expect(library.item(old.key)!.enriched, isFalse, reason: 'that was long ago');

      Enricher(library, catalog, settings).add(keys);
      for (var i = 0; i < 300 && !library.item(old.key)!.enriched; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      final item = library.item(old.key)!, title = item.entity as ScreenTitle;
      expect((item.enriched, title.checked, title.year, title.numbers[TitleDb.tvmaze]), (true, today, 2017, 17861));
      expect((item.rating, item.watch.wanted, item.watch.episodes['1x1']), (5, true, true));
      expect(asked.where((url) => url.host == 'musicbrainz.org'), isEmpty);
      expect('$asked', isNot(contains('tt0000002')), reason: 'nobody asked for the others');
      catalog.close();
      db.close();
    });
  });
}

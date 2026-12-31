import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';
import 'package:melora/ui/actions.dart';
import 'package:melora/ui/pages/library_page.dart';
import 'package:melora/ui/shell/catalog_search.dart';
import 'package:melora/ui/shell/shell_controller.dart';
import 'package:melora/ui/widgets/cover.dart';
import 'package:melora/ui/widgets/items.dart';
import 'package:melora/ui/widgets/watch.dart';

import 'support/shots.dart';

ScreenTitle _title(int n, String name, {ItemType type = ItemType.movie}) =>
    ScreenTitle(type: type, mbid: TitleDb.imdb.idFor(n), title: name, date: '2017-12-01');
final _dune = _title(1, 'Dune'), _pi = _title(2, 'Pi');
final _dark = _title(3, 'Dark', type: ItemType.show);
const _song = Song(mbid: '6b9d8b4e-0000-4000-8000-000000000001', title: 'Teardrop', credit: 'Massive Attack');

http.Response _json(Object? body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  setUpAll(Stage.load);

  test('the library narrows down to a mark', () {
    final db = MeloraDatabase.memory();
    addTearDown(db.close);
    final library = Library(RecordStore(db))..saveAll([_song, _dune, _pi, _dark]);
    library
      ..setWatch(_dune.key, WatchMark.watched.flip(const Watch()))
      ..setWatch(_dark.key, WatchMark.wanted.flip(const Watch()));
    List<String> shown(LibraryFilter filter) => [
      for (final item in arrange(library, filter, LibrarySort.title)) item.title,
    ];
    const wanted = LibraryFilter(watch: WatchMark.wanted);
    expect(shown(const LibraryFilter()), hasLength(4));
    expect(shown(wanted), ['Dark']);
    expect(shown(const LibraryFilter(type: ItemType.movie, watch: WatchMark.watched)), ['Dune']);
    expect(wanted.isActive, isTrue);
    expect(wanted.copyWith(text: 'x').watch, WatchMark.wanted);
    expect(wanted.cleared().isActive, isFalse);
    // A second press takes the mark away.
    expect(WatchMark.wanted.flip(library.item(_dark.key)!.watch).isEmpty, isTrue);
  });

  test('a search asks for movies and shows too, and further pages come from the same database', () async {
    final db = MeloraDatabase.memory();
    addTearDown(db.close);
    final asked = <Uri>[];
    final catalog = Catalog(
      ApiClient(
        db,
        client: MockClient((request) async {
          asked.add(request.url);
          final offset = int.parse(request.url.queryParameters['gsroffset'] ?? '0');
          return switch (request.url.host) {
            'api.tvmaze.com' => _json([
              {
                'score': 1,
                'show': {'id': 17861, 'name': 'Dark', 'premiered': '2017-12-01'},
              },
            ]),
            'en.wikipedia.org' => _json({
              if (offset == 0) 'continue': {'gsroffset': 20},
              'query': {
                'pages': [
                  {
                    'index': 1,
                    'title': 'Dark City (${1998 + offset} film)',
                    'pageprops': {'wikibase_item': 'Q${100 + offset}'},
                  },
                ],
              },
            }),
            _ => _json({'recordings': [], 'artists': [], 'release-groups': [], 'count': 0}),
          };
        }),
        retryDelay: const Duration(milliseconds: 1),
      ),
    );
    addTearDown(catalog.close);
    final search = CatalogSearch(catalog, SettingsStore(db, RecordStore(db)));
    addTearDown(search.dispose);
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 400 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue);
    }

    search.submit('dark');
    // Music goes at one request a second, and these don't wait for it.
    await until(() => search[ItemType.show].items.isNotEmpty && search[ItemType.movie].items.isNotEmpty);
    expect(search[ItemType.artist].items, isEmpty);
    expect(search[ItemType.show].items.single.fullName, 'Dark (2017)');
    expect(search[ItemType.movie].items.single.title, 'Dark City');

    unawaited(search.loadMore(ItemType.movie));
    await until(() => search[ItemType.movie].items.length == 2);
    expect(search[ItemType.movie].next, isNull);
    expect(asked.where((url) => url.host == 'api.tvmaze.com'), hasLength(1));
  });

  testWidgets('marks are set from the menu and narrow the library page', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final semantics = tester.ensureSemantics();
    final stage = await Stage.open(
      tester,
      size: const Size(393, 852),
      platform: TargetPlatform.android,
      client: MockClient((_) async => http.Response('{}', 404)),
      coverClient: MockClient((_) async => http.Response('', 404)),
    );
    final library = stage.app.library..saveAll([_song, _dune, _pi, _dark]);
    Watch watch(ScreenTitle title) => library.item(title.key)!.watch;
    Finder card(String title) => find.descendant(of: find.byType(EntityCard), matching: find.text(title));

    stage.shell.openLibrary(const LibraryFilter());
    await stage.wait();
    // Among square covers a poster keeps its shape, and the grid its rows.
    Size cover(String title) => tester.getSize(
      find
          .descendant(
            of: find.ancestor(of: card(title), matching: find.byType(EntityCard)),
            matching: find.byWidgetPredicate((w) => w is CustomPaint && w.size == Size.infinite),
          )
          .first,
    );
    expect(cover('Teardrop').aspectRatio, closeTo(1, 0.01));
    expect(cover('Dune').aspectRatio, closeTo(Cover.ratioOf(ItemType.movie), 0.01));
    expect(cover('Dune').height, closeTo(cover('Teardrop').height, 1));

    for (final before in [false, true, false]) {
      unawaited(stage.context.showItemMenu(_dune));
      await stage.wait();
      final entry = find.text('Want to watch').last;
      expect(tester.getSemantics(entry), isSemantics(hasCheckedState: true, isChecked: before, hasTapAction: true));
      await tester.tap(entry);
      await stage.wait();
      expect(watch(_dune).wanted, !before);
    }

    // Its kind is off the screen until it is chosen.
    await tester.ensureVisible(find.text('Movies'));
    await tester.tap(find.text('Movies'));
    await stage.wait();
    expect(card('Dune'), findsOne);
    expect(card('Pi'), findsOne);
    expect(card('Teardrop'), findsNothing);
    expect(cover('Dune').width, greaterThan(cover('Dune').height * 0.6));
    await tester.tap(find.text('Want to watch').first);
    await stage.wait();
    expect(card('Dune'), findsOne);
    expect(card('Pi'), findsNothing);

    // Songs have no marks, so the mark is let go.
    await tester.ensureVisible(find.text('Songs'));
    await tester.tap(find.text('Songs'));
    await stage.wait();
    expect(card('Teardrop'), findsOne);
    expect(stage.shell.filter.value.watch, isNull);

    // Chosen from elsewhere, it is brought into view.
    stage.shell.openLibrary(const LibraryFilter(type: ItemType.show));
    await stage.wait();
    expect(tester.getRect(find.text('TV shows')).right, lessThan(393));
    expect(card('Dark'), findsOne);

    semantics.dispose();
    await stage.close();
    debugDefaultTargetPlatformOverride = null;
  });
}

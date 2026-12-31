import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/core/format.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';

import 'support/shots.dart';

/// Answers by the end of the address, and "not found" to everything else.
MockClient _databases(Map<String, Object? Function(Uri uri)> answers) => MockClient((request) async {
  final address = '${request.url.host}${request.url.path}';
  for (final MapEntry(key: place, value: answer) in answers.entries) {
    if (!address.endsWith(place)) continue;
    final found = answer(request.url);
    if (found is int) return http.Response('', found);
    return http.Response(jsonEncode(found), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  }
  return http.Response('', 404);
});

/// What TVmaze says about a show with these episodes, each as (season, number, day).
Map<String, Object?> _tvmaze(List<(int, int, String)> episodes) => {
  'id': 169,
  'name': 'Lights Out',
  'url': 'https://www.tvmaze.com/shows/169/lights-out',
  'averageRuntime': 47,
  'premiered': '2008-01-20',
  'genres': ['Drama', 'Crime'],
  'network': {
    'name': 'AMC',
    'country': {'name': 'United States'},
  },
  'externals': {'imdb': 'tt0903747'},
  'summary': '<p>A teacher runs out of chalk.</p>',
  '_embedded': {
    'episodes': [
      for (final (season, number, day) in episodes)
        {'season': season, 'number': number, 'name': 'Part $season.$number', 'airdate': day, 'runtime': 47},
    ],
    'cast': [
      {
        'person': {'name': 'Ana Lee'},
        'character': {'name': 'The Teacher'},
      },
    ],
  },
};

final _today = dayOf(DateTime.now());
final _show = ScreenTitle(type: ItemType.show, mbid: TitleDb.tvmaze.idFor(169), title: 'Lights Out');

void main() {
  setUpAll(Stage.load);

  Future<Stage> open(WidgetTester tester, ScreenTitle title, http.Client client, {String? tmdbKey}) async {
    final stage = await Stage.open(
      tester,
      size: const Size(1360, 2400),
      client: client,
      coverClient: MockClient((_) async => http.Response('', 404)),
    );
    if (tmdbKey != null) stage.app.api.setKey('tmdb', tmdbKey);
    await stage.wait(200);
    stage.shell.openEntity(title);
    await stage.wait(800);
    return stage;
  }

  Watch watchOf(Stage stage) => stage.app.library.items.single.watch;

  Future<void> press(Stage stage, Finder what) async {
    await stage.tester.tap(what);
    await stage.wait(200);
  }

  testWidgets('a movie shows what Wikipedia knows when there is no key', (tester) async {
    Map<String, Object?> claim(Object value) => {
      'mainsnak': {
        'datavalue': {'value': value},
      },
    };
    final stage = await open(
      tester,
      ScreenTitle(type: ItemType.movie, mbid: TitleDb.wikidata.idFor(25188), title: 'Inception'),
      _databases({
        'www.wikidata.org/w/api.php': (uri) => {
          'entities': uri.queryParameters['props'] == 'labels'
              ? {
                  for (final (id, name) in const [
                    ('Q1', 'Christopher Nolan'),
                    ('Q2', 'Elliot Page'),
                    ('Q3', 'heist film'),
                  ])
                    id: {
                      'labels': {
                        'en': {'value': name},
                      },
                    },
                }
              : {
                  'Q25188': {
                    'labels': {
                      'en': {'value': 'Inception'},
                    },
                    'claims': {
                      'P57': [
                        claim({'id': 'Q1'}),
                      ],
                      'P161': [
                        claim({'id': 'Q2'}),
                      ],
                      'P136': [
                        claim({'id': 'Q3'}),
                      ],
                      'P577': [
                        claim({'time': '+2010-07-08T00:00:00Z', 'precision': 11}),
                      ],
                      'P2047': [
                        claim({'amount': '+148'}),
                      ],
                      'P345': [claim('tt1375666')],
                    },
                    'sitelinks': {
                      'enwiki': {'site': 'enwiki', 'title': 'Inception'},
                    },
                  },
                },
        },
        'en.wikipedia.org/w/api.php': (_) => {
          'query': {
            'pages': [
              {'extract': 'Inception is a 2010 film.', 'fullurl': 'https://en.wikipedia.org/wiki/Inception'},
            ],
          },
        },
      }),
    );
    expect(find.text('Movie'), findsOneWidget);
    expect(find.text('2010  ·  2 hr 28 min  ·  heist'), findsOneWidget);
    expect(find.text('Christopher Nolan'), findsWidgets);
    expect(find.text('Elliot Page'), findsOneWidget);
    expect(find.text('Inception is a 2010 film.'), findsOneWidget);
    expect(find.text('From Wikipedia'), findsOneWidget);
    expect(find.text('8 Jul 2010'), findsOneWidget);
    expect(find.text('MusicBrainz'), findsNothing);
    // Looking at a page changes nothing.
    expect(stage.app.library.items, isEmpty);
    await stage.close();
  });

  testWidgets('marking a movie saves it', (tester) async {
    final semantics = tester.ensureSemantics();
    final stage = await open(
      tester,
      const ScreenTitle(
        type: ItemType.movie,
        mbid: '7b7d9e0e-3a57-4b5c-9a43-0c8f8f3c2d11',
        title: 'Home video',
        manual: true,
      ),
      _databases(const {}),
    );
    final wanted = find.bySemanticsLabel('Want to watch'), watched = find.bySemanticsLabel(RegExp('^Watched'));
    expect(tester.getSemantics(wanted), isSemantics(hasCheckedState: true, isChecked: false, hasTapAction: true));
    await press(stage, wanted);
    expect(stage.app.library.items.single.title, 'Home video');
    expect(watchOf(stage).wanted, isTrue);
    expect(tester.getSemantics(wanted), isSemantics(hasCheckedState: true, isChecked: true));

    await press(stage, watched);
    expect((watchOf(stage).on, watchOf(stage).wanted), (_today, false));
    expect(tester.getSemantics(watched), isSemantics(label: 'Watched, ${formatDate(_today)}', isChecked: true));
    await press(stage, watched);
    expect(watchOf(stage).on, isNull);
    semantics.dispose();
    await stage.close();
  });

  testWidgets('ticking the last episode that is out marks the show', (tester) async {
    final semantics = tester.ensureSemantics();
    final stage = await open(
      tester,
      _show,
      _databases({
        'api.tvmaze.com/shows/169': (_) => _tvmaze(const [
          (1, 1, '2008-01-20'),
          (1, 2, '2008-01-27'),
          (2, 1, '2009-03-08'),
          (2, 2, '2009-03-15'),
          (2, 3, '2999-01-01'),
        ]),
      }),
    );
    expect(find.text('2008  ·  47 min an episode  ·  drama, crime'), findsOneWidget);
    expect(find.text('A teacher runs out of chalk.'), findsOneWidget);
    expect(find.text('The Teacher'), findsOneWidget);
    expect(find.text('0 of 4 watched'), findsOneWidget);

    final first = find.bySemanticsLabel('Episode 1, Part 1.1, 20 Jan 2008, 47 min');
    expect(tester.getSemantics(first), isSemantics(hasCheckedState: true, isChecked: false, hasTapAction: true));
    await press(stage, first);
    expect(tester.getSemantics(first), isSemantics(isChecked: true));
    expect(find.text('1 of 4 watched'), findsOneWidget);
    expect(watchOf(stage).episodes, {'1x1': true});

    await press(stage, find.text('Mark season watched'));
    expect(watchOf(stage).episodes, {'1x1': true, '1x2': true});
    await press(stage, find.text('Unmark season'));
    expect(find.text('0 of 4 watched'), findsOneWidget);
    await press(stage, find.text('Undo'));
    expect(find.text('2 of 4 watched'), findsOneWidget);

    await press(stage, find.text('Season 1'));
    await press(stage, find.text('Season 2'));
    final upcoming = find.bySemanticsLabel('Episode 3, Part 2.3, Airs 1 Jan 2999, 47 min');
    expect(tester.getSemantics(upcoming), isSemantics(isChecked: false, isEnabled: false, hasTapAction: false));
    await press(stage, upcoming);
    expect(watchOf(stage).episodes, hasLength(2));

    await press(stage, find.text('Part 2.1'));
    expect(watchOf(stage).on, isNull);
    await press(stage, find.text('Part 2.2'));
    expect(watchOf(stage).on, _today);
    expect(find.text('4 of 4 watched'), findsOneWidget);

    // One that wasn't seen after all leaves the others as they are.
    await press(stage, find.text('Part 2.1'));
    expect(watchOf(stage).on, _today);
    expect(find.text('3 of 4 watched'), findsOneWidget);
    semantics.dispose();
    await stage.close();
  });

  testWidgets('a show opens at the first episode that is left, however long the season', (tester) async {
    final stage = await open(
      tester,
      _show,
      _databases({
        'api.tvmaze.com/shows/169': (_) =>
            _tvmaze([(1, 1, '2008-01-20'), for (var i = 1; i <= 600; i++) (2, i, '2009-03-08')]),
      }),
    );
    final library = stage.app.library;
    library.setWatch(
      library.save(_show).key,
      const Watch().tick(['1x1', for (var i = 1; i < 300; i++) '2x$i'], seen: true),
    );
    stage.shell
      ..back()
      ..openEntity(_show);
    await stage.wait(800);
    expect(find.text('Part 2.300').hitTestable(), findsOneWidget);
    expect(find.textContaining('Part 2.').evaluate().length, lessThan(40));
    await stage.close();
  });

  testWidgets('seasons that need a request each are asked for when opened', (tester) async {
    var isDown = true;
    final asked = <String>[];
    final stage = await open(
      tester,
      ScreenTitle(type: ItemType.show, mbid: TitleDb.tmdb.idFor(1396), title: 'Lights Out'),
      _databases({
        '/3/tv/1396': (_) => {
          'id': 1396,
          'name': 'Lights Out',
          'first_air_date': '2008-01-20',
          'seasons': [
            {'season_number': 0, 'name': 'Specials', 'episode_count': 1, 'air_date': '2009-02-17'},
            {'season_number': 1, 'name': 'Season 1', 'episode_count': 1, 'air_date': '2008-01-20'},
            {'season_number': 2, 'name': 'Season 2', 'episode_count': 1, 'air_date': '2009-03-08'},
            {'season_number': 3, 'name': 'Season 3', 'episode_count': 0, 'air_date': null},
          ],
        },
        for (final season in [0, 1, 2])
          '/3/tv/1396/season/$season': (_) {
            asked.add('$season');
            if (isDown) return 401;
            return {
              'episodes': [
                {'episode_number': 1, 'name': 'Part $season.1', 'air_date': '2008-01-20'},
              ],
            };
          },
      }),
      tmdbKey: 'test',
    );
    expect(find.text('0 of 2 watched'), findsOneWidget);
    expect(find.textContaining('TMDB didn’t accept your key'), findsOneWidget);
    isDown = false;
    await press(stage, find.text('Try again'));
    expect(asked, ['1', '1']);

    await press(stage, find.text('Part 1.1'));
    expect((watchOf(stage).on, find.text('1 of 2 watched').evaluate().length), (null, 1));
    await press(stage, find.text('Season 1'));
    await press(stage, find.text('Specials'));
    await press(stage, find.text('Part 0.1'));
    // They don't count.
    expect((watchOf(stage).on, find.text('1 of 2 watched').evaluate().length), (null, 1));
    await press(stage, find.text('Specials'));
    await press(stage, find.text('Season 2'));
    await press(stage, find.text('Part 2.1'));
    expect(watchOf(stage).on, _today);

    // With nothing left it opens the last season that has episodes.
    stage.shell
      ..back()
      ..openEntity(stage.app.library.items.single.entity);
    await stage.wait(800);
    expect(find.text('Part 2.1'), findsOneWidget);
    await stage.close();
  });
}

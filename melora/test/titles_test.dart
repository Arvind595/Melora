import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/catalog/title_sources.dart';
import 'package:melora/catalog/titles.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';

const _tmdb = 'api.themoviedb.org', _tmdbToo = 'api.tmdb.org', _omdb = 'www.omdbapi.com';
const _maze = 'api.tvmaze.com', _wiki = 'en.wikipedia.org', _data = 'www.wikidata.org';

/// Made up, in the two shapes TMDB has.
const _key = '0123456789abcdef0123456789abcdef', _token = 'eyJhbGciOiJIUzI1NiJ9.0123456789abcdef.0123456789abcdef';

/// Says what a database answers: JSON, or the number of an error. Null is when
/// it can't be reached.
typedef _Answers = Object? Function(Map<String, String> asked, String path);

// ------------------------------------------------- answers, as they really look

Map<String, Object?> _tmdbPage(List<Object?> rows, {int pages = 1}) => {
  'page': 1,
  'results': rows,
  'total_pages': pages,
  'total_results': rows.length,
};
const _tmdbDune = {
  'adult': false,
  'genre_ids': [878, 12],
  'id': 438631,
  'original_language': 'en',
  'original_title': 'Dune',
  'overview': 'Paul Atreides must travel to the most dangerous planet.',
  'poster_path': '/d5NXSklXo0qyIYkgV94XAgMIckC.jpg',
  'release_date': '2021-09-15',
  'title': 'Dune',
  'vote_average': 7.8,
};
const _tmdbDark = {
  'id': 70523,
  'name': 'Dark',
  'original_name': 'Dark',
  'first_air_date': '2017-12-01',
  'origin_country': ['DE'],
  'poster_path': null,
};
const _tmdbNothing = {'movie_results': <Object>[], 'tv_results': <Object>[], 'tv_episode_results': <Object>[]};

const _omdbNothing = {'Response': 'False', 'Error': 'Movie not found!'};
const _omdbDune = {
  'Search': [
    {'Title': 'Dune', 'Year': '2021', 'imdbID': 'tt1160419', 'Type': 'movie', 'Poster': 'N/A'},
  ],
  'totalResults': '1',
  'Response': 'True',
};

Map<String, Object?> _mazeShow(int id, String name, String? premiered, {String? imdb}) => {
  'id': id,
  'url': 'https://www.tvmaze.com/shows/$id/x',
  'name': name,
  'language': 'English',
  'genres': ['Drama', 'Science-Fiction'],
  'status': 'Ended',
  'runtime': 60,
  'averageRuntime': 56,
  'premiered': premiered,
  'rating': {'average': 8.2},
  'network': null,
  'webChannel': {'id': 1, 'name': 'Netflix', 'country': null},
  'externals': {'tvrage': null, 'thetvdb': 334824, 'imdb': imdb},
  'image': {'medium': 'https://static.tvmaze.com/m.jpg', 'original': 'https://static.tvmaze.com/o.jpg'},
  'summary': '<p><b>Dark</b> is set in a German town &amp; its past.</p>',
};
List<Object?> _mazeRows(List<Map<String, Object?>> shows) => [
  for (final show in shows) {'score': 1.1, 'show': show},
];

Map<String, Object?> _wikiPage(String title, String item, {String? about, String? extract, String? picture}) => {
  'title': title,
  'description': ?about,
  'extract': ?extract,
  'pageprops': {'wikibase_item': item},
  if (picture != null) 'thumbnail': {'source': picture, 'width': 260, 'height': 384},
};
Map<String, Object?> _wikiPages(List<Map<String, Object?>> pages, {int? next}) => {
  if (next != null) 'continue': {'gsroffset': next, 'continue': 'gsroffset||'},
  'query': {
    // They come in any order.
    'pages': [
      for (final (i, page) in pages.indexed) {...page, 'index': i + 1},
    ].reversed.toList(),
  },
};

/// Something on Wikidata. Numbers of other things have a "Q" in front, and days
/// how much of them is known behind a "/".
Map<String, Object?> _entity(String label, Map<String, List<Object>> claims, {Map<String, String> sites = const {}}) =>
    {
      'labels': {
        'en': {'language': 'en', 'value': label},
      },
      'sitelinks': {
        for (final MapEntry(:key, :value) in sites.entries) key: {'site': key, 'title': value},
      },
      'claims': {
        for (final MapEntry(:key, :value) in claims.entries)
          key: [
            for (final one in value)
              {
                'mainsnak': {
                  'snaktype': 'value',
                  'datavalue': {
                    'value': switch (one) {
                      int() => {'amount': '+$one', 'unit': 'http://www.wikidata.org/entity/Q7727'},
                      final String text when RegExp(r'^\d{4}-\d\d-\d\d/').hasMatch(text) => {
                        'time': '+${text.split('/').first}T00:00:00Z',
                        'precision': int.parse(text.split('/').last),
                      },
                      final String text when RegExp(r'^Q\d+$').hasMatch(text) => {'entity-type': 'item', 'id': text},
                      _ => one,
                    },
                  },
                },
                'rank': 'normal',
              },
          ],
      },
    };

/// Wikidata with what is in [entities], and [names] for all that those mention.
_Answers _wikidata(Map<String, Map<String, Object?>> entities, {Map<String, String> names = const {}}) =>
    (asked, _) => switch (asked) {
      {'action': 'query', 'srsearch': final search} => {
        'query': {
          'search': [
            for (final MapEntry(key: id, value: entity) in entities.entries)
              if (RegExp(r'P\d+=([^|]+)').allMatches(search).any((m) => jsonEncode(entity).contains('"${m[1]}"')))
                {'ns': 0, 'title': id},
          ],
        },
      },
      {'props': 'labels', 'ids': final ids} => {
        'entities': {
          for (final id in ids.split('|'))
            id: {
              'labels': {
                'en': {'language': 'en', 'value': names[id] ?? 'Name of $id'},
              },
            },
        },
      },
      _ => {
        'entities': {asked['ids']: entities[asked['ids']] ?? const <String, Object?>{}},
      },
    };

// -----------------------------------------------------------------------------

void main() {
  late MeloraDatabase db;
  late ApiClient api;
  late Catalog catalog;
  final asked = <http.Request>[];
  setUp(() {
    db = MeloraDatabase.memory();
    api = ApiClient(db);
    catalog = Catalog(api);
    asked.clear();
  });
  tearDown(() {
    catalog.close();
    db.close();
  });

  /// Whoever isn't in [answers] can't be reached.
  TitleCatalog open(Map<String, _Answers> answers, {String? tmdb, String? omdb}) {
    api = ApiClient(
      db,
      retryDelay: const Duration(milliseconds: 1),
      client: MockClient((request) async {
        asked.add(request);
        return switch (answers[request.url.host]?.call(request.url.queryParameters, request.url.path)) {
          null => throw const SocketException('down'),
          final int status => http.Response('{}', status),
          final answer => http.Response.bytes(utf8.encode(jsonEncode(answer)), 200),
        };
      }),
    );
    catalog = Catalog(api);
    if (tmdb != null) api.setKey('tmdb', tmdb);
    if (omdb != null) api.setKey('omdb', omdb);
    return catalog.titles;
  }

  /// The hosts that were asked since the last time.
  List<String> hosts() {
    final all = [for (final request in asked) request.url.host];
    asked.clear();
    return all;
  }

  List<String> names(SearchPage<ScreenTitle> page) => [for (final one in page.items) one.fullName];
  ScreenTitle numbered(ItemType type, TitleDb db, int number) =>
      ScreenTitle(type: type, mbid: db.idFor(number), title: '');
  Matcher fails(String message) =>
      throwsA(isA<CatalogException>().having((e) => e.message, 'message', startsWith(message)));

  test('a year behind a title comes off', () {
    expect(splitYear('Dune 2021'), (name: 'Dune', year: 2021));
    expect(splitYear(' Dune (2021) '), (name: 'Dune', year: 2021));
    expect(splitYear('1917 (2019)'), (name: '1917', year: 2019));
    expect(splitYear('Blade Runner 2049'), (name: 'Blade Runner', year: 2049));
    expect(splitYear('Blade Runner 2049', inBrackets: true), isNull);
    expect(splitYear('Dune (2021)', inBrackets: true)?.name, 'Dune');
    for (final name in ['1917', 'Apollo 13', '(2021)', '2001: A Space Odyssey', 'Area 5150', 'The 100', '']) {
      expect(splitYear(name), isNull, reason: name);
    }
  });

  group('a search', () {
    test('goes on when a database fails, and when it has nothing', () async {
      final titles = open(
        {
          _tmdb: (_, _) => 500,
          _omdb: (_, _) => _omdbNothing,
          _wiki: (_, _) => _wikiPages([
            _wikiPage(
              'Dune (2021 film)',
              'Q60834962',
              about: '2021 film by Denis Villeneuve',
              picture: 'https://w/d.jpg',
            ),
          ]),
        },
        tmdb: _key,
        omdb: 'abcd1234',
      );
      final page = await titles.search(ItemType.movie, 'dune');
      final dune = page.items.single;
      expect(hosts(), [_tmdb, _omdb, _wiki]);
      expect(
        (page.query.source, dune.title, dune.year, dune.credit, dune.imageUrl, dune.key),
        (
          'Wikipedia',
          'Dune',
          2021,
          'Denis Villeneuve',
          'https://w/d.jpg',
          'movie:00000000-0004-8000-8000-000060834962',
        ),
      );
    });

    test('shows the first problem when nobody answers', () async {
      final titles = open({_tmdb: (_, _) => 401, _wiki: (_, _) => 500}, tmdb: _key, omdb: 'abcd1234');
      await expectLater(titles.search(ItemType.movie, 'dune'), fails('TMDB didn’t accept your key'));
      expect(hosts(), [_tmdb, _omdb, _wiki, _wiki], reason: 'only the last one is asked twice');
    });

    test('finds nothing only when those that want no key say so', () async {
      Object? wikipedia = _wikiPages(const []);
      final titles = open({_tmdb: (_, _) => 500, _maze: (_, _) => <Object>[], _wiki: (_, _) => wikipedia}, tmdb: _key);
      final page = await titles.search(ItemType.show, 'qwxzv');
      expect((page.items.length, page.total, page.nextOffset), (0, 0, null));
      api.clearCache();
      wikipedia = 500;
      await expectLater(titles.search(ItemType.show, 'qwxzv'), fails('Wikipedia had a problem'));
    });

    test('still asks Wikipedia after a moment without a connection', () async {
      final answers = <String, _Answers>{};
      final titles = open(answers);
      // TVmaze has nothing to go by here, which is not the same as an answer.
      final dark = numbered(ItemType.show, TitleDb.wikidata, 28443710);
      await expectLater(titles.details(dark), fails('Can’t reach Wikipedia'));
      answers[_wiki] = (_, _) => _wikiPages([_wikiPage('Dune (2021 film)', 'Q60834962')]);
      expect(names(await titles.search(ItemType.movie, 'dune')), ['Dune (2021)']);
    });

    test('leaves a database alone that can’t be reached while others can', () async {
      var isBack = false;
      final answers = <String, _Answers>{};
      final titles = open(answers);
      // Nobody can: that is the connection.
      await expectLater(titles.search(ItemType.show, 'dark'), fails('Can’t reach TVmaze'));
      expect(hosts(), [_maze, _wiki, _wiki]);
      answers
        ..[_maze] = ((_, _) => isBack ? _mazeRows([_mazeShow(17861, 'Dark', '2017-12-01')]) : null)
        ..[_wiki] = (_, _) => _wikiPages([_wikiPage('Dark (TV series)', 'Q28443710')]);
      await titles.search(ItemType.show, 'dark');
      expect(hosts(), [_maze, _wiki]);
      isBack = true;
      await titles.search(ItemType.show, 'dark matter');
      expect(hosts(), [_wiki], reason: 'it is left alone for a while');
    });

    test('goes on when all that comes back only sounds alike', () async {
      var knows = true;
      final titles = open({
        _maze: (asked, _) => _mazeRows([_mazeShow(49531, 'The Office: Blackmail', '2009-05-07')]),
        _wiki: (_, _) => _wikiPages([if (knows) _wikiPage('Office Office', 'Q7079129', about: 'Indian sitcom (2001)')]),
      });
      expect(names(await titles.search(ItemType.show, 'office office')), ['Office Office (2001)']);
      // When nobody has it, that is better than nothing.
      knows = false;
      expect(names(await titles.search(ItemType.show, 'the ofice blackmail')), ['The Office: Blackmail (2009)']);
    });

    test('goes on where it began, whatever has changed since', () async {
      var isDown = false;
      final titles = open({
        _tmdb: (_, _) => isDown ? 500 : _tmdbPage([_tmdbDune], pages: 3),
        _wiki: (_, _) => _wikiPages([_wikiPage('Dune (2021 film)', 'Q60834962')], next: 20),
      }, tmdb: _key);
      final first = await titles.search(ItemType.movie, 'dune');
      expect((first.query.source, first.nextOffset), ('TMDB', 20));
      final second = await titles.search(ItemType.movie, 'dune', offset: 20, query: first.query);
      expect(asked.last.url.queryParameters, allOf(containsPair('query', 'dune'), containsPair('page', '2')));
      expect(second.nextOffset, 40);
      asked.clear();
      isDown = true;
      await expectLater(
        titles.search(ItemType.movie, 'dune', offset: 40, query: second.query),
        fails('TMDB had a problem'),
      );
      expect(hosts().toSet(), {_tmdb});

      // The other way round: a key that came later doesn't mix two lists.
      api.setKey('tmdb', null);
      final other = await titles.search(ItemType.movie, 'dune');
      api.setKey('tmdb', _key);
      asked.clear();
      await titles.search(ItemType.movie, 'dune', offset: other.nextOffset!, query: other.query);
      expect(asked.single.url.queryParameters, containsPair('gsroffset', '20'));
    });
  });

  group('a year in a search', () {
    /// What each was asked for, as far as [fields] go.
    List<List<String?>> questions(List<String> fields) => [
      for (final request in asked) [for (final field in fields) request.url.queryParameters[field]],
    ];

    test('is asked for by itself when the whole text finds nothing', () async {
      final titles = open(
        {
          _tmdb: (asked, _) => _tmdbPage([if (asked['query'] == 'Dune') _tmdbDune], pages: 2),
          _omdb: (asked, _) => asked['s'] == 'Dune' ? _omdbDune : _omdbNothing,
        },
        tmdb: _key,
        omdb: 'abcd1234',
      );
      final page = await titles.search(ItemType.movie, 'Dune (2021)');
      expect(names(page), ['Dune (2021)']);
      expect(questions(['query', 'primary_release_year', 'page']), [
        ['Dune (2021)', null, '1'],
        ['Dune', '2021', '1'],
      ]);
      asked.clear();
      await titles.search(ItemType.movie, 'Dune (2021)', offset: page.nextOffset!, query: page.query);
      expect(questions(['query', 'primary_release_year', 'page']), [
        ['Dune', '2021', '2'],
      ]);

      asked.clear();
      api.setKey('tmdb', null);
      expect(names(await titles.search(ItemType.movie, 'Dune 2021')), ['Dune (2021)']);
      expect(questions(['s', 'y']), [
        ['Dune 2021', null],
        ['Dune', '2021'],
      ]);
    });

    test('has another name for shows, and TVmaze has none', () async {
      final titles = open({
        _maze: (asked, _) => _mazeRows([
          if (asked['q'] == 'the office') ...[
            _mazeShow(1292, 'The Office', '2001-07-09'),
            _mazeShow(526, 'The Office', '2005-03-24'),
            _mazeShow(85120, 'The Office: Superfan Episodes', null),
          ],
        ]),
        _tmdb: (asked, _) => _tmdbPage([if (asked['query'] == 'Dark') _tmdbDark]),
      }, tmdb: _key);
      final office = await titles.search(ItemType.show, 'the office 2005');
      expect((names(office).single, office.total), ('The Office (2005)', 1));
      asked.clear();
      expect(names(await titles.search(ItemType.show, 'Dark 2017')), ['Dark (2017)']);
      expect(questions(['q', 'query', 'first_air_date_year']), [
        ['Dark 2017', null, null],
        ['Dark', null, null],
        [null, 'Dark 2017', null],
        [null, 'Dark', '2017'],
      ]);
    });

    test('stays when it is part of the name', () async {
      final titles = open({
        _tmdb: (_, _) => _tmdbPage([
          {..._tmdbDune, 'id': 335984, 'title': 'Blade Runner 2049', 'release_date': '2017-10-04'},
        ]),
      }, tmdb: _key);
      final page = await titles.search(ItemType.movie, 'blade runner 2049');
      expect((names(page).single, asked.length, page.query.year), ('Blade Runner 2049 (2017)', 1, null));
    });
  });

  group('TMDB', () {
    test('has a second address for networks that block the first', () async {
      final titles = open({
        _tmdbToo: (_, _) => _tmdbPage([_tmdbDune]),
        _wiki: (_, _) => _wikiPages(const []),
      }, tmdb: _key);
      expect((await titles.search(ItemType.movie, 'dune')).query.source, 'TMDB');
      expect(hosts(), [_tmdb, _tmdbToo]);
      await titles.search(ItemType.movie, 'dune part two');
      expect(hosts().first, _tmdbToo, reason: 'it remembers which one worked');
    });

    test('takes both kinds of key', () async {
      final titles = open({
        _tmdb: (_, _) => _tmdbPage([_tmdbDune]),
      }, tmdb: _key);
      await titles.search(ItemType.movie, 'dune');
      expect(asked.last.url.queryParameters['api_key'], _key);
      expect(asked.last.headers.keys, isNot(contains('Authorization')));
      api
        ..setKey('tmdb', _token)
        ..clearCache();
      await titles.search(ItemType.movie, 'dune');
      expect(asked.last.headers['Authorization'], 'Bearer $_token');
      expect('${asked.last.url}', isNot(contains(_token)));
    });

    test('finds a title by the number of another database, and what kind it is', () async {
      final titles = open({
        _tmdb: (asked, path) => switch (path) {
          '/3/find/tt5753856' => {
            ..._tmdbNothing,
            'tv_results': [_tmdbDark],
          },
          '/3/tv/70523' => {
            ..._tmdbDark,
            'overview': 'A missing child sets four families on a hunt for answers.',
            'episode_run_time': <int>[],
            'genres': [
              {'id': 10765, 'name': 'Sci-Fi & Fantasy'},
              {'id': 18, 'name': 'Drama'},
              {'id': 10770, 'name': 'TV Movie'},
            ],
            'networks': [
              {'id': 213, 'name': 'Netflix'},
            ],
            'created_by': [
              {'name': 'Baran bo Odar'},
              {'name': 'Jantje Friese'},
            ],
            'seasons': [
              {'id': 1, 'name': 'Specials', 'season_number': 0, 'episode_count': 2, 'air_date': null},
              {'id': 2, 'name': 'Season 1', 'season_number': 1, 'episode_count': 10, 'air_date': '2017-12-01'},
            ],
            'status': 'Ended',
            'vote_average': 8.42,
            'homepage': '',
            'aggregate_credits': {
              'cast': [
                {
                  'name': 'Louis Hofmann',
                  'roles': [
                    {'character': 'Jonas Kahnwald', 'episode_count': 26},
                  ],
                },
              ],
            },
            'external_ids': {'imdb_id': 'tt5753856', 'tvdb_id': 334824, 'wikidata_id': 'Q28443710'},
          },
          '/3/tv/70523/season/1' => {
            'episodes': [
              {'episode_number': 1, 'season_number': 1, 'name': 'Secrets', 'air_date': '2017-12-01', 'runtime': 51},
              {'episode_number': 2, 'season_number': 1, 'name': '', 'air_date': '', 'runtime': null},
            ],
          },
          _ => 404,
        },
      }, tmdb: _key);
      final found = await titles.details(numbered(ItemType.movie, TitleDb.imdb, 5753856));
      final title = found.title;
      expect(
        (title.key, title.fullName, title.credit),
        ('tv:${TitleDb.imdb.idFor(5753856)}', 'Dark (2017)', 'Netflix'),
      );
      expect(title.genres, ['science fiction', 'fantasy', 'drama']);
      expect(title.numbers, {TitleDb.imdb: 5753856, TitleDb.tmdb: 70523, TitleDb.wikidata: 28443710});
      expect(found.cast.single, (name: 'Louis Hofmann', role: 'Jonas Kahnwald'));
      expect(found.facts, contains(('Created by', 'Baran bo Odar, Jantje Friese')));
      expect(found.facts, contains(('Score', '8.4 of 10 on TMDB')));
      expect([for (final s in found.seasons) (s.label, s.count)], [('Specials', 2), ('Season 1', 10)]);
      final [first, second] = await found.seasons.last.load();
      expect((first.id, first.title, first.minutes), ('1x1', 'Secrets', 51));
      expect((second.title, second.date), ('Episode 2', null));
    });
  });

  group('a key', () {
    test('that is refused leaves the old one in place', () async {
      int? status = 200;
      final titles = open({_tmdb: (_, _) => status, _tmdbToo: (_, _) => status});
      final source = titles.withKeys.first;
      expect((source.name, source.isReady), ('TMDB', false));
      expect(await source.setKey(' $_key\n'), isTrue);
      expect(source.key, _key);
      status = 401;
      await expectLater(source.setKey('nonsense'), fails('TMDB didn’t accept your key'));
      expect(source.key, _key);
      // Without a connection nobody can tell, so it is kept and tried later.
      status = null;
      expect(await source.setKey(_token), isFalse);
      expect(source.key, _token);
      source.forgetKey();
      expect(source.isReady, isFalse);
    });

    test('stays on this device', () async {
      final records = RecordStore(db), library = Library(records), settings = SettingsStore(db, records);
      final titles = open(
        {
          _tmdb: (_, path) => path.endsWith('dune') ? 404 : _tmdbPage([_tmdbDune]),
          _omdb: (_, _) => _omdbDune,
        },
        tmdb: _key,
        omdb: 'abcd1234',
      );
      library.saveAll((await titles.search(ItemType.movie, 'dune')).items);
      await titles.withKeys.last.search(ItemType.movie, 'dune', 0, (
        cancel: null,
        priority: 0,
        retries: 0,
        language: 'en',
      ));
      expect(api.cachedCount, 2);
      final cache = db.raw.select('SELECT key, value FROM cache').rows;
      for (final (where, what) in [
        ('cache', '$cache'),
        ('backup', Backup.ofLibrary(library, settings: settings.value)),
        ('records', jsonEncode(records.snapshot().values.map((r) => r.toJson()).toList())),
      ]) {
        expect(what, contains('Dune'), reason: where);
        expect(what, isNot(anyOf(contains(_key), contains('abcd1234'))), reason: where);
      }
    });
  });

  group('OMDb', () {
    const answer = {
      'Title': 'Dune',
      'Year': '1984',
      'Rated': 'PG-13',
      'Released': '14 Dec 1984',
      'Runtime': '137 min',
      'Genre': 'Action, Adventure, Sci-Fi',
      'Director': 'David Lynch',
      'Writer': 'Frank Herbert, David Lynch',
      'Actors': 'Kyle MacLachlan, Virginia Madsen',
      'Plot': 'A Duke’s son leads desert warriors.',
      'Language': 'English',
      'Country': 'United States, Mexico',
      'Awards': 'N/A',
      'Poster': 'N/A',
      'Ratings': [
        {'Source': 'Internet Movie Database', 'Value': '6.3/10'},
      ],
      'imdbID': 'tt0087182',
      'Type': 'movie',
      'Website': 'N/A',
      'Response': 'True',
    };

    test('says "N/A" for what it doesn’t know', () async {
      Object? now = answer;
      final titles = open({_omdb: (_, _) => now, _data: _wikidata(const {}), _maze: (_, _) => 404}, omdb: 'abcd1234');
      final found = await titles.details(numbered(ItemType.movie, TitleDb.imdb, 87182));
      final title = found.title;
      expect(asked.first.url.queryParameters['i'], 'tt0087182');
      expect((title.date, title.minutes, title.credit, title.imageUrl), ('1984-12-14', 137, 'David Lynch', null));
      expect(title.genres, ['action', 'adventure', 'science fiction']);
      expect(found.facts, [
        ('IMDb', '6.3/10'),
        ('Written by', 'Frank Herbert, David Lynch'),
        ('Country', 'United States, Mexico'),
        ('Language', 'English'),
      ]);
      expect(found.web, isEmpty);

      api.clearCache();
      now = {
        for (final field in answer.keys) field: 'N/A',
        'Title': 'X',
        'Year': '2008–',
        'Type': 'movie',
        'imdbID': 'tt0087182',
        'Ratings': <Object>[],
        'Response': 'True',
      };
      final bare = await titles.details(numbered(ItemType.movie, TitleDb.imdb, 87182));
      expect((bare.title.fullName, bare.title.credit, bare.title.minutes), ('X (2008)', '', null));
      expect((bare.about, bare.cast.length, bare.facts.length, bare.title.genres.length), ('', 0, 0, 0));

      // An answer like any other, and the next one is asked. TVmaze is too, since
      // IMDb has the same numbers for shows.
      api.clearCache();
      asked.clear();
      now = _omdbNothing;
      await expectLater(titles.details(numbered(ItemType.movie, TitleDb.imdb, 87182)), throwsA(TitleCatalog.unknown));
      expect(hosts(), [_omdb, _data, _maze]);
      now = {...answer, 'Type': 'game'};
      api.clearCache();
      await expectLater(titles.details(numbered(ItemType.movie, TitleDb.imdb, 87182)), throwsA(TitleCatalog.unknown));
    });

    test('tells that a movie is a show, which then comes from TVmaze', () async {
      final titles = open({
        _omdb: (_, _) => {...answer, 'Title': 'Dark', 'Type': 'series', 'imdbID': 'tt5753856', 'totalSeasons': '3'},
        _maze: (_, path) => switch (path) {
          '/lookup/shows' => {'id': 17861},
          '/shows/17861' => {
            ..._mazeShow(17861, 'Dark', '2017-12-01', imdb: 'tt5753856'),
            '_embedded': {
              'seasons': [
                {'number': 1, 'name': ''},
                {'number': 2, 'name': '2'},
                {'number': 3, 'name': 'The Last Cycle'},
              ],
              'episodes': [
                for (final (season, count) in const [(1, 10), (2, 8), (3, 8)])
                  for (var n = 1; n <= count; n++)
                    {'season': season, 'number': n, 'name': 'E$n', 'airdate': '20${16 + season}-12-01', 'runtime': 50},
                {'season': 3, 'number': null, 'name': 'A special', 'airdate': '', 'runtime': 5},
              ],
              'cast': [
                {
                  'person': {'name': 'Louis Hofmann'},
                  'character': {'name': 'Jonas Kahnwald'},
                },
              ],
            },
          },
          _ => 404,
        },
      }, omdb: 'abcd1234');
      final found = await titles.details(numbered(ItemType.movie, TitleDb.imdb, 5753856));
      expect(hosts(), [_omdb, _maze, _maze]);
      final title = found.title;
      expect((title.key, found.source.label), ('tv:${TitleDb.imdb.idFor(5753856)}', 'TVmaze'));
      expect((title.credit, title.minutes), ('Netflix', 56));
      expect(title.genres, ['drama', 'science fiction']);
      expect(title.numbers, {TitleDb.imdb: 5753856, TitleDb.tvmaze: 17861});
      expect(found.about, 'Dark is set in a German town & its past.');
      expect(
        [for (final s in found.seasons) (s.label, s.count)],
        [('Season 1', 10), ('Season 2', 8), ('The Last Cycle', 8)],
      );
    });
  });

  group('Wikipedia', () {
    test('leaves out pages that aren’t about one title', () async {
      final titles = open({
        _wiki: (asked, _) => _wikiPages(
          asked['gsrsearch']!.contains('television')
              ? [
                  _wikiPage('Chernobyl (miniseries)', 'Q1', about: '2019 historical drama television miniseries'),
                  _wikiPage('Archangel (2005 film)', 'Q2', about: '2005 television film'),
                  _wikiPage('List of Chernobyl episodes', 'Q3'),
                ]
              : [
                  _wikiPage('Star Wars (film)', 'Q17738', about: '1977 American film by George Lucas'),
                  _wikiPage('Star Wars', 'Q462', about: 'American media franchise'),
                  _wikiPage('Mission: Impossible (film series)', 'Q4'),
                  _wikiPage('List of Star Wars films', 'Q5', about: 'Wikimedia list article'),
                  _wikiPage('Production of The Lord of the Rings film series', 'Q6'),
                  _wikiPage('Star Wars original trilogy', 'Q7', about: 'First three films'),
                  _wikiPage('3 Idiots', 'Q229633', about: '2009 Indian film directed by Rajkumar Hirani'),
                  _wikiPage('Scary Movie', 'Q8', about: '2000 film in the Scary Movie film series'),
                  _wikiPage('No number', 'x'),
                ],
        ),
      });
      // Without letters in it, no page can miss any.
      final films = await titles.search(ItemType.movie, '***');
      expect(
        [for (final one in films.items) (one.fullName, one.credit)],
        [('Star Wars (1977)', 'George Lucas'), ('3 Idiots (2009)', 'Rajkumar Hirani'), ('Scary Movie (2000)', '')],
      );
      expect(names(await titles.search(ItemType.show, 'chernobyl')), ['Chernobyl (2019)']);
    });

    test('leaves out pages that only mention the words somewhere', () async {
      final titles = open({
        _wiki: (_, _) => _wikiPages([
          _wikiPage('Inception', 'Q25188', about: '2010 film by Christopher Nolan', picture: 'https://w/i.jpg?utm=api'),
          _wikiPage('Dinner for Schmucks', 'Q1', about: '2010 film by Jay Roach'),
          {..._wikiPage('Dilwale Dulhania Le Jayenge', 'Q2', about: '1995 Indian film'), 'redirecttitle': 'DDLJ'},
          _wikiPage('Tenet (film)', 'Q3', extract: 'Tenet is a 2020 film directed by Christopher Nolan.'),
          _wikiPage('Spider-Man: No Way Home', 'Q4', about: '2021 film by Jon Watts'),
          _wikiPage('Memento (film)', 'Q5', about: '2000 film by Christopher Nolan'),
        ], next: 20),
      });
      for (final (text, found) in [
        ('inception', ['Inception (2010)']),
        ('spiderman', ['Spider-Man: No Way Home (2021)']),
        ('Inception movie', ['Inception (2010)']),
        ('christopher nolan', ['Inception (2010)', 'Tenet (2020)', 'Memento (2000)']),
        ('ddlj', ['Dilwale Dulhania Le Jayenge (1995)']),
        ('interstellar', <String>[]),
      ]) {
        expect(names(await titles.search(ItemType.movie, text)), found, reason: text);
      }
      final first = await titles.search(ItemType.movie, 'inception');
      expect((first.total, first.nextOffset, first.items.single.imageUrl), (1, null, 'https://w/i.jpg'));
      // Only as long as the last one fits there may be more.
      expect((await titles.search(ItemType.movie, 'christopher nolan')).nextOffset, 20);
    });

    test('looks up the year where there is one', () async {
      final titles = open({
        _wiki: (_, _) => _wikiPages([
          _wikiPage('Dune: Part Two', 'Q1', extract: 'Dune: Part Two is a 2024 American epic space opera film.'),
          _wikiPage('Dune (1984 film)', 'Q2', about: 'Film directed by David Lynch', extract: 'From the 1965 novel.'),
        ]),
      });
      expect(names(await titles.search(ItemType.movie, 'dune')), ['Dune: Part Two (2024)', 'Dune (1984)']);
      await titles.search(ItemType.movie, 'M*A*S*H');
      expect(asked.last.url.queryParameters['gsrsearch'], 'hastemplate:"Infobox film" M A S H');
    });

    test('and Wikidata tell about a title', () async {
      final titles = open({
        _data: _wikidata(
          {
            'Q155653': _entity(
              'Spirited Away',
              {
                'P4947': ['129'],
                'P345': ['tt0245429'],
                'P577': ['2001-07-20/11', '2002-00-00/9'],
                'P57': ['Q55400'],
                'P725': ['Q100', 'Q101'],
                'P136': ['Q200', 'Q201', 'Q202', 'Q203', 'Q204'],
                'P2047': [125],
                'P495': ['Q17'],
                'P856': ['https://example.com/advertisement'],
              },
              sites: {'enwiki': 'Spirited Away', 'dewiki': 'Chihiros Reise ins Zauberland'},
            ),
          },
          names: {
            'Q55400': 'Hayao Miyazaki',
            'Q100': 'Rumi Hiiragi',
            'Q101': 'Miyu Irino',
            'Q200': 'fantasy film',
            'Q201': 'fantasy anime and manga',
            'Q202': 'animated film',
            'Q203': 'film based on literature',
            'Q204': "children's film",
            'Q17': 'Japan',
          },
        ),
        'de.wikipedia.org': (_, _) => {
          'query': {
            'pages': [
              {
                'title': 'Chihiros Reise ins Zauberland',
                'extract': 'Ein Zeichentrickfilm von Hayao Miyazaki.',
                'fullurl': 'https://de.wikipedia.org/wiki/Chihiros_Reise_ins_Zauberland',
                'thumbnail': {'source': 'https://w/logo.png'},
              },
            ],
          },
        },
        _wiki: (_, _) => {
          'query': {
            'pages': [
              {
                'title': 'Spirited Away',
                'extract': 'A 2001 Japanese animated fantasy film.',
                'fullurl': 'https://en.wikipedia.org/wiki/Spirited_Away',
                'thumbnail': {'source': 'https://w/poster.png'},
              },
            ],
          },
        },
      });
      // Only TMDB's number is known, and there is no key for TMDB.
      final found = await titles.details(numbered(ItemType.movie, TitleDb.tmdb, 129), language: 'de');
      final title = found.title;
      expect((title.mbid, title.date, title.minutes), (TitleDb.tmdb.idFor(129), '2001-07-20', 125));
      expect(title.credit, 'Hayao Miyazaki');
      expect(title.genres, ['fantasy', 'animation', 'children']);
      expect(title.numbers, {TitleDb.wikidata: 155653, TitleDb.imdb: 245429, TitleDb.tmdb: 129});
      expect([for (final who in found.cast) who.name], ['Rumi Hiiragi', 'Miyu Irino']);
      // The words are in the user's language, the poster is only in the English one.
      expect((found.about, title.imageUrl), ('Ein Zeichentrickfilm von Hayao Miyazaki.', 'https://w/poster.png'));
      expect(found.source.url, 'https://de.wikipedia.org/wiki/Chihiros_Reise_ins_Zauberland');
      expect(found.web, isEmpty, reason: 'the website there is often an advertisement');
    });
  });

  test('a movie is unknown only when Wikidata says so', () async {
    var busy = 1;
    final wikidata = _wikidata({
      'Q25188': _entity('Inception', {
        'P345': ['tt1375666'],
        'P4947': ['27205'],
      }),
    });
    final titles = open({
      _maze: (_, _) => 404,
      _omdb: (_, _) => 401,
      _data: (asked, path) => busy-- > 0 ? 429 : wikidata(asked, path),
    }, omdb: 'abcd1234');
    final inception = numbered(ItemType.movie, TitleDb.imdb, 1375666);
    expect((await titles.details(inception)).title.title, 'Inception');
    // OMDb can do nothing with a number of Wikidata, so its complaint stands.
    await titles.details(numbered(ItemType.movie, TitleDb.wikidata, 25188));
    expect(titles.withKeys.last.refusal, startsWith('OMDb didn’t accept your key'));

    api.clearCache();
    busy = 1000;
    await expectLater(titles.details(inception), fails('Wikipedia is busy'));
  });

  group('a saved title', () {
    final dark = _entity('Dark', {
      'P345': ['tt5753856'],
      'P4983': ['70523'],
      'P8600': ['17861'],
      'P1113': [26],
    });

    test('gets its other numbers from Wikidata, and is known by each of them', () async {
      final library = Library(RecordStore(db));
      final titles = open({
        _maze: (_, path) => path == '/search/shows'
            ? _mazeRows([_mazeShow(17861, 'Dark', '2017-12-01', imdb: 'tt5753856')])
            : _mazeShow(17861, 'Dark', '2017-12-01', imdb: 'tt5753856'),
        _data: _wikidata({'Q28443710': dark}),
      });
      final found = (await titles.search(ItemType.show, 'dark')).items.single;
      library
        ..save(found)
        ..enrich(found.key, await catalog.enrich(found, 'en'));
      final saved = library.item(found.key)!;
      expect((saved.entity as ScreenTitle).numbers, {
        TitleDb.imdb: 5753856,
        TitleDb.tmdb: 70523,
        TitleDb.tvmaze: 17861,
        TitleDb.wikidata: 28443710,
      });
      expect(saved.enriched, isTrue);

      // The same show, found elsewhere under another id.
      open({
        _tmdb: (_, _) => _tmdbPage([_tmdbDark]),
        _wiki: (_, _) => _wikiPages([_wikiPage('Dark (TV series)', 'Q28443710')]),
      }, tmdb: _key);
      api.clearCache();
      final fromTmdb = (await catalog.titles.search(ItemType.show, 'dark')).items.single;
      api
        ..setKey('tmdb', null)
        ..clearCache();
      final fromWikipedia = (await catalog.titles.search(ItemType.show, 'dark')).items.single;
      for (final one in [fromTmdb, fromWikipedia]) {
        expect(library.contains(one.key), isFalse);
        expect(library.savedVersionOf(one), saved);
      }
      // A movie can have the same number at TMDB.
      final movie = ScreenTitle(
        type: ItemType.movie,
        mbid: TitleDb.tmdb.idFor(70523),
        title: 'Another',
        links: linksTo(ItemType.movie, {TitleDb.tmdb: 70523}),
      );
      expect(library.savedVersionOf(movie), isNull);
    });

    test('keeps what is there when Wikidata has a bad day', () async {
      final titles = open({
        _maze: (_, _) => _mazeShow(17861, 'Dark', '2017-12-01', imdb: 'tt5753856'),
        _data: (_, _) => 500,
      });
      final found = await titles.enrich(numbered(ItemType.show, TitleDb.tvmaze, 17861), 'en');
      expect(found.numbers, {TitleDb.imdb: 5753856, TitleDb.tvmaze: 17861});
    });

    test('is looked up by its id, with the unknown left out', () async {
      final titles = open({
        _maze: (_, path) => path.endsWith('/17861') ? _mazeShow(17861, 'Dark', '2017-12-01') : 404,
        _data: _wikidata(const {}),
      });
      final known = TitleDb.tvmaze.idFor(17861), unknown = TitleDb.tvmaze.idFor(99999999);
      final found = await titles.byIds(ItemType.show, [known, unknown]);
      expect(found.keys, [known]);
      expect(found[known]!.title, 'Dark');
      open(const {});
      api.clearCache();
      await expectLater(catalog.titles.byIds(ItemType.show, [known]), fails('Can’t reach TVmaze'));
    });
  });
}

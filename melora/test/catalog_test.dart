import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/catalog/mb_mapping.dart';
import 'package:melora/catalog/mb_query.dart';
import 'package:melora/catalog/request_queue.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/models/music.dart';

/// MusicBrainz answers shared with the web app's tests.
final Map<String, Json> samples = (jsonDecode(File('test/support/musicbrainz.json').readAsStringSync()) as Map)
    .cast<String, Object?>()
    .map((k, v) => MapEntry(k, (v as Map).cast<String, Object?>()));

void main() {
  group('queries', () {
    test('escape special characters and defuse operators', () {
      expect(escapeLucene('AC/DC: "Back in Black"'), r'AC\/DC\: \"Back in Black\"');
      expect(escapeLucene('rock AND roll'), 'rock and roll');
      expect(escapeLucene('(what?)'), r'\(what\?\)');
    });

    test('read "Artist - Title"', () {
      final q = buildSearchQuery(ItemType.song, 'Queen - Bohemian Rhapsody');
      expect(q.text, 'recording:(Bohemian Rhapsody) AND artist:(Queen)');
      expect((q.simple, q.artist, q.title), (false, 'Queen', 'Bohemian Rhapsody'));
      expect(buildSearchQuery(ItemType.album, 'Queen - Jazz').text, 'releasegroup:(Jazz) AND artist:(Queen)');
      expect(buildSearchQuery(ItemType.artist, 'Queen - Jazz').text, 'Queen');
      expect(buildSearchQuery(ItemType.song, ' love ').simple, isTrue);
    });
  });

  group('mapping', () {
    test('a recording belongs to its studio album, not a compilation', () {
      final song = songFrom(samples['bohemianStudio']!)!;
      expect(song.album, 'A Night at the Opera');
      expect(
        [song.credit, song.albumType, song.date, song.lengthMs, song.year],
        ['Queen', 'Album', '1975-10-31', 354320, 1975],
      );
      expect(song.genres, ['rock', 'progressive rock', 'opera']);
    });

    test('credits keep their join phrases', () {
      final duet = songFrom(samples['underPressure']!)!;
      expect(duet.credit, 'Queen & David Bowie');
      expect(duet.artists.map((a) => a.name), ['Queen', 'David Bowie']);
    });

    test('remasters and live versions merge into one result', () {
      final songs = [
        'bohemianStudio',
        'bohemianRemaster',
        'bohemianLive',
        'underPressure',
      ].map((k) => songFrom(samples[k]!)!);
      final merged = mergeVersions(songs);
      expect(merged, hasLength(2));
      expect(merged.first.mbid, samples['bohemianStudio']!['id']);
      expect(merged.first.versionIds, hasLength(3));
      expect(merged.first.date, '1975-10-31');
    });

    test('albums, artists and discography sections', () {
      final album = albumFrom(samples['operaGroup']!)!;
      expect(album.genres, ['rock', 'progressive rock']);
      expect((album.releaseCount, album.releaseMbid), (64, 'b1c9b4f3-0f4a-4c5e-9f8a-1a7e2d8f4a11'));
      final artist = artistFrom(samples['queenArtist']!)!;
      expect([artist.artistType, artist.country, artist.beginArea, artist.begin], ['Group', 'GB', 'London', '1970']);
      final sections = maps(samples['queenDiscography']!['release-groups'])
          .map((g) => DiscographySection.of(albumFrom(g)!).label);
      expect(sections, ['Albums', 'Albums', 'Albums', 'Compilations', 'Live', 'Singles']);
    });

    test('links split into services and the rest', () {
      final (:services, :web) = splitLinks(samples['queenArtist']!['relations']);
      expect(services.keys, unorderedEquals(['spotify', 'deezer', 'youtube', 'apple-music']));
      expect(web.map((w) => w.label), ['Official website', 'Wikidata', 'instagram.com']);
    });

    test('odd or missing data never throws', () {
      expect(songFrom(const {}), isNull);
      expect(
        songFrom({
          'id': 'x',
          'title': 'T',
          'releases': 'none',
          'length': 'long',
          'tags': [1, null],
        })!.title,
        'T',
      );
      expect(artistFrom({'id': 'x', 'name': 'N', 'life-span': [], 'area': 4})!.title, 'N');
    });
  });

  group('the request queue', () {
    test('spaces starts, runs urgent work first and drops cancelled work', () {
      fakeAsync((async) {
        final start = DateTime(2026);
        final queue = RequestQueue(const Duration(seconds: 1), now: () => start.add(async.elapsed));
        final ran = <String>[];
        Future<void> job(String name, {int priority = 0, CancelToken? cancel}) =>
            queue.schedule(() async => ran.add('$name@${async.elapsed.inSeconds}'), priority: priority, cancel: cancel);
        final cancel = CancelToken();
        job('low', priority: -1);
        job('high', priority: 5);
        job('dropped', cancel: cancel).ignore();
        job('normal');
        cancel.cancel();
        async.elapse(const Duration(seconds: 5));
        expect(ran, ['high@0', 'normal@1', 'low@2']);
        expect(queue.pending, 0);
      });
    });
  });

  group('the client', () {
    late MeloraDatabase db;
    setUp(() => db = MeloraDatabase.memory());
    tearDown(() => db.close());

    ApiClient client(Future<http.Response> Function(http.Request) answer) =>
        ApiClient(db, client: MockClient(answer), retryDelay: const Duration(milliseconds: 1));
    final uri = Uri.parse('https://example.test/a');

    test('identifies itself, retries when busy, and caches the answer', () async {
      var calls = 0;
      final api = client((request) async {
        expect(request.headers['User-Agent'], startsWith('Melora/'));
        return ++calls < 3
            ? http.Response('busy', 503)
            : http.Response('{"ok":"é"}', 200, headers: {'content-type': 'application/json; charset=utf-8'});
      });
      final queue = RequestQueue(Duration.zero);
      Future<Object?> get() => api.getCached(queue, uri, keepFor: const Duration(hours: 1));
      expect(await get(), {'ok': 'é'});
      expect(await get(), {'ok': 'é'});
      expect(calls, 3);
      expect(
        await ApiClient(
          db,
          client: MockClient((_) async => http.Response('', 500)),
        ).getCached(queue, uri, keepFor: const Duration(hours: 1)),
        {'ok': 'é'},
        reason: 'kept across restarts',
      );
    });

    test('does not retry what cannot succeed, and explains failures', () async {
      var calls = 0;
      final missing = client((_) async {
        calls++;
        return http.Response('no', 404);
      });
      await expectLater(
        missing.getJson(RequestQueue(Duration.zero), uri),
        throwsA(isA<CatalogException>().having((e) => e.status, 'status', 404)),
      );
      expect(calls, 1);
      final offline = client((_) async => throw const SocketException('down'));
      await expectLater(
        offline.getJson(RequestQueue(Duration.zero), uri),
        throwsA(isA<CatalogException>().having((e) => e.isOffline, 'offline', isTrue)),
      );
    });

    test('searches page by page and falls back to a plain query', () async {
      final asked = <Uri>[];
      final catalog = Catalog(
        client((request) async {
          asked.add(request.url);
          final simple = request.url.queryParameters['dismax'] == 'true';
          return http.Response(
            jsonEncode(simple ? {'count': 0, 'recordings': <Object>[]} : samples['recordingSearch']),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final page = await catalog.search(ItemType.song, 'x!');
      expect(asked.map((u) => u.queryParameters['query']), ['x!', r'x\!']);
      expect((page.items.length, page.total, page.nextOffset), (4, 412, 4));
      catalog.close();
    });
  });

  test('a song that MusicBrainz merged into another one stays in the library', () async {
    const old = '00000000-0000-4000-8000-000000000001', merged = '00000000-0000-4000-8000-000000000002';
    final db = MeloraDatabase.memory();
    final library = Library(RecordStore(db));
    final catalog = Catalog(
      ApiClient(
        db,
        client: MockClient((_) async => http.Response(jsonEncode({'id': merged, 'title': 'Yellow', 'length': 1}), 200)),
      ),
    );
    final song = library.save(const Song(mbid: old, title: 'Yellow')).entity;
    library
      ..rate(song.key, 5)
      ..enrich(song.key, await catalog.enrich(song, 'en'));
    final kept = library.item(song.key);
    expect((kept?.rating, kept?.enriched, (kept?.entity as Song?)?.lengthMs), (5, true, 1));
    catalog.close();
    db.close();
  });

  test('summaries end at a sentence', () {
    final text = '${'A sentence of words. ' * 50}End';
    final cut = trimExtract(text, max: 200);
    expect(cut, endsWith('words.'));
    expect(cut.length, lessThanOrEqualTo(200));
  });
}

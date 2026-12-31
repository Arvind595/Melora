// Looks up movies and shows the way the app does and shows what it finds.
//
//   flutter test tool/titles_test.dart
//   flutter test tool/titles_test.dart "--dart-define=TITLES=movie/Dune;tv/Dark" --dart-define=TMDB=your-key
//
// A link in place of the words is looked up by the number in it. Without keys
// this asks TVmaze, Wikipedia and Wikidata. TMDB and OMDB bring one along, and
// WIKI is the language of the introductions.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/catalog/titles.dart';
import 'package:melora/data/database.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';

const _titles = String.fromEnvironment(
  'TITLES',
  defaultValue:
      'movie/Inception;movie/3 Idiots;movie/Spirited Away;tv/Breaking Bad;tv/Sacred Games;tv/The Office 2001;'
      'movie/https://www.imdb.com/title/tt5753856/',
);
const _keys = {'tmdb': String.fromEnvironment('TMDB'), 'omdb': String.fromEnvironment('OMDB')};
const _wiki = String.fromEnvironment('WIKI', defaultValue: 'en');

void main() => test('titles', () async {
  HttpOverrides.global = null;
  final db = MeloraDatabase.memory();
  final api = ApiClient(db);
  _keys.forEach((name, key) => api.setKey(name, key.isEmpty ? null : key));
  final catalog = Catalog(api);
  final browser = http.Client();

  Future<String> picture(String? url) async {
    if (url == null) return 'none';
    final answer = await browser.get(Uri.parse(url), headers: const {'User-Agent': userAgent});
    return '${answer.statusCode}, ${answer.bodyBytes.length ~/ 1024} KB, $url';
  }

  Future<ScreenTitle?> find(ItemType type, String words, StringSink out) async {
    if (TitleDb.ofPage(words) case (:final db, :final number, type: _)?) {
      final id = db.idFor(number);
      return (await catalog.byIds(type, [id]))[id] as ScreenTitle?;
    }
    final page = await catalog.search(type, words);
    out.writeln('  ${page.items.length} of ${page.total} from ${page.query.source}, asked for ${page.query.year}');
    for (final one in page.items.take(6)) {
      out.writeln('  - ${one.fullName} [${one.disambiguation ?? ''}] ${one.credit} ${one.links.values.join(' ')}');
    }
    if (page.nextOffset case final next?) {
      final more = await catalog.search(type, words, offset: next, query: page.query);
      out.writeln('  then ${more.items.take(6).map((one) => one.fullName).join(', ')}');
    }
    return page.items.firstOrNull as ScreenTitle?;
  }

  Future<void> look(ItemType type, String words, StringSink out) async {
    out.writeln('\n${type.one}: $words');
    final first = await find(type, words, out);
    if (first == null) return;
    final clock = Stopwatch()..start();
    final found = await catalog.titles.details(first, language: _wiki);
    final title = found.title;
    out.writeln('''
  = ${title.fullName} [${title.disambiguation ?? ''}] from ${found.source.label}, ${found.source.url} (${clock.elapsedMilliseconds} ms)
    ${title.type.one}, ${title.credit}, ${title.date}, ${title.minutes} min, ${title.genres}
    ${title.key}
    picture ${await picture(title.imageUrl)}
    about ${found.about.length} letters: ${found.about}
    with ${found.cast.take(4).map((c) => '${c.name} (${c.role})').join(', ')}, ${found.cast.length} in all
    ${found.facts.map((f) => '${f.$1}: ${f.$2}').join(' | ')} ${found.web.map((w) => w.url).join(' ')}''');
    for (final (i, season) in found.seasons.indexed) {
      final episodes = i > 0 ? const <Episode>[] : await season.load();
      final first = episodes.take(3).map((e) => '${e.id} ${e.title} ${e.date}').join(', ');
      out.writeln('    ${season.label}, ${season.count} from ${season.date} $first');
    }
    out.writeln('    saved ${(await catalog.enrich(title, _wiki)).links.values.join(' ')}');
  }

  for (final what in _titles.split(';')) {
    final type = ItemType.parse(what.split('/').first)!;
    try {
      await look(type, what.substring(type.id.length + 1), stdout);
    } on CatalogException catch (error) {
      stdout.writeln('  $error');
    }
  }
  browser.close();
  catalog.close();
  db.close();
}, timeout: const Timeout(Duration(minutes: 3)));

import '../core/text.dart' show normalize;
import '../models/music.dart';
import '../models/title_ids.dart';
import 'api_client.dart';
import 'catalog.dart';
import 'mb_mapping.dart' show WebLink;
import 'mb_query.dart';
import 'request_queue.dart';
import 'title_sources.dart';

class Episode {
  const Episode(this.season, this.number, this.title, {this.date, this.minutes});

  /// Season 0 holds the specials.
  final int season, number;
  final String title;
  final String? date;
  final int? minutes;

  /// What the user's ticks are kept under.
  String get id => '${season}x$number';

  bool isOut(String today) => date == null || date!.compareTo(today) <= 0;
}

class Season {
  const Season(this.number, this.load, {this.name, this.count, this.date});
  final int number;
  final String? name, date;

  /// How many episodes it has, where that is known before loading them.
  final int? count;
  final Future<List<Episode>> Function() load;

  String get label => name ?? (number == 0 ? 'Specials' : 'Season $number');
}

class TitleDetails {
  const TitleDetails(
    this.title, {
    required this.source,
    this.about = '',
    this.cast = const [],
    this.facts = const [],
    this.seasons = const [],
    this.web = const [],
  });

  final ScreenTitle title;

  /// Who said all this, and the page there.
  final WebLink source;
  final String about;

  /// Who plays whom. The part is empty when it isn't known.
  final List<({String name, String role})> cast;
  final List<(String, String)> facts;
  final List<Season> seasons;
  final List<WebLink> web;

  TitleDetails withTitle(ScreenTitle title) =>
      TitleDetails(title, source: source, about: about, cast: cast, facts: facts, seasons: seasons, web: web);
}

/// "Dune 2021" and "Dune (2021)" as the name and the year. People add it to tell
/// titles apart, and so does Melora. Null without a year, or with nothing else.
///
/// Only [inBrackets] it is a year for sure: "Blade Runner 2049" is a name.
({String name, int year})? splitYear(String text, {bool inBrackets = false}) {
  final m = _yearBehind.firstMatch(text.trim());
  if (m == null || inBrackets && !m[0]!.endsWith(')')) return null;
  return (name: m[1]!, year: int.parse(m[2]!));
}

final _yearBehind = RegExp(r'^(.*\S)\s*[\s(]((?:18|19|20)\d\d)\)?$');

/// Movies and shows. There are several databases for them, and none is always
/// there: some want a key, some are blocked in places, and none knows all. So
/// they are asked in turn until one has an answer.
class TitleCatalog {
  TitleCatalog(ApiClient api, Catalog catalog)
    : _tmdb = Tmdb(api),
      _omdb = Omdb(api),
      _tvmaze = TvMaze(api),
      _wikipedia = WikipediaTitles(catalog);

  final Tmdb _tmdb;
  final Omdb _omdb;
  final TvMaze _tvmaze;
  final WikipediaTitles _wikipedia;

  /// Those the user can bring a key for.
  late final List<KeyedSource> withKeys = [_tmdb, _omdb];

  /// Databases that were out of reach while another one wasn't, and until when
  /// to leave them alone. It saves waiting for them each time. Wikipedia is
  /// never among them: without a key there is nobody else to ask about movies.
  final _resting = <TitleSource, DateTime>{};
  static const _rest = Duration(minutes: 5);

  /// Best first. For shows that is TVmaze, even with keys for the others: it has
  /// every episode in one answer, and ticks then mean the same on all devices.
  ///
  /// It comes last for a movie that [mayBeShow].
  List<TitleSource> _sources(ItemType type, {bool mayBeShow = false}) {
    final now = DateTime.now();
    final isShow = type == ItemType.show;
    return [
      for (final source in [if (isShow) _tvmaze, _tmdb, _omdb, _wikipedia, if (!isShow && mayBeShow) _tvmaze])
        if (source.isReady && !(_resting[source]?.isAfter(now) ?? false)) source,
    ];
  }

  /// The first answer that [isGood], or else the first one at all. Null when
  /// nobody has one, and an error when somebody who might couldn't be asked.
  Future<({T answer, TitleSource from})?> _ask<T>(
    List<TitleSource> sources,
    Future<T?> Function(TitleSource source, int retries) question, {
    bool Function(T answer)? isGood,
  }) async {
    ({T answer, TitleSource from})? found;
    CatalogException? problem, gap;
    var answered = false;
    final silent = <TitleSource>[];
    for (final source in sources) {
      final isLastHope = found == null && (source == _wikipedia || source == sources.last);
      try {
        final answer = await question(source, isLastHope ? 1 : 0);
        answered = true;
        if (answer == null) continue;
        if (source is KeyedSource) source.refusal = null;
        if (isGood?.call(answer) ?? true) {
          found = (answer: answer, from: source);
          break;
        }
        found ??= (answer: answer, from: source);
      } on CatalogException catch (error) {
        if (error.isOffline && source != _wikipedia) silent.add(source);
        if (source is KeyedSource && error.status == 401) source.refusal = error.message;
        problem ??= error;
        if (source is! KeyedSource) gap ??= error;
      }
    }
    // When nobody answers, it is the connection and not them.
    if (!answered && problem != null) throw problem;
    // Those that want no key know nearly everything between them. While one of
    // them can't say, nobody can tell that a title is unknown.
    if (found == null && gap != null) throw gap;
    for (final source in silent) {
      _resting[source] = DateTime.now().add(_rest);
    }
    return found;
  }

  static const unknown = CatalogException('None of the movie and TV databases knows this one.', status: 404);

  /// Pass the [query] of the previous page to continue it.
  Future<SearchPage<ScreenTitle>> search(
    ItemType type,
    String input, {
    int offset = 0,
    SearchQuery? query,
    CancelToken? cancel,
  }) async {
    final text = query?.text ?? input.trim();
    final dated = query == null ? splitYear(text) : null;
    String letters(String? name) => normalize(name ?? '').replaceAll(' ', '');
    final found = await _ask<SearchPage<ScreenTitle>>(
      query == null
          ? _sources(type)
          : [
              for (final one in [_tvmaze, _tmdb, _omdb, _wikipedia])
                if (one.name == query.source && one.isReady) one,
            ],
      (source, retries) async {
        final ask = (cancel: cancel, priority: 0, retries: retries, language: 'en');
        var page = await source.search(type, text, offset, ask, year: query?.year);
        // "Blade Runner 2049" is a name, so the year is only taken off when that finds nothing.
        if (page.items.isEmpty && dated != null) {
          page = await source.search(type, dated.name, offset, ask, year: dated.year);
        }
        return page.items.isEmpty ? null : page;
      },
      // Some answer with whatever sounds alike, and the next one may know it.
      isGood: (page) => page.items.any(
        (one) => [one.fullName, one.disambiguation].any((name) => letters(name).contains(letters(page.query.text))),
      ),
    );
    return found?.answer ?? SearchPage(const [], total: 0, query: SearchQuery(text));
  }

  /// Everything about a title, found by whichever of its numbers a database can
  /// use. Of the [title] itself only those numbers matter.
  Future<TitleDetails> details(
    ScreenTitle title, {
    String language = 'en',
    CancelToken? cancel,
    int priority = 0,
  }) async {
    final passed = <TitleSource>[];
    // A link to IMDb doesn't say which of the two it is.
    final sources = _sources(title.type, mayBeShow: title.numbers.containsKey(TitleDb.imdb));
    final first = await _ask<TitleDetails>(sources, (source, retries) async {
      final found = await source.details(title, (
        cancel: cancel,
        priority: priority,
        retries: retries,
        language: language,
      ));
      if (found == null) passed.add(source);
      return found;
    });
    if (first == null) throw unknown;
    var found = first.answer;
    // The answer brings more numbers. With them a better database may know it
    // after all, and so may those for shows when it turned out to be one.
    final asked = found.title.type == title.type ? passed : _sources(found.title.type);
    for (final source in asked) {
      if (source == first.from) break;
      try {
        final better = await source.details(found.title, (
          cancel: cancel,
          priority: priority,
          retries: 0,
          language: language,
        ));
        if (better == null) continue;
        found = better.withTitle(better.title.withLinks({...found.title.links, ...better.title.links}));
        break;
      } on CatalogException {
        // What is there already will do.
      }
    }
    // It keeps the id it was asked for by, whatever else it is known as.
    final links = {...linksTo(found.title.type, title.numbers), ...found.title.links};
    return found.withTitle(found.title.copyWith(mbid: title.mbid, links: links));
  }

  /// Several at once, by their ids. Those that nobody knows are left out.
  Future<Map<String, MusicEntity>> byIds(ItemType type, List<String> ids, {CancelToken? cancel}) async {
    final found = <String, MusicEntity>{};
    await Future.wait([
      for (final id in ids)
        () async {
          try {
            final title = ScreenTitle(type: type, mbid: id, title: '');
            found[id] = (await details(title, cancel: cancel, priority: -1)).title;
          } on CatalogException catch (error) {
            if (error.isOffline) rethrow;
          }
        }(),
    ]);
    return found;
  }

  /// A full lookup of a saved title, with its numbers in the other databases.
  /// They tell later that a search result from elsewhere is the same title.
  Future<ScreenTitle> enrich(ScreenTitle title, String language, {CancelToken? cancel}) async {
    final found = (await details(title, language: language, cancel: cancel, priority: -5)).title;
    final numbers = found.numbers;
    if (numbers.containsKey(TitleDb.imdb) && numbers.containsKey(TitleDb.tmdb)) return found;
    try {
      final more = await _wikipedia.numbersOf(found, cancel: cancel, priority: -5);
      return found.withLinks({...linksTo(found.type, more), ...found.links});
    } on CatalogException {
      return found;
    }
  }

  void close() {
    _tmdb.queue.close();
    _omdb.queue.close();
    _tvmaze.queue.close();
  }
}

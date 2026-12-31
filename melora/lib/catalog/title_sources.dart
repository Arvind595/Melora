import '../core/json.dart';
import '../core/text.dart' show containsWords, normalize;
import '../import/web_page.dart' show unescapeHtml;
import '../models/music.dart';
import '../models/title_ids.dart';
import 'api_client.dart';
import 'catalog.dart';
import 'mb_mapping.dart' show Json, maps;
import 'mb_query.dart';
import 'request_queue.dart';
import 'titles.dart';

/// How to ask: what every request passes on.
typedef Ask = ({CancelToken? cancel, int priority, int retries, String language});

/// One database of movies and shows.
abstract class TitleSource {
  String get name;

  /// Whether it can be asked at all.
  bool get isReady => true;

  /// With a [year], only what came out then.
  Future<SearchPage<ScreenTitle>> search(ItemType type, String text, int offset, Ask ask, {int? year});

  /// Null when none of the numbers of [title] helps to find it here. What comes
  /// back can be of the other kind, for one that only an IMDb link told of.
  Future<TitleDetails?> details(ScreenTitle title, Ask ask);

  static const searchFor = Duration(hours: 6), lookupFor = Duration(days: 3);
}

/// A database that wants a key. Everybody gets their own there, for free.
abstract class KeyedSource extends TitleSource {
  KeyedSource(this.api, this.queue);

  final ApiClient api;
  final RequestQueue queue;

  /// Where the key is to be had.
  String get keyPage;

  @override
  String get name => queue.source;

  String? get key => api.key(name.toLowerCase());
  @override
  bool get isReady => key != null;

  /// What it said when it last turned the key down. The others are asked then,
  /// so nobody would notice.
  String? refusal;

  void forgetKey() {
    api.setKey(name.toLowerCase(), null);
    refusal = null;
  }

  /// Tries [key] and keeps it. Returns false when there was no connection to try
  /// it with, and throws when the database turns it down.
  Future<bool> setKey(String key) async {
    final before = this.key;
    api.setKey(name.toLowerCase(), key.trim());
    try {
      await check();
      refusal = null;
      return true;
    } on CatalogException catch (error) {
      if (error.isOffline) return false;
      api.setKey(name.toLowerCase(), before);
      rethrow;
    }
  }

  /// A small request that fails when the key is wrong.
  Future<void> check();
}

/// The Movie Database: https://developer.themoviedb.org
class Tmdb extends KeyedSource {
  Tmdb(ApiClient api) : super(api, RequestQueue(const Duration(milliseconds: 50), source: 'TMDB'));

  @override
  String get keyPage => 'https://www.themoviedb.org/settings/api';

  /// Some networks, many in India among them, don't let the first one through.
  /// Both are TMDB's.
  static const _hosts = ['api.themoviedb.org', 'api.tmdb.org'];
  var _host = 0;

  static const _pictures = 'https://image.tmdb.org/t/p/w500';

  Uri _uri(int host, String path, Map<String, String> params) =>
      Uri.https(_hosts[host], '/3/$path', {...params, if (!_isToken) 'api_key': key!});

  /// Of the two kinds of key, the long one goes into the header.
  bool get _isToken => key!.length > 40;
  Map<String, String> get _headers => {if (_isToken) 'Authorization': 'Bearer $key'};

  Future<T> _reach<T>(Future<T> Function(int host) request) async {
    final host = _host;
    try {
      return await request(host);
    } on CatalogException catch (error) {
      if (!error.isOffline) rethrow;
      final answer = await request(1 - host);
      _host = 1 - host;
      return answer;
    }
  }

  Future<Json> _get(String path, Map<String, String> params, Duration keepFor, Ask ask) async =>
      asMap(
        await _reach(
          (host) => api.getCached(
            queue,
            _uri(host, path, params),
            cacheKey: 'tmdb ${Uri(path: path, queryParameters: params)}',
            headers: _headers,
            keepFor: keepFor,
            cancel: ask.cancel,
            priority: ask.priority,
            retries: ask.retries,
          ),
        ),
      ) ??
      const {};

  @override
  Future<void> check() =>
      _reach((host) => api.getJson(queue, _uri(host, 'authentication', const {}), headers: _headers, retries: 0));

  @override
  Future<SearchPage<ScreenTitle>> search(ItemType type, String text, int offset, Ask ask, {int? year}) async {
    // Its pages always hold twenty.
    final page = offset ~/ 20 + 1;
    final data = await _get(
      'search/${type.id}',
      {
        'query': text,
        'page': '$page',
        'include_adult': 'false',
        if (year != null) type == ItemType.show ? 'first_air_date_year' : 'primary_release_year': '$year',
      },
      TitleSource.searchFor,
      ask,
    );
    final rows = maps(data['results']);
    return SearchPage(
      [for (final row in rows) ?_title(type, row)],
      total: asInt(data['total_results']) ?? rows.length,
      query: SearchQuery(text, source: name, year: year),
      nextOffset: page < (asInt(data['total_pages']) ?? 1) ? page * 20 : null,
    );
  }

  static ScreenTitle? _title(ItemType type, Json row, {String credit = '', Map<TitleDb, int?> also = const {}}) {
    final title = asText(row['title']) ?? asText(row['name']);
    final original = asText(row['original_title']) ?? asText(row['original_name']);
    final poster = asText(row['poster_path']);
    return _titleOf(
      type,
      title,
      {TitleDb.tmdb: asInt(row['id']), ...also},
      original: original,
      credit: credit,
      date: asText(row['release_date']) ?? asText(row['first_air_date']),
      image: poster == null ? null : '$_pictures$poster',
      minutes: asInt(row['runtime']) ?? asList(row['episode_run_time']).map(asInt).firstOrNull,
      genres: _names(row['genres']),
    );
  }

  static List<String> _names(Object? list, {String field = 'name'}) => [
    for (final one in maps(list)) ?asText(one[field]),
  ];

  @override
  Future<TitleDetails?> details(ScreenTitle title, Ask ask) async {
    final numbers = title.numbers;
    var type = title.type;
    var id = numbers[TitleDb.tmdb];
    if (id == null) {
      final (other, source) = switch (numbers) {
        {TitleDb.imdb: final number} => (_imdbId(number), 'imdb_id'),
        {TitleDb.wikidata: final number} => ('Q$number', 'wikidata_id'),
        _ => (null, ''),
      };
      if (other == null) return null;
      final data = await _get('find/$other', {'external_source': source}, TitleSource.lookupFor, ask);
      for (final kind in [ItemType.movie, ItemType.show]) {
        final found = asInt(maps(data['${kind.id}_results']).firstOrNull?['id']);
        if (found != null) (type, id) = (kind, found);
      }
      if (id == null) return null;
    }

    final isShow = type == ItemType.show;
    final credits = isShow ? 'aggregate_credits' : 'credits';
    final show = id;
    final data = await _get(
      '${type.id}/$id',
      {'append_to_response': '$credits,external_ids'},
      TitleSource.lookupFor,
      ask,
    );
    final people = asMap(data[credits]), ids = asMap(data['external_ids']);
    final found = _title(
      type,
      data,
      credit: isShow
          ? _names(data['networks']).firstOrNull ?? ''
          : [
              for (final one in maps(people?['crew']))
                if (one['job'] == 'Director') ?asText(one['name']),
            ].take(3).join(', '),
      also: {TitleDb.imdb: _digits(ids?['imdb_id']), TitleDb.wikidata: _digits(ids?['wikidata_id'])},
    );
    if (found == null) return null;
    final score = asDouble(data['vote_average']) ?? 0;
    return TitleDetails(
      found,
      source: (label: name, url: TitleDb.tmdb.pageOf(type, id)),
      about: asText(data['overview']) ?? '',
      cast: [
        for (final one in maps(people?['cast']).take(_most))
          if (asText(one['name']) case final who?)
            (name: who, role: asText(one['character']) ?? asText(maps(one['roles']).firstOrNull?['character']) ?? ''),
      ],
      facts: [
        if (score > 0) ('Score', _outOfTen(score, name)),
        ..._list('Created by', _names(data['created_by'])),
        ..._list('Country', _names(data['production_countries'])),
        ..._list('Language', _names(data['spoken_languages'], field: 'english_name')),
        if (asText(data['status']) case final status?) ('Status', status),
      ],
      seasons: [
        for (final season in maps(data['seasons']))
          if (asInt(season['season_number']) case final number?)
            Season(
              number,
              () => _episodes(show, number),
              name: asText(season['name']),
              count: asInt(season['episode_count']),
              date: asText(season['air_date']),
            ),
      ],
      web: _official(data['homepage']),
    );
  }

  Future<List<Episode>> _episodes(int show, int season) async {
    final data = await _get('tv/$show/season/$season', const {}, TitleSource.lookupFor, _asked);
    return [
      for (final one in maps(data['episodes']))
        if (asInt(one['episode_number']) case final number?)
          Episode(
            season,
            number,
            asText(one['name']) ?? 'Episode $number',
            date: asText(one['air_date']),
            minutes: asInt(one['runtime']),
          ),
    ];
  }
}

/// The Open Movie Database, which has what IMDb says: https://www.omdbapi.com
class Omdb extends KeyedSource {
  Omdb(ApiClient api) : super(api, RequestQueue(const Duration(milliseconds: 100), source: 'OMDb'));

  @override
  String get keyPage => 'https://www.omdbapi.com/apikey.aspx';

  Uri _uri(Map<String, String> params) => Uri.https('www.omdbapi.com', '/', {...params, 'apikey': key!});

  /// Null when there is no such thing. It says so with a page like any other.
  Future<Json?> _get(Map<String, String> params, Duration keepFor, Ask ask) async {
    final data = asMap(
      await api.getCached(
        queue,
        _uri(params),
        cacheKey: 'omdb ${Uri(queryParameters: params)}',
        keepFor: keepFor,
        cancel: ask.cancel,
        priority: ask.priority,
        retries: ask.retries,
      ),
    );
    return data?['Response'] == 'True' ? data : null;
  }

  @override
  Future<void> check() => api.getJson(queue, _uri(const {'i': 'tt0111161'}), retries: 0);

  /// What it doesn't know is "N/A".
  static String? _text(Object? value) => value == 'N/A' ? null : asText(value);
  static int? _number(Object? value) => int.tryParse(RegExp(r'\d+').stringMatch(_text(value) ?? '') ?? '');
  static List<String> _parts(Object? value) => _text(value)?.split(', ') ?? const [];

  @override
  Future<SearchPage<ScreenTitle>> search(ItemType type, String text, int offset, Ask ask, {int? year}) async {
    final page = offset ~/ 10 + 1;
    final data = await _get(
      {'s': text, 'type': type == ItemType.show ? 'series' : 'movie', 'page': '$page', if (year != null) 'y': '$year'},
      TitleSource.searchFor,
      ask,
    );
    final rows = maps(data?['Search']);
    final total = _number(data?['totalResults']) ?? rows.length;
    return SearchPage(
      [for (final row in rows) ?_title(type, row)],
      total: total,
      query: SearchQuery(text, source: name, year: year),
      // It has no more than a hundred pages.
      nextOffset: rows.isNotEmpty && page * 10 < total && page < 100 ? page * 10 : null,
    );
  }

  static ScreenTitle? _title(ItemType type, Json row) => _titleOf(
    type,
    _text(row['Title']),
    {TitleDb.imdb: _digits(row['imdbID'])},
    credit: type == ItemType.movie ? _text(row['Director']) ?? '' : '',
    date: _date(_text(row['Released'])) ?? '${_number(row['Year']) ?? ''}',
    image: _text(row['Poster']),
    minutes: _number(row['Runtime']),
    genres: _parts(row['Genre']),
  );

  static const _months = 'JanFebMarAprMayJunJulAugSepOctNovDec';

  /// "16 Jul 2010".
  static String? _date(String? text) {
    final m = RegExp(r'^(\d{1,2}) ([A-Z][a-z]{2}) (\d{4})$').firstMatch(text ?? '');
    final month = m == null ? -1 : _months.indexOf(m[2]!);
    if (month < 0) return null;
    return '${m![3]}-${'${month ~/ 3 + 1}'.padLeft(2, '0')}-${m[1]!.padLeft(2, '0')}';
  }

  @override
  Future<TitleDetails?> details(ScreenTitle title, Ask ask) async {
    final number = title.numbers[TitleDb.imdb];
    if (number == null) return null;
    final id = _imdbId(number);
    final data = await _get({'i': id}, TitleSource.lookupFor, ask);
    if (data == null) return null;
    final type = switch (data['Type']) {
      'series' => ItemType.show,
      'movie' => ItemType.movie,
      // An episode, or a game.
      _ => null,
    };
    final found = type == null ? null : _title(type, data);
    if (found == null) return null;
    return TitleDetails(
      found,
      source: (label: name, url: 'https://www.omdbapi.com'),
      about: _text(data['Plot']) ?? '',
      cast: [for (final who in _parts(data['Actors'])) (name: who, role: '')],
      facts: [
        for (final rating in maps(data['Ratings']))
          if ((asText(rating['Source']), asText(rating['Value'])) case (final who?, final score?))
            (who == 'Internet Movie Database' ? 'IMDb' : who, score),
        ..._list('Written by', _parts(data['Writer'])),
        ..._list('Country', _parts(data['Country'])),
        ..._list('Language', _parts(data['Language'])),
        if (_text(data['Awards']) case final awards?) ('Awards', awards),
      ],
      seasons: [
        for (var season = 1; season <= (_number(data['totalSeasons']) ?? 0); season++)
          Season(season, () => _episodes(id, season)),
      ],
      web: _official(_text(data['Website'])),
    );
  }

  Future<List<Episode>> _episodes(String id, int season) async {
    final data = await _get({'i': id, 'Season': '$season'}, TitleSource.lookupFor, _asked);
    return [
      for (final one in maps(data?['Episodes']))
        if (_number(one['Episode']) case final number?)
          Episode(season, number, _text(one['Title']) ?? 'Episode $number', date: _text(one['Released'])),
    ];
  }
}

/// TVmaze has shows only, and wants no key: https://www.tvmaze.com/api
class TvMaze extends TitleSource {
  TvMaze(this._api);

  final ApiClient _api;

  /// Twenty requests in ten seconds are allowed.
  final queue = RequestQueue(const Duration(milliseconds: 500), source: 'TVmaze');

  @override
  String get name => queue.source;

  Future<Object?> _get(
    String path,
    Map<String, Object> params,
    Duration keepFor,
    Ask ask, {
    Object? Function(Object? answer)? pick,
  }) => _api.getCached(
    queue,
    Uri.https('api.tvmaze.com', '/$path', params),
    keepFor: keepFor,
    cancel: ask.cancel,
    priority: ask.priority,
    retries: ask.retries,
    pick: pick,
  );

  @override
  Future<SearchPage<ScreenTitle>> search(ItemType type, String text, int offset, Ask ask, {int? year}) async {
    final rows = maps(await _get('search/shows', {'q': text}, TitleSource.searchFor, ask));
    final items = [
      for (final row in rows)
        if (_title(asMap(row['show']) ?? const {}) case final show? when year == null || show.year == year) show,
    ];
    // These are its ten best. It has no further pages.
    return SearchPage(
      items,
      total: items.length,
      query: SearchQuery(text, source: name, year: year),
    );
  }

  static ScreenTitle? _title(Json show) {
    final elsewhere = asMap(show['externals']);
    return _titleOf(
      ItemType.show,
      asText(show['name']),
      {TitleDb.tvmaze: asInt(show['id']), TitleDb.imdb: _digits(elsewhere?['imdb'])},
      credit: asText(asMap(show['network'])?['name']) ?? asText(asMap(show['webChannel'])?['name']) ?? '',
      date: asText(show['premiered']),
      image: asText(asMap(show['image'])?['original']) ?? asText(asMap(show['image'])?['medium']),
      minutes: asInt(show['averageRuntime']) ?? asInt(show['runtime']),
      genres: asStrings(show['genres']),
    );
  }

  @override
  Future<TitleDetails?> details(ScreenTitle title, Ask ask) async {
    final numbers = title.numbers;
    final id = numbers[TitleDb.tvmaze] ?? await _byImdb(numbers[TitleDb.imdb], ask);
    if (id == null) return null;
    final show =
        asMap(
          await _get(
            'shows/$id',
            {
              'embed[]': ['episodes', 'seasons', 'cast'],
            },
            TitleSource.lookupFor,
            ask,
            pick: _slim,
          ),
        ) ??
        const {};
    final found = _title(show);
    if (found == null) return null;
    final inside = asMap(show['_embedded']);
    final episodes = <int, List<Episode>>{};
    for (final one in maps(inside?['episodes'])) {
      final season = asInt(one['season']), number = asInt(one['number']);
      if (season == null || number == null) continue;
      (episodes[season] ??= []).add(
        Episode(
          season,
          number,
          asText(one['name']) ?? 'Episode $number',
          date: asText(one['airdate']),
          minutes: asInt(one['runtime']),
        ),
      );
    }
    final names = {for (final season in maps(inside?['seasons'])) asInt(season['number']): asText(season['name'])};
    final country = asMap(asMap(show['network'])?['country']) ?? asMap(asMap(show['webChannel'])?['country']);
    final score = asDouble(asMap(show['rating'])?['average']);
    return TitleDetails(
      found,
      source: (label: name, url: asText(show['url']) ?? TitleDb.tvmaze.pageOf(ItemType.show, id)),
      about: _plain(show['summary']),
      cast: [
        for (final one in maps(inside?['cast']).take(_most))
          if (asText(asMap(one['person'])?['name']) case final who?)
            (name: who, role: asText(asMap(one['character'])?['name']) ?? ''),
      ],
      facts: [
        if (score != null) ('Score', _outOfTen(score, name)),
        ..._list('Country', [?asText(country?['name'])]),
        ..._list('Language', [?asText(show['language'])]),
        if (asText(show['status']) case final status?) ('Status', status),
      ],
      seasons: [
        for (final MapEntry(key: number, value: list) in episodes.entries)
          Season(
            number,
            () async => list,
            // Some are named, such as "Part One". Others just say the number or the title again.
            name: {'$number', found.title}.contains(names[number]) ? null : names[number],
            count: list.length,
            date: list.first.date,
          ),
      ],
      web: _official(show['officialSite']),
    );
  }

  Future<int?> _byImdb(int? number, Ask ask) async {
    if (number == null) return null;
    try {
      return asInt(asMap(await _get('lookup/shows', {'imdb': _imdbId(number)}, TitleSource.lookupFor, ask))?['id']);
    } on CatalogException catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  /// Long shows come with a megabyte of pictures and summaries of episodes.
  static Object? _slim(Object? answer) {
    final show = asMap(answer);
    final inside = asMap(show?['_embedded']);
    if (show == null || inside == null) return answer;
    return {
      ...show,
      '_embedded': {
        ...inside,
        'episodes': [
          for (final one in maps(inside['episodes']))
            {
              for (final field in const ['season', 'number', 'name', 'airdate', 'runtime']) field: one[field],
            },
        ],
      },
    };
  }

  static String _plain(Object? html) => unescapeHtml(
    (asString(html) ?? '').replaceAll(RegExp(r'</?(p|br)\b[^>]*>'), ' ').replaceAll(RegExp('<[^>]*>'), ''),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// What Wikipedia and Wikidata know. It takes more requests and shows less, but
/// it wants no key and hardly misses anything.
class WikipediaTitles extends TitleSource {
  WikipediaTitles(this._catalog);

  final Catalog _catalog;

  @override
  String get name => 'Wikipedia';

  Future<Json> _data(Map<String, String> params, Ask ask, {Object? Function(Object? answer)? pick}) => _catalog.wikiApi(
    'www.wikidata.org',
    params,
    cancel: ask.cancel,
    priority: ask.priority,
    retries: ask.retries,
    pick: pick,
  );

  @override
  Future<SearchPage<ScreenTitle>> search(ItemType type, String text, int offset, Ask ask, {int? year}) async {
    // A star stands for any letters there, which finds everything but "M*A*S*H".
    final words = [text.replaceAll('*', ' '), ?year].join(' ');
    final data = await _catalog.wikiApi(
      'en.wikipedia.org',
      {
        'action': 'query',
        'generator': 'search',
        'gsrsearch': 'hastemplate:"Infobox ${type == ItemType.show ? 'television' : 'film'}" $words',
        'gsrlimit': '20',
        'gsrprop': 'redirecttitle',
        'gsroffset': '$offset',
        'prop': 'pageimages|pageprops|description|extracts',
        'exintro': '1',
        'explaintext': '1',
        'exsentences': '1',
        'exlimit': 'max',
        'ppprop': 'wikibase_item',
        'piprop': 'thumbnail',
        'pithumbsize': '500',
        'pilimit': 'max',
        'pilicense': 'any',
      },
      cancel: ask.cancel,
      priority: ask.priority,
      retries: ask.retries,
    );
    final pages = maps(asMap(data['query'])?['pages'])
      ..sort((a, b) => (asInt(a['index']) ?? 0).compareTo(asInt(b['index']) ?? 0));
    // It looks through whole articles, best first. What one is about is in its
    // names, its description and its first sentence. One word in a name has to
    // do when nothing has them all, as in "Dune movie". Spaces don't count:
    // people write "Spiderman".
    String told(Json page, List<String> fields) =>
        normalize([for (final field in fields) ?page[field]].join(' ')).replaceAll(' ', '');
    const names = ['title', 'redirecttitle'];
    var fitting = pages.where((page) => containsWords(told(page, [...names, 'description', 'extract']), text)).toList();
    if (fitting.isEmpty) {
      fitting = pages.where((page) => normalize(text).split(' ').any(told(page, names).contains)).toList();
    }
    final next = fitting.lastOrNull == pages.lastOrNull ? asInt(asMap(data['continue'])?['gsroffset']) : null;
    final items = [for (final page in fitting) ?_fromPage(type, page)];
    return SearchPage(
      items,
      total: offset + items.length + (next == null ? 0 : 1),
      query: SearchQuery(text, source: name, year: year),
      nextOffset: next,
    );
  }

  /// "Dune (2021 film)" is called "Dune".
  static final _suffix = RegExp(
    r'\s*\([^()]*\b(film|movie|TV|television|series|miniseries|serial|show|program|programme|special)\b[^()]*\)$',
    caseSensitive: false,
  );
  static final _year = RegExp(r'\b(18|19|20)\d{2}\b');
  static final _director = RegExp(r'\b(?:film|movie|documentary|directed) by (.+)$', caseSensitive: false);

  // The same boxes are on pages about several films, about the making of one,
  // and among the shows about films for television.
  static final _notOne = RegExp(r'^(lists?|production|development) of |\(film series\)$', caseSensitive: false);
  static final _several = RegExp(r'\b(films|series|trilogy|franchise|group of)\b', caseSensitive: false);
  static final _oneFilm = RegExp(r'\b(film|movie)\b(?! (series|trilogy|franchise))', caseSensitive: false);
  static final _forTelevision = RegExp(r'\b(TV|television) (film|movie)\b|\bfilm\)$', caseSensitive: false);

  static ScreenTitle? _fromPage(ItemType type, Json page) {
    final name = asText(page['title']) ?? '';
    // "2010 film by Christopher Nolan".
    final words = asText(page['description']) ?? '';
    final isOther = type == ItemType.show
        ? _forTelevision.hasMatch('$words $name')
        : _several.hasMatch(words) && !_oneFilm.hasMatch(words);
    if (isOther || _notOne.hasMatch(name)) return null;
    return _titleOf(
      type,
      asText(name.replaceFirst(_suffix, '')),
      {TitleDb.wikidata: _digits(asMap(page['pageprops'])?['wikibase_item'])},
      credit: type == ItemType.movie ? (_director.firstMatch(words)?[1] ?? '') : '',
      date:
          _year.stringMatch(words) ??
          _year.stringMatch(_suffix.stringMatch(name) ?? '') ??
          // "Dune: Part Two is a 2024 American epic space opera film".
          _year.stringMatch(asString(page['extract']) ?? ''),
      image: asString(asMap(page['thumbnail'])?['source']),
    );
  }

  /// The number Wikidata has for something that is known by another one.
  Future<int?> _find(ScreenTitle title, Ask ask) async {
    final numbers = title.numbers;
    final known = [
      if (numbers[TitleDb.imdb] case final number?) 'P345=${_imdbId(number)}',
      if (numbers[TitleDb.tmdb] case final number?) '${title.type == ItemType.show ? 'P4983' : 'P4947'}=$number',
      if (numbers[TitleDb.tvmaze] case final number?) 'P8600=$number',
    ];
    if (known.isEmpty) return null;
    final data = await _data({
      'action': 'query',
      'list': 'search',
      'srsearch': 'haswbstatement:${known.join('|')}',
      'srlimit': '1',
    }, ask);
    return _digits(maps(asMap(data['query'])?['search']).firstOrNull?['title']);
  }

  /// What Wikidata keeps about films and shows, by what it calls it.
  static const _properties = {
    'P345', 'P4947', 'P4983', 'P8600', // IMDb, TMDB (movies and shows), TVmaze
    'P577', 'P580', 'P582', // published, begun, ended
    'P57', 'P170', 'P161', 'P725', 'P449', // director, creator, cast, voices, channel
    'P136', 'P495', 'P364', 'P2047', // genre, country, language, minutes
    'P2437', 'P1113', // seasons, episodes
    // Not P856, the website: too often somebody has put an advertisement there.
  };

  Future<Json> _entity(int number, Ask ask) => _data(
    {
      'action': 'wbgetentities',
      'ids': 'Q$number',
      'props': 'labels|claims|sitelinks',
      'languages': 'en|mul',
      'sitefilter': {'enwiki', '${ask.language}wiki'}.join('|'),
    },
    ask,
    pick: _slim,
  );

  /// All of what it knows about one film can take a third of a megabyte.
  static Object? _slim(Object? answer) {
    final entity = asMap(asMap(asMap(answer)?['entities'])?.values.firstOrNull);
    final claims = asMap(entity?['claims']);
    return {
      'label': _label(entity),
      'sites': {
        for (final site in (asMap(entity?['sitelinks'])?.values ?? const <Object?>[]).map(asMap))
          ?asString(site?['site']): site?['title'],
      },
      for (final property in _properties) property: _values(maps(claims?[property])),
    };
  }

  /// Those marked as the best where there are any, otherwise all that aren't
  /// marked as outdated.
  static List<Object> _values(List<Json> claims) {
    final best = claims.where((c) => c['rank'] == 'preferred').toList();
    return [
      for (final claim in best.isEmpty ? claims.where((c) => c['rank'] != 'deprecated') : best)
        if (asMap(asMap(claim['mainsnak'])?['datavalue']) case final data?) ?_value(data['value']),
    ];
  }

  static Object? _value(Object? value) {
    if (value is! Map) return asText(value);
    if (asString(value['amount']) case final amount?) return num.tryParse(amount)?.round();
    if (asString(value['time']) case final time? when time.length > 10) {
      // "+2010-07-08T00:00:00Z", of which only as much counts as is certain.
      final certain = switch (asInt(value['precision']) ?? 0) {
        >= 11 => 10,
        10 => 7,
        9 => 4,
        _ => 0,
      };
      return asText(time.substring(1, certain + 1));
    }
    return asString(value['id']);
  }

  static String? _label(Object? entity) {
    final labels = asMap(asMap(entity)?['labels']);
    return asText(asMap(labels?['en'])?['value']) ?? asText(asMap(labels?['mul'])?['value']);
  }

  @override
  Future<TitleDetails?> details(ScreenTitle title, Ask ask) async {
    final number = title.numbers[TitleDb.wikidata] ?? await _find(title, ask);
    if (number == null) return null;
    final entity = await _entity(number, ask);
    List<Object?> all(String property) => asList(entity[property]);
    int? count(String property) => all(property).map(asInt).firstOrNull;
    String? day(String property) => (all(property).whereType<String>().toList()..sort()).firstOrNull;

    final isMovie = all('P4947').isNotEmpty;
    var isShow = const ['P4983', 'P8600', 'P2437', 'P1113'].any((property) => all(property).isNotEmpty);
    if (isShow == isMovie) isShow = title.type == ItemType.show;
    final type = isShow ? ItemType.show : ItemType.movie;

    // People, places and languages come as numbers too.
    const most = {'P57': 3, 'P170': 3, 'P161': 12, 'P725': 12, 'P449': 2, 'P136': 5, 'P495': 3, 'P364': 3};
    final wanted = {
      for (final MapEntry(key: property, value: limit) in most.entries)
        ...all(property).whereType<String>().take(limit),
    };
    final sites = asMap(entity['sites']);
    Future<WikiSummary?> article(String language) async {
      final page = asText(sites?['${language}wiki']);
      if (page == null) return null;
      return _catalog.introduction(language, page, anyImage: true, cancel: ask.cancel, priority: ask.priority);
    }

    final [labels, own, english] = await Future.wait<Object?>([
      if (wanted.isEmpty)
        Future.value()
      else
        _data({
          'action': 'wbgetentities',
          'ids': wanted.take(50).join('|'),
          'props': 'labels',
          'languages': 'en|mul',
        }, ask),
      if (ask.language != 'en') article(ask.language) else Future.value(),
      article('en'),
    ]);
    final text = (own ?? english) as WikiSummary?;
    // Posters are only in the English one. Others show the cast, or a logo.
    final poster = ((english ?? own) as WikiSummary?)?.image;
    final known = asMap(asMap(labels)?['entities']);
    List<String> named(String property) => [
      for (final id in all(property).whereType<String>().take(most[property]!)) ?_label(known?[id]),
    ];

    final found = _titleOf(
      type,
      asText(entity['label']) ??
          asText((asText(sites?['enwiki']) ?? asText(sites?.values.firstOrNull))?.replaceFirst(_suffix, '')) ??
          asText(title.title),
      {
        TitleDb.wikidata: number,
        TitleDb.imdb: _digits(all('P345').firstOrNull),
        TitleDb.tmdb: _digits(all(isShow ? 'P4983' : 'P4947').firstOrNull),
        if (isShow) TitleDb.tvmaze: _digits(all('P8600').firstOrNull),
      },
      credit: named(isShow ? 'P449' : 'P57').join(', '),
      date: isShow ? day('P580') ?? day('P577') : day('P577'),
      image: poster,
      minutes: count('P2047'),
      genres: named('P136'),
    );
    if (found == null) return null;
    // The voices of a film with actors in it are those of its translations.
    final cast = named('P161').isEmpty ? named('P725') : named('P161');
    return TitleDetails(
      found,
      source: (label: name, url: text?.url ?? TitleDb.wikidata.pageOf(type, number)),
      about: text?.extract ?? '',
      cast: [for (final who in cast) (name: who, role: '')],
      facts: [
        ..._list('Created by', named('P170')),
        if (isShow && count('P2437') != null) ('Seasons', '${count('P2437')}'),
        if (isShow && count('P1113') != null) ('Episodes', '${count('P1113')}'),
        ..._list('Country', named('P495')),
        ..._list('Language', named('P364')),
      ],
    );
  }

  /// The numbers a title has in all the databases Wikidata links to.
  Future<Map<TitleDb, int?>> numbersOf(ScreenTitle title, {CancelToken? cancel, int priority = 0}) async {
    final Ask ask = (cancel: cancel, priority: priority, retries: 1, language: 'en');
    final number = title.numbers[TitleDb.wikidata] ?? await _find(title, ask);
    if (number == null) return const {};
    final entity = await _entity(number, ask);
    int? of(String property) => _digits(asList(entity[property]).firstOrNull);
    return {
      TitleDb.wikidata: number,
      TitleDb.imdb: of('P345'),
      TitleDb.tmdb: of(title.type == ItemType.show ? 'P4983' : 'P4947'),
      if (title.type == ItemType.show) TitleDb.tvmaze: of('P8600'),
    };
  }
}

// ----------------------------------------------------------------- in common

const Ask _asked = (cancel: null, priority: 0, retries: 1, language: 'en');

/// As many of the cast as are shown.
const _most = 18;

String _imdbId(int number) => 'tt${'$number'.padLeft(7, '0')}';

/// "tt1375666", "Q25188" or "27205" as a number.
int? _digits(Object? value) => int.tryParse((asString(value) ?? '').replaceFirst(RegExp('^(tt|Q)'), ''));

String _outOfTen(double score, String who) => '${score.toStringAsFixed(1)} of 10 on $who';

List<(String, String)> _list(String label, List<String> values) => [if (values.isNotEmpty) (label, values.join(', '))];

List<({String label, String url})> _official(Object? page) => [
  if (asText(page) case final url? when isWebUrl(url)) (label: 'Official site', url: url),
];

/// Links to a title in the databases that have a number for it.
Map<String, String> linksTo(ItemType type, Map<TitleDb, int?> numbers) => {
  for (final MapEntry(key: db, value: number) in numbers.entries)
    if (number != null) db.name: db.pageOf(type, number),
};

/// Null without a name or any number. The id is the one from IMDb if possible,
/// which most databases know, so that a title is the same wherever it was found.
ScreenTitle? _titleOf(
  ItemType type,
  String? title,
  Map<TitleDb, int?> numbers, {
  String? original,
  String credit = '',
  String? date,
  String? image,
  int? minutes,
  List<String> genres = const [],
}) {
  final id = [
    for (final db in TitleDb.values)
      if (numbers[db] case final number? when number > 0) db.idFor(number),
  ].firstOrNull;
  if (title == null || id == null) return null;
  return ScreenTitle(
    type: type,
    mbid: id,
    title: title,
    disambiguation: original == title ? null : original,
    credit: credit,
    date: asText(date),
    // Wikipedia adds "?utm_source=" and more.
    imageUrl: image != null && isWebUrl(image) ? image.split('?').first : null,
    minutes: minutes != null && minutes > 0 ? minutes : null,
    genres: {
      for (final genre in genres)
        // TMDB has "Action & Adventure".
        for (final one in genre.toLowerCase().split(' & ')) ?_genre(one),
    }.toList(),
    links: linksTo(type, numbers),
    checked: dayOf(DateTime.now()),
  );
}

final _genreEnding = RegExp(r'( (film|movie|tv|television|program|series|anime and manga|related))+$');

/// The databases call the same things by different names. Null for what only
/// tells how something was made, such as "TV movie".
String? _genre(String name) => switch (name.replaceAll('-', ' ').replaceFirst(_genreEnding, '')) {
  'sci fi' => 'science fiction',
  'animated' => 'animation',
  "children's" => 'children',
  'tv' || 'television' || 'web' || 'feature' || '3d' => null,
  final plain => plain.contains('based on') ? null : plain,
};

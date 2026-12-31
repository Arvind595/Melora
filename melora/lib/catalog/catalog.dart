import '../core/json.dart';
import '../models/music.dart';
import 'api_client.dart';
import 'mb_mapping.dart';
import 'mb_query.dart';
import 'request_queue.dart';
import 'titles.dart';

class SearchPage<T extends MusicEntity> {
  const SearchPage(this.items, {required this.total, required this.query, this.nextOffset});
  final List<T> items;
  final int total;
  final SearchQuery query;

  /// Where the next page starts, or null after the last one.
  final int? nextOffset;
}

class Track {
  const Track(this.number, this.song);
  final String number;
  final Song song;
}

class Disc {
  const Disc(this.position, this.tracks, {this.format, this.title});
  final int position;
  final List<Track> tracks;
  final String? format, title;
}

/// A release an individual song appears on.
class Appearance {
  const Appearance(this.album, this.note);
  final Album album;

  /// "1975, Album".
  final String note;
}

class SongDetails {
  const SongDetails(this.song, this.appearances, this.web);
  final Song song;
  final List<Appearance> appearances;
  final List<WebLink> web;
}

class AlbumDetails {
  const AlbumDetails(this.album, this.web, this.relations);
  final Album album;
  final List<WebLink> web;
  final Object? relations;
}

class ReleaseDetails {
  const ReleaseDetails(this.discs, {this.label, this.catalogNumber, this.links = const {}, this.web = const []});
  final List<Disc> discs;
  final String? label, catalogNumber;
  final Map<String, String> links;
  final List<WebLink> web;
}

class ArtistDetails {
  const ArtistDetails(this.artist, this.web, this.relations);
  final Artist artist;
  final List<WebLink> web;
  final Object? relations;
}

class WikiSummary {
  const WikiSummary({required this.extract, required this.url, this.image});
  final String extract, url;
  final String? image;
}

class MatchCandidate {
  const MatchCandidate(this.entity, this.confidence);
  final MusicEntity entity;

  /// 0 to 1.
  final double confidence;
}

/// Everything Melora looks up: MusicBrainz for the catalog, ListenBrainz for
/// what is popular, Wikipedia for a few words and a photo, and [titles] for
/// movies and shows.
class Catalog {
  Catalog(this._api);

  final ApiClient _api;

  late final titles = TitleCatalog(_api, this);

  final musicBrainz = RequestQueue(const Duration(milliseconds: 1100));
  final _listenBrainz = RequestQueue(const Duration(milliseconds: 400));
  final _wikipedia = RequestQueue(const Duration(milliseconds: 250), source: 'Wikipedia');

  static const _searchFor = Duration(hours: 6), _lookupFor = Duration(days: 3), _browseFor = Duration(days: 1);

  Future<Json> _mb(
    String path,
    Map<String, Object> params,
    Duration keepFor, {
    CancelToken? cancel,
    int priority = 0,
  }) async {
    final uri = Uri.https('musicbrainz.org', '/ws/2/$path', {...params, 'fmt': 'json'});
    return asMap(await _api.getCached(musicBrainz, uri, keepFor: keepFor, cancel: cancel, priority: priority)) ??
        const {};
  }

  // ----------------------------------------------------------------- search

  /// Pass the [query] of the previous page to continue it.
  Future<SearchPage<MusicEntity>> search(
    ItemType type,
    String input, {
    int offset = 0,
    int limit = 25,
    SearchQuery? query,
    CancelToken? cancel,
  }) async {
    if (!type.isMusic) return titles.search(type, input, offset: offset, query: query, cancel: cancel);
    var used = query ?? buildSearchQuery(type, input);
    Future<Json> run(SearchQuery q) => _mb(
      type.id,
      {'query': q.text, if (q.simple) 'dismax': 'true', 'limit': '$limit', 'offset': '$offset'},
      _searchFor,
      cancel: cancel,
    );

    var data = await run(used);
    if (asInt(data['count']) == 0 && used.simple && offset == 0) {
      final plain = plainQuery(used);
      if (plain.text.isNotEmpty) data = await run(used = plain);
    }
    final rows = maps(data[_resultsField[type]!]);
    final items = [for (final row in rows) ?entityFrom(type, row)];
    final total = asInt(data['count']) ?? items.length;
    final next = offset + rows.length;
    return SearchPage(items, total: total, query: used, nextOffset: rows.isNotEmpty && next < total ? next : null);
  }

  static const _resultsField = {
    ItemType.song: 'recordings',
    ItemType.album: 'release-groups',
    ItemType.artist: 'artists',
  };

  /// Out of what MusicBrainz sends, which is only music.
  static MusicEntity? entityFrom(ItemType type, Json row) => switch (type) {
    ItemType.song => songFrom(row),
    ItemType.album => albumFrom(row),
    ItemType.artist => artistFrom(row),
    ItemType.movie || ItemType.show => null,
  };

  /// Search results as MusicBrainz sends them, for telling candidates apart.
  Future<List<Json>> rows(
    ItemType type,
    String query, {
    bool simple = false,
    int limit = 25,
    CancelToken? cancel,
  }) async {
    final data = await _mb(
      type.id,
      {'query': query, if (simple) 'dismax': 'true', 'limit': '$limit'},
      _searchFor,
      cancel: cancel,
      priority: -1,
    );
    return maps(data[_resultsField[type]!]);
  }

  /// The ids of things that MusicBrainz knows under these links to other
  /// services. Links it doesn't know are left out.
  Future<Map<String, String>> idsByLink(ItemType type, List<String> urls, {CancelToken? cancel}) async {
    // Albums are linked from their releases.
    final target = type == ItemType.album ? 'release' : type.id;
    final Json data;
    try {
      data = await _mb('url', {'resource': urls, 'inc': '$target-rels'}, _lookupFor, cancel: cancel, priority: -1);
    } on CatalogException catch (error) {
      if (error.status == 404) return const {};
      rethrow;
    }
    // A single link is answered with the link itself, several with a list.
    final found = {
      for (final url in data.containsKey('urls') ? maps(data['urls']) : [data])
        for (final relation in maps(url['relations']))
          if ((asString(url['resource']), asString(asMap(relation[target])?['id'])) case (final link?, final id?))
            link: id,
    };
    if (type != ItemType.album || found.isEmpty) return found;
    final rows = await this.rows(type, 'reid:(${found.values.toSet().join(' OR ')})', limit: 100, cancel: cancel);
    final groupOf = {
      for (final row in rows)
        for (final release in maps(row['releases'])) asString(release['id']): asString(row['id']),
    };
    return {for (final MapEntry(key: link, value: release) in found.entries) link: ?groupOf[release]};
  }

  Future<Map<String, MusicEntity>> byIds(ItemType type, List<String> ids, {CancelToken? cancel}) async {
    final field = switch (type) {
      ItemType.song => 'rid',
      ItemType.album => 'rgid',
      ItemType.artist => 'arid',
      ItemType.movie || ItemType.show => null,
    };
    if (field == null) return titles.byIds(type, ids, cancel: cancel);
    final found = await rows(type, '$field:(${ids.join(' OR ')})', limit: 100, cancel: cancel);
    return {for (final row in found) asString(row['id']) ?? '': ?entityFrom(type, row)};
  }

  // ---------------------------------------------------------------- lookups

  Future<SongDetails> song(String mbid, {CancelToken? cancel, int priority = 0}) async {
    final data = await _mb(
      'recording/$mbid',
      {'inc': 'artist-credits+releases+release-groups+isrcs+url-rels+genres+tags'},
      _lookupFor,
      cancel: cancel,
      priority: priority,
    );
    final song = songFrom(data);
    if (song == null) throw const CatalogException('This is no longer in the music database.', status: 404);
    return SongDetails(song, _appearances(data), splitLinks(data['relations']).web);
  }

  static List<Appearance> _appearances(Json recording) {
    final earliest = <String, Json>{};
    for (final release in maps(recording['releases'])) {
      final id = asString(asMap(release['release-group'])?['id']);
      if (id == null) continue;
      final known = earliest[id];
      if (known == null || _date(release).compareTo(_date(known)) < 0) earliest[id] = release;
    }
    final releases = earliest.values.toList()..sort((a, b) => _date(a).compareTo(_date(b)));
    return [
      for (final release in releases)
        if (albumFrom({
              ...asMap(release['release-group'])!,
              'title': asMap(release['release-group'])!['title'] ?? release['title'],
              'artist-credit': release['artist-credit'] ?? recording['artist-credit'],
              'releases': [release],
            })
            case final album?)
          Appearance(
            album,
            ['${yearOf(asString(release['date'])) ?? ''}', album.kind].where((s) => s.isNotEmpty).join(', '),
          ),
    ];
  }

  static String _date(Json release) =>
      asText(release['date']) ?? asText(asMap(release['release-group'])?['first-release-date']) ?? '9999';

  Future<AlbumDetails> album(String mbid, {CancelToken? cancel, int priority = 0}) async {
    final data = await _mb(
      'release-group/$mbid',
      {'inc': 'artist-credits+releases+genres+tags+url-rels'},
      _lookupFor,
      cancel: cancel,
      priority: priority,
    );
    final album = albumFrom(data);
    if (album == null) throw const CatalogException('This is no longer in the music database.', status: 404);
    return AlbumDetails(album, splitLinks(data['relations']).web, data['relations']);
  }

  /// The track list of an album, from the release that best represents it.
  Future<ReleaseDetails> release(Album album, {CancelToken? cancel}) async {
    final id = album.releaseMbid;
    if (id == null) return const ReleaseDetails([]);
    final data = await _mb(
      'release/$id',
      {'inc': 'recordings+artist-credits+release-groups+url-rels+labels'},
      _lookupFor,
      cancel: cancel,
    );
    final discs = [
      for (final medium in maps(data['media']))
        Disc(
          asInt(medium['position']) ?? 1,
          [for (final track in maps(medium['tracks'])) ?_track(track, album, data)],
          format: asText(medium['format']),
          title: asText(medium['title']),
        ),
    ];
    final info = maps(data['label-info']).where((l) => asText(asMap(l['label'])?['name']) != null).firstOrNull;
    final links = splitLinks(data['relations']);
    return ReleaseDetails(
      discs,
      label: asText(asMap(info?['label'])?['name']),
      catalogNumber: asText(info?['catalog-number']),
      links: links.services,
      web: links.web,
    );
  }

  static Track? _track(Json track, Album album, Json release) {
    final recording = asMap(track['recording']);
    final id = asString(recording?['id']);
    final title = asText(track['title']) ?? asText(recording?['title']);
    if (recording == null || id == null || title == null) return null;
    final credit = track['artist-credit'] ?? recording['artist-credit'] ?? release['artist-credit'];
    return Track(
      asText(track['number']) ?? '${asInt(track['position']) ?? ''}',
      Song(
        mbid: id,
        title: title,
        credit: creditText(credit),
        artists: creditArtists(credit),
        album: album.title,
        albumMbid: album.mbid,
        releaseMbid: asString(release['id']),
        albumType: album.primaryType,
        date: asText(recording['first-release-date']) ?? asText(release['date']) ?? album.date,
        lengthMs: asInt(track['length']) ?? asInt(recording['length']),
        genres: topGenres(recording),
      ),
    );
  }

  Future<ArtistDetails> artist(String mbid, {CancelToken? cancel, int priority = 0}) async {
    final data = await _mb(
      'artist/$mbid',
      {'inc': 'url-rels+genres+tags'},
      _lookupFor,
      cancel: cancel,
      priority: priority,
    );
    final artist = artistFrom(data);
    if (artist == null) throw const CatalogException('This is no longer in the music database.', status: 404);
    return ArtistDetails(artist, splitLinks(data['relations']).web, data['relations']);
  }

  /// One page (up to 100) of everything an artist released.
  Future<({List<Album> albums, int total, int? next})> discography(
    String artistMbid, {
    int offset = 0,
    CancelToken? cancel,
  }) async {
    final data = await _mb(
      'release-group',
      {'artist': artistMbid, 'limit': '100', 'offset': '$offset', 'inc': 'artist-credits'},
      _browseFor,
      cancel: cancel,
    );
    final rows = maps(data['release-groups']);
    final total = asInt(data['release-group-count']) ?? rows.length;
    final next = offset + rows.length;
    return (
      albums: [for (final row in rows) ?albumFrom(row)],
      total: total,
      next: rows.isNotEmpty && next < total ? next : null,
    );
  }

  /// An artist's most-played songs on ListenBrainz.
  Future<List<Song>> popularSongs(Artist artist, {CancelToken? cancel}) async {
    final uri = Uri.https('api.listenbrainz.org', '/1/popularity/top-recordings-for-artist/${artist.mbid}');
    final rows = maps(await _api.getCached(_listenBrainz, uri, keepFor: _browseFor, retries: 1, cancel: cancel));
    return [
      for (final row in rows)
        if ((asString(row['recording_mbid']), asText(row['recording_name'])) case (final id?, final title?))
          Song(
            mbid: id,
            title: title,
            credit: asText(row['artist_name']) ?? artist.title,
            artists: [
              for (final artistId in asStrings(row['artist_mbids']))
                ArtistRef(
                  artistId,
                  artistId == artist.mbid ? artist.title : asText(row['artist_name']) ?? artist.title,
                ),
            ],
            album: asText(row['release_name']),
            releaseMbid: asText(row['caa_release_mbid']) ?? asText(row['release_mbid']),
            lengthMs: asInt(row['length']),
            listens: asInt(row['total_listen_count']),
          ),
    ];
  }

  // -------------------------------------------------------------- Wikipedia

  /// A short introduction, found through the links on MusicBrainz.
  Future<WikiSummary?> wiki(Object? relations, String language, {CancelToken? cancel, int priority = 0}) async {
    final target = await _article(maps(relations), language, cancel, priority);
    return target == null ? null : introduction(target.language, target.title, cancel: cancel, priority: priority);
  }

  /// How the article called [title] begins. With [anyImage] its picture may also
  /// be one that isn't free, which is what posters are.
  Future<WikiSummary?> introduction(
    String language,
    String title, {
    bool anyImage = false,
    CancelToken? cancel,
    int priority = 0,
  }) async {
    final data = await wikiApi(
      '$language.wikipedia.org',
      {
        'action': 'query',
        'prop': 'extracts|pageimages|info',
        'exintro': '1',
        'explaintext': '1',
        'piprop': 'thumbnail',
        'pithumbsize': '600',
        if (anyImage) 'pilicense': 'any',
        'inprop': 'url',
        'redirects': '1',
        'titles': title,
      },
      cancel: cancel,
      priority: priority,
    );
    final page = maps(asMap(data['query'])?['pages']).firstOrNull;
    if (page == null || page['missing'] == true) return null;
    final image = asString(asMap(page['thumbnail'])?['source']);
    return WikiSummary(
      extract: trimExtract(asString(page['extract']) ?? ''),
      url: asString(page['fullurl']) ?? Uri.https('$language.wikipedia.org', '/wiki/$title').toString(),
      image: image != null && isWebUrl(image) ? image : null,
    );
  }

  Future<({String language, String title})?> _article(
    List<Json> relations,
    String language,
    CancelToken? cancel,
    int priority,
  ) async {
    String? address(String type) => [
      for (final r in relations)
        if (r['type'] == type) ?asString(asMap(r['url'])?['resource']),
    ].firstOrNull;

    final id = RegExp(r'Q\d+').firstMatch(address('wikidata') ?? '')?[0];
    if (id != null) {
      final data = await wikiApi(
        'www.wikidata.org',
        {
          'action': 'wbgetentities',
          'ids': id,
          'props': 'sitelinks',
          'sitefilter': language == 'en' ? 'enwiki' : '${language}wiki|enwiki',
        },
        cancel: cancel,
        priority: priority,
      );
      final sites = asMap(asMap(asMap(data['entities'])?[id])?['sitelinks']);
      for (final code in {language, 'en'}) {
        final title = asText(asMap(sites?['${code}wiki'])?['title']);
        if (title != null) return (language: code, title: title);
      }
    }
    final direct = Uri.tryParse(address('wikipedia') ?? '');
    if (direct == null || !direct.host.endsWith('.wikipedia.org') || direct.pathSegments.length < 2) return null;
    return (language: direct.host.split('.').first, title: direct.pathSegments.skip(1).join('/').replaceAll('_', ' '));
  }

  /// Asks Wikipedia in one of its languages, or Wikidata.
  Future<Json> wikiApi(
    String host,
    Map<String, String> params, {
    CancelToken? cancel,
    int priority = 0,
    int retries = 1,
    Object? Function(Object? answer)? pick,
  }) async {
    final uri = Uri.https(host, '/w/api.php', {'format': 'json', 'formatversion': '2', ...params});
    return asMap(
          await _api.getCached(
            _wikipedia,
            uri,
            keepFor: const Duration(days: 7),
            retries: retries,
            cancel: cancel,
            priority: priority,
            pick: pick,
          ),
        ) ??
        const {};
  }

  /// A full lookup of a saved item, run quietly in the background: genres,
  /// exact links and, for artists, a photo.
  Future<MusicEntity> enrich(MusicEntity entity, String wikiLanguage, {CancelToken? cancel}) async {
    switch (entity) {
      case Song():
        return (await song(entity.mbid, cancel: cancel, priority: -5)).song;
      case Album():
        return (await album(entity.mbid, cancel: cancel, priority: -5)).album;
      case Artist():
        final details = await artist(entity.mbid, cancel: cancel, priority: -5);
        try {
          final summary = await wiki(details.relations, wikiLanguage, cancel: cancel, priority: -5);
          return details.artist.copyWith(imageUrl: summary?.image);
        } on CatalogException {
          return details.artist;
        }
      case ScreenTitle():
        return titles.enrich(entity, wikiLanguage, cancel: cancel);
    }
  }

  void close() {
    titles.close();
    musicBrainz.close();
    _listenBrainz.close();
    _wikipedia.close();
  }
}

/// A full stop that isn't the one of "Warner Bros." or "S. S. Rajamouli".
final _sentenceEnd = RegExp(r'(?<!\b(?:[A-Z]|Bros|Dr|Jr|Mr|Mrs|Ms|No|Sr|St|vs))\. ');

/// Whole sentences adding up to at most [max] characters.
String trimExtract(String text, {int max = 700}) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= max) return clean;
  final cut = clean.substring(0, max);
  final end = cut.lastIndexOf(_sentenceEnd);
  return end > max / 2 ? cut.substring(0, end + 1) : '${cut.trimRight()}…';
}

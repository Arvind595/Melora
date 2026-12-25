/// Turns MusicBrainz JSON into the app's entities.
library;

import '../core/json.dart';
import '../core/text.dart';
import '../models/music.dart';
import '../players/services.dart';

typedef Json = Map<String, Object?>;

List<Json> maps(Object? value) => [for (final entry in asList(value)) ?asMap(entry)];

String creditText(Object? credit) =>
    maps(credit).map((c) => '${c['name'] ?? ''}${c['joinphrase'] ?? ''}').join().trim();

List<ArtistRef> creditArtists(Object? credit) {
  final seen = <String>{};
  return [
    for (final entry in maps(credit))
      if (asMap(entry['artist']) case {'id': final String id, 'name': final String name})
        if (seen.add(id)) ArtistRef(id, name),
  ];
}

/// Genres when there are any, otherwise the most-voted tags.
List<String> topGenres(Json source, {int limit = 5}) {
  final genres = maps(source['genres']);
  final list = (genres.isNotEmpty ? genres : maps(source['tags']))
      .where((t) => t['name'] is String && (asInt(t['count']) ?? 0) >= 0)
      .toList();
  final order = {for (final (i, t) in list.indexed) t: i};
  list.sort((a, b) {
    final votes = (asInt(b['count']) ?? 0).compareTo(asInt(a['count']) ?? 0);
    return votes != 0 ? votes : order[a]!.compareTo(order[b]!);
  });
  return [for (final t in list.take(limit)) (t['name']! as String).toLowerCase()];
}

const _weakKinds = {
  'Compilation',
  'Live',
  'DJ-mix',
  'Mixtape/Street',
  'Remix',
  'Demo',
  'Interview',
  'Spokenword',
  'Audiobook',
  'Audio drama',
  'Field recording',
};

/// How good an answer a release is to "which album is this song from?".
int _releaseRank(Json release) {
  var score = switch (release['status']) {
    'Official' => 4,
    'Bootleg' => -3,
    _ => 0,
  };
  final group = asMap(release['release-group']);
  score += switch (group?['primary-type']) {
    'Album' => 3,
    'Single' || 'EP' => 2,
    _ => 0,
  };
  return score + (asStrings(group?['secondary-types']).any(_weakKinds.contains) ? -3 : 1);
}

String _dateOrder(Object? date) => date is String && date.length >= 4 ? date : '9999';

/// The release that best represents a recording or album: official, original.
Json? pickRelease(Object? releases) {
  Json? best;
  for (final release in maps(releases)) {
    if (best == null) {
      best = release;
      continue;
    }
    final rank = _releaseRank(release).compareTo(_releaseRank(best));
    if (rank > 0 || (rank == 0 && _dateOrder(release['date']).compareTo(_dateOrder(best['date'])) < 0)) {
      best = release;
    }
  }
  return best;
}

Song? songFrom(Json r) {
  final id = asString(r['id']), title = asText(r['title']);
  if (id == null || title == null) return null;
  final release = pickRelease(r['releases']);
  final group = asMap(release?['release-group']);
  return Song(
    mbid: id,
    title: title,
    disambiguation: asText(r['disambiguation']),
    genres: topGenres(r),
    links: splitLinks(r['relations']).services,
    credit: creditText(r['artist-credit']),
    artists: creditArtists(r['artist-credit']),
    album: asText(group?['title']) ?? asText(release?['title']),
    albumMbid: asText(group?['id']),
    releaseMbid: asText(release?['id']),
    albumType: asText(group?['primary-type']),
    date: asText(r['first-release-date']) ?? asText(release?['date']),
    lengthMs: asInt(r['length']),
    isrcs: asStrings(r['isrcs']),
    video: r['video'] == true,
    score: asInt(r['score']) ?? 0,
  );
}

Album? albumFrom(Json g) {
  final id = asString(g['id']), title = asText(g['title']);
  if (id == null || title == null) return null;
  return Album(
    mbid: id,
    title: title,
    disambiguation: asText(g['disambiguation']),
    genres: topGenres(g),
    links: splitLinks(g['relations']).services,
    credit: creditText(g['artist-credit']),
    artists: creditArtists(g['artist-credit']),
    primaryType: asText(g['primary-type']),
    secondaryTypes: asStrings(g['secondary-types']),
    date: asText(g['first-release-date']),
    releaseCount: asInt(g['count']) ?? (g['releases'] is List ? asList(g['releases']).length : null),
    releaseMbid: asText(pickRelease(g['releases'])?['id']),
  );
}

Artist? artistFrom(Json a) {
  final id = asString(a['id']), name = asText(a['name']);
  if (id == null || name == null) return null;
  final area = asMap(a['area']);
  final life = asMap(a['life-span']);
  return Artist(
    mbid: id,
    title: name,
    disambiguation: asText(a['disambiguation']),
    genres: topGenres(a),
    links: splitLinks(a['relations']).services,
    sortName: asText(a['sort-name']),
    artistType: asText(a['type']),
    country: asText(a['country']) ?? asStrings(area?['iso-3166-1-codes']).firstOrNull,
    area: asText(area?['name']),
    beginArea: asText(asMap(a['begin-area'])?['name']),
    begin: asText(life?['begin']),
    end: asText(life?['end']),
    ended: life?['ended'] == true,
  );
}

// -------------------------------------------------------- merging versions

final _weakVersion = RegExp(
  r'\b(live|remix|demo|instrumental|karaoke|acoustic|edit|version|cover|rehearsal)\b',
  caseSensitive: false,
);

double _songQuality(Song song) {
  var quality = song.score / 25;
  if (song.albumType == 'Album') {
    quality += 2;
  } else if (song.albumType != null) {
    quality += 1;
  }
  if (song.video) quality -= 2;
  if (_weakVersion.hasMatch(song.disambiguation ?? '')) quality -= 3;
  if (RegExp(r'\b(live|remix|karaoke|instrumental)\b', caseSensitive: false).hasMatch(song.title)) quality -= 1;
  return quality;
}

/// Collapses near-identical recordings (one song on many compilations,
/// remasters and live albums) into one result. The search ranking is kept, and
/// the best-looking version stands for the group.
List<Song> mergeVersions(Iterable<Song> songs) {
  final groups = <String, List<Song>>{};
  for (final song in songs) {
    (groups['${normalize(baseTitle(song.title))}|${normalize(song.credit)}'] ??= []).add(song);
  }
  return [
    for (final group in groups.values)
      if (group.length == 1) group.single else _representative(group),
  ];
}

Song _representative(List<Song> group) {
  var best = group.first;
  for (final song in group.skip(1)) {
    final order = _songQuality(song).compareTo(_songQuality(best));
    if (order > 0 || (order == 0 && _dateOrder(song.date).compareTo(_dateOrder(best.date)) < 0)) best = song;
  }
  final dates = [for (final s in group) ?s.date]..sort();
  return best.copyWith(
    date: dates.firstOrNull,
    versionIds: [
      for (final s in group)
        if (s.versionIds.isEmpty) s.mbid else ...s.versionIds,
    ],
  );
}

// ------------------------------------------------------------- discography

/// Sections of an artist page, in display order.
enum DiscographySection {
  albums('Albums'),
  eps('EPs'),
  singles('Singles'),
  soundtracks('Soundtracks'),
  live('Live'),
  compilations('Compilations'),
  other('Other');

  const DiscographySection(this.label);
  final String label;

  static DiscographySection of(Album album) {
    final kinds = album.secondaryTypes;
    if (kinds.contains('Soundtrack')) return soundtracks;
    if (kinds.contains('Live')) return live;
    if (kinds.contains('Compilation')) return compilations;
    if (kinds.isNotEmpty) return other;
    return switch (album.primaryType) {
      'Album' => albums,
      'EP' => eps,
      'Single' => singles,
      _ => other,
    };
  }
}

// ------------------------------------------------------------------- links

typedef WebLink = ({String label, String url});

const _linkNames = {
  'official homepage': 'Official website',
  'wikidata': 'Wikidata',
  'wikipedia': 'Wikipedia',
  'discogs': 'Discogs',
  'allmusic': 'AllMusic',
  'video channel': 'Video channel',
  'lyrics': 'Lyrics',
  'bandcamp': 'Bandcamp',
  'songkick': 'Songkick',
  'setlistfm': 'setlist.fm',
  'last.fm': 'Last.fm',
  'imdb': 'IMDb',
  'other databases': 'Database',
};

/// Splits MusicBrainz' links into exact ones for music services and the rest.
({Map<String, String> services, List<WebLink> web}) splitLinks(Object? relations) {
  final services = <String, String>{};
  final web = <WebLink>[];
  final seen = <String>{};
  final all = maps(relations);
  // Links marked as ended are only used when there is no current one.
  for (final relation in [...all.where((r) => r['ended'] != true), ...all.where((r) => r['ended'] == true)]) {
    final url = asString(asMap(relation['url'])?['resource']);
    final type = asString(relation['type']) ?? '';
    if (url == null || !isWebUrl(url) || !seen.add(url)) continue;
    final service = serviceIdForUrl(url);
    if (service != null) {
      services.putIfAbsent(service, () => url);
    } else if (type != 'image') {
      web.add((label: _linkNames[type] ?? Uri.parse(url).host.replaceFirst('www.', ''), url: url));
    }
  }
  return (services: services, web: web);
}

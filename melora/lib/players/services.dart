import '../core/json.dart';
import '../models/music.dart';

/// Music services the app can open. Each has a search address, so every song,
/// album and artist can be opened even when MusicBrainz has no exact link.
/// Add a service here and it appears in Settings automatically.
class MusicService {
  const MusicService({
    required this.id,
    required this.name,
    required this.short,
    required this.color,
    required this.search,
    this.hosts,
    this.androidPackage,
    this.appUri,
    this.isPlayer = true,
    this.enabledByDefault = true,
    this.template,
  });

  final String id, name;

  /// One or two letters for the badge.
  final String short;
  final int color;

  /// Matches the host names of exact links found on MusicBrainz.
  final String? hosts;
  final String? androidPackage;

  /// False for information sites such as lyrics.
  final bool isPlayer;
  final bool enabledByDefault;

  final String Function(String query, ItemType type, String region) search;

  /// An address that opens the desktop app instead of the website.
  final String Function(String query)? appUri;

  /// Set for services the user added: a URL with placeholders.
  final String? template;

  bool get isCustom => template != null;
}

String _q(String value) => Uri.encodeComponent(value);

String _byType(ItemType type, String song, String album, String artist) => switch (type) {
  ItemType.album => album,
  ItemType.artist => artist,
  _ => song,
};

const _amazonHosts = {
  'in': 'music.amazon.in',
  'gb': 'music.amazon.co.uk',
  'de': 'music.amazon.de',
  'fr': 'music.amazon.fr',
  'it': 'music.amazon.it',
  'es': 'music.amazon.es',
  'jp': 'music.amazon.co.jp',
  'ca': 'music.amazon.ca',
  'au': 'music.amazon.com.au',
  'br': 'music.amazon.com.br',
  'mx': 'music.amazon.com.mx',
};

final List<MusicService> builtInServices = [
  MusicService(
    id: 'spotify',
    name: 'Spotify',
    short: 'S',
    color: 0xff1db954,
    hosts: r'(^|\.)spotify\.com$',
    androidPackage: 'com.spotify.music',
    search: (q, type, _) => 'https://open.spotify.com/search/${_q(q)}/${_byType(type, 'tracks', 'albums', 'artists')}',
    appUri: (q) => 'spotify:search:${_q(q)}',
  ),
  MusicService(
    // music.youtube.com has to be tried before the wider youtube.com pattern.
    id: 'youtube-music',
    name: 'YouTube Music',
    short: 'YM',
    color: 0xffff0033,
    hosts: r'^music\.youtube\.com$',
    androidPackage: 'com.google.android.apps.youtube.music',
    search: (q, _, _) => 'https://music.youtube.com/search?q=${_q(q)}',
  ),
  MusicService(
    id: 'youtube',
    name: 'YouTube',
    short: 'YT',
    color: 0xffe62117,
    hosts: r'^((www|m)\.)?(youtube\.com|youtu\.be)$',
    androidPackage: 'com.google.android.youtube',
    search: (q, _, _) => 'https://www.youtube.com/results?search_query=${_q(q)}',
  ),
  MusicService(
    id: 'apple-music',
    name: 'Apple Music',
    short: 'A',
    color: 0xfffa243c,
    hosts: r'^(music|itunes|geo\.music)\.apple\.com$',
    androidPackage: 'com.apple.android.music',
    search: (q, _, region) => 'https://music.apple.com/${region.isEmpty ? 'us' : region}/search?term=${_q(q)}',
  ),
  MusicService(
    id: 'amazon-music',
    name: 'Amazon Music',
    short: 'am',
    color: 0xff00a8e1,
    hosts: r'^music\.amazon\.',
    androidPackage: 'com.amazon.mp3',
    search: (q, _, region) => 'https://${_amazonHosts[region] ?? 'music.amazon.com'}/search/${_q(q)}',
  ),
  MusicService(
    id: 'deezer',
    name: 'Deezer',
    short: 'D',
    color: 0xffa238ff,
    hosts: r'(^|\.)deezer\.com$',
    androidPackage: 'deezer.android.app',
    search: (q, type, _) => 'https://www.deezer.com/search/${_q(q)}/${_byType(type, 'track', 'album', 'artist')}',
  ),
  MusicService(
    id: 'tidal',
    name: 'TIDAL',
    short: 'T',
    color: 0xff2b2b2b,
    hosts: r'(^|\.)tidal\.com$',
    androidPackage: 'com.aspiro.tidal',
    search: (q, _, _) => 'https://listen.tidal.com/search?q=${_q(q)}',
  ),
  MusicService(
    id: 'soundcloud',
    name: 'SoundCloud',
    short: 'SC',
    color: 0xffff5500,
    hosts: r'(^|\.)soundcloud\.com$',
    androidPackage: 'com.soundcloud.android',
    search: (q, _, _) => 'https://soundcloud.com/search?q=${_q(q)}',
  ),
  MusicService(
    id: 'jiosaavn',
    name: 'JioSaavn',
    short: 'JS',
    color: 0xff1fa898,
    hosts: r'(^|\.)(jiosaavn|saavn)\.com$',
    androidPackage: 'com.jio.media.jiobeats',
    search: (q, _, _) => 'https://www.jiosaavn.com/search/${_q(q)}',
  ),
  MusicService(
    id: 'gaana',
    name: 'Gaana',
    short: 'G',
    color: 0xffe72c30,
    hosts: r'(^|\.)gaana\.com$',
    androidPackage: 'com.gaana',
    search: (q, _, _) => 'https://gaana.com/search/${_q(q)}',
  ),
  MusicService(
    id: 'bandcamp',
    name: 'Bandcamp',
    short: 'bc',
    color: 0xff1da0c3,
    hosts: r'(^|\.)bandcamp\.com$',
    androidPackage: 'com.bandcamp.android',
    enabledByDefault: false,
    search: (q, _, _) => 'https://bandcamp.com/search?q=${_q(q)}',
  ),
  MusicService(
    id: 'genius',
    name: 'Genius lyrics',
    short: 'G',
    color: 0xffffe600,
    isPlayer: false,
    hosts: r'(^|\.)genius\.com$',
    androidPackage: 'com.genius.android',
    search: (q, _, _) => 'https://genius.com/search?q=${_q(q)}',
  ),
  MusicService(
    id: 'lastfm',
    name: 'Last.fm',
    short: 'fm',
    color: 0xffd51007,
    isPlayer: false,
    hosts: r'(^|\.)last\.fm$',
    androidPackage: 'fm.last.android',
    enabledByDefault: false,
    search: (q, type, _) => 'https://www.last.fm/search/${_byType(type, 'tracks', 'albums', 'artists')}?q=${_q(q)}',
  ),
];

/// JustWatch translates its addresses. Countries it has no page for get the one
/// of the United States, which still finds everything.
String _justWatch(String region) => switch (region) {
  'gb' => 'uk/search',
  'de' || 'at' || 'ch' => '$region/Suche',
  'fr' || 'be' => '$region/recherche',
  'es' || 'mx' || 'ar' || 'cl' || 'co' || 'pe' || 've' || 'ec' || 'uy' => '$region/buscar',
  'br' || 'pt' => '$region/busca',
  'it' => 'it/cerca',
  'tr' => 'tr/arama',
  'fi' => 'fi/etsi',
  'ee' => 'ee/otsing',
  'jp' => 'jp/検索',
  'kr' => 'kr/검색',
  _ when _plainJustWatch.contains(region) => '$region/search',
  _ => 'us/search',
};

const _plainJustWatch = {
  ...{'ae', 'au', 'bg', 'ca', 'dk', 'eg', 'fj', 'gh', 'gr', 'hk', 'id', 'ie', 'il', 'in', 'ke', 'kw', 'lt', 'lv'},
  ...{'my', 'ng', 'nl', 'no', 'nz', 'om', 'ph', 'pk', 'pl', 'qa', 'ro', 'sa', 'se', 'sg', 'th', 'tw', 'za'},
};

/// Where movies and shows open. JustWatch tells which apps have them. The sites
/// after it are the databases, whose ids are those of [TitleDb].
final List<MusicService> titleServices = [
  MusicService(
    id: 'justwatch',
    name: 'JustWatch',
    short: 'JW',
    color: 0xfffbc500,
    androidPackage: 'com.justwatch.justwatch',
    search: (q, _, region) => 'https://www.justwatch.com/${_justWatch(region)}?q=${_q(q)}',
  ),
  MusicService(
    id: 'trailer',
    name: 'Trailer on YouTube',
    short: 'YT',
    color: 0xffe62117,
    androidPackage: 'com.google.android.youtube',
    search: (q, _, _) => 'https://www.youtube.com/results?search_query=${_q('$q trailer')}',
  ),
  MusicService(
    id: 'imdb',
    name: 'IMDb',
    short: 'IM',
    color: 0xfff5c518,
    isPlayer: false,
    androidPackage: 'com.imdb.mobile',
    search: (q, _, _) => 'https://www.imdb.com/find/?q=${_q(q)}',
  ),
  MusicService(
    id: 'tmdb',
    name: 'TMDB',
    short: 'TM',
    color: 0xff01b4e4,
    isPlayer: false,
    search: (q, type, _) => 'https://www.themoviedb.org/search/${type.id}?query=${_q(q)}',
  ),
  MusicService(
    id: 'tvmaze',
    name: 'TVmaze',
    short: 'TV',
    color: 0xff3c948b,
    isPlayer: false,
    search: (q, _, _) => 'https://www.tvmaze.com/search?q=${_q(q)}',
  ),
];

final Map<String, MusicService> _byId = {for (final s in builtInServices) s.id: s};

MusicService? builtInService(String id) => _byId[id];

/// A service the user added: a search URL with {query}, {title} or {artist}.
class CustomService {
  const CustomService({required this.id, required this.name, required this.template, required this.color});
  final String id, name, template;
  final int color;

  static final _placeholder = RegExp(r'\{(query|title|artist)\}');

  static bool isValidTemplate(String template) =>
      _placeholder.hasMatch(template) && isWebUrl(template.replaceAll(_placeholder, 'x'));

  MusicService toService() {
    final letters = name.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    return MusicService(
      id: id,
      name: name,
      short: letters.isEmpty ? '?' : String.fromCharCodes(letters.runes.take(2)),
      color: color,
      template: template,
      search: (q, _, _) => template.replaceAll('{query}', _q(q)),
    );
  }

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'template': template, 'color': colorToHex(color)};

  static List<CustomService> listFrom(Object? json) => [
    for (final entry in asList(json))
      if (asMap(entry)
          case {'id': final String id, 'name': final String name, 'template': final String template} && final map
          when isValidTemplate(template))
        CustomService(
          id: id,
          name: name,
          template: template,
          color: colorFromJson(map['color']) ?? MusicSet.defaultColor,
        ),
  ];
}

class ServicePref {
  const ServicePref(this.id, {required this.enabled});
  final String id;
  final bool enabled;
}

/// How the user wants music opened.
class LinkPreferences {
  const LinkPreferences({
    required this.services,
    required this.customServices,
    required this.defaultService,
    required this.region,
  });

  /// Built-in services in the user's order.
  final List<ServicePref> services;
  final List<CustomService> customServices;
  final String defaultService;

  /// Two-letter country code for services with national stores.
  final String region;

  /// Enabled services in order, the user's own ones after the built-in players.
  List<MusicService> enabled({required bool players}) => [
    for (final pref in services)
      if (pref.enabled)
        if (_byId[pref.id] case final service? when service.isPlayer == players) service,
    if (players)
      for (final custom in customServices) custom.toService(),
  ];
}

class ServiceLink {
  const ServiceLink({required this.service, required this.url, required this.exact, this.appUri});
  final MusicService service;
  final String url;

  /// True when the link goes straight to the item rather than to a search.
  final bool exact;

  /// Opens the desktop app, where the service has one.
  final String? appUri;
}

/// The words sent to a service's search: "Title Artist", the artist's name, or
/// a movie with its year.
String searchTermFor(MusicEntity entity) => switch (entity) {
  Artist() => entity.title,
  ScreenTitle() => '${entity.title} ${entity.year ?? ''}'.trim(),
  _ => '${entity.title} ${_mainArtist(entity)}'.trim(),
};

String _mainArtist(MusicEntity entity) => entity.artists.firstOrNull?.name ?? entity.credit;

ServiceLink linkFor(MusicService service, MusicEntity entity, String region) {
  final exact = entity.links[service.id];
  if (exact != null) {
    return ServiceLink(
      service: service,
      url: exact,
      exact: true,
      appUri: service.id == 'spotify' ? spotifyUri(exact) : null,
    );
  }
  final query = searchTermFor(entity);
  final template = service.template;
  final url = template == null
      ? service.search(query, entity.type, region)
      : template
            .replaceAll('{query}', _q(query))
            .replaceAll('{title}', _q(entity.title))
            .replaceAll('{artist}', _q(entity.type == ItemType.artist ? entity.title : _mainArtist(entity)));
  return ServiceLink(service: service, url: url, exact: false, appUri: service.appUri?.call(query));
}

List<ServiceLink> linksFor(MusicEntity entity, LinkPreferences prefs, {required bool players}) => [
  if (entity is ScreenTitle)
    for (final service in titleServices)
      if (service.isPlayer == players)
        // A database that doesn't know it is no use. IMDb knows nearly all.
        if (players || service.id == 'imdb' || entity.links.containsKey(service.id))
          linkFor(service, entity, prefs.region),
  if (entity is! ScreenTitle)
    for (final service in prefs.enabled(players: players)) linkFor(service, entity, prefs.region),
];

/// Where the main Open button goes: the default service, or the first enabled one.
ServiceLink? primaryLink(MusicEntity entity, LinkPreferences prefs) {
  final links = linksFor(entity, prefs, players: true);
  for (final link in links) {
    if (link.service.id == prefs.defaultService) return link;
  }
  return links.firstOrNull;
}

/// Turns an open.spotify.com address into a spotify: one for the desktop app.
String? spotifyUri(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !RegExp(r'(^|\.)spotify\.com$').hasMatch(uri.host)) return null;
  final parts = uri.pathSegments.where((p) => p.isNotEmpty && !p.startsWith('intl-')).toList();
  if (parts.length < 2 || !const ['track', 'album', 'artist', 'playlist'].contains(parts[0])) return null;
  return 'spotify:${parts[0]}:${parts[1]}';
}

String? serviceIdForUrl(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  if (host.isEmpty) return null;
  for (final service in builtInServices) {
    if (service.hosts case final hosts? when RegExp(hosts).hasMatch(host)) return service.id;
  }
  return null;
}

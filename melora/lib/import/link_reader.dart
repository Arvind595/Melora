import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../catalog/api_client.dart' show userAgent;
import '../catalog/request_queue.dart' show CancelToken, CancelledException;
import '../core/fetch.dart';
import '../core/json.dart';
import '../core/text.dart';
import '../core/titles.dart';
import '../models/described.dart';
import '../models/music.dart';
import '../models/title_ids.dart';
import '../players/services.dart';
import 'web_page.dart';

/// Why a link could not be read, in words for the user.
class LinkException implements Exception {
  const LinkException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads what is behind a link shared from another app: one song, an album, an
/// artist or a whole playlist. It opens the same public page a browser would,
/// and needs no account with the service.
class LinkReader {
  LinkReader({http.Client? client, this.region = 'us'}) : _http = client ?? http.Client();

  final http.Client _http;

  /// Store to ask at Apple when a link doesn't name one.
  final String region;

  static final _address = RegExp(
    r'''https?://[^\s<>"'“”’)\]}]+|\bspotify:(?:track|album|artist|playlist):[A-Za-z0-9]{10,}''',
    caseSensitive: false,
  );

  /// The first link in what was shared or pasted.
  static String? linkIn(String text) => _address.firstMatch(text)?[0]?.replaceFirst(RegExp(r'[.,;:!?]+$'), '');

  /// The pages of music services take a few megabytes at most.
  static const _largestPage = 8 * 1024 * 1024;

  /// Whether [text] is a link with at most a few words around it, rather than a
  /// list of songs in which links occur.
  static bool isLink(String text) =>
      linkIn(text) != null && linesOf(text).length <= 4 && linesOf(text).where(_isBare).length < 2;

  /// Whether [text] is several songs copied at once: a link on each line.
  static bool isListOfLinks(String text) => linesOf(text).length > 1 && linesOf(text).every(_isBare);

  static List<String> linesOf(String text) => [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  static bool _isBare(String line) => linkIn(line) == line;

  /// A link without what apps add for counting, so that the same song always has
  /// the same address.
  static String plain(String link) {
    final Uri uri;
    try {
      uri = _uri(link);
    } on LinkException {
      return link;
    }
    final host = uri.host.toLowerCase();
    if (host.endsWith('spotify.com')) {
      final parts = uri.pathSegments.where((p) => p.isNotEmpty && !p.startsWith('intl-') && p != 'embed').toList();
      return Uri.https('open.spotify.com', '/${parts.join('/')}').toString();
    }
    if (host == 'youtu.be' && uri.pathSegments.isNotEmpty) {
      return 'https://www.youtube.com/watch?v=${uri.pathSegments.first}';
    }
    if (host.endsWith('youtube.com')) {
      final kept = {
        for (final key in const ['v', 'list']) key: ?uri.queryParameters[key],
      };
      return uri.replace(host: host == 'm.youtube.com' ? 'www.youtube.com' : host, queryParameters: kept).toString();
    }
    return link;
  }

  /// [subject] is what some apps send along with the text.
  Future<DescribedList> read(String text, {String? subject, CancelToken? cancel}) async {
    final link = linkIn(text);
    if (link == null) throw const LinkException('There is no link in this.');
    final around = _WordsAround(text.replaceFirst(link, ' '), subject);
    try {
      return await _read(await _unshorten(_uri(link), cancel), cancel, around);
    } on LinkException {
      // The page keeps quiet, but the app said what it was sharing.
      final said = around.describe(link);
      if (said != null) return DescribedList([said], source: _nameOf(Uri.parse(link)), isPlaylist: false);
      rethrow;
    }
  }

  static Uri _uri(String link) {
    if (link.toLowerCase().startsWith('spotify:')) {
      return Uri.parse('https://open.spotify.com/${link.substring(8).replaceAll(':', '/')}');
    }
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host.isEmpty) throw const LinkException('This link is incomplete.');
    return uri;
  }

  /// What to call the place a link leads to: "Spotify", or its address.
  static String nameOf(String link) {
    try {
      return _nameOf(_uri(link));
    } on LinkException {
      return 'the web';
    }
  }

  static String _nameOf(Uri uri) {
    final service = serviceIdForUrl('$uri');
    if (service != null) return builtInService(service)!.name;
    return TitleDb.ofPage('$uri')?.db.label ?? uri.host.replaceFirst('www.', '');
  }

  Future<DescribedList> _read(Uri uri, CancelToken? cancel, _WordsAround around) async {
    if (TitleDb.ofPage('$uri') case (:final db, :final number, :final type)?) {
      // The number is enough. An IMDb link doesn't tell movies from shows, but
      // what is found with it does.
      return DescribedList(
        [Described(type: type ?? ItemType.movie, title: '', mbid: db.idFor(number), url: '$uri')],
        source: db.label,
        isPlaylist: false,
      );
    }
    final host = uri.host.toLowerCase();
    bool on(String domain) => host == domain || host.endsWith('.$domain');
    if (on('spotify.com')) return _spotify(uri, cancel);
    if (on('music.apple.com') || on('itunes.apple.com')) return _apple(uri, cancel);
    if (on('youtube.com') || host == 'youtu.be') return _youtube(uri, cancel);
    if (on('musicbrainz.org')) return _musicBrainz(uri);
    if (on('soundcloud.com')) return _soundCloud(uri, cancel);
    if (on('last.fm')) return _lastFm(uri, cancel);
    return _anyPage(uri, cancel);
  }

  // ---------------------------------------------------------------- Spotify

  Future<DescribedList> _spotify(Uri uri, CancelToken? cancel) async {
    final parts = uri.pathSegments
        .where((p) => p.isNotEmpty && !p.startsWith('intl-') && p != 'embed' && p != 'user')
        .toList();
    final at = parts.indexWhere(const ['track', 'album', 'artist', 'playlist'].contains);
    if (at < 0 || at + 1 >= parts.length) {
      throw const LinkException('This Spotify link is not a song, album, artist or playlist.');
    }
    final kind = parts[at], id = parts[at + 1];
    final address = 'https://open.spotify.com/$kind/$id';
    // The page that websites embed. It lists up to 100 songs.
    final page = await _page(Uri.parse('https://open.spotify.com/embed/$kind/$id'), cancel);
    final entity = findMaps(
      page.script('__NEXT_DATA__'),
      (m) => m['type'] == kind && (asText(m['title']) ?? asText(m['name'])) != null,
    ).firstOrNull;
    if (entity == null) {
      throw LinkException(
        kind == 'playlist'
            ? 'Spotify doesn’t show this playlist. Make it public in Spotify, or export it as a file.'
            : 'Spotify doesn’t show what is behind this link.',
      );
    }
    final title = (asText(entity['title']) ?? asText(entity['name']))!;
    String clean(String? names) => (names ?? '').replaceAll('\u00a0', ' ').trim();
    final date = asText(asMap(entity['releaseDate'])?['isoString']);
    final day = date == null || date.length < 10 ? null : date.substring(0, 10);
    switch (kind) {
      case 'track':
        return DescribedList(
          [
            Described(
              title: title,
              artists: [for (final artist in asList(entity['artists'])) ?asText(asMap(artist)?['name'])],
              date: day,
              lengthMs: asInt(entity['duration']),
              url: address,
            ),
          ],
          source: 'Spotify',
          isPlaylist: false,
        );
      case 'artist':
        return DescribedList(
          [Described(type: ItemType.artist, title: title, url: address)],
          source: 'Spotify',
          isPlaylist: false,
        );
    }
    final songs = [
      for (final track in asList(entity['trackList']).map(asMap))
        if (asText(track?['title']) case final name?)
          Described(
            title: name,
            // Names are separated by a comma and a fixed space.
            artists: [
              for (final artist in (asString(track!['subtitle']) ?? '').split(',\u00a0'))
                if (clean(artist).isNotEmpty) clean(artist),
            ],
            album: kind == 'album' ? title : null,
            lengthMs: asInt(track['duration']),
            url: switch (asString(track['uri'])?.split(':')) {
              ['spotify', 'track', final track] => 'https://open.spotify.com/track/$track',
              _ => null,
            },
          ),
    ];
    if (kind == 'album') {
      return DescribedList(
        [
          Described(type: ItemType.album, title: title, artists: [clean(asString(entity['subtitle']))], url: address),
        ],
        source: 'Spotify',
        isPlaylist: false,
      );
    }
    if (songs.isEmpty) throw const LinkException('This playlist is empty.');
    return DescribedList(
      songs,
      title: title,
      source: 'Spotify',
      url: address,
      total: songs.length < 100 ? null : await _spotifyTotal(address, cancel),
    );
  }

  /// The normal page says how many songs there are, the embedded one doesn't.
  Future<int?> _spotifyTotal(String address, CancelToken? cancel) async {
    try {
      final page = await _page(Uri.parse(address), cancel);
      final said = RegExp(r'(\d[\d,. ]*)\s+(?:songs|items)').firstMatch(page.meta('og:description') ?? '')?[1];
      return asInt(page.meta('music:song_count')) ?? int.tryParse((said ?? '').replaceAll(RegExp(r'\D'), ''));
    } on LinkException {
      return null;
    }
  }

  // ------------------------------------------------------------ Apple Music

  Future<DescribedList> _apple(Uri uri, CancelToken? cancel) async {
    final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
    final store = parts.isNotEmpty && parts.first.length == 2 ? parts.first : region;
    final kind = const ['song', 'album', 'artist', 'playlist'].where(parts.contains).firstOrNull;
    final id = (uri.queryParameters['i'] ?? parts.lastOrNull ?? '').replaceFirst(RegExp('^id'), '');
    if (kind == 'playlist') return _applePlaylist(uri, cancel);
    if (kind == null || !RegExp(r'^\d+$').hasMatch(id)) {
      throw const LinkException('This Apple Music link is not a song, album, artist or playlist.');
    }
    final answer = await _json(Uri.https('itunes.apple.com', '/lookup', {'id': id, 'country': store}), cancel);
    final found = [for (final entry in asList(asMap(answer)?['results'])) ?asMap(entry)];
    if (found.isEmpty) throw const LinkException('Apple Music doesn’t have this in your region.');
    return DescribedList([?_appleItem(found.first, store)], source: 'Apple Music', isPlaylist: false);
  }

  static Described? _appleItem(Map<String, Object?> m, String store) {
    final artist = asText(m['artistName']);
    final date = asText(m['releaseDate']);
    final day = date == null || date.length < 10 ? null : date.substring(0, 10);
    switch (m['wrapperType']) {
      case 'artist':
        return Described(
          type: ItemType.artist,
          title: artist!,
          url: 'https://music.apple.com/$store/artist/${m['artistId']}',
        );
      case 'collection':
        return Described(
          type: ItemType.album,
          title: asText(m['collectionName'])!,
          artists: [?artist],
          date: day,
          url: 'https://music.apple.com/$store/album/${m['collectionId']}',
        );
      default:
        final title = asText(m['trackName']);
        if (title == null) return null;
        return Described(
          title: title,
          artists: [?artist],
          album: asText(m['collectionName']),
          date: day,
          lengthMs: asInt(m['trackTimeMillis']),
          url: 'https://music.apple.com/$store/song/${m['trackId']}',
        );
    }
  }

  Future<DescribedList> _applePlaylist(Uri uri, CancelToken? cancel) async {
    final page = await _page(uri.replace(query: ''), cancel);
    final data = page.script('serialized-server-data');
    final songs = [
      for (final row in findMaps(
        data,
        (m) => asText(m['title']) != null && asText(m['artistName']) != null && m['duration'] is num,
      ))
        Described(
          title: asText(row['title'])!,
          artists: [asText(row['artistName'])!],
          album: asText(asMap(asList(row['tertiaryLinks']).firstOrNull)?['title']),
          lengthMs: asInt(row['duration']),
          url: _appleSong(asString(asMap(row['contentDescriptor'])?['url'])),
        ),
    ];
    if (songs.isEmpty) {
      throw const LinkException(
        'Apple Music doesn’t show this playlist. Turn on “Show on My Profile and in Search” for it.',
      );
    }
    final head = findMaps(data, (m) => m['trackCount'] is num && asText(m['title']) != null).firstOrNull;
    return DescribedList(
      songs,
      title: asText(head?['title']) ?? page.meta('og:title')?.replaceFirst(RegExp(r'\s+on Apple Music$'), ''),
      source: 'Apple Music',
      url: '${uri.replace(query: '')}'.replaceFirst(RegExp(r'\?$'), ''),
      total: asInt(head?['trackCount']),
    );
  }

  /// ".../us/album/housewife/6822497770?i=6822497774" as the song's own address.
  static String? _appleSong(String? url) {
    final uri = Uri.tryParse(url ?? '');
    final id = uri?.queryParameters['i'] ?? uri?.pathSegments.lastOrNull;
    if (uri == null || id == null || uri.pathSegments.isEmpty) return url;
    return 'https://music.apple.com/${uri.pathSegments.first}/song/$id';
  }

  // ---------------------------------------------------------------- YouTube

  Future<DescribedList> _youtube(Uri uri, CancelToken? cancel) async {
    final music = uri.host.startsWith('music.');
    final video = uri.host == 'youtu.be'
        ? uri.pathSegments.firstOrNull
        : uri.queryParameters['v'] ??
              (uri.pathSegments.length > 1 && const ['shorts', 'live', 'embed'].contains(uri.pathSegments.first)
                  ? uri.pathSegments[1]
                  : null);
    final list = uri.queryParameters['list'];
    // A video that was opened from a playlist names both. The video is meant.
    if (video != null) return _youtubeVideo(video, music, cancel);
    if (list == null) throw const LinkException('This YouTube link is not a video or a playlist.');
    final page = await _page(Uri.https('www.youtube.com', '/playlist', {'list': list}), cancel, language: 'en');
    final data = page.variable('ytInitialData');
    final songs = <Described>[];
    for (final row in findMaps(
      data,
      (m) =>
          (m['contentType'] == 'LOCKUP_CONTENT_TYPE_VIDEO' && m['contentId'] is String) ||
          (m['videoId'] is String && m['title'] is Map && m['shortBylineText'] is Map),
    )) {
      final id = asString(row['contentId']) ?? asString(row['videoId'])!;
      final texts = [
        for (final m in findMaps(
          row['metadata'] ?? row['shortBylineText'],
          (m) => m['content'] is String || m['text'] is String,
        ))
          (asText(m['content']) ?? asText(m['text']))!,
      ];
      final title =
          asText(asMap(asMap(asMap(row['metadata'])?['lockupMetadataViewModel'])?['title'])?['content']) ??
          [for (final run in asList(asMap(row['title'])?['runs'])) asString(asMap(run)?['text']) ?? ''].join();
      if (title.isEmpty || title == '[Private video]' || title == '[Deleted video]') continue;
      final channel = texts.where((t) => t != title).firstOrNull;
      songs.add(describeVideo(title, channel, url: 'https://${music ? 'music' : 'www'}.youtube.com/watch?v=$id'));
    }
    if (songs.isEmpty) {
      throw const LinkException(
        'YouTube doesn’t show this playlist. Set it to public or unlisted, then share it again.',
      );
    }
    final head = findMaps(data, (m) => m['playlistMetadataRenderer'] is Map).firstOrNull;
    final count = RegExp(r'"(\d[\d,]*) videos"').firstMatch(page.html)?[1];
    return DescribedList(
      songs,
      title: asText(asMap(head?['playlistMetadataRenderer'])?['title']) ?? page.title?.replaceFirst(' - YouTube', ''),
      source: music ? 'YouTube Music' : 'YouTube',
      url: 'https://${music ? 'music' : 'www'}.youtube.com/playlist?list=$list',
      total: int.tryParse((count ?? '').replaceAll(',', '')),
    );
  }

  Future<DescribedList> _youtubeVideo(String id, bool music, CancelToken? cancel) async {
    final address = 'https://www.youtube.com/watch?v=$id';
    final answer = asMap(
      await _json(Uri.https('www.youtube.com', '/oembed', {'url': address, 'format': 'json'}), cancel),
    );
    final title = asText(answer?['title']);
    if (title == null) throw const LinkException('YouTube doesn’t show this video.');
    final url = music ? 'https://music.youtube.com/watch?v=$id' : address;
    return DescribedList(
      [describeVideo(title, asText(answer!['author_name']), url: url)],
      source: music ? 'YouTube Music' : 'YouTube',
      isPlaylist: false,
    );
  }

  static final _videoNoise = RegExp(
    r'\s*[(\[【][^)\]】]*\b(official|oficial|video|vid[eé]o|audio|lyrics?|letra|visuali[sz]er|mv|m/v|hd|hq|4k|full song|clip)\b[^)\]】]*[)\]】]|'
    r'\s+[-–|]?\s*\b(official (music |lyric |hd )?(video|audio)|lyric(s|al)? video|full (video|audio|song)|official mv|video song)\b.*$',
    caseSensitive: false,
  );

  /// Reads a video's title: "Artist - Title (Official Video)", or the way film
  /// songs are named, "Title - Film | Singer | Composer".
  static Described describeVideo(String title, String? channel, {String? url}) {
    final by = (channel ?? '').trim();
    // Channels that YouTube makes for artists have exact titles.
    if (by.endsWith(' - Topic')) {
      return Described(title: title, artists: [by.substring(0, by.length - 8)], url: url);
    }
    final owner = by.replaceFirst(RegExp(r'\s*(VEVO|Official.*|Music|Topic)$', caseSensitive: false), '').trim();
    final parts = [
      for (final part in title.replaceAll(_videoNoise, ' ').split(RegExp(r'\s*[|｜]{1,2}\s*')))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    final main = parts.isEmpty ? title : parts.first;
    final sides = main.split(RegExp(r'\s+[-–—~]\s+|:\s+', unicode: true));
    if (sides.length >= 2) {
      final left = sides.first.trim(), right = sides.skip(1).join(' - ').trim();
      double isOwner(String side) => splitNames(
        side,
      ).fold(similarity(side, owner), (most, name) => similarity(name, owner) > most ? similarity(name, owner) : most);
      if (parts.length == 1 && isOwner(left) >= isOwner(right)) {
        return Described(title: _unquoted(right), artists: splitNames(left), url: url, raw: title);
      }
      if (isOwner(right) > 0.7) {
        return Described(title: _unquoted(left), artists: splitNames(right), url: url, raw: title);
      }
      // Which side is which can't be told. Offer both to the search.
      return Described(title: _unquoted(left), hints: [right, ...parts.skip(1), owner], url: url, raw: title);
    }
    return Described(
      title: _unquoted(main),
      hints: [...parts.skip(1), if (owner.isNotEmpty) owner],
      url: url,
      raw: title,
    );
  }

  static String _unquoted(String text) =>
      text.replaceAll(RegExp(r'^["“‘]+|["”’]+$'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

  // ------------------------------------------------------------ the smaller ones

  Future<DescribedList> _musicBrainz(Uri uri) async {
    final parts = uri.pathSegments;
    final type = ItemType.parse(parts.firstOrNull);
    if (type == null || parts.length < 2) {
      throw const LinkException('This MusicBrainz link is not a song, album or artist.');
    }
    return DescribedList(
      [Described(type: type, title: type.one, mbid: parts[1].toLowerCase())],
      source: 'MusicBrainz',
      isPlaylist: false,
    );
  }

  Future<DescribedList> _soundCloud(Uri uri, CancelToken? cancel) async {
    final address = '${uri.replace(query: '', fragment: '')}'.replaceFirst(RegExp(r'[?#]+$'), '');
    final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
    final answer = asMap(
      await _json(Uri.https('soundcloud.com', '/oembed', {'url': address, 'format': 'json'}), cancel),
    );
    final title = asText(answer?['title']), by = asText(answer?['author_name']);
    if (title == null) throw const LinkException('SoundCloud doesn’t show what is behind this link.');
    final name = by != null && title.endsWith(' by $by') ? title.substring(0, title.length - by.length - 4) : title;
    if (parts.length == 1) {
      return DescribedList(
        [Described(type: ItemType.artist, title: by ?? name, url: address)],
        source: 'SoundCloud',
        isPlaylist: false,
      );
    }
    if (parts.contains('sets')) {
      throw LinkException('SoundCloud doesn’t say which songs are in “$name”. Share them one by one instead.');
    }
    // Uploads are often named "Artist - Title" by someone else.
    return DescribedList([describeVideo(name, by, url: address)], source: 'SoundCloud', isPlaylist: false);
  }

  /// Last.fm escapes some names twice. In others the sign for it is meant.
  static String _decodedTwice(String part) {
    try {
      return Uri.decodeComponent(part);
    } on ArgumentError {
      return part;
    } on FormatException {
      return part;
    }
  }

  /// Everything is in the address: /music/Artist/_/Song.
  Future<DescribedList> _lastFm(Uri uri, CancelToken? cancel) async {
    final parts = [for (final p in uri.pathSegments) _decodedTwice(p.replaceAll('+', ' '))];
    final at = parts.indexOf('music');
    if (at < 0 || parts.length < at + 2) return _anyPage(uri, cancel);
    final artist = parts[at + 1];
    final one = switch (parts.sublist(at + 2)) {
      ['_', final song, ...] => Described(title: song, artists: [artist]),
      [final album, final song, ...] when !album.startsWith('+') => Described(
        title: song,
        artists: [artist],
        album: album,
      ),
      [final album] when !album.startsWith('+') => Described(type: ItemType.album, title: album, artists: [artist]),
      _ => Described(type: ItemType.artist, title: artist),
    };
    return DescribedList([one], source: 'Last.fm', isPlaylist: false);
  }

  // ---------------------------------------------------------------- any page

  Future<DescribedList> _anyPage(Uri uri, CancelToken? cancel) async {
    final page = await _page(uri, cancel);
    final source = _nameOf(uri);
    final address = page.meta('og:url') ?? '${uri.replace(query: '')}'.replaceFirst(RegExp(r'\?$'), '');
    for (final data in page.linkedData) {
      final read = _fromLinkedData(data, source, address);
      if (read != null) return read;
    }
    final one = describePage(page, address);
    if (one == null) {
      throw LinkException('$source doesn’t say what is behind this link. Search for the song by name instead.');
    }
    return DescribedList([one], source: source, isPlaylist: false);
  }

  static DescribedList? _fromLinkedData(Map<String, Object?> data, String source, String address) {
    final kinds = switch (data['@type']) {
      final String kind => [kind],
      final List<Object?> kinds => kinds,
      _ => const <Object?>[],
    };
    final name = asText(data['name']);
    if (name == null) return null;
    List<String> names(Object? by) => switch (by) {
      final String one => splitNames(unescapeHtml(one)),
      final List<Object?> several => [for (final one in several) ...names(one)],
      _ => [if (asText(asMap(by)?['name']) case final one?) unescapeHtml(one)],
    };
    Described song(Map<String, Object?> m, {String? album}) => Described(
      title: unescapeHtml(asText(m['name']) ?? ''),
      artists: names(m['byArtist'] ?? asMap(m['audio'])?['byArtist'] ?? m['author']),
      album: asText(asMap(m['inAlbum'])?['name']) ?? album,
      date: plainDate(m['datePublished']),
      lengthMs: isoDuration(m['duration'] ?? asMap(m['audio'])?['duration']),
      isrc: asText(m['isrcCode']),
      url: asString(m['url']) ?? asString(m['@id']),
    );
    if (kinds.contains('MusicRecording')) {
      final one = song(data);
      if (one.artists.isEmpty) return null;
      return DescribedList(
        [
          Described(
            title: one.title,
            artists: one.artists,
            album: one.album,
            date: one.date,
            lengthMs: one.lengthMs,
            isrc: one.isrc,
            url: address,
          ),
        ],
        source: source,
        isPlaylist: false,
      );
    }
    if (kinds.contains('MusicAlbum')) {
      return DescribedList(
        [
          Described(
            type: ItemType.album,
            title: unescapeHtml(name),
            artists: names(data['byArtist']),
            date: plainDate(data['datePublished']),
            url: address,
          ),
        ],
        source: source,
        isPlaylist: false,
      );
    }
    if (kinds.contains('MusicGroup') || kinds.contains('Person')) {
      return DescribedList(
        [Described(type: ItemType.artist, title: unescapeHtml(name), url: address)],
        source: source,
        isPlaylist: false,
      );
    }
    if (kinds.contains('MusicPlaylist')) {
      final tracks = data['track'] is List ? data['track'] : asMap(data['track'])?['itemListElement'];
      final songs = [
        for (final entry in asList(tracks))
          if (asMap(asMap(entry)?['item'] ?? entry) case final track? when asText(track['name']) != null) song(track),
      ];
      if (songs.isEmpty) return null;
      return DescribedList(
        songs,
        title: unescapeHtml(name),
        source: source,
        url: address,
        total: asInt(data['numTracks']),
      );
    }
    return null;
  }

  static final _tail = RegExp(
    r'\s*(?:[|•·–-]|\bon\b)\s*(?:JioSaavn|Gaana|TIDAL|Deezer|Apple Music|Spotify|SoundCloud|Shazam|Genius( Lyrics)?|Bandcamp|'
    r'Amazon Music|Wynk Music|Hungama|Boomplay|Anghami|Qobuz|Napster|Pandora).*$',
    caseSensitive: false,
  );

  /// Makes sense of the title a page has for link previews.
  static Described? describePage(WebPage page, String address) {
    final raw = page.meta('og:title') ?? page.meta('twitter:title') ?? page.title;
    if (raw == null) return null;
    final kind = page.meta('og:type') ?? '';
    final title = raw.replaceFirst(_tail, '').trim();
    final about = page.meta('og:description') ?? '';
    final type = kind.contains('album')
        ? ItemType.album
        : kind.contains('musician') || kind.contains('artist') || kind.contains('profile')
        ? ItemType.artist
        : ItemType.song;
    if (type == ItemType.artist) return Described(type: type, title: title, url: address);
    Described of(String name, String by) => Described(
      type: type,
      title: name.replaceFirst(RegExp(r'\s+(song|lyrics|album|single|mp3 song)$', caseSensitive: false), '').trim(),
      artists: splitNames(by),
      lengthMs: switch (asInt(page.meta('music:duration'))) {
        final seconds? when seconds > 0 => seconds * 1000,
        _ => null,
      },
      url: address,
    );
    // "Title - Song by A, B", "Title Song by A" and "Title, by A".
    final by = RegExp(
      r'^(.+?)(?:\s+[-–—]\s+(?:song|single|ep|album)|,)?\s+(?:lyrics )?by\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(title);
    if (by != null) return of(by[1]!, by[2]!);
    final sides = title.split(RegExp(r'\s+[-–—]\s+', unicode: true));
    if (sides.length == 2) {
      // Most write the artist first. The description settles it where it can.
      final flipped = about.toLowerCase().contains('by ${sides[1].toLowerCase()}');
      return flipped ? of(sides[0], sides[1]) : of(sides[1], sides[0]);
    }
    final musician = page.meta('music:musician_description') ?? page.meta('twitter:audio:artist_name');
    if (musician != null) return of(title, musician);
    return kind.startsWith('music') ? Described(type: type, title: title, hints: [?asText(about)], url: address) : null;
  }

  // ---------------------------------------------------------------- fetching

  static const _short = {
    'spotify.link',
    'spotify.app.link',
    'spoti.fi',
    'link.tospotify.com',
    'on.soundcloud.com',
    'deezer.page.link',
    'link.deezer.com',
    'dzr.page.link',
    'apple.co',
    'geo.music.apple.com',
    'amzn.to',
    'tidal.link',
    'shz.am',
    'yt.be',
    'bit.ly',
    'tinyurl.com',
  };

  /// Follows a short link to where it leads.
  Future<Uri> _unshorten(Uri uri, CancelToken? cancel) async {
    var at = uri;
    for (var hop = 0; hop < 6 && _short.contains(at.host.toLowerCase()); hop++) {
      final response = await _send(at, cancel, follow: false);
      final next = response.headers['location'];
      if (next != null) {
        at = at.resolve(next);
        continue;
      }
      // Some lead on from inside the page.
      final inside = RegExp(
        r'https://(?:open\.spotify\.com/(?:track|album|artist|playlist)/\w+|music\.apple\.com/[^\s"\\<]+|'
        r'(?:www\.)?deezer\.com/[^\s"\\<]+|soundcloud\.com/[^\s"\\<]+)',
      ).firstMatch(response.body)?[0];
      if (inside == null) break;
      at = Uri.parse(unescapeHtml(inside));
    }
    return at;
  }

  Future<WebPage> _page(Uri uri, CancelToken? cancel, {String? language}) async {
    final response = await _send(uri, cancel, language: language);
    if (response.statusCode == 404) throw LinkException('${_nameOf(uri)} says this no longer exists.');
    if (response.statusCode != 200) {
      throw LinkException('${_nameOf(uri)} didn’t answer (${response.statusCode}). Try again later.');
    }
    return WebPage(utf8.decode(response.bodyBytes, allowMalformed: true));
  }

  Future<Object?> _json(Uri uri, CancelToken? cancel) async {
    final response = await _send(uri, cancel);
    if (response.statusCode != 200) {
      throw LinkException(
        response.statusCode == 429
            ? '${_nameOf(uri)} is busy. Try again in a minute.'
            : '${_nameOf(uri)} doesn’t show what is behind this link.',
      );
    }
    return tryJson(utf8.decode(response.bodyBytes, allowMalformed: true));
  }

  Future<http.Response> _send(Uri uri, CancelToken? cancel, {bool follow = true, String? language}) async {
    if (uri.scheme != 'https' && uri.scheme != 'http') throw const LinkException('This link can’t be opened.');
    try {
      return await fetchWithin(
        _http,
        const Duration(seconds: 25),
        'GET',
        uri,
        follow: follow,
        headers: {
          'User-Agent': userAgent,
          'Accept': '*/*',
          'Accept-Language': '${language ?? Platform.localeName.split('.').first.replaceAll('_', '-')},en;q=0.7',
        },
        largest: _largestPage,
        cancel: cancel?.whenCancelled,
      );
    } on http.RequestAbortedException {
      throw const CancelledException();
    } on TooLargeException {
      throw const LinkException('This link leads to a large file, and not to a song or playlist.');
    } on Exception {
      if (cancel?.isCancelled ?? false) throw const CancelledException();
      throw LinkException('Can’t reach ${_nameOf(uri)}. Check your connection.');
    }
  }
}

/// "Listen to Yellow by Coldplay on Spotify": what apps write around a link.
class _WordsAround {
  _WordsAround(String text, String? subject)
    : _texts = [
        for (final t in [subject ?? '', ...text.split('\n')])
          if (t.trim().isNotEmpty) t.trim(),
      ];
  final List<String> _texts;

  static final _start = RegExp(
    r'''^(?:hey[,!]?\s+)?(?:check (?:this )?out|listen to|i(?:'|’)?m listening to|i used shazam to discover|now playing|🎶|🎵|♫|#nowplaying|'''
    r'''here(?:'|’)?s a song for you(?:…|\.\.\.)?|i found|discover|share|play)\s*:?\s*''',
    caseSensitive: false,
  );

  Described? describe(String url) {
    for (var text in _texts) {
      final introduced = _start.hasMatch(text);
      text = text
          .replaceFirst(_start, '')
          .replaceFirst(LinkReader._tail, '')
          .replaceFirst(RegExp(r'\s*(?:\bat\b|\bon\b|[:.…-])\s*$', caseSensitive: false), '')
          .trim();
      final by = RegExp(r'^["“‘]?(.+?)["”’]?(?:,)?\s+by\s+(.+)$', caseSensitive: false).firstMatch(text);
      if (by != null) return Described(title: by[1]!, artists: splitNames(by[2]!), url: url, raw: text);
      final (:artist, :title, text: _) = parseSmartQuery(text);
      if (artist != null && title != null) {
        return Described(title: title, hints: [artist], url: url, raw: text);
      }
      // "Listen to Kesariya on Amazon Music" names the song and no more.
      if (introduced && text.isNotEmpty) return Described(title: text, url: url, raw: text);
    }
    return null;
  }
}

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../catalog/titles.dart' show splitYear;
import '../core/inflate.dart';
import '../core/json.dart';
import '../core/text.dart';
import '../core/titles.dart';
import '../data/backup.dart';
import '../models/described.dart';
import '../models/music.dart';
import '../models/title_ids.dart';
import 'link_reader.dart';
import 'web_page.dart';

/// What was in a file: lists of songs, or a whole Melora library.
class FileContent {
  const FileContent(this.lists, {this.backup});
  final List<DescribedList> lists;
  final Backup? backup;
}

/// Reads the files that music apps and transfer services write: tables (CSV and
/// text), playlists (M3U, PLS, XSPF, JSPF, WPL), iTunes libraries, and the data
/// that Spotify, Google and Apple hand out on request, also while still zipped.
class FileReader {
  FileReader({this.order = LineOrder.artistTitle});

  /// How lines without a heading are to be read.
  final LineOrder order;

  /// Throws a [FormatException] with a message for the user.
  FileContent read(String name, Uint8List bytes) {
    if (bytes.length > 3 && bytes[0] == 0x50 && bytes[1] == 0x4b) return _readZip(name, bytes);
    return _readText(name, _decode(bytes));
  }

  FileContent _readZip(String name, Uint8List bytes) {
    final lists = <DescribedList>[];
    final plays = <Object?>[];
    for (final (path, content) in _unzip(bytes)) {
      final file = path.split('/').last;
      if (RegExp(r'streaming_?history', caseSensitive: false).hasMatch(file)) {
        plays.addAll(asList(tryJson(_decode(content))));
        continue;
      }
      try {
        final read = _readText(file, _decode(content));
        if (read.backup != null) return read;
        lists.addAll(read.lists);
      } on FormatException {
        // Archives hold much besides playlists.
      }
    }
    if (_mostPlayed(plays) case final most?) lists.add(most);
    if (lists.isEmpty) throw FormatException('There are no song lists in $name.');
    return FileContent(lists);
  }

  FileContent _readText(String name, String text) {
    final dot = name.lastIndexOf('.');
    final title = (dot > 0 ? name.substring(0, dot) : name).replaceAll('_', ' ').trim();
    final extension = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
    final start = text.trimLeft();
    var lists = <DescribedList>[];
    if (start.toLowerCase().startsWith('[playlist]')) {
      lists = [_fromPls(text, title)];
    } else if (start.startsWith('{') || start.startsWith('[')) {
      final json = tryJson(start);
      if (json == null) throw FormatException('$name is damaged or not complete.');
      if (asMap(json)?['format'] is String && asMap(json)?['items'] is List) {
        return FileContent(const [], backup: Backup.parse(text));
      }
      lists = _fromJson(json, title);
    } else if (start.startsWith('<')) {
      lists = _fromXml(start, title);
    } else if (start.startsWith('#EXTM3U') || extension.startsWith('m3u')) {
      lists = [_fromM3u(text, title)];
    } else {
      lists = _fromTable(text, title) ?? [fromLines(text, title: title)];
    }
    lists = [
      for (final list in lists)
        if (list.items.isNotEmpty) list,
    ];
    if (lists.isEmpty) throw FormatException('Melora found no songs in $name.');
    return FileContent(lists);
  }

  /// iTunes writes UTF-16. Everything else is UTF-8, or old enough to be neither.
  static String _decode(Uint8List bytes) {
    if (bytes.length >= 2 && ((bytes[0] == 0xff && bytes[1] == 0xfe) || (bytes[0] == 0xfe && bytes[1] == 0xff))) {
      final little = bytes[0] == 0xff;
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          little ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1],
      ]);
    }
    try {
      final text = utf8.decode(bytes);
      return text.startsWith('\ufeff') ? text.substring(1) : text;
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  // ------------------------------------------------------------------ lines

  /// One song per line, as text or as links. Selecting songs in Spotify on a
  /// computer and copying them gives such a list of links.
  DescribedList fromLines(String text, {String? title, ItemType type = ItemType.song}) {
    final items = <Described>[];
    final words = <String>[];
    void flush() {
      if (words.isEmpty) return;
      for (final line in parseImportText(words.join('\n'), order: type.hasCredit ? order : null)) {
        final dated = type.isMusic ? null : splitYear(line.title, inBrackets: true);
        items.add(
          Described(
            type: type,
            title: dated?.name ?? line.title,
            date: dated?.year.toString(),
            artists: [?line.artist],
            raw: line.raw,
          ),
        );
      }
      words.clear();
    }

    for (final line in text.split(RegExp(r'\r?\n'))) {
      final link = LinkReader.linkIn(line);
      if (link != null && line.trim().length <= link.length + 2) {
        flush();
        items.add(Described(title: '', url: LinkReader.plain(link), raw: link));
      } else {
        words.add(line);
      }
    }
    flush();
    return DescribedList(items, title: title, isPlaylist: title != null);
  }

  // ------------------------------------------------------------------ tables

  static const _columns = {
    'title': [
      'track name', 'song title', 'song name', 'track title', 'video title', 'title', 'song', 'track', 'name', //
      'titel', 'titre', 'titulo', 'nombre', 'trackname', 'master metadata track name', 'song description',
    ],
    'artist': [
      'artist name s',
      'artist names',
      'artist name',
      'artists',
      'artist',
      'artist name 1',
      'track artist',
      'creator', //
      'performer', 'interpret', 'artiste', 'artista', 'artistname', 'album artist', 'channel', 'channel name', 'author',
      'master metadata album artist name', 'directors',
    ],
    'album': [
      'album name', 'album title', 'album', 'release', 'collection', 'albumname', 'container description', //
      'master metadata album album name',
    ],
    'isrc': ['isrc', 'isrc code'],
    'length': [
      'track duration ms', 'duration ms', 'track duration', 'duration', 'length', 'total time', 'time', 'duration s', //
      'duration seconds', 'durationms',
    ],
    'date': ['album release date', 'release date', 'release year', 'year', 'date released'],
    'url': [
      'track uri',
      'spotify uri',
      'spotify track uri',
      'track url',
      'song url',
      'video url',
      'spotify id',
      'spotify track id', //
      'url', 'link', 'uri', 'trackuri', 'track id', 'location',
    ],
    'video': ['video id'],
    'list': ['playlist name', 'playlist', 'list name', 'list', 'folder'],
    'type': ['title type', 'type'],
    'page': ['page'],
  };

  static String _heading(String text) => normalize(text);

  /// Null when the first line is not a heading.
  List<DescribedList>? _fromTable(String text, String title) {
    final first = text.trimLeft().split('\n').take(3).join('\n');
    final separator = [
      '\t',
      ';',
      ',',
    ].reduce((a, b) => a.allMatches(first).length >= b.allMatches(first).length ? a : b);
    // A single column of links or ids has no separator at all.
    final rows = _splitTable(text, separator);
    if (rows.length < 2) return null;
    // Shazam writes its own name above the heading.
    var heading = const <String>[];
    var at = const <String, int>{};
    while (rows.length > 1 && heading.length < 2 && (heading.isEmpty || rows.first.length > 1)) {
      heading = rows.first.map(_heading).toList();
      at = {
        for (final MapEntry(key: field, value: names) in _columns.entries)
          field: ?names.map(heading.indexOf).where((i) => i >= 0).firstOrNull,
      };
      if (at.containsKey('title') || at.containsKey('video') || rows.first.length > 1) break;
      rows.removeAt(0);
      heading = const [];
    }
    if (!at.containsKey('title') && !at.containsKey('video')) return null;
    if (at.length == 1 && heading.length > 1 && !at.containsKey('video')) return null;
    // YouTube Music gives every artist a column.
    final artists = [
      for (final (i, name) in heading.indexed)
        if (RegExp(r'^artist name \d+$').hasMatch(name)) i,
    ];
    final lists = <String, List<Described>>{};
    for (final row in rows.skip(1)) {
      String? cell(String field) => switch (at[field]) {
        final i? when i < row.length => asText(row[i]),
        _ => null,
      };
      final one = _fromFields(
        cell,
        artists: artists.isEmpty
            ? null
            : [
                for (final i in artists)
                  if (i < row.length) ?asText(row[i]),
              ],
      );
      if (one != null) (lists[cell('list') ?? title] ??= []).add(one);
    }
    return [for (final MapEntry(:key, :value) in lists.entries) DescribedList(value, title: key, source: title)];
  }

  static Described? _fromFields(String? Function(String field) cell, {List<String>? artists}) {
    final video = cell('video');
    final title = cell('title');
    if (title == null && video == null) return null;
    final by = cell('artist');
    // Lists from IMDb say "TV Mini Series", and Melora's own tables "TV show".
    final kind = normalize(cell('type') ?? '').replaceAll(' ', '');
    final page = TitleDb.ofPage(cell('url') ?? cell('page') ?? '');
    return Described(
      type: kind.endsWith('series') || kind.endsWith('show')
          ? ItemType.show
          : kind.endsWith('movie') || kind == 'film'
          ? ItemType.movie
          : page == null
          ? ItemType.song
          : page.type ?? ItemType.movie,
      title: title ?? '',
      mbid: page?.db.idFor(page.number),
      artists: artists ?? (by == null ? const [] : _names(by)),
      album: cell('album'),
      isrc: switch (cell('isrc')?.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase()) {
        final code? when code.length == 12 => code,
        _ => null,
      },
      lengthMs: _length(cell('length')),
      date: plainDate(cell('date')),
      url: video != null ? 'https://www.youtube.com/watch?v=$video' : _address(cell('url')),
    );
  }

  /// Exports separate names by semicolon, or by comma as in "Simon, Garfunkel".
  static List<String> _names(String by) => [
    for (final name in by.split(by.contains(';') ? ';' : RegExp(r',\s+')))
      if (name.trim().isNotEmpty) name.trim(),
  ];

  static String? _address(String? value) {
    if (value == null) return null;
    if (isWebUrl(value) || value.startsWith('spotify:')) return LinkReader.plain(value);
    // A bare Spotify id.
    return RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(value) ? 'https://open.spotify.com/track/$value' : null;
  }

  /// "3:45", "225", "225.3" or "225000" in milliseconds.
  static int? _length(String? value) {
    if (value == null) return null;
    final clock = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})(?:\.\d+)?$').firstMatch(value);
    if (clock != null) {
      return (int.parse(clock[1] ?? '0') * 3600 + int.parse(clock[2]!) * 60 + int.parse(clock[3]!)) * 1000;
    }
    final number = double.tryParse(value);
    if (number == null || number <= 0) return isoDuration(value);
    return number < 20000 ? (number * 1000).round() : number.round();
  }

  /// Splits a table with quoted cells, which may themselves hold line breaks.
  static List<List<String>> _splitTable(String text, String separator) {
    final rows = <List<String>>[];
    var row = <String>[], cell = StringBuffer();
    var quoted = false;
    void endCell() {
      row.add(cell.toString().trim());
      cell = StringBuffer();
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c != '"') {
          cell.write(c);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"' && cell.isEmpty) {
        quoted = true;
      } else if (c == separator) {
        endCell();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        endCell();
        if (row.any((cell) => cell.isNotEmpty)) rows.add(row);
        row = [];
      } else {
        cell.write(c);
      }
    }
    endCell();
    if (row.any((cell) => cell.isNotEmpty)) rows.add(row);
    return rows;
  }

  // ------------------------------------------------------------------ JSON

  List<DescribedList> _fromJson(Object? json, String title) {
    final map = asMap(json);
    // Spotify: "Download your data", one file with all playlists.
    if (map?['playlists'] case final List<Object?> playlists) {
      return [
        for (final playlist in playlists.map(asMap))
          DescribedList(
            [
              for (final item in asList(playlist?['items'] ?? playlist?['tracks']))
                if (asMap(item) case final item?) ?_fromObject(asMap(item['track']) ?? item),
            ],
            title: asText(playlist?['name']) ?? title,
            source: 'Spotify',
          ),
      ];
    }
    // Spotify: everything that was liked or followed.
    if (map != null && map['tracks'] is List && (map['albums'] is List || map['artists'] is List)) {
      String? link(Object? uri) => _address(asText(uri));
      return [
        DescribedList(
          [
            for (final track in asList(map['tracks']).map(asMap))
              if (asText(track?['track']) case final name?)
                Described(
                  title: name,
                  artists: [?asText(track!['artist'])],
                  album: asText(track['album']),
                  url: link(track['uri']),
                ),
          ],
          title: 'Liked songs',
          source: 'Spotify',
          isPlaylist: false,
        ),
        DescribedList(
          [
            for (final album in asList(map['albums']).map(asMap))
              if (asText(album?['album']) case final name?)
                Described(
                  type: ItemType.album,
                  title: name,
                  artists: [?asText(album!['artist'])],
                  url: link(album['uri']),
                ),
          ],
          title: 'Saved albums',
          source: 'Spotify',
          isPlaylist: false,
        ),
        DescribedList(
          [
            for (final artist in asList(map['artists']).map(asMap))
              if (asText(artist?['name']) case final name?)
                Described(type: ItemType.artist, title: name, url: link(artist!['uri'])),
          ],
          title: 'Followed artists',
          source: 'Spotify',
          isPlaylist: false,
        ),
      ];
    }
    // JSPF, which ListenBrainz and others write.
    if (asMap(map?['playlist']) case final playlist? when playlist['track'] is List) {
      return [
        DescribedList(
          [
            for (final track in asList(playlist['track']).map(asMap))
              if (asText(track?['title']) case final name?)
                Described(
                  title: name,
                  artists: [?asText(track!['creator'])],
                  album: asText(track['album']),
                  lengthMs: asInt(track['duration']),
                  mbid: _recording(track['identifier']),
                ),
          ],
          title: asText(playlist['title']) ?? title,
          source: asText(playlist['creator']),
        ),
      ];
    }
    if (json is List && _mostPlayed(json) != null) return [_mostPlayed(json)!];
    // Anything else that holds a list of things with a title and an artist.
    final songs = [
      for (final object in findMaps(json, (m) => _fromObject(m)?.artists.isNotEmpty ?? false)) _fromObject(object)!,
    ];
    return [DescribedList(songs, title: asText(map?['name']) ?? asText(map?['title']) ?? title)];
  }

  static Described? _fromObject(Map<String, Object?> object) {
    final byName = {
      for (final key in object.keys) _heading(key.replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]}')): key,
    };
    Object? value(String field) {
      for (final name in _columns[field]!) {
        if (byName[name] case final key? when object[key] != null) return object[key];
      }
      return null;
    }

    String? text(String field) => switch (value(field)) {
      final String s => asText(s),
      final num n => '$n',
      final List<Object?> names => names.map((n) => asText(n) ?? asText(asMap(n)?['name'])).nonNulls.join('; '),
      final Object other => asText(asMap(other)?['name']),
      null => null,
    };
    return _fromFields(text);
  }

  static String? _recording(Object? identifier) {
    final text = identifier is List ? identifier.whereType<String>().firstOrNull : asString(identifier);
    return RegExp(r'recording/([0-9a-f-]{36})').firstMatch(text ?? '')?[1];
  }

  /// A listening history becomes the songs that were played the most.
  static DescribedList? _mostPlayed(List<Object?> plays) {
    final time = <String, ({Described song, int ms})>{};
    for (final play in plays.map(asMap)) {
      if (play == null) return null;
      final ms = asInt(play['msPlayed'] ?? play['ms_played']);
      if (ms == null) return null;
      final song = _fromObject(play);
      if (song == null || song.title.isEmpty) continue;
      final id = '${normalize(song.title)}|${normalize(song.credit)}';
      time[id] = (song: time[id]?.song ?? song, ms: (time[id]?.ms ?? 0) + ms);
    }
    if (time.isEmpty) return null;
    final most = time.values.toList()..sort((a, b) => b.ms.compareTo(a.ms));
    return DescribedList([for (final one in most.take(100)) one.song], title: 'Most played', source: 'Spotify');
  }

  // ------------------------------------------------------------------ playlists

  static DescribedList _fromM3u(String text, String title) {
    final items = <Described>[];
    var name = title;
    String? info;
    int? seconds;
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        final said = RegExp(r'^#EXTINF:\s*(-?\d+)[^,]*,(.*)$').firstMatch(line);
        if (said != null) {
          seconds = int.tryParse(said[1]!);
          info = said[2]!.trim();
        } else if (line.toUpperCase().startsWith('#PLAYLIST:')) {
          name = line.substring(10).trim();
        }
        continue;
      }
      final described = info == null || info.isEmpty ? _fromPath(line) : _fromName(info);
      items.add(
        Described(
          title: described.title,
          artists: described.artists,
          hints: described.hints,
          lengthMs: seconds != null && seconds > 0 ? seconds * 1000 : null,
          url: isWebUrl(line) ? line : null,
          raw: info ?? line,
        ),
      );
      info = null;
      seconds = null;
    }
    return DescribedList(items, title: name);
  }

  static DescribedList _fromPls(String text, String title) {
    final fields = {
      for (final m in RegExp(
        r'^\s*(file|title|length)(\d+)\s*=\s*(.*?)\s*$',
        multiLine: true,
        caseSensitive: false,
      ).allMatches(text))
        '${m[1]!.toLowerCase()}${m[2]}': m[3]!,
    };
    final items = <Described>[];
    for (var i = 1; fields.containsKey('file$i') || fields.containsKey('title$i'); i++) {
      final name = fields['title$i'];
      final one = name == null || name.isEmpty ? _fromPath(fields['file$i'] ?? '') : _fromName(name);
      final seconds = int.tryParse(fields['length$i'] ?? '') ?? 0;
      items.add(
        Described(
          title: one.title,
          artists: one.artists,
          hints: one.hints,
          lengthMs: seconds > 0 ? seconds * 1000 : null,
        ),
      );
    }
    return DescribedList(items, title: title);
  }

  static Described _fromName(String name) {
    final (:artist, :title, :text) = parseSmartQuery(name);
    return artist == null ? Described(title: text) : Described(title: title!, artists: splitNames(artist));
  }

  /// ".../Queen/A Night at the Opera/11 Bohemian Rhapsody.mp3"
  static Described _fromPath(String path) {
    var clean = path;
    try {
      clean = Uri.decodeFull(path);
    } on Object {
      // Not an address after all.
    }
    final parts = clean.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return Described(title: path);
    final file = parts.last
        .replaceFirst(RegExp(r'\.\w{2,4}$'), '')
        .replaceFirst(RegExp(r'^\d{1,2}[-.]?\d{0,2}\s*[-.)]?\s+'), '');
    final one = _fromName(file);
    if (one.artists.isNotEmpty) return one;
    return Described(title: one.title, hints: [for (final folder in parts.reversed.skip(1).take(2)) folder]);
  }

  // ------------------------------------------------------------------ XML

  static List<DescribedList> _fromXml(String text, String title) {
    final root = _Tag.parse(text);
    // iTunes and Apple Music for Windows and Mac.
    if (root.find('plist') case final plist?) {
      final library = asMap(plist.children.where((t) => t.name == 'dict').firstOrNull?.plistValue) ?? const {};
      final tracks = <int, Described>{};
      asMap(library['Tracks'])?.forEach((id, value) {
        final track = asMap(value);
        final name = asText(track?['Name']);
        if (track == null || name == null || track['Podcast'] == true || track['Movie'] == true) return;
        tracks[int.tryParse(id) ?? 0] = Described(
          title: name,
          artists: [?asText(track['Artist'])],
          album: asText(track['Album']),
          lengthMs: asInt(track['Total Time']),
          date: plainDate(track['Year']),
        );
      });
      final lists = [
        for (final list in asList(library['Playlists']).map(asMap))
          if (list != null && list['Master'] != true && list['Distinguished Kind'] == null && list['Folder'] != true)
            DescribedList(
              [for (final item in asList(list['Playlist Items'])) ?tracks[asInt(asMap(item)?['Track ID'])]],
              title: asText(list['Name']) ?? title,
              source: 'Apple Music',
            ),
      ];
      // An exported playlist holds one list with everything in it.
      final whole = DescribedList(tracks.values.toList(), title: 'All songs', source: 'Apple Music', isPlaylist: false);
      return lists.length == 1 && lists.first.items.length == tracks.length ? lists : [...lists, whole];
    }
    if (root.find('playlist') case final playlist?) {
      return [
        DescribedList([
          for (final track in playlist.all('track'))
            if (track.textOf('title') ?? track.textOf('location') case final name?)
              Described(
                title: track.textOf('title') ?? _fromPath(name).title,
                artists: [?track.textOf('creator')],
                album: track.textOf('album'),
                lengthMs: int.tryParse(track.textOf('duration') ?? ''),
                mbid: _recording(track.textOf('identifier')),
              ),
        ], title: playlist.children.where((t) => t.name == 'title').firstOrNull?.text ?? title),
      ];
    }
    final media = root.all('media').map((m) => m.attributes['src']).nonNulls.toList();
    if (media.isNotEmpty) {
      return [DescribedList(media.map(_fromPath).toList(), title: root.find('title')?.text ?? title)];
    }
    throw FormatException('Melora can’t read this kind of file.');
  }

  // ------------------------------------------------------------------ zip

  static const _mostUnpacked = 60 * 1024 * 1024;

  /// The files in an archive, by their path. Only what a music export contains
  /// is unpacked, and nothing unreasonably large.
  static Iterable<(String, Uint8List)> _unzip(Uint8List bytes) sync* {
    final data = ByteData.sublistView(bytes);
    // The list of contents is at the end, behind it at most a comment.
    var end = -1;
    for (var i = bytes.length - 22; i >= math.max(0, bytes.length - 22 - 0xffff); i--) {
      if (data.getUint32(i, Endian.little) == 0x06054b50) {
        end = i;
        break;
      }
    }
    if (end < 0) throw const FormatException('This archive is damaged.');
    final count = data.getUint16(end + 10, Endian.little);
    var at = data.getUint32(end + 16, Endian.little);
    for (var n = 0; n < count && at + 46 <= bytes.length; n++) {
      if (data.getUint32(at, Endian.little) != 0x02014b50) break;
      final method = data.getUint16(at + 10, Endian.little);
      final packed = data.getUint32(at + 20, Endian.little), size = data.getUint32(at + 24, Endian.little);
      final nameLength = data.getUint16(at + 28, Endian.little);
      final skip = data.getUint16(at + 30, Endian.little) + data.getUint16(at + 32, Endian.little);
      final header = data.getUint32(at + 42, Endian.little);
      final path = utf8.decode(bytes.sublist(at + 46, at + 46 + nameLength), allowMalformed: true);
      at += 46 + nameLength + skip;
      if (!RegExp(r'\.(json|csv|txt|xml|m3u8?|pls|xspf|jspf|wpl)$', caseSensitive: false).hasMatch(path)) continue;
      if (size > _mostUnpacked || header + 30 > bytes.length) continue;
      final from =
          header + 30 + data.getUint16(header + 26, Endian.little) + data.getUint16(header + 28, Endian.little);
      if (from + packed > bytes.length) continue;
      final content = Uint8List.sublistView(bytes, from, from + packed);
      if (method == 0) {
        yield (path, content);
      } else if (method == 8) {
        try {
          yield (path, inflate(content, atMost: _mostUnpacked));
        } on FormatException {
          continue;
        }
      }
    }
  }
}

/// Just enough XML for playlist files, which programs write and not people.
class _Tag {
  _Tag(this.name, this.attributes);
  final String name;
  final Map<String, String> attributes;
  final children = <_Tag>[];
  final _text = StringBuffer();

  String? get text => asText(_text.toString());

  static final _token = RegExp(
    r'<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|<[?!][^>]*>|<(/?)([\w:.-]+)([^>]*?)(/?)>|([^<]+)',
  );
  static final _attribute = RegExp(r'''([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''');

  static _Tag parse(String text) {
    final root = _Tag('', const {});
    final open = [root];
    for (final m in _token.allMatches(text)) {
      if (m[1] != null) {
        open.last._text.write(m[1]);
      } else if (m[6] != null) {
        open.last._text.write(unescapeHtml(m[6]!));
      } else if (m[3] != null) {
        final name = m[3]!.split(':').last;
        if (m[2] == '/') {
          final at = open.lastIndexWhere((t) => t.name == name);
          if (at > 0) open.removeRange(at, open.length);
          continue;
        }
        final tag = _Tag(name, {for (final a in _attribute.allMatches(m[4]!)) a[1]!: unescapeHtml(a[2] ?? a[3] ?? '')});
        open.last.children.add(tag);
        if (m[5] != '/') open.add(tag);
      }
    }
    return root;
  }

  _Tag? find(String name) => all(name).firstOrNull;

  Iterable<_Tag> all(String name) sync* {
    for (final child in children) {
      if (child.name == name) yield child;
      yield* child.all(name);
    }
  }

  String? textOf(String name) => children.where((t) => t.name == name).firstOrNull?.text;

  /// A property list value: Apple's way of writing data in XML.
  Object? get plistValue {
    switch (name) {
      case 'dict':
        final map = <String, Object?>{};
        for (var i = 0; i + 1 < children.length; i += 2) {
          if (children[i].name == 'key') map[children[i].text ?? ''] = children[i + 1].plistValue;
        }
        return map;
      case 'array':
        return [for (final child in children) child.plistValue];
      case 'integer':
        return int.tryParse(text ?? '');
      case 'real':
        return double.tryParse(text ?? '');
      case 'true':
        return true;
      case 'false':
        return false;
      default:
        return text;
    }
  }
}

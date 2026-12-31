import 'dart:convert';

import '../catalog/cover_art.dart';
import '../core/format.dart';
import '../models/music.dart';
import '../players/services.dart';
import 'backup.dart';

/// Turns a set, or any group of saved items, into files other apps understand.
enum ExportFormat {
  xspf('XSPF playlist', 'xspf', 'application/xspf+xml', songsOnly: true, usesService: true),
  m3u('M3U playlist', 'm3u8', 'audio/x-mpegurl', songsOnly: true, usesService: true),
  jspf('JSPF for ListenBrainz', 'jspf', 'application/json', songsOnly: true),
  text('Artist - Title lines', 'txt', 'text/plain', copyable: true),
  html('Links page', 'html', 'text/html'),
  links('Links list', 'txt', 'text/plain', usesService: true, copyable: true),
  csv('Spreadsheet (CSV)', 'csv', 'text/csv'),
  backup('Melora backup', 'json', 'application/json');

  const ExportFormat(
    this.label,
    this.extension,
    this.mime, {
    this.songsOnly = false,
    this.usesService = false,
    this.copyable = false,
  });

  final String label, extension, mime;
  final bool songsOnly;

  /// The file contains links to one chosen service.
  final bool usesService;
  final bool copyable;

  String help(String service) => switch (this) {
    xspf => 'Import it in a playlist-transfer tool such as Soundiiz, then pick where it should go.',
    m3u => 'A playlist file with $service links. Transfer tools can match and import the songs.',
    jspf => 'The playlist format ListenBrainz uses. Songs are identified by their MusicBrainz ids.',
    text =>
      'One line per item, to paste anywhere. TuneMyMusic and Soundiiz turn the songs into a playlist in your app.',
    html => 'One web page with a button under every item for each place it opens in. Open it anywhere or send it to a friend.',
    links => 'Each item with a link, ready to paste into a chat or a note.',
    csv => 'Opens in Excel or Google Sheets, with tags, ratings and notes.',
    backup => 'Keeps everything, including notes, tags and ratings. Import it in Settings on any device.',
  };
}

class Exporter {
  const Exporter({
    required this.name,
    required this.items,
    required this.prefs,
    required this.serviceId,
    this.set,
    this.now,
  });

  final String name;
  final List<LibraryItem> items;
  final LinkPreferences prefs;

  /// Service whose links go into playlist files and link lists.
  final String serviceId;

  /// The set being exported, so that a backup recreates it.
  final MusicSet? set;
  final DateTime? now;

  String get _description => set?.description ?? '';
  DateTime get _now => (now ?? DateTime.now()).toUtc();
  Iterable<Song> get _songs => items.map((i) => i.entity).whereType<Song>();

  String build(ExportFormat format) => switch (format) {
    ExportFormat.m3u => _m3u(),
    ExportFormat.xspf => _xspf(),
    ExportFormat.jspf => _jspf(),
    ExportFormat.text => '${items.map((i) => i.entity.fullName).map(_oneLine).join('\n')}\n',
    ExportFormat.links => _linkList(),
    ExportFormat.html => _page(),
    ExportFormat.csv => _csv(),
    ExportFormat.backup => Backup.write(items, [?set]),
  };

  String _url(MusicEntity entity) {
    // Services can only search for movies and shows. Their own page is exact.
    if (entity is ScreenTitle && entity.pageUrl.isNotEmpty) return entity.pageUrl;
    final links = linksFor(entity, prefs, players: true);
    for (final link in links) {
      if (link.service.id == serviceId) return link.url;
    }
    return links.firstOrNull?.url ?? entity.pageUrl;
  }

  String _m3u() {
    final lines = ['#EXTM3U', '#PLAYLIST:${_oneLine(name)}'];
    for (final song in _songs) {
      final length = song.lengthMs;
      lines
        ..add('#EXTINF:${length == null ? -1 : (length / 1000).round()},${_oneLine(song.fullName)}')
        ..add(_url(song));
    }
    return '${lines.join('\n')}\n';
  }

  String _xspf() {
    final out = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<playlist version="1" xmlns="http://xspf.org/ns/0/">')
      ..writeln('  <title>${escapeXml(name)}</title>')
      ..writeln('  <creator>Melora</creator>');
    if (_description.isNotEmpty) out.writeln('  <annotation>${escapeXml(_description)}</annotation>');
    out
      ..writeln('  <date>${_now.toIso8601String()}</date>')
      ..writeln('  <trackList>');
    for (final song in _songs) {
      out
        ..writeln('    <track>')
        ..writeln('      <location>${escapeXml(_url(song))}</location>');
      if (!song.manual) out.writeln('      <identifier>${escapeXml(song.pageUrl)}</identifier>');
      out
        ..writeln('      <title>${escapeXml(song.title)}</title>')
        ..writeln('      <creator>${escapeXml(song.credit)}</creator>');
      if (song.album case final album?) out.writeln('      <album>${escapeXml(album)}</album>');
      if (song.lengthMs case final ms?) out.writeln('      <duration>$ms</duration>');
      out.writeln('    </track>');
    }
    out
      ..writeln('  </trackList>')
      ..writeln('</playlist>');
    return out.toString();
  }

  String _jspf() =>
      '${const JsonEncoder.withIndent('  ').convert({
        'playlist': {
          'title': name,
          'creator': 'Melora',
          if (_description.isNotEmpty) 'annotation': _description,
          'date': _now.toIso8601String(),
          'track': [
            for (final song in _songs) {
                'title': song.title,
                'creator': song.credit,
                'album': ?song.album,
                'duration': ?song.lengthMs,
                if (!song.manual) 'identifier': [song.pageUrl],
              },
          ],
        },
      })}\n';

  String _linkList() {
    final blocks = items.map((i) => '${_oneLine(i.entity.fullName)}\n${_url(i.entity)}');
    return '${_oneLine(name)}\n\n${blocks.join('\n\n')}\n';
  }

  String _csv() {
    const header = [
      'Type',
      'Title',
      'Artist',
      'Album',
      'Year',
      'Length',
      'Rating',
      'Tags',
      'Genres',
      'Notes',
      'Added',
      'Page',
      'Want to watch',
      'Watched on',
    ];
    final rows = items.map((item) {
      final entity = item.entity;
      return [
        entity.type.one,
        entity.title,
        entity.credit,
        entity is Song ? entity.album ?? '' : '',
        '${entity.year ?? ''}',
        formatDuration(switch (entity) {
          Song(:final lengthMs) => lengthMs,
          ScreenTitle(:final minutes?) => minutes * 60000,
          _ => null,
        }),
        item.rating == 0 ? '' : '${item.rating}',
        item.tags.join('; '),
        entity.genres.join('; '),
        item.notes,
        DateTime.fromMillisecondsSinceEpoch(item.addedAt).toUtc().toIso8601String().split('T').first,
        entity.manual ? entity.links.values.firstOrNull ?? '' : entity.pageUrl,
        item.watch.wanted ? 'Yes' : '',
        item.watch.on ?? '',
      ];
    });
    // The mark at the start makes Excel read the file as UTF-8.
    return '\uFEFF${[header, ...rows].map((row) => row.map(_csvCell).join(',')).join('\r\n')}\r\n';
  }

  static String _csvCell(String value) {
    // A leading = + - or @ would run as a formula when opened in a spreadsheet.
    final safe = RegExp(r'^\s*[=+\-@]').hasMatch(value) ? "'$value" : value;
    return RegExp(r'[",\r\n]').hasMatch(safe) ? '"${safe.replaceAll('"', '""')}"' : safe;
  }

  /// A self-contained web page with a button per service under every item.
  String _page() {
    final rows = items.map((item) {
      final entity = item.entity;
      final cover = coverUrls(entity).firstOrNull;
      final sub = [
        entity.credit,
        entity is Song ? entity.album ?? '' : entity.type.one,
        '${entity.year ?? ''}',
      ].where((s) => s.isNotEmpty).join(', ');
      final links = [
        ...linksFor(entity, prefs, players: true),
        // TVmaze asks for a link back wherever its data is shown.
        if (entity is ScreenTitle) ...linksFor(entity, prefs, players: false).where((link) => link.exact),
      ];
      final buttons = [
        for (final link in links)
          '<a class="svc" href="${escapeXml(link.url)}" target="_blank" rel="noopener noreferrer" '
              'style="--c:${colorToHex(link.service.color)}">${escapeXml(link.service.name)}'
              '${link.exact ? '' : ' <small>search</small>'}</a>',
      ].join();
      final art = cover == null ? '' : '<img src="${escapeXml(cover)}" alt="" loading="lazy" onerror="this.remove()">';
      final shape = entity.type == ItemType.artist ? ' round' : (entity.type.isMusic ? '' : ' tall');
      return '<li><div class="art$shape">$art</div>'
          '<div class="text"><b>${escapeXml(entity.title)}</b><span class="sub">${escapeXml(sub)}</span>'
          '<div class="svcs">$buttons</div></div></li>';
    });
    final about = _description.isEmpty ? plural(items.length, 'item') : _description;
    final sources = [
      if (items.any((i) => i.type.isMusic)) ' Music data from MusicBrainz.',
      if (items.any((i) => !i.type.isMusic)) ' Movie and TV data from TMDB, OMDb, TVmaze and Wikipedia.',
    ].join();
    return '''
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeXml(name)}</title>
<style>
:root{color-scheme:light dark;--bg:#f4f1f7;--card:#fff;--ink:#1c1724;--ink2:#5d576a;--line:#e4dce9}
@media (prefers-color-scheme:dark){:root{--bg:#111017;--card:#191720;--ink:#f7f3ff;--ink2:#aca2bb;--line:#302c3d}}
*{box-sizing:border-box}body{margin:0;font:15px/1.5 system-ui,"Segoe UI",sans-serif;background:var(--bg);color:var(--ink)}
main{max-width:860px;margin:0 auto;padding:40px 20px 64px}
h1{font-size:44px;line-height:1.05;margin:0 0 8px;letter-spacing:-.03em}
p{color:var(--ink2);margin:0 0 24px}
ul{list-style:none;margin:0;padding:0;display:grid;gap:10px}
li{display:flex;gap:14px;padding:12px;background:var(--card);border:1px solid var(--line);border-radius:14px}
.art{width:64px;height:64px;flex:none;border-radius:4px;overflow:hidden;background:linear-gradient(135deg,#c2a9ff,#5a3fa8)}
.art.round{border-radius:50%}.art.tall{height:96px}.art img{width:100%;height:100%;object-fit:cover;display:block}
.text{display:flex;flex-direction:column;gap:2px;min-width:0}.sub{color:var(--ink2);font-size:13px}
.svcs{display:flex;flex-wrap:wrap;gap:6px;margin-top:8px}
.svc{font-size:13px;font-weight:600;padding:4px 10px;border-radius:999px;border:1px solid var(--line);color:inherit;text-decoration:none;box-shadow:inset 4px 0 0 var(--c)}
.svc:hover{border-color:var(--c)}.svc small{color:var(--ink2);font-weight:500}
footer{margin-top:28px;color:var(--ink2);font-size:13px}
</style>
</head>
<body>
<main>
<h1>${escapeXml(name)}</h1>
<p>${escapeXml(about)}</p>
<ul>
${rows.join('\n')}
</ul>
<footer>Made with Melora, ${formatDay(_now)}.$sources</footer>
</main>
</body>
</html>
''';
  }

  static String _oneLine(String value) => value.replaceAll(RegExp(r'[\r\n]+'), ' ');
}

final _controlCharacters = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]');

String escapeXml(String value) => value
    .replaceAll(_controlCharacters, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

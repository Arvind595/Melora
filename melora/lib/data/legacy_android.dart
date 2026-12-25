import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../core/json.dart';
import '../core/text.dart';
import '../models/music.dart';
import 'library.dart';
import 'settings.dart';

/// Brings over the library of the earlier native Android app, which this app
/// installs over. The old database is only read, and stays where it is.
abstract final class LegacyAndroid {
  /// Returns how many items were found.
  static int importLibrary(String path, Library library) {
    final db = sqlite3.open(path, mode: OpenMode.readWrite);
    try {
      final items = <LibraryItem>[for (final row in db.select('SELECT * FROM music')) ?_item(row)];
      final members = <String, List<String>>{};
      for (final row in db.select('SELECT mix, music FROM membership ORDER BY mix, position, rowid')) {
        (members[row['mix'] as String] ??= []).add(row['music'] as String);
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final sets = <MusicSet>[
        for (final (i, row) in db.select('SELECT * FROM mixes ORDER BY rowid').indexed)
          MusicSet(
            id: row['id'] as String,
            name: row['name'] as String,
            group: normalizeGroup(row['category'] as String),
            description: row['description'] as String,
            color: colorFromJson(row['color']) ?? MusicSet.defaultColor,
            itemKeys: members[row['id']] ?? const [],
            createdAt: now + i,
            updatedAt: now,
          ),
      ];
      library.importAll(items, sets);
      return items.length;
    } finally {
      db.close();
    }
  }

  static LibraryItem? _item(Row row) {
    final entity = MusicEntity.fromJson({
      'type': row['kind'],
      'mbid': row['id'],
      'title': row['title'],
      'artistCredit': row['artist'],
      'album': row['album'],
      'albumMbid': row['cover'],
      'date': row['airdate'],
      'lengthMs': row['duration'],
      'manual': row['manual'] == 1,
    });
    if (entity == null) return null;
    List<String> tags;
    try {
      tags = asStrings(jsonDecode(row['tags'] as String));
    } on FormatException {
      tags = const [];
    }
    final link = asText(row['link']);
    final added = asTimestamp(row['added']) ?? 0;
    return LibraryItem(
      entity: entity,
      addedAt: added,
      updatedAt: added,
      tags: [for (final tag in tags) normalizeTag(tag)],
      rating: (asInt(row['rating']) ?? 0).clamp(0, 5),
      notes: asString(row['notes']) ?? '',
      customLinks: [if (link != null && isWebUrl(link)) CustomLink(url: link)],
    );
  }

  static const _players = {
    'SPOTIFY': 'spotify',
    'YOUTUBE': 'youtube-music',
    'APPLE': 'apple-music',
    'JIOSAAVN': 'jiosaavn',
    'AMAZON': 'amazon-music',
    'SOUNDCLOUD': 'soundcloud',
    'DEEZER': 'deezer',
    'TIDAL': 'tidal',
  };

  static void importSettings(Map<String, Object?> old, SettingsStore settings) => settings.update(
    (s) => s.copyWith(
      defaultService: _players[old['player']],
      preferApps: asBool(old['prefer_apps']),
      sound: asBool(old['sound']),
      motion: asBool(old['motion']),
    ),
  );
}

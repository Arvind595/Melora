import 'dart:convert';

import '../core/json.dart';
import '../core/text.dart';
import '../models/music.dart';
import 'library.dart';
import 'settings.dart';

/// JSON backups. The format is the one the web app introduced, so files move
/// freely between every version of Melora.
class Backup {
  const Backup({required this.items, required this.sets, this.settings, this.skipped = 0, this.exportedAt});

  final List<LibraryItem> items;
  final List<MusicSet> sets;
  final Map<String, Object?>? settings;

  /// Entries that could not be read.
  final int skipped;
  final DateTime? exportedAt;

  static const format = 'melora-backup', version = 1;

  /// The web app, the native Android app and the project it grew out of.
  static const _readable = {format, 'melora-native', 'melodex-backup'};

  /// Throws a [FormatException] whose message can be shown to the user.
  static Backup parse(String text) {
    Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      throw const FormatException('This file is not valid JSON.');
    }
    final json = asMap(data);
    if (json == null || !_readable.contains(json['format'])) {
      throw const FormatException('This is not a Melora backup file.');
    }
    final fileVersion = json['version'];
    if (fileVersion is num && fileVersion > version) {
      throw const FormatException('This backup was made by a newer version of Melora.');
    }
    final rawItems = json['items'], rawSets = json['lists'];
    if (fileVersion != version || rawItems is! List || rawSets is! List) {
      throw const FormatException('This backup is incomplete or has an invalid format.');
    }
    final items = [for (final raw in rawItems) ?readItem(raw)];
    final sets = [for (final raw in rawSets) ?_readSet(raw)];
    return Backup(
      items: items,
      sets: sets,
      settings: asMap(json['settings']),
      skipped: rawItems.length - items.length + rawSets.length - sets.length,
      exportedAt: DateTime.tryParse(asString(json['exportedAt']) ?? ''),
    );
  }

  static LibraryItem? readItem(Object? raw) {
    final json = asMap(raw);
    final entity = MusicEntity.fromJson(raw);
    if (json == null || entity == null) return null;
    final added = asTimestamp(json['addedAt']) ?? DateTime.now().millisecondsSinceEpoch;
    final links = CustomLink.listFrom(json['customLinks']);
    // The native app kept a single link per item.
    final single = asText(json['link']);
    if (single != null && isWebUrl(single) && !links.any((l) => l.url == single)) {
      links.add(CustomLink(url: single));
    }
    return LibraryItem(
      entity: entity,
      addedAt: added,
      updatedAt: asTimestamp(json['updatedAt']) ?? added,
      tags: {
        for (final tag in asStrings(json['tags']))
          if (normalizeTag(tag).isNotEmpty) normalizeTag(tag),
      }.toList(),
      rating: (asInt(json['rating']) ?? 0).clamp(0, 5),
      notes: asString(json['notes']) ?? '',
      customLinks: links,
      enriched: json['enrichedAt'] is num,
      watch: Watch.fromJson(json),
    );
  }

  static MusicSet? _readSet(Object? raw) {
    final json = asMap(raw);
    final id = asText(json?['id']);
    final name = asString(json?['name']);
    if (json == null || id == null || name == null || json['itemKeys'] is! List) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    return MusicSet(
      id: id,
      name: name.trim().isEmpty ? 'Untitled set' : name.trim(),
      description: asString(json['description']) ?? '',
      group: normalizeGroup(asString(json['group']) ?? ''),
      color: colorFromJson(json['color']) ?? MusicSet.defaultColor,
      itemKeys: asStrings(json['itemKeys']).toSet().toList(),
      link: switch (asText(json['link'])) {
        final link? when isWebUrl(link) => link,
        _ => null,
      },
      createdAt: asTimestamp(json['createdAt']) ?? now,
      updatedAt: asTimestamp(json['updatedAt']) ?? now,
    );
  }

  static String write(Iterable<LibraryItem> items, Iterable<MusicSet> sets, {Settings? settings}) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': format,
        'version': version,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'items': [for (final item in items) _itemJson(item)],
        'lists': [for (final set in sets) _setJson(set)],
        'settings': ?settings?.toBackupJson(),
      });

  static String ofLibrary(Library library, {Settings? settings}) =>
      write(library.items, library.sets, settings: settings);

  static Map<String, Object?> _itemJson(LibraryItem item) => {
    // The older apps expect these to be present.
    'genres': const <String>[],
    'links': const <String, String>{},
    if (item.type != ItemType.artist) 'artists': const <Object>[],
    ...item.entity.toJson(),
    'key': item.key,
    'tags': item.tags,
    'rating': item.rating,
    'notes': item.notes,
    ...item.watch.toJson(),
    'customLinks': [for (final link in item.customLinks) link.toJson()],
    'addedAt': item.addedAt,
    'updatedAt': item.updatedAt,
    if (item.enriched) 'enrichedAt': item.updatedAt,
  };

  static Map<String, Object?> _setJson(MusicSet set) => {
    'id': set.id,
    'name': set.name,
    'description': set.description,
    'group': set.group,
    'color': colorToHex(set.color),
    'itemKeys': set.itemKeys,
    'link': ?set.link,
    'createdAt': set.createdAt,
    'updatedAt': set.updatedAt,
  };
}

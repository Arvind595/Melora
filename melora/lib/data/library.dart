import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/hybrid_clock.dart';
import '../core/ids.dart';
import '../core/json.dart';
import '../core/text.dart';
import '../models/music.dart';
import '../sync/lww.dart';
import 'record_store.dart';

/// Everything needed to put removed items back where they were.
class Removal {
  const Removal(this.items, this.places);
  final List<LibraryItem> items;

  /// Set id, item key and position of each removed membership.
  final List<({String setId, String key, double position})> places;

  bool get isEmpty => items.isEmpty && places.isEmpty;
}

class ImportSummary {
  const ImportSummary({this.added = 0, this.updated = 0, this.unchanged = 0, this.sets = 0});
  final int added, updated, unchanged, sets;
}

/// The saved collection. A typed view over the synced records: widgets listen to
/// it, and every change goes through one of its methods.
class Library extends ChangeNotifier {
  Library(this._records) {
    _rebuildAll();
    _records.listen(_onRecords);
  }

  final RecordStore _records;

  final Map<String, LibraryItem> _items = {};
  final Map<String, MusicSet> _sets = {};
  List<LibraryItem>? _recent;
  List<MusicSet>? _setList;
  List<({String tag, int count})>? _tags;
  Map<String, String>? _haystacks, _titles;

  static const _itemPrefix = 'item/', _setPrefix = 'set/', _tagField = 'tag:', _memberField = 'has:';
  static const _seenField = 'seen:';

  static String _itemId(String key) => '$_itemPrefix$key';
  static String _setId(String id) => '$_setPrefix$id';

  // ---------------------------------------------------------------- reading

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  bool contains(String key) => _items.containsKey(key);
  LibraryItem? item(String key) => _items[key];
  MusicSet? set(String id) => _sets[id];

  /// All items, most recently added first.
  List<LibraryItem> get items => _recent ??= List.unmodifiable(
    _items.values.toList()..sort((a, b) {
      final order = b.addedAt.compareTo(a.addedAt);
      return order != 0 ? order : a.key.compareTo(b.key);
    }),
  );

  /// All sets, oldest first.
  List<MusicSet> get sets => _setList ??= List.unmodifiable(
    _sets.values.toList()..sort((a, b) {
      final order = a.createdAt.compareTo(b.createdAt);
      return order != 0 ? order : a.id.compareTo(b.id);
    }),
  );

  /// Tags with how many items use them, most used first.
  List<({String tag, int count})> get tags {
    if (_tags case final tags?) return tags;
    final counts = <String, int>{};
    for (final item in _items.values) {
      for (final tag in item.tags) {
        counts.update(tag, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return _tags = [for (final e in counts.entries) (tag: e.key, count: e.value)]
      ..sort((a, b) => b.count != a.count ? b.count.compareTo(a.count) : a.tag.compareTo(b.tag));
  }

  List<LibraryItem> itemsIn(MusicSet set) => [for (final key in set.itemKeys) ?_items[key]];

  List<MusicSet> setsWith(String key) => [
    for (final set in sets)
      if (set.itemKeys.contains(key)) set,
  ];

  /// Sets by group, ungrouped ones last.
  List<({String group, List<MusicSet> sets})> get groupedSets {
    final groups = <String, List<MusicSet>>{};
    for (final set in _sets.values) {
      (groups[set.group] ??= []).add(set);
    }
    final names = groups.keys.toList()
      ..sort((a, b) => a.isEmpty ? 1 : (b.isEmpty ? -1 : a.toLowerCase().compareTo(b.toLowerCase())));
    return [
      for (final name in names)
        (group: name, sets: groups[name]!..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()))),
    ];
  }

  /// The saved item a catalog entity corresponds to. A search result can stand
  /// for several recordings of one song, any of which may be the saved one. And
  /// a movie has a different id in every database, but a link to each.
  LibraryItem? savedVersionOf(MusicEntity entity) {
    final direct = _items[entity.key];
    if (direct != null) return direct;
    final others = switch (entity) {
      Song(:final versionIds) => versionIds.map((id) => '${ItemType.song.id}:$id'),
      ScreenTitle(:final links) => links.values.map((link) => _titlesByLink[link]),
      _ => const <String>[],
    };
    return others.map((key) => _items[key]).nonNulls.firstOrNull;
  }

  Map<String, String> get _titlesByLink => _titles ??= {
    for (final item in _items.values)
      if (item.entity is ScreenTitle)
        for (final link in item.entity.links.values) link: item.key,
  };

  /// Normalised text of an item for filtering, built once per change.
  String searchText(LibraryItem item) => (_haystacks ??= {}).putIfAbsent(item.key, () {
    final entity = item.entity;
    return normalize(
      [
        entity.title,
        entity.credit,
        if (entity is Song) entity.album ?? '',
        if (entity is Artist) entity.sortName ?? '',
        // The title in its own language.
        if (entity is ScreenTitle) entity.disambiguation ?? '',
        ...item.tags,
        ...entity.genres,
        item.notes,
      ].join(' '),
    );
  });

  // ------------------------------------------------------------------ items

  LibraryItem save(MusicEntity entity, {List<String> tags = const [], List<CustomLink> customLinks = const []}) {
    _records.write((w) => _save(w, entity, tags: tags, customLinks: customLinks));
    return _items[entity.key]!;
  }

  /// Saves many at once, returning their keys without duplicates.
  List<String> saveAll(Iterable<MusicEntity> entities, {List<String> tags = const []}) {
    final keys = <String>{};
    _records.write((w) {
      // A moment apart, so that the first of a list also comes first later.
      final now = HybridClock.millisOf(w.stamp);
      for (final entity in entities) {
        if (keys.add(entity.key)) _save(w, entity, tags: tags, addedAt: now - keys.length + 1);
      }
    });
    return keys.toList();
  }

  void _save(
    RecordWriter w,
    MusicEntity entity, {
    List<String> tags = const [],
    List<CustomLink> customLinks = const [],
    int rating = 0,
    String notes = '',
    int? addedAt,
    bool enriched = false,
    Watch watch = const Watch(),
  }) {
    final id = _itemId(entity.key);
    final existing = _readItem(entity.key, w.read(id));
    if (existing == null) {
      w.setAll(id, {
        'entity': entity.toJson(),
        'added': addedAt ?? HybridClock.millisOf(w.stamp),
        if (rating > 0) 'rating': rating.clamp(0, 5),
        if (notes.isNotEmpty) 'notes': notes,
        if (customLinks.isNotEmpty) 'links': [for (final l in customLinks) l.toJson()],
        if (enriched) 'enriched': true,
        ..._watchFields(watch),
      });
    } else {
      w.set(id, 'entity', existing.entity.enrichedBy(entity).toJson());
    }
    for (final tag in tags.map(normalizeTag)) {
      if (tag.isNotEmpty) w.set(id, '$_tagField$tag', true);
    }
  }

  void rate(String key, int rating) => _edit(key, {'rating': rating.clamp(0, 5)});

  void setNotes(String key, String notes) => _edit(key, {'notes': notes});

  void setCustomLinks(String key, List<CustomLink> links) => _edit(key, {
    'links': [
      for (final link in links)
        if (isWebUrl(link.url)) link.toJson(),
    ],
  });

  /// Changes what the user has seen of a movie or a show, or wants to see.
  void setWatch(String key, Watch watch) {
    if (_items[key] case final item?) _edit(key, _watchFields(watch, instead: item.watch));
  }

  /// What has to be written to get from [instead] to [watch]. Every episode has
  /// a field of its own, so that ticks from two devices add up.
  static Map<String, Object?> _watchFields(Watch watch, {Watch instead = const Watch()}) => {
    if (watch.wanted != instead.wanted) 'want': watch.wanted,
    if (watch.on != instead.on) 'watched': watch.on,
    for (final id in {...instead.episodes.keys, ...watch.episodes.keys})
      if (watch.episodes[id] != instead.episodes[id]) '$_seenField$id': watch.episodes[id],
  };

  void _edit(String key, Map<String, Object?> fields) {
    if (!contains(key)) return;
    _records.write((w) => w.setAll(_itemId(key), fields));
  }

  /// Stores what a full catalog lookup found for a saved item.
  void enrich(String key, MusicEntity entity) {
    final item = _items[key];
    if (item == null) return;
    _records.write(
      (w) => w.setAll(_itemId(key), {'entity': item.entity.enrichedBy(entity).toJson(), 'enriched': true}),
    );
  }

  void addTags(Iterable<String> keys, Iterable<String> tags) {
    final clean = tags.map(normalizeTag).where((t) => t.isNotEmpty).toSet();
    _records.write((w) {
      for (final key in keys.where(contains)) {
        for (final tag in clean) {
          w.set(_itemId(key), '$_tagField$tag', true);
        }
      }
    });
  }

  void removeTag(Iterable<String> keys, String tag) => _records.write((w) {
    for (final key in keys) {
      if (_items[key]?.tags.contains(tag) ?? false) w.set(_itemId(key), '$_tagField$tag', false);
    }
  });

  /// Renames a tag everywhere. Renaming onto an existing tag merges the two.
  int renameTag(String from, String to) {
    final target = normalizeTag(to);
    if (target.isEmpty || target == from) return 0;
    final keys = [
      for (final item in _items.values)
        if (item.tags.contains(from)) item.key,
    ];
    _records.write((w) {
      for (final key in keys) {
        w.set(_itemId(key), '$_tagField$from', false);
        w.set(_itemId(key), '$_tagField$target', true);
      }
    });
    return keys.length;
  }

  int deleteTag(String tag) {
    final keys = [
      for (final item in _items.values)
        if (item.tags.contains(tag)) item.key,
    ];
    removeTag(keys, tag);
    return keys.length;
  }

  /// Removes items from the library and from every set.
  Removal remove(Iterable<String> keys) {
    final gone = keys.where(contains).toSet();
    final removal = Removal([for (final key in gone) _items[key]!], _placesOf(gone));
    _records.write((w) {
      for (final key in gone) {
        w.delete(_itemId(key));
      }
      // Signed out, an item comes back with its account, and then it belongs
      // into its sets again.
      if (_records.isDetached) return;
      for (final place in removal.places) {
        w.set(_setId(place.setId), '$_memberField${place.key}', null);
      }
    });
    return removal;
  }

  /// Undoes a [remove] or [removeFromSet]. Anything saved or edited since then
  /// is left as it is.
  void restore(Removal removal) => _records.write((w) {
    for (final item in removal.items) {
      if (contains(item.key)) continue;
      _save(
        w,
        item.entity,
        tags: item.tags,
        rating: item.rating,
        notes: item.notes,
        customLinks: item.customLinks,
        addedAt: item.addedAt,
        enriched: item.enriched,
        watch: item.watch,
      );
    }
    for (final place in removal.places) {
      final set = _sets[place.setId];
      final saved = w.read(_itemId(place.key))?['added'] != null;
      if (set == null || !saved || set.itemKeys.contains(place.key)) continue;
      w.set(_setId(place.setId), '$_memberField${place.key}', place.position);
    }
  });

  List<({String setId, String key, double position})> _placesOf(Set<String> keys, {String? setId}) => [
    for (final set in _sets.values)
      if (setId == null || set.id == setId)
        for (final entry in _members(_records[_setId(set.id)]))
          if (keys.contains(entry.key)) (setId: set.id, key: entry.key, position: entry.position),
  ];

  // ------------------------------------------------------------------- sets

  static const setColors = [
    0xffb59cff, // violet
    0xffff8fbf, // rose
    0xff6fd9c4, // mint
    0xfff4bf6a, // amber
    0xff8fb8ff, // sky
    0xffff9d73, // coral
    0xffa7d66b, // lime
    0xffc7bdd6, // fog
  ];

  static const moodPresets = ['Chill', 'Happy', 'Focus', 'Workout', 'Party', 'Romantic', 'Sad', 'Devotional'];

  static const groupSuggestions = ['Mood', 'Activity', 'Language', 'Era', 'Occasion', 'Playlist'];

  MusicSet createSet(
    String name, {
    String description = '',
    String group = '',
    int? color,
    List<String> itemKeys = const [],
    String? link,
  }) {
    final id = newUuid();
    _records.write(
      (w) => _createSet(
        w,
        MusicSet(
          id: id,
          name: name,
          description: description,
          group: group,
          color: color ?? setColors[_sets.length % setColors.length],
          itemKeys: itemKeys,
          link: link,
          createdAt: HybridClock.millisOf(w.stamp),
          updatedAt: 0,
        ),
      ),
    );
    return _sets[id]!;
  }

  void _createSet(RecordWriter w, MusicSet set) {
    final id = _setId(set.id);
    w.setAll(id, {
      'name': set.name.trim().isEmpty ? 'Untitled set' : set.name.trim(),
      'created': set.createdAt,
      'color': set.color,
      if (set.description.trim().isNotEmpty) 'about': set.description.trim(),
      if (normalizeGroup(set.group).isNotEmpty) 'group': normalizeGroup(set.group),
      if (set.link case final link? when isWebUrl(link)) 'link': link,
    });
    var position = 0.0;
    for (final key in set.itemKeys.toSet()) {
      w.set(id, '$_memberField$key', ++position);
    }
  }

  /// Adds the ready-made mood sets that don't exist yet.
  int createMoodSets() {
    final taken = {for (final set in _sets.values) set.name.toLowerCase()};
    final missing = moodPresets.where((name) => !taken.contains(name.toLowerCase())).toList();
    _records.write((w) {
      for (final (i, name) in missing.indexed) {
        _createSet(
          w,
          MusicSet(
            id: newUuid(),
            name: name,
            group: 'Mood',
            color: setColors[(_sets.length + i) % setColors.length],
            createdAt: HybridClock.millisOf(w.stamp) + i,
            updatedAt: 0,
          ),
        );
      }
    });
    return missing.length;
  }

  void updateSet(String id, {String? name, String? description, String? group, int? color}) {
    if (!_sets.containsKey(id)) return;
    _records.write(
      (w) => w.setAll(_setId(id), {
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        'about': ?description?.trim(),
        if (group != null) 'group': normalizeGroup(group),
        'color': ?color,
      }),
    );
  }

  MusicSet? deleteSet(String id) {
    final set = _sets[id];
    if (set != null) _records.write((w) => w.delete(_setId(id)));
    return set;
  }

  void restoreSet(MusicSet set) {
    if (!_sets.containsKey(set.id)) _records.write((w) => _createSet(w, set));
  }

  /// Adds saved items to the end of a set. Returns how many were new to it.
  int addToSet(String id, Iterable<String> keys) {
    final set = _sets[id];
    if (set == null) return 0;
    final fresh = keys.toSet().where((k) => contains(k) && !set.itemKeys.contains(k)).toList();
    _records.write((w) {
      final members = _members(w.read(_setId(id)));
      var position = members.isEmpty ? 0.0 : members.last.position;
      for (final key in fresh) {
        w.set(_setId(id), '$_memberField$key', ++position);
      }
    });
    return fresh.length;
  }

  Removal removeFromSet(String id, Iterable<String> keys) {
    final removal = Removal(const [], _placesOf(keys.toSet(), setId: id));
    _records.write((w) {
      for (final place in removal.places) {
        w.set(_setId(id), '$_memberField${place.key}', null);
      }
    });
    return removal;
  }

  /// Returns true when the item is in the set afterwards.
  bool toggleInSet(String id, String key) {
    if (_sets[id]?.itemKeys.contains(key) ?? false) {
      removeFromSet(id, [key]);
      return false;
    }
    return addToSet(id, [key]) > 0;
  }

  /// Moves the item at [from] so that it ends up at index [to]. Only the moved
  /// item is rewritten, so reordering on two devices at once keeps both moves.
  void moveInSet(String id, int from, int to) {
    final set = _sets[id];
    if (set == null || from == to) return;
    final keys = [...set.itemKeys];
    if (from < 0 || from >= keys.length || to < 0 || to >= keys.length) return;
    final moved = keys.removeAt(from);
    final positions = {for (final m in _members(_records[_setId(id)])) m.key: m.position};
    final before = to > 0 ? positions[keys[to - 1]] : null;
    final after = to < keys.length ? positions[keys[to]] : null;
    final position = switch ((before, after)) {
      (final a?, final b?) => (a + b) / 2,
      (final a?, null) => a + 1,
      (null, final b?) => b - 1,
      _ => 1.0,
    };
    _records.write((w) {
      final crowded = (before != null && position - before < 1e-7) || (after != null && after - position < 1e-7);
      if (!crowded) {
        w.set(_setId(id), '$_memberField$moved', position);
        return;
      }
      // Halving the gap many times runs out of precision: number them afresh.
      keys.insert(to, moved);
      for (final (i, key) in keys.indexed) {
        w.set(_setId(id), '$_memberField$key', i + 1.0);
      }
    });
  }

  // ----------------------------------------------------------- whole library

  /// Adds [items] and [sets] to the library, or with [replace] makes them the
  /// whole library. Where an item exists on both sides the more recent edit
  /// wins, tags are combined, and a filled-in detail is never blanked.
  ImportSummary importAll(List<LibraryItem> items, List<MusicSet> sets, {bool replace = false}) {
    var added = 0, updated = 0, unchanged = 0;
    final incomingKeys = {for (final item in items) item.key};
    final incomingSets = {for (final set in sets) set.id};
    _records.write((w) {
      if (replace) {
        for (final key in _items.keys) {
          if (!incomingKeys.contains(key)) w.delete(_itemId(key));
        }
        for (final id in _sets.keys) {
          if (!incomingSets.contains(id)) w.delete(_setId(id));
        }
      }
      for (final item in items) {
        final current = _items[item.key];
        if (current == null) {
          _save(
            w,
            item.entity,
            tags: item.tags,
            rating: item.rating,
            notes: item.notes,
            customLinks: item.customLinks,
            addedAt: item.addedAt,
            enriched: item.enriched,
            watch: item.watch,
          );
          added++;
          continue;
        }
        final id = _itemId(item.key);
        final before = w.read(id)!;
        final newer = replace || item.updatedAt > current.updatedAt;
        if (newer) {
          _save(w, item.entity);
          if (replace || item.rating > 0) w.set(id, 'rating', item.rating);
          if (replace || item.notes.isNotEmpty) w.set(id, 'notes', item.notes);
          if (replace || item.customLinks.isNotEmpty) {
            w.set(id, 'links', [for (final l in item.customLinks) l.toJson()]);
          }
          if (replace || !item.watch.isEmpty) {
            final Watch(:wanted, :on, :episodes) = item.watch;
            final had = current.watch;
            final both = Watch(wanted: wanted, on: on ?? had.on, episodes: {...had.episodes, ...episodes});
            w.setAll(id, _watchFields(replace ? item.watch : both, instead: had));
          }
        }
        for (final tag in item.tags) {
          w.set(id, '$_tagField$tag', true);
        }
        if (replace) {
          for (final tag in current.tags) {
            if (!item.tags.contains(tag)) w.set(id, '$_tagField$tag', false);
          }
        }
        w.set(id, 'added', replace ? item.addedAt : math.min(item.addedAt, current.addedAt));
        w.read(id)!.sameAs(before) ? unchanged++ : updated++;
      }
      for (final set in sets) {
        final id = _setId(set.id);
        final current = _sets[set.id];
        final keys = [
          for (final key in set.itemKeys)
            if (w.read(_itemId(key))?['added'] != null) key,
        ];
        if (current == null) {
          _createSet(w, set.withItems(keys));
          continue;
        }
        if (replace) {
          w.setAll(id, {
            'name': set.name,
            'about': set.description,
            'group': set.group,
            'color': set.color,
            'link': set.link,
          });
          for (final key in current.itemKeys) {
            w.set(id, '$_memberField$key', null);
          }
        }
        final members = _members(w.read(id));
        var position = members.isEmpty ? 0.0 : members.last.position;
        final present = {for (final m in members) m.key};
        for (final key in keys) {
          if (present.add(key)) w.set(id, '$_memberField$key', ++position);
        }
      }
    });
    return ImportSummary(added: added, updated: updated, unchanged: unchanged, sets: sets.length);
  }

  /// Fills the library with what the app comes with.
  void seed(List<LibraryItem> items, List<MusicSet> sets, String stamp) => _records.seed(stamp, (w) {
    for (final item in items) {
      _save(w, item.entity, tags: item.tags, addedAt: item.addedAt, enriched: item.enriched);
    }
    for (final set in sets) {
      _createSet(w, set);
    }
  });

  /// Takes out what is left of a seed, except for what the user has changed or
  /// put into a set of their own. Other devices of the account hear of it, unless
  /// it is done [quietly].
  void removeSeed(String stamp, {bool quietly = false}) {
    final used = {
      for (final set in _sets.values)
        if (_records[_setId(set.id)]?.latest != stamp) ...set.itemKeys.map(_itemId),
    };
    final ids = {
      for (final id in _records.ids)
        if (_records[id]!.latest == stamp && !used.contains(id)) id,
    };
    quietly ? _records.drop(ids) : _records.write((w) => ids.forEach(w.delete));
  }

  /// Lets everyone look again, though nothing changed here.
  void touch() => notifyListeners();

  /// Combines this library with one from the cloud, the first time this device
  /// joins an account. Neither side has seen the other, so beyond the usual
  /// merge:
  ///
  ///  * a deletion on one side takes nothing away that the other side had,
  ///  * both notes are kept when they differ, and links are combined,
  ///  * a set from here goes into the one of the same name in the account.
  void join(RecordMap incoming) {
    final mine = {for (final id in incoming.keys) id: ?_records[id]};
    final onlyHere = {
      for (final set in _sets.values)
        if (!incoming.containsKey(_setId(set.id))) set.id,
    };
    _records.merge(incoming);

    _records.write((w) {
      mine.forEach((id, ours) {
        final theirs = incoming[id]!;
        final both = LwwRecord.join(LwwRecord(fields: ours.fields), LwwRecord(fields: theirs.fields));
        both.fields.forEach((field, register) {
          if (!(w.read(id)?.fields.containsKey(field) ?? false)) w.set(id, field, register.value);
        });
        if (!id.startsWith(_itemPrefix)) return;

        final a = asText(ours['notes']) ?? '', b = asText(theirs['notes']) ?? '';
        if (a.isNotEmpty && b.isNotEmpty) {
          w.set(id, 'notes', a.contains(b) ? a : (b.contains(a) ? b : '$a\n\n$b'));
        }
        final seen = <String>{};
        final links = [
          for (final link in [...CustomLink.listFrom(ours['links']), ...CustomLink.listFrom(theirs['links'])])
            if (seen.add(link.url)) link.toJson(),
        ];
        if (links.isNotEmpty) w.set(id, 'links', links);
      });
      _foldTwinSets(w, onlyHere);
    });
  }

  /// Sets that were in the account together stay apart, even with the same name.
  void _foldTwinSets(RecordWriter w, Set<String> onlyHere) {
    String nameOf(MusicSet set) => '${set.group}/${set.name}'.toLowerCase();
    final theirs = <String, MusicSet>{};
    for (final set in _sets.values) {
      if (onlyHere.contains(set.id)) continue;
      final other = theirs[nameOf(set)];
      if (other == null || set.id.compareTo(other.id) < 0) theirs[nameOf(set)] = set;
    }
    for (final twin in [for (final id in onlyHere) ?_sets[id]]) {
      final keep = theirs[nameOf(twin)];
      if (keep == null) continue;
      final members = _members(w.read(_setId(keep.id)));
      final present = {for (final m in members) m.key};
      var position = members.isEmpty ? 0.0 : members.last.position;
      for (final key in twin.itemKeys) {
        if (present.add(key)) w.set(_setId(keep.id), '$_memberField$key', ++position);
      }
      if (keep.description.isEmpty && twin.description.isNotEmpty) w.set(_setId(keep.id), 'about', twin.description);
      if (keep.link == null && twin.link != null) w.set(_setId(keep.id), 'link', twin.link);
      w.delete(_setId(twin.id));
    }
  }

  // ---------------------------------------------------------------- records

  void _onRecords(RecordChange change) {
    var membershipMayChange = false;
    var touched = false;
    for (final id in change.ids) {
      if (id.startsWith(_itemPrefix)) {
        touched = true;
        final key = id.substring(_itemPrefix.length);
        final item = _readItem(key, _records[id]);
        final was = _items.containsKey(key);
        if (item == null) {
          _items.remove(key);
        } else {
          _items[key] = item;
        }
        if (was != (item != null)) membershipMayChange = true;
      } else if (id.startsWith(_setPrefix)) {
        touched = true;
        membershipMayChange = true;
      }
    }
    if (!touched) return;
    if (membershipMayChange) _rebuildSets();
    _forgetDerived();
    notifyListeners();
  }

  void _rebuildAll() {
    _items.clear();
    for (final id in _records.ids) {
      if (!id.startsWith(_itemPrefix)) continue;
      final key = id.substring(_itemPrefix.length);
      final item = _readItem(key, _records[id]);
      if (item != null) _items[key] = item;
    }
    _rebuildSets();
    _forgetDerived();
  }

  void _rebuildSets() {
    _sets.clear();
    for (final id in _records.ids) {
      if (!id.startsWith(_setPrefix)) continue;
      final set = _readSet(id.substring(_setPrefix.length), _records[id]);
      if (set != null) _sets[set.id] = set;
    }
  }

  void _forgetDerived() {
    _recent = null;
    _setList = null;
    _tags = null;
    _haystacks = null;
    _titles = null;
  }

  static LibraryItem? _readItem(String key, LwwRecord? record) {
    // `added` is written only by saving. An edit that arrives after a deletion
    // therefore can't bring an item back on its own.
    final added = asTimestamp(record?['added']);
    final entity = MusicEntity.fromJson(record?['entity']);
    if (record == null || added == null || entity == null || entity.key != key) return null;
    var latest = '';
    final tags = <String>[];
    final episodes = <String, bool>{};
    record.fields.forEach((name, register) {
      if (name != 'entity' && name != 'enriched' && register.stamp.compareTo(latest) > 0) {
        latest = register.stamp;
      }
      if (name.startsWith(_tagField) && register.value == true) tags.add(name.substring(_tagField.length));
      if (name.startsWith(_seenField)) {
        if (register.value case final bool seen) episodes[name.substring(_seenField.length)] = seen;
      }
    });
    return LibraryItem(
      entity: entity,
      addedAt: added,
      updatedAt: latest.isEmpty ? added : HybridClock.millisOf(latest),
      tags: tags..sort(),
      rating: (asInt(record['rating']) ?? 0).clamp(0, 5),
      notes: asString(record['notes']) ?? '',
      customLinks: CustomLink.listFrom(record['links']),
      enriched: record['enriched'] == true && !entity.isStale(DateTime.now()),
      watch: Watch(wanted: record['want'] == true, on: isoDay(record['watched']), episodes: episodes),
    );
  }

  MusicSet? _readSet(String id, LwwRecord? record) {
    final created = asTimestamp(record?['created']);
    final name = asText(record?['name']);
    if (record == null || created == null || name == null) return null;
    return MusicSet(
      id: id,
      name: name,
      description: asString(record['about']) ?? '',
      group: asString(record['group']) ?? '',
      color: asInt(record['color']) ?? MusicSet.defaultColor,
      createdAt: created,
      updatedAt: HybridClock.millisOf(record.latest),
      link: switch (asText(record['link'])) {
        final link? when isWebUrl(link) => link,
        _ => null,
      },
      itemKeys: [
        for (final member in _members(record))
          if (_items.containsKey(member.key)) member.key,
      ],
    );
  }

  static List<({String key, double position})> _members(LwwRecord? record) =>
      [
        for (final MapEntry(key: field, value: register) in (record?.fields ?? const {}).entries)
          if (field.startsWith(_memberField))
            if (asDouble(register.value) case final position?)
              (key: field.substring(_memberField.length), position: position),
      ]..sort((a, b) {
        final order = a.position.compareTo(b.position);
        return order != 0 ? order : a.key.compareTo(b.key);
      });
}

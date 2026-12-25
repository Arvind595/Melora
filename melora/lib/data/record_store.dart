import 'dart:convert';

import '../core/hybrid_clock.dart';
import '../core/ids.dart';
import '../sync/lww.dart';
import 'database.dart';

class RecordChange {
  const RecordChange(this.ids, {required this.fromSync});
  final Set<String> ids;
  final bool fromSync;
}

/// Every synced record, kept in memory and written through to SQLite.
///
/// The library and the shared settings are both views over this store, and
/// sync exchanges its contents without knowing what they mean.
class RecordStore {
  RecordStore(this._db, {int Function()? wallMillis}) {
    var node = _db.getMeta('node');
    if (node is! String || node.length != HybridClock.nodeLength) {
      node = newToken(HybridClock.nodeLength);
      _db.setMeta('node', node);
    }
    clock = HybridClock(node: node, wallMillis: wallMillis);
    revision = _db.getMeta('revision') as int? ?? 0;
    for (final row in _db.raw.select('SELECT id, data FROM records')) {
      final record = LwwRecord.fromJson(jsonDecode(row['data'] as String));
      if (record == null) continue;
      _records[row['id'] as String] = record;
      clock.observe(record.latest);
    }
  }

  final MeloraDatabase _db;
  final RecordMap _records = {};
  final _listeners = <void Function(RecordChange)>[];

  late final HybridClock clock;

  /// Goes up with every change. Sync compares it to know what was uploaded.
  late int revision;

  /// Whether deletions leave a marker behind. Without an account there is no
  /// other device to tell, so deleted records simply go away.
  bool get keepsDeletions => _db.getMeta('sync.account') != null;

  /// Signed out, but still holding the library of an account. What is deleted
  /// now comes back with the next sign-in, since no marker says otherwise.
  bool get isDetached => !keepsDeletions && _db.getMeta('sync.lastAccount') != null;

  LwwRecord? operator [](String id) => _records[id];
  Iterable<String> get ids => _records.keys;
  bool get isEmpty => _records.isEmpty;

  /// A consistent copy for uploading. Records are immutable, so this is cheap.
  RecordMap snapshot() => Map.of(_records);

  void listen(void Function(RecordChange) listener) => _listeners.add(listener);

  /// Applies one user action. All of its writes share a stamp and a transaction.
  void write(void Function(RecordWriter writer) action) {
    final writer = RecordWriter._(this, clock.tick());
    action(writer);
    if (writer._changed.isEmpty) return;
    _commit(writer._changed);
    _emit(RecordChange(writer._changed.keys.toSet(), fromSync: false));
  }

  /// Adds what the app comes with, under a [stamp] of its own. Whatever is there
  /// already is newer and stays.
  void seed(String stamp, void Function(RecordWriter writer) action) {
    final writer = RecordWriter._(this, stamp);
    action(writer);
    final fresh = {
      for (final MapEntry(key: id, value: record) in writer._changed.entries)
        if (record != null && _records[id] == null) id: record,
    };
    if (fresh.isEmpty) return;
    _commit(fresh);
    _emit(RecordChange(fresh.keys.toSet(), fromSync: false));
  }

  bool holdsSeed(String stamp) => _records.values.any((r) => r.latest == stamp);

  /// Takes records out on this device alone, without a marker.
  void drop(Set<String> ids) {
    if (ids.isEmpty) return;
    _commit({for (final id in ids) id: null});
    _emit(RecordChange(ids, fromSync: true));
  }

  /// Joins records from another device into this one. Returns the ids that
  /// changed here.
  Set<String> merge(RecordMap incoming) {
    final changed = <String, LwwRecord?>{};
    incoming.forEach((id, theirs) {
      clock.observe(theirs.latest);
      final ours = _records[id];
      final joined = ours == null ? theirs : LwwRecord.join(ours, theirs);
      if (ours == null || !joined.sameAs(ours)) changed[id] = joined;
    });
    if (changed.isEmpty) return const {};
    _commit(changed);
    final ids = changed.keys.toSet();
    _emit(RecordChange(ids, fromSync: true));
    return ids;
  }

  /// Whether [other] holds exactly the same edits as this device.
  bool sameAs(RecordMap other) =>
      other.length == _records.length && _records.entries.every((e) => other[e.key]?.sameAs(e.value) ?? false);

  /// Forgets deletion markers, so a library joined to a different account is
  /// added to it rather than deleting things from it.
  void dropDeletions() {
    final gone = {
      for (final MapEntry(:key, :value) in _records.entries)
        if (value.isTombstone) key: null,
    };
    if (gone.isNotEmpty) _commit(gone);
  }

  /// Removes everything from this device without telling other devices.
  void clear() {
    final all = _records.keys.toSet();
    if (all.isEmpty) return;
    _commit({for (final id in all) id: null});
    _emit(RecordChange(all, fromSync: true));
  }

  void _commit(Map<String, LwwRecord?> changes) {
    _db.transaction(() {
      final put = _db.raw.prepare('INSERT OR REPLACE INTO records (id, data) VALUES (?, ?)');
      final delete = _db.raw.prepare('DELETE FROM records WHERE id = ?');
      try {
        changes.forEach((id, record) {
          if (record == null) {
            delete.execute([id]);
          } else {
            put.execute([id, jsonEncode(record.toJson())]);
          }
        });
      } finally {
        put.close();
        delete.close();
      }
      _db.setMeta('revision', revision + 1);
    });
    // Memory follows only after the transaction is safely on disk.
    revision++;
    changes.forEach((id, record) {
      if (record == null) {
        _records.remove(id);
      } else {
        _records[id] = record;
      }
    });
  }

  void _emit(RecordChange change) {
    for (final listener in List.of(_listeners)) {
      listener(change);
    }
  }
}

/// Collects the writes of one user action.
class RecordWriter {
  RecordWriter._(this._store, this.stamp);

  final RecordStore _store;
  final String stamp;
  final Map<String, LwwRecord?> _changed = {};

  /// The record as it will be once this action is applied.
  LwwRecord? read(String id) => _changed.containsKey(id) ? _changed[id] : _store[id];

  void set(String id, String field, Object? value) {
    final record = read(id) ?? const LwwRecord();
    final current = record.fields[field];
    if (current != null && jsonEncode(current.value) == jsonEncode(value)) return;
    _changed[id] = record.withField(field, Register(value, stamp));
  }

  void setAll(String id, Map<String, Object?> values) => values.forEach((field, value) => set(id, field, value));

  void delete(String id) {
    if (read(id) == null) return;
    _changed[id] = _store.keepsDeletions ? LwwRecord(cut: stamp) : null;
  }
}

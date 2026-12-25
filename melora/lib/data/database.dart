import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

/// The app's SQLite file: synced records, small settings, and cached lookups.
class MeloraDatabase {
  MeloraDatabase._(this.raw) {
    raw.execute('PRAGMA journal_mode = WAL');
    raw.execute('PRAGMA synchronous = NORMAL');
    raw.execute('PRAGMA busy_timeout = 4000');
    _migrate();
  }

  factory MeloraDatabase.open(String path) => MeloraDatabase._(sqlite3.open(path));
  factory MeloraDatabase.memory() => MeloraDatabase._(sqlite3.openInMemory());

  static const schemaVersion = 1;

  final Database raw;

  void _migrate() {
    final version = raw.userVersion;
    if (version > schemaVersion) {
      throw StateError('This library was opened by a newer version of Melora. Update to use it.');
    }
    if (version == schemaVersion) return;
    transaction(() {
      raw.execute('''
        CREATE TABLE records (
          id TEXT NOT NULL PRIMARY KEY,
          data TEXT NOT NULL
        ) WITHOUT ROWID
      ''');
      raw.execute('''
        CREATE TABLE meta (
          key TEXT NOT NULL PRIMARY KEY,
          value TEXT NOT NULL
        ) WITHOUT ROWID
      ''');
      raw.execute('''
        CREATE TABLE cache (
          key TEXT NOT NULL PRIMARY KEY,
          value TEXT NOT NULL,
          expires INTEGER NOT NULL
        )
      ''');
      raw.userVersion = schemaVersion;
    });
  }

  T transaction<T>(T Function() body) {
    raw.execute('BEGIN IMMEDIATE');
    try {
      final result = body();
      raw.execute('COMMIT');
      return result;
    } catch (_) {
      raw.execute('ROLLBACK');
      rethrow;
    }
  }

  /// A small JSON value stored on this device only.
  Object? getMeta(String key) {
    final rows = raw.select('SELECT value FROM meta WHERE key = ?', [key]);
    if (rows.isEmpty) return null;
    try {
      return jsonDecode(rows.first['value'] as String);
    } on FormatException {
      return null;
    }
  }

  void setMeta(String key, Object? value) {
    if (value == null) {
      raw.execute('DELETE FROM meta WHERE key = ?', [key]);
    } else {
      raw.execute('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [key, jsonEncode(value)]);
    }
  }

  void close() => raw.close();
}

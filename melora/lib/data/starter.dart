import 'package:flutter/services.dart';

import 'backup.dart';
import 'database.dart';
import 'library.dart';
import 'record_store.dart';

/// The playlist that a new install starts with, so that there is something on
/// the shelf from the first moment.
///
/// It is stamped older than anything a user can do, and the same on every
/// device. So every edit and deletion wins over it, and two devices that both
/// start with it have one copy between them.
class Starter {
  Starter(this._db, this._records, this._library);

  final MeloraDatabase _db;
  final RecordStore _records;
  final Library _library;

  /// What comes with the app. tool/starter_test.dart makes these files.
  static const _file = 'assets/starter/must_have.json';

  /// Raise this when the file changes. Equal stamps have to mean equal content.
  static const version = 1;
  static final stamp = '${version.toRadixString(36).padLeft(9, '0')}000melora';

  static const _key = 'starter', _shown = 'shown', _done = 'done';

  /// Whether a library may take its place without asking. Not once the user has
  /// said that it should stay, or has asked for it.
  static bool isOnTrial(MeloraDatabase db) => db.getMeta(_key) == _shown;

  /// Whether to ask if it should stay.
  bool get isNew => _db.getMeta(_key) == _shown && _records.holdsSeed(stamp);

  /// Puts it on the shelf of an install that never had anything on it.
  Future<void> addToNewInstall({bool isUpgrade = false}) async {
    if (_db.getMeta(_key) != null) return;
    if (isUpgrade || !_records.isEmpty) {
      _db.setMeta(_key, _done);
      return;
    }
    await add();
    _db.setMeta(_key, _shown);
  }

  Future<void> add() async {
    final backup = Backup.parse(await rootBundle.loadString(_file));
    if (_records.keepsDeletions) {
      // There may be markers that it was removed, and only something newer than
      // those counts.
      _library.importAll(backup.items, backup.sets);
    } else {
      _library.seed(backup.items, backup.sets, stamp);
    }
  }

  void keep() {
    _db.setMeta(_key, _done);
    _library.touch();
  }

  /// Takes out what the user hasn't made their own.
  void remove() {
    _db.setMeta(_key, _done);
    _library.removeSeed(stamp);
  }
}

import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../core/json.dart';
import '../data/database.dart';
import '../data/library.dart';
import '../data/record_store.dart';
import '../data/starter.dart';
import 'drive_store.dart';
import 'google_account.dart';
import 'lww.dart';
import 'snapshot.dart';

enum SyncStatus {
  signedOut,

  /// Waiting for the user to finish in the browser or the account picker.
  signingIn,
  syncing,

  /// Signed in, nothing going on.
  idle,

  /// No connection, or Google is busy. Tries again by itself.
  waiting,

  /// Only the user can fix it.
  needsAttention,
}

/// What to do with a library that was synced with a different account.
enum JoinChoice { combine, startFresh, cancel }

/// Keeps the library the same on every device signed in to one Google account.
///
/// Drive has no way to say "replace this file only if nobody else did", so
/// uploaded files are never replaced. Each sync downloads the files it hasn't
/// seen, joins them into the local records, uploads the result as a new file if
/// it says more than any single existing one, and only then deletes the files it
/// has folded in. Two devices doing this at the same moment leave two files
/// behind, and the next sync joins those.
class SyncService extends ChangeNotifier {
  SyncService({
    required this._db,
    required this._records,
    required this._library,
    required this._auth,
    required this._drive,
    required this.deviceName,
    this.quietPeriod = const Duration(seconds: 4),
    this.pollInterval = const Duration(minutes: 5),
    this._now = DateTime.now,
  }) {
    _account = GoogleAccount.fromJson(_db.getMeta(_accountKey));
    _status = _account == null ? SyncStatus.signedOut : SyncStatus.idle;
    final last = asTimestamp(_db.getMeta(_lastKey));
    _lastSynced = last == null ? null : DateTime.fromMillisecondsSinceEpoch(last);
    _known = asStrings(_db.getMeta(_knownKey)).toSet();
    final covered = asMap(_db.getMeta(_coveredKey));
    if (covered case {'id': final String id, 'revision': final int revision}) {
      _covered = (id: id, revision: revision);
    }
    _records.listen((change) {
      if (!change.fromSync && isSignedIn) _localChange();
    });
  }

  // `sync.account` also tells the record store to keep deletion markers.
  static const _accountKey = 'sync.account',
      _lastAccountKey = 'sync.lastAccount',
      _joiningKey = 'sync.joining',
      _lastKey = 'sync.last',
      _knownKey = 'sync.known',
      _coveredKey = 'sync.covered';

  final MeloraDatabase _db;
  final RecordStore _records;
  final Library _library;
  final GoogleAuth _auth;
  final DriveStore _drive;
  final DateTime Function() _now;
  final String deviceName;

  /// How long to wait after an edit, so a burst of edits is one upload.
  final Duration quietPeriod;

  /// How often to look for changes made elsewhere while the app is open.
  final Duration pollInterval;

  late SyncStatus _status;
  GoogleAccount? _account;
  DateTime? _lastSynced;
  String? _message;
  AuthProblem? _problem;

  /// Files already joined into the local records.
  late Set<String> _known;

  /// The file that says exactly what this device said at a revision.
  ({String id, int revision})? _covered;

  /// Files that aren't readable. Left alone, never deleted.
  final _unreadable = <String>{};

  Timer? _quiet, _poll, _retry;
  int _failures = 0;
  Future<void>? _running;
  bool _again = false;

  /// Somebody is signing in and it isn't known yet who. Nothing syncs then, or
  /// one person's library could end up in another's account.
  bool _identifying = false;
  bool _disposed = false;

  SyncStatus get status => _status;
  GoogleAccount? get account => _account;
  bool get isSignedIn => _account != null;
  DateTime? get lastSynced => _lastSynced;

  /// Why sync is waiting or needs attention.
  String? get message => _message;
  AuthProblem? get problem => _problem;

  /// There are edits here that aren't in Google Drive yet.
  bool get hasUnsyncedChanges => isSignedIn && !_records.isEmpty && _covered?.revision != _records.revision;

  // ---------------------------------------------------------------- account

  /// Asks the user to sign in and finds out who it is. When that can't be told,
  /// the new sign-in is forgotten again.
  Future<GoogleAccount> _identify() async {
    await _auth.signIn();
    try {
      return await _drive.account();
    } catch (_) {
      await _auth.signOut();
      rethrow;
    }
  }

  /// Signs in and does the first sync. [onOtherAccount] is asked what to do when
  /// the library on this device was last synced with somebody else, and is told
  /// whether some of it is nowhere but here.
  ///
  /// Throws an [AuthException] or [DriveException] when signing in fails.
  Future<bool> signIn({
    required Future<JoinChoice> Function(GoogleAccount account, String previousEmail, bool onlyHere) onOtherAccount,
  }) async {
    _identifying = true;
    _set(SyncStatus.signingIn);
    try {
      final account = await _identify();
      final last = asMap(_db.getMeta(_lastAccountKey));
      final returning = last?['id'] == account.id;
      if (last != null && !returning && !_library.isEmpty) {
        final choice = await onOtherAccount(
          account,
          asString(last['email']) ?? 'another account',
          last['revision'] != _records.revision,
        );
        if (choice == JoinChoice.cancel) {
          await _auth.signOut();
          _set(SyncStatus.signedOut);
          return false;
        }
        if (choice == JoinChoice.startFresh) _records.clear();
      }
      await _auth.remember(account);
      // Also when an earlier first sync never got as far as joining.
      final joining = !returning || _db.getMeta(_joiningKey) == true;
      if (joining) _records.dropDeletions();
      _forgetFiles();
      _db.setMeta(_accountKey, account.toJson());
      _db.setMeta(_lastAccountKey, {'id': account.id, 'email': account.email});
      // Survives a restart, in case the first sync doesn't finish.
      _db.setMeta(_joiningKey, joining ? true : null);
      _account = account;
      _set(SyncStatus.idle);
    } catch (_) {
      _set(isSignedIn ? SyncStatus.idle : SyncStatus.signedOut);
      rethrow;
    } finally {
      _identifying = false;
    }
    start();
    await syncNow();
    return true;
  }

  void cancelSignIn() => _auth.cancelSignIn();

  /// Renews a sign-in that ran out, without touching the library.
  Future<void> signInAgain() async {
    final expected = _account;
    if (expected == null) return;
    final before = _status, message = _message, problem = _problem;
    _identifying = true;
    _set(SyncStatus.signingIn);
    try {
      // A sync that is under way would go on with the new sign-in.
      await _running;
      final account = await _identify();
      if (account.id != expected.id) {
        await _auth.signOut();
        throw AuthException(
          AuthProblem.expired,
          'That was ${account.email}. Choose ${expected.email} to go on, or sign out first to switch accounts.',
        );
      }
      await _auth.remember(account);
      _set(SyncStatus.idle);
    } catch (_) {
      _set(before, message: message, problem: problem);
      rethrow;
    } finally {
      _identifying = false;
    }
    await syncNow();
  }

  /// Signs out on this device. With [removeLibrary] the local copy goes too,
  /// which is refused while it has edits that never reached Google Drive,
  /// unless [force] is set.
  Future<void> signOut({bool removeLibrary = false, bool force = false}) async {
    if (hasUnsyncedChanges && !force) {
      await flush(const Duration(seconds: 20));
      if (removeLibrary && hasUnsyncedChanges) {
        throw const DriveException(
          DriveProblem.offline,
          'Some changes on this device haven’t reached Google Drive yet.',
        );
      }
    }
    _stop();
    await _running;
    await _auth.signOut();
    // For telling later whether the library here has anything the account hasn't.
    final uploaded = hasUnsyncedChanges ? null : _records.revision;
    _db.setMeta(_lastAccountKey, {...?asMap(_db.getMeta(_lastAccountKey)), 'revision': uploaded});
    _account = null;
    _db.setMeta(_accountKey, null);
    _db.setMeta(_lastKey, null);
    _lastSynced = null;
    _forgetFiles();
    if (removeLibrary) {
      _records.clear();
      // Whatever is saved from here on belongs to nobody yet.
      _db.setMeta(_lastAccountKey, null);
      _db.setMeta(_joiningKey, null);
    }
    _set(SyncStatus.signedOut);
  }

  /// Deletes everything Melora stored in Google Drive and signs out here. The
  /// library on this device stays.
  Future<void> deleteCloudCopy() async {
    _stop();
    await _running;
    try {
      for (final file in await _drive.list()) {
        await _drive.delete(file.id);
      }
    } catch (_) {
      start();
      rethrow;
    }
    // Nothing to flush: the user just asked for the cloud copy to go.
    _covered = null;
    await signOut(force: true);
  }

  // --------------------------------------------------------------- schedule

  /// Starts watching for changes elsewhere. Call when the app comes forward.
  void start() {
    if (!isSignedIn || _disposed) return;
    _poll?.cancel();
    _poll = Timer.periodic(pollInterval, (_) => unawaited(syncNow()));
  }

  /// Call when the app goes to the background.
  void pause() {
    _poll?.cancel();
    if (_quiet?.isActive ?? false) {
      _quiet!.cancel();
      unawaited(syncNow());
    }
  }

  void _stop() {
    _quiet?.cancel();
    _poll?.cancel();
    _retry?.cancel();
    _failures = 0;
  }

  void _localChange() {
    _quiet?.cancel();
    _quiet = Timer(quietPeriod, () => unawaited(syncNow()));
    notifyListeners();
  }

  /// Uploads outstanding edits, giving up after [limit].
  Future<void> flush(Duration limit) async {
    if (!hasUnsyncedChanges) return;
    try {
      await syncNow().timeout(limit);
    } on TimeoutException {
      // It stays marked as unsynced and goes out next time.
    }
  }

  /// Syncs now. Never throws: the result is in [status] and [message].
  Future<void> syncNow() async {
    if (!isSignedIn || _disposed || _identifying) return;
    if (_running case final running?) {
      _again = true;
      return running;
    }
    _quiet?.cancel();
    _retry?.cancel();
    final run = _running = _runs();
    try {
      await run;
    } finally {
      _running = null;
    }
  }

  Future<void> _runs() async {
    do {
      _again = false;
      _set(SyncStatus.syncing);
      try {
        await _sync();
        _failures = 0;
        _lastSynced = _now();
        _db.setMeta(_lastKey, _lastSynced!.millisecondsSinceEpoch);
        _set(SyncStatus.idle);
      } on NewerSnapshotException {
        _again = false;
        _set(
          SyncStatus.needsAttention,
          message: 'Another device uses a newer version of Melora. Update this one to keep syncing.',
        );
      } on AuthException catch (error) {
        _again = false;
        if (error.problem == AuthProblem.offline) {
          _wait(error.message);
        } else {
          _set(SyncStatus.needsAttention, message: error.message, problem: error.problem);
        }
      } on DriveException catch (error) {
        _again = false;
        switch (error.problem) {
          case DriveProblem.offline || DriveProblem.busy || DriveProblem.missing || DriveProblem.other:
            _wait(error.message);
          case DriveProblem.denied:
            _set(SyncStatus.needsAttention, message: error.message, problem: AuthProblem.expired);
          case DriveProblem.notSetUp:
            _set(SyncStatus.needsAttention, message: error.message, problem: AuthProblem.notSetUp);
          case DriveProblem.full:
            _set(SyncStatus.needsAttention, message: error.message);
        }
      }
    } while (_again && isSignedIn);
  }

  void _wait(String message) {
    _set(SyncStatus.waiting, message: message);
    final delay = Duration(seconds: 15 * (1 << _failures.clamp(0, 5)));
    _failures++;
    _retry?.cancel();
    _retry = Timer(delay, () => unawaited(syncNow()));
  }

  // ------------------------------------------------------------------- sync

  Future<void> _sync() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final files = await _drive.list();
      final present = {for (final f in files) f.id};
      _known.retainAll(present);

      final incoming = <String, RecordMap>{};
      var raced = false;
      for (final id in present.difference(_known).difference(_unreadable)) {
        try {
          incoming[id] = await _decode(await _drive.download(id));
        } on DriveException catch (error) {
          if (error.problem != DriveProblem.missing) rethrow;
          // Another device just folded this file into a newer one.
          raced = true;
          break;
        } on FormatException {
          _unreadable.add(id);
        }
      }
      if (raced) continue;

      _merge(incoming.values);
      _known.addAll(incoming.keys);
      for (final MapEntry(key: id, value: records) in incoming.entries) {
        if (_records.sameAs(records)) _covered = (id: id, revision: _records.revision);
      }
      _saveFiles();

      final covered = _covered;
      final upToDate = covered != null && covered.revision == _records.revision && present.contains(covered.id);
      if (!upToDate && !(_records.isEmpty && files.isEmpty)) {
        final revision = _records.revision;
        final uploaded = await _drive.upload(
          await _encode(_records.snapshot()),
          device: deviceName,
          items: _library.length,
        );
        _known.add(uploaded.id);
        _covered = (id: uploaded.id, revision: revision);
        _saveFiles();
      }

      for (final id in present) {
        if (id == _covered?.id || !_known.contains(id)) continue;
        await _drive.delete(id);
        _known.remove(id);
      }
      _saveFiles();
      return;
    }
    throw const DriveException(
      DriveProblem.busy,
      'Several devices are syncing at once. Melora will try again shortly.',
    );
  }

  // Big libraries are packed and unpacked off the UI thread.

  static Future<RecordMap> _decode(Uint8List bytes) async =>
      bytes.length < 64 * 1024 ? Snapshot.decode(bytes) : Isolate.run(() => Snapshot.decode(bytes));

  Future<Uint8List> _encode(RecordMap records) async {
    final device = deviceName, at = _now();
    return records.length < 400
        ? Snapshot.encode(records, device: device, at: at)
        : Isolate.run(() => Snapshot.encode(records, device: device, at: at));
  }

  void _merge(Iterable<RecordMap> files) {
    final joining = _db.getMeta(_joiningKey) == true;
    final all = <String, LwwRecord>{};
    for (final file in files) {
      file.forEach((id, record) {
        final other = all[id];
        all[id] = other == null ? record : LwwRecord.join(other, record);
      });
    }
    if (joining) {
      if (all.isNotEmpty) {
        // The example a new install comes with is not worth adding to a library
        // that exists already.
        if (Starter.isOnTrial(_db)) _library.removeSeed(Starter.stamp, quietly: true);
        _library.join(all);
      }
      _db.setMeta(_joiningKey, null);
    } else {
      _records.merge(all);
    }
  }

  void _forgetFiles() {
    _known = {};
    _covered = null;
    _unreadable.clear();
    _saveFiles();
  }

  void _saveFiles() {
    _db.setMeta(_knownKey, _known.toList());
    final covered = _covered;
    _db.setMeta(_coveredKey, covered == null ? null : {'id': covered.id, 'revision': covered.revision});
  }

  void _set(SyncStatus status, {String? message, AuthProblem? problem}) {
    _status = status;
    _message = message;
    _problem = problem;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}

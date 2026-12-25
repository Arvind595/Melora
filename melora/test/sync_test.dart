import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/core/hybrid_clock.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/sync/drive_store.dart';
import 'package:melora/sync/google_account.dart';
import 'package:melora/sync/lww.dart';
import 'package:melora/sync/snapshot.dart';
import 'package:melora/sync/sync_service.dart';

import 'support/device.dart';
import 'support/fake_google.dart';

void main() {
  late FakeGoogle google;
  late TestClock clock;
  late Device phone, pc;
  final devices = <Device>[];

  Device device(String name, {int skew = 0}) {
    final d = Device(name, google, clock, skew: skew);
    devices.add(d);
    return d;
  }

  setUp(() async {
    google = await FakeGoogle.start();
    clock = TestClock();
    phone = device('Pixel');
    pc = device('Desk');
  });

  tearDown(() async {
    for (final d in devices) {
      d.dispose();
    }
    devices.clear();
    await google.close();
  });

  Future<void> bothSignedIn() async {
    await phone.signIn();
    await pc.signIn();
    expect(phone.sync.status, SyncStatus.idle);
    expect(pc.sync.status, SyncStatus.idle);
  }

  /// Syncs until nobody has anything new to say.
  Future<void> settle([List<Device>? who]) async {
    for (var i = 0; i < 2; i++) {
      for (final d in who ?? [phone, pc]) {
        await d.sync.syncNow();
        expect(d.sync.status, SyncStatus.idle, reason: d.sync.message);
      }
    }
  }

  group('two devices', () {
    test('a library saved on one appears on the other', () async {
      final a = phone.library.save(song(1), tags: ['road trip']);
      phone.library
        ..rate(a.key, 4)
        ..setNotes(a.key, 'First heard on the radio');
      final set = phone.library.createSet('Drive', group: 'Mood', itemKeys: [a.key]);
      await bothSignedIn();

      final copy = pc.library.item(a.key)!;
      expect(
        [copy.rating, copy.notes, copy.tags],
        [
          4,
          'First heard on the radio',
          ['road trip'],
        ],
      );
      expect(pc.library.set(set.id)!.itemKeys, [a.key]);
      expect(pc.visible, phone.visible);
      expect(pc.sync.account!.email, 'ann@example.com');
    });

    test('edits to different details of one song are both kept', () async {
      final key = phone.library.save(song(1)).key;
      await bothSignedIn();
      phone.library.rate(key, 5);
      pc.library
        ..setNotes(key, 'Best on vinyl')
        ..addTags([key], ['rock']);
      await settle();
      for (final d in [phone, pc]) {
        final item = d.library.item(key)!;
        expect(
          [item.rating, item.notes, item.tags],
          [
            5,
            'Best on vinyl',
            ['rock'],
          ],
        );
      }
    });

    test('the later edit of the same detail wins, whatever the sync order', () async {
      final key = phone.library.save(song(1)).key;
      await bothSignedIn();
      pc.library.rate(key, 2);
      phone.library.rate(key, 5);
      await settle([pc, phone]);
      expect(pc.library.item(key)!.rating, 5);
      expect(phone.library.item(key)!.rating, 5);
    });

    test('a device with a slow clock can still change what it has seen', () async {
      final slow = device('Slow', skew: -const Duration(days: 400).inMilliseconds);
      final key = phone.library.save(song(1)).key;
      phone.library.rate(key, 1);
      await phone.signIn();
      await slow.signIn();
      slow.library.rate(key, 4);
      await settle([slow, phone]);
      expect(phone.library.item(key)!.rating, 4);
    });

    test('removing a song and a tag travels, and removed songs leave sets', () async {
      final [a, b] = phone.library.saveAll([song(1), song(2)], tags: ['x', 'y']);
      final set = phone.library.createSet('Both', itemKeys: [a, b]);
      await bothSignedIn();
      phone.library
        ..remove([a])
        ..removeTag([b], 'x');
      await settle();
      expect(pc.library.contains(a), isFalse);
      expect(pc.library.item(b)!.tags, ['y']);
      expect(pc.library.set(set.id)!.itemKeys, [b]);
    });

    test('an edit made elsewhere does not bring a removed song back', () async {
      final key = phone.library.save(song(1)).key;
      await bothSignedIn();
      phone.library.remove([key]);
      pc.library.setNotes(key, 'Written after the removal, before syncing');
      pc.library.enrich(key, song(1, title: 'Song 1'));
      await settle();
      expect(phone.library.contains(key), isFalse);
      expect(pc.library.contains(key), isFalse);
    });

    test('a song saved again after removal starts clean everywhere', () async {
      final key = phone.library.save(song(1), tags: ['old']).key;
      phone.library.rate(key, 3);
      await bothSignedIn();
      phone.library.remove([key]);
      phone.library.save(song(1), tags: ['new']);
      await settle();
      final item = pc.library.item(key)!;
      expect(
        [item.rating, item.tags],
        [
          0,
          ['new'],
        ],
      );
    });

    test('undoing a removal restores everything on both', () async {
      final [a, b, c] = phone.library.saveAll([song(1), song(2), song(3)], tags: ['t']);
      final set = phone.library.createSet('All', itemKeys: [a, b, c]);
      await bothSignedIn();
      final before = phone.visible;
      final removal = phone.library.remove([b]);
      await settle();
      expect(pc.library.length, 2);
      phone.library.restore(removal);
      await settle();
      expect(pc.library.set(set.id)!.itemKeys, [a, b, c]);
      expect(pc.visible, before);
    });

    test('moves made on both devices are kept', () async {
      final keys = phone.library.saveAll([for (var i = 1; i <= 5; i++) song(i)]);
      final id = phone.library.createSet('Order', itemKeys: keys).id;
      await bothSignedIn();
      phone.library.moveInSet(id, 4, 0);
      pc.library.moveInSet(id, 1, 3);
      await settle();
      expect(phone.library.set(id)!.itemKeys, [keys[4], keys[0], keys[2], keys[3], keys[1]]);
      expect(pc.visible, phone.visible);
    });

    test('music services sync, appearance does not', () async {
      await bothSignedIn();
      phone.settings.update((s) => s.copyWith(defaultService: 'jiosaavn', region: 'in', theme: ThemeChoice.light));
      await settle();
      expect(pc.settings.value.defaultService, 'jiosaavn');
      expect(pc.settings.value.region, 'in');
      expect(pc.settings.value.theme, ThemeChoice.dark);
    });
  });

  group('joining an account', () {
    test('two separate libraries are combined without losing anything', () async {
      final shared = song(1).key;
      phone.library.save(song(1), tags: ['phone']);
      phone.library.setNotes(shared, 'Note from the phone');
      phone.library.save(song(2));
      pc.library.save(song(1), tags: ['pc']);
      pc.library.setNotes(shared, 'Note from the PC');
      pc.library.save(song(3));
      await bothSignedIn();
      await settle();

      expect(phone.library.length, 3);
      final item = phone.library.item(shared)!;
      expect(item.tags, ['pc', 'phone']);
      expect(item.notes, allOf(contains('Note from the phone'), contains('Note from the PC')));
      expect(pc.visible, phone.visible);
    });

    test('sets with the same name become one', () async {
      final a = phone.library.save(song(1)).key, b = pc.library.save(song(2)).key;
      phone.library.createMoodSets();
      pc.library.createMoodSets();
      final onPhone = phone.library.sets.firstWhere((s) => s.name == 'Chill');
      final onPc = pc.library.sets.firstWhere((s) => s.name == 'Chill');
      phone.library.addToSet(onPhone.id, [a]);
      pc.library.addToSet(onPc.id, [b]);
      await bothSignedIn();
      await settle();
      expect(phone.library.sets, hasLength(8));
      expect(phone.library.sets.singleWhere((s) => s.name == 'Chill').itemKeys, unorderedEquals([a, b]));
      expect(pc.visible, phone.visible);
    });

    test('an old deletion in the cloud does not remove what is saved here', () async {
      pc.library.save(song(1), tags: ['mine']);
      final key = phone.library.save(song(1)).key;
      await phone.signIn();
      phone.library.remove([key]);
      await phone.sync.syncNow();
      await pc.signIn();
      expect(pc.library.item(key)?.tags, ['mine']);
      await settle();
      expect(phone.library.item(key)?.tags, ['mine']);
    });

    test('an interrupted first sync still joins, not merges, next time', () async {
      phone.library.save(song(1));
      phone.library.setNotes(song(1).key, 'phone');
      await phone.signIn();
      pc.library.save(song(1));
      pc.library.setNotes(song(1).key, 'pc');
      var broken = true;
      google.onDrive = (method, uri) async =>
          broken && uri.queryParameters['alt'] == 'media' ? (500, 'backendError') : null;
      unawaited(pc.signIn());
      await _until(() => pc.sync.status == SyncStatus.waiting);
      broken = false;
      await pc.sync.syncNow();
      expect(pc.library.item(song(1).key)!.notes, allOf(contains('phone'), contains('pc')));
    });

    test('asks before mixing in a library from another account', () async {
      phone.library.save(song(1));
      await phone.signIn();
      await phone.sync.signOut();
      google.user = 'bob@example.com';

      expect(await phone.signIn(JoinChoice.cancel), isFalse);
      expect(phone.sync.status, SyncStatus.signedOut);
      expect(google.filesOf('bob@example.com'), isEmpty);

      expect(await phone.signIn(JoinChoice.startFresh), isTrue);
      expect(phone.library.isEmpty, isTrue);
      expect(google.filesOf('ann@example.com'), hasLength(1), reason: 'the first account keeps its library');
    });
  });

  group('signing out', () {
    test('uploads what is outstanding and keeps the library here', () async {
      await phone.signIn();
      phone.library.save(song(1));
      expect(phone.sync.hasUnsyncedChanges, isTrue);
      await phone.sync.signOut();
      expect(phone.library.length, 1);
      expect(phone.secrets.value, isNull);
      await pc.signIn();
      expect(pc.library.length, 1);
    });

    test('removing the library here does not remove it from the account', () async {
      phone.library.save(song(1));
      await bothSignedIn();
      await phone.sync.signOut(removeLibrary: true);
      expect(phone.library.isEmpty, isTrue);
      await settle([pc]);
      expect(pc.library.length, 1);
    });

    test('refuses to remove edits that never reached the cloud', () async {
      await phone.signIn();
      phone.library.save(song(1));
      google.onDrive = (_, _) async => (403, 'storageQuotaExceeded');
      await expectLater(phone.sync.signOut(removeLibrary: true), throwsA(isA<DriveException>()));
      expect(phone.sync.isSignedIn, isTrue);
      expect(phone.library.length, 1);
      await phone.sync.signOut(removeLibrary: true, force: true);
      expect(phone.library.isEmpty, isTrue);
    });

    test('things removed while signed out come back rather than vanish everywhere', () async {
      final key = phone.library.save(song(1)).key;
      await bothSignedIn();
      await phone.sync.signOut();
      phone.library.remove([key]);
      await phone.signIn();
      await settle();
      expect(phone.library.contains(key), isTrue);
      expect(pc.library.contains(key), isTrue);
    });

    test('deleting the cloud copy leaves this device alone', () async {
      phone.library.save(song(1));
      await phone.signIn();
      await phone.sync.deleteCloudCopy();
      expect(google.files, isEmpty);
      expect(phone.library.length, 1);
      expect(phone.sync.isSignedIn, isFalse);
    });
  });

  group('the files in Drive', () {
    test('stay at one, and are only uploaded when something changed', () async {
      phone.library.save(song(1));
      await bothSignedIn();
      expect(google.files, hasLength(1));
      expect(google.log.where((l) => l.startsWith('POST')), hasLength(1), reason: 'the PC had nothing to add');
      google.log.clear();
      await settle();
      expect(google.log.toSet(), {'GET /files'}, reason: 'an idle check is one small request');
      pc.library.rate(song(1).key, 5);
      await settle();
      expect(google.files, hasLength(1));
      expect(google.files.single.properties, {'device': 'Desk', 'items': '1'});
    });

    test('two uploads at the same moment lose nothing', () async {
      await bothSignedIn();
      phone.library.save(song(1));
      pc.library.save(song(2));
      // Hold both uploads until each device has listed the same old files.
      final gate = Completer<void>();
      var waiting = 0;
      google.onDrive = (method, uri) async {
        if (method == 'POST') {
          if (++waiting == 2) gate.complete();
          await gate.future;
        }
        return null;
      };
      await Future.wait([phone.sync.syncNow(), pc.sync.syncNow()]);
      google.onDrive = null;
      expect(google.files, hasLength(2));
      await settle();
      expect(phone.library.length, 2);
      expect(pc.visible, phone.visible);
      expect(google.files, hasLength(1));
    });

    test('a file folded away mid-sync is found in its successor', () async {
      await bothSignedIn();
      phone.library.save(song(1));
      await phone.sync.syncNow();
      var raced = false;
      google.onDrive = (method, uri) async {
        if (!raced && uri.queryParameters['alt'] == 'media') {
          raced = true;
          phone.library.save(song(2));
          await phone.sync.syncNow();
        }
        return null;
      };
      await pc.sync.syncNow();
      expect(raced, isTrue);
      expect(pc.sync.status, SyncStatus.idle);
      expect(pc.library.length, 2);
    });

    test('from a newer version are left strictly alone', () async {
      phone.library.save(song(1));
      await phone.signIn();
      final newer = gzip.encode(utf8.encode(jsonEncode({'format': 'melora-sync', 'version': 2, 'records': {}})));
      final file = google.files.single;
      google.files[0] = FakeFile('newer', file.owner, Uint8List.fromList(newer), const {}, file.created);
      phone.library.save(song(2));
      google.log.clear();
      await phone.sync.syncNow();
      expect(phone.sync.status, SyncStatus.needsAttention);
      expect(phone.sync.message, contains('newer version'));
      expect(google.files.single.id, 'newer');
      expect(google.log.where((l) => !l.startsWith('GET')), isEmpty);
    });

    test('that are damaged are ignored but not deleted', () async {
      phone.library.save(song(1));
      google.files.add(FakeFile('junk', 'ann@example.com', Uint8List.fromList([1, 2, 3]), const {}, DateTime(2026)));
      await bothSignedIn();
      expect(pc.library.length, 1);
      expect(google.files.map((f) => f.id), contains('junk'));
    });

    test('hold fields this version does not know, and keep them', () async {
      phone.library.save(song(1));
      await phone.signIn();
      final stamp = HybridClock(node: 'future').tick();
      final records = {...phone.records.snapshot()};
      final id = 'item/${song(1).key}';
      records[id] = records[id]!.withField('mood-ring', Register('teal', stamp));
      final file = google.files.single;
      final bytes = Snapshot.encode(records, device: 'Future', at: DateTime(2026));
      google.files[0] = FakeFile('future', file.owner, bytes, const {}, file.created);
      pc.library.save(song(2));
      await pc.signIn();
      final stored = Snapshot.decode(google.files.single.bytes);
      expect(stored[id]!['mood-ring'], 'teal');
    });
  });

  group('trouble', () {
    test('an expired token is renewed without anyone noticing', () async {
      await phone.signIn();
      google.expireAccess();
      phone.library.save(song(1));
      await phone.sync.syncNow();
      expect(phone.sync.status, SyncStatus.idle);
      expect(google.files, hasLength(1));
    });

    test('revoked access asks for a new sign-in and keeps the edits', () async {
      await phone.signIn();
      google.revoke();
      phone.library.save(song(1));
      await phone.sync.syncNow();
      expect(phone.sync.status, SyncStatus.needsAttention);
      expect(phone.sync.problem, AuthProblem.expired);
      await phone.sync.signInAgain();
      expect(phone.sync.status, SyncStatus.idle);
      expect(google.files, hasLength(1));
    });

    test('signing in again as somebody else is turned away', () async {
      await phone.signIn();
      google
        ..revoke()
        ..user = 'bob@example.com';
      await expectLater(phone.sync.signInAgain(), throwsA(isA<AuthException>()));
      expect(phone.sync.account!.email, 'ann@example.com');
      expect(google.filesOf('bob@example.com'), isEmpty);
    });

    test('no connection means waiting, not failing', () async {
      await phone.signIn();
      phone.library.save(song(1));
      await google.close();
      await phone.sync.syncNow();
      expect(phone.sync.status, SyncStatus.waiting);
      expect(phone.sync.hasUnsyncedChanges, isTrue);
      expect(phone.library.length, 1);
    });

    test('a full Drive and a missing API say so in words', () async {
      await phone.signIn();
      phone.library.save(song(1));
      google.onDrive = (method, _) async => method == 'POST' ? (403, 'storageQuotaExceeded') : null;
      await phone.sync.syncNow();
      expect(phone.sync.message, contains('storage is full'));
      google.onDrive = (_, _) async => (403, 'accessNotConfigured');
      await phone.sync.syncNow();
      expect(phone.sync.problem, AuthProblem.notSetUp);
    });

    test('a busy server is retried within the same sync', () async {
      await phone.signIn();
      phone.library.save(song(1));
      var failures = 2;
      google.onDrive = (_, _) async => failures-- > 0 ? (429, 'rateLimitExceeded') : null;
      await phone.sync.syncNow();
      expect(phone.sync.status, SyncStatus.idle);
    });

    test('edits made while a sync is running are sent too', () async {
      await phone.signIn();
      phone.library.save(song(1));
      var once = true;
      google.onDrive = (method, _) async {
        if (method == 'POST' && once) {
          once = false;
          phone.library.save(song(2));
          unawaited(phone.sync.syncNow());
        }
        return null;
      };
      await phone.sync.syncNow();
      expect(phone.sync.hasUnsyncedChanges, isFalse);
      await pc.signIn();
      expect(pc.library.length, 2);
    });
  });

  test('a big library goes through in a resumable upload', () async {
    final random = Random(1);
    String noise() => String.fromCharCodes([for (var i = 0; i < 900; i++) 33 + random.nextInt(90)]);
    phone.library.importAll([
      for (var i = 0; i < 6000; i++) LibraryItem(entity: song(i), addedAt: i, updatedAt: i, notes: noise()),
    ], const []);
    await phone.signIn();
    expect(phone.sync.message, isNull);
    expect(google.files.single.bytes.length, greaterThan(4 * 1024 * 1024));
    await pc.signIn();
    expect(pc.library.length, 6000);
  });

  test('random edits on three devices always end up the same', () async {
    final random = Random(20261225);
    final laptop = device('Laptop', skew: -90 * 60 * 1000);
    final all = [phone, pc, laptop];
    for (final d in all) {
      await d.signIn();
    }
    for (var step = 0; step < 400; step++) {
      final d = all[random.nextInt(3)];
      final lib = d.library;
      final entity = song(random.nextInt(12));
      final set = lib.sets.isEmpty ? null : lib.sets[random.nextInt(lib.sets.length)];
      switch (random.nextInt(12)) {
        case 0 || 1 || 2:
          lib.save(entity, tags: ['t${random.nextInt(4)}']);
        case 3:
          lib.remove([entity.key]);
        case 4:
          lib.rate(entity.key, random.nextInt(6));
        case 5:
          lib.setNotes(entity.key, 'note $step');
        case 6:
          lib.removeTag([entity.key], 't${random.nextInt(4)}');
        case 7:
          if (lib.sets.length < 4) lib.createSet('Set $step', itemKeys: [for (final i in lib.items.take(3)) i.key]);
        case 8:
          if (set != null) lib.toggleInSet(set.id, entity.key);
        case 9:
          if (set != null && set.itemKeys.length > 1) {
            lib.moveInSet(set.id, random.nextInt(set.itemKeys.length), random.nextInt(set.itemKeys.length));
          }
        case 10:
          if (set != null && random.nextInt(4) == 0) lib.deleteSet(set.id);
        case 11:
          await d.sync.syncNow();
      }
    }
    await settle(all);
    await settle(all);
    expect(phone.visible, isNotEmpty);
    expect(pc.visible, phone.visible);
    expect(laptop.visible, phone.visible);
    expect(google.files, hasLength(1));
  });
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 400 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  expect(condition(), isTrue);
}

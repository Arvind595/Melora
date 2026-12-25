import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:melora/data/starter.dart';
import 'package:melora/sync/drive_store.dart';
import 'package:melora/sync/google_account.dart';
import 'package:melora/sync/sync_service.dart';

import 'support/device.dart';
import 'support/fake_google.dart';

/// Unusual orders of events in which a library could get lost or mixed up.
void main() {
  late FakeGoogle google;
  late TestClock clock;
  late Device phone, pc;

  setUp(() async {
    google = await FakeGoogle.start();
    clock = TestClock();
    phone = Device('Pixel', google, clock);
    pc = Device('Desk', google, clock);
  });

  tearDown(() async {
    phone.dispose();
    pc.dispose();
    await google.close();
  });

  Future<void> settle() async {
    for (var i = 0; i < 2; i++) {
      for (final d in [phone, pc]) {
        if (!d.sync.isSignedIn) continue;
        await d.sync.syncNow();
        expect(d.sync.status, SyncStatus.idle, reason: d.sync.message);
      }
    }
  }

  group('signing in again with somebody else’s account', () {
    setUp(() async {
      phone.library.save(song(1));
      await phone.signIn();
      google.revoke();
      await phone.sync.syncNow();
      expect(phone.sync.status, SyncStatus.needsAttention);
      google.user = 'bob@example.com';
    });

    test('mixes nothing when the check of the account fails', () async {
      google.onDrive = (_, uri) async => uri.path.endsWith('/about') ? (400, 'unknown') : null;
      await expectLater(phone.sync.signInAgain(), throwsA(isA<DriveException>()));
      google.onDrive = null;
      await phone.sync.syncNow();
      expect(google.filesOf('bob@example.com'), isEmpty);
      expect(phone.library.length, 1);
      expect(phone.sync.status, SyncStatus.needsAttention);
      expect(phone.sync.account!.email, 'ann@example.com');
    });

    test('mixes nothing when a sync is asked for during the check', () async {
      google.onDrive = (_, uri) async {
        if (uri.path.endsWith('/about')) await phone.sync.syncNow();
        return null;
      };
      await expectLater(phone.sync.signInAgain(), throwsA(isA<AuthException>()));
      expect(google.filesOf('bob@example.com'), isEmpty);
    });
  });

  group('the first sign-in on another device', () {
    test('leaves sets with the same name apart when both were in the cloud', () async {
      final a = phone.library.save(song(1)).key, b = phone.library.save(song(2)).key;
      phone.library
        ..createSet('Discover Weekly', group: 'Playlist', itemKeys: [a])
        ..createSet('Discover Weekly', group: 'Playlist', itemKeys: [b]);
      await phone.signIn();
      final c = pc.library.save(song(3)).key;
      pc.library.createSet('Discover Weekly', group: 'Playlist', itemKeys: [c]);
      await pc.signIn();
      await settle();
      for (final d in [phone, pc]) {
        final sets = d.library.sets.where((s) => s.name == 'Discover Weekly').toList();
        expect(sets, hasLength(2), reason: 'the one from here goes into one of them');
        expect({for (final s in sets) ...s.itemKeys}, {a, b, c});
        expect(sets.where((s) => s.itemKeys.contains(a) && s.itemKeys.contains(b)), isEmpty);
      }
    });

    test('keeps notes, rating and tags of a song that was removed and saved again elsewhere', () async {
      final key = pc.library.save(song(1), tags: ['mine']).key;
      pc.library
        ..rate(key, 4)
        ..setNotes(key, 'From the PC')
        ..createSet('Here', itemKeys: [key]);
      phone.library.save(song(1));
      await phone.signIn();
      phone.library.remove([key]);
      phone.library.save(song(1), tags: ['theirs']);
      await phone.sync.syncNow();
      await pc.signIn();
      await settle();
      for (final d in [phone, pc]) {
        final item = d.library.item(key)!;
        expect((item.rating, item.notes, item.tags.toSet().length), (4, 'From the PC', 2), reason: d.name);
        expect(d.library.sets.single.itemKeys, [key]);
      }
    });

    test('keeps what the cloud says when it was removed and saved again here', () async {
      // Bob's account knows the song with notes.
      final key = pc.library.save(song(1), tags: ['bob']).key;
      pc.library
        ..rate(key, 5)
        ..setNotes(key, 'From Bob');
      google.user = 'bob@example.com';
      await pc.signIn();
      // This phone removed and saved it again while signed in as Ann.
      google.user = 'ann@example.com';
      phone.library.save(song(1));
      await phone.signIn();
      phone.library.remove([key]);
      phone.library.save(song(1));
      await phone.sync.signOut();
      google.user = 'bob@example.com';
      await phone.signIn();
      await settle();
      for (final d in [phone, pc]) {
        final item = d.library.item(key)!;
        expect((item.rating, item.notes, item.tags.join()), (5, 'From Bob', 'bob'), reason: d.name);
      }
    });

    test('still counts as the first after it failed and the user signed out', () async {
      phone.library.save(song(1));
      phone.library.save(song(2));
      phone.library.setNotes(song(1).key, 'phone');
      await phone.signIn();
      phone.library.remove([song(2).key]);
      await phone.sync.syncNow();

      // Older than the deletion, and never synced.
      final old = Device('Old laptop', google, TestClock()..millis = DateTime.utc(2025).millisecondsSinceEpoch);
      addTearDown(old.dispose);
      old.library.save(song(1));
      old.library.save(song(2));
      old.library.setNotes(song(1).key, 'laptop');
      google.onDrive = (_, uri) async => uri.queryParameters['alt'] == 'media' ? (400, 'unknown') : null;
      await old.signIn();
      expect(old.sync.status, SyncStatus.waiting);
      await old.sync.signOut();
      google.onDrive = null;
      await old.signIn();
      expect(old.sync.status, SyncStatus.idle);
      expect(old.library.item(song(1).key)!.notes, allOf(contains('phone'), contains('laptop')));
      expect(old.library.contains(song(2).key), isTrue);
    });
  });

  group('switching to somebody else’s library', () {
    setUp(() async {
      phone.library.save(song(1));
      await phone.signIn();
      await phone.sync.signOut();
      google.user = 'bob@example.com';
    });

    test('warns when something is only on this device', () async {
      phone.library.save(song(2));
      expect(await phone.signIn(JoinChoice.cancel), isFalse);
      expect(phone.askedAbout, isTrue);
    });

    test('doesn’t warn when the other account has everything', () async {
      expect(await phone.signIn(JoinChoice.cancel), isFalse);
      expect(phone.askedAbout, isFalse);
    });

    test('doesn’t ask when the first library was removed from this device', () async {
      google.user = 'ann@example.com';
      await phone.signIn();
      await phone.sync.signOut(removeLibrary: true);
      phone.library.save(song(5));
      google.user = 'bob@example.com';
      expect(await phone.signIn(JoinChoice.cancel), isTrue);
      expect([phone.askedAbout, phone.library.length], [null, 1]);
    });

    test('warns when the copy in the other account was deleted', () async {
      google.user = 'ann@example.com';
      await phone.signIn();
      await phone.sync.deleteCloudCopy();
      google.user = 'bob@example.com';
      await phone.signIn(JoinChoice.cancel);
      expect(phone.askedAbout, isTrue);
    });
  });

  test('a request that is never answered doesn’t hold up sync for good', () async {
    final store = DriveStore(
      _AlwaysSignedIn(),
      endpoints: google.endpoints,
      client: _Silence(),
      patience: const Duration(milliseconds: 60),
    );
    await expectLater(
      store.list().timeout(const Duration(seconds: 5)),
      throwsA(isA<DriveException>().having((e) => e.problem, 'problem', DriveProblem.offline)),
    );
  });

  test('songs removed while signed out come back into their sets', () async {
    final key = phone.library.save(song(1)).key, other = phone.library.save(song(2)).key;
    phone.library.createSet('Drive', itemKeys: [key, other]);
    await phone.signIn();
    await pc.signIn();
    await phone.sync.signOut();
    phone.library.remove([key]);
    expect(phone.library.sets.single.itemKeys, [other]);
    await phone.signIn();
    await settle();
    expect(phone.library.sets.single.itemKeys, [key, other]);
    expect(pc.library.sets.single.itemKeys, [key, other]);
  });

  group('the example playlist', () {
    Starter seeded(Device d) {
      d.db.setMeta('starter', 'shown');
      final items = [for (var i = 1; i <= 3; i++) song(i)];
      final source = Device('Source', google, TestClock());
      addTearDown(source.dispose);
      source.library.saveAll(items);
      source.library.createSet('Must have', itemKeys: [for (final i in items) i.key]);
      d.library.seed(source.library.items, source.library.sets, Starter.stamp);
      return Starter(d.db, d.records, d.library);
    }

    test('stays away after it was removed on one of two devices', () async {
      final starter = seeded(phone);
      await phone.signIn();
      await pc.signIn();
      expect(pc.library.length, 3);
      starter.remove();
      expect(phone.library.isEmpty, isTrue);
      await settle();
      expect((phone.library.length, phone.library.sets.length), (0, 0));
      expect((pc.library.length, pc.library.sets.length), (0, 0));
    });

    test('stays when it was kept, also when signing in to a library that exists', () async {
      phone.library.save(song(9));
      await phone.signIn();
      seeded(pc).keep();
      await pc.signIn();
      expect(pc.library.length, 4);
      expect(pc.library.sets.single.name, 'Must have');
    });

    test('makes way for a library that exists, except for songs in the user’s own sets', () async {
      phone.library.save(song(9));
      await phone.signIn();
      final starter = seeded(pc);
      expect(starter, isNotNull);
      pc.library.createSet('Mine', itemKeys: [song(2).key]);
      await pc.signIn();
      expect({for (final i in pc.library.items) i.key}, {song(9).key, song(2).key});
      expect(pc.library.sets.single.itemKeys, [song(2).key]);
    });
  });
}

/// Takes requests and never answers.
class _Silence extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => Completer<http.StreamedResponse>().future;
}

class _AlwaysSignedIn extends GoogleAuth {
  @override
  Future<String> signIn() async => 'token';
  @override
  Future<String> accessToken() async => 'token';
  @override
  Future<void> discard(String token) async {}
  @override
  Future<void> signOut() async {}
}

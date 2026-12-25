import 'package:flutter_test/flutter_test.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/starter.dart';
import 'package:melora/models/music.dart';

class Device {
  Device({int clock = 1800000000000}) {
    db = MeloraDatabase.memory();
    records = RecordStore(db, wallMillis: () => clock);
    library = Library(records);
    starter = Starter(db, records, library);
  }
  late final MeloraDatabase db;
  late final RecordStore records;
  late final Library library;
  late final Starter starter;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a new install starts with the playlist, once', () async {
    final device = Device();
    await device.starter.addToNewInstall();
    final set = device.library.sets.single;
    expect((set.name, set.itemKeys.length), ('Must have', 20));
    expect(set.link, startsWith('https://open.spotify.com/playlist/'));
    expect(device.library.items.first.title, 'Stand Off', reason: 'the first song of the playlist comes first');
    expect(device.library.items.every((i) => i.entity.links['spotify'] != null), isTrue);
    expect(device.starter.isNew, isTrue);

    device.starter.remove();
    expect(device.library.isEmpty && device.library.sets.isEmpty, isTrue);
    await device.starter.addToNewInstall();
    expect(device.library.isEmpty, isTrue, reason: 'gone is gone');
  });

  test('a library that exists already is left alone', () async {
    final device = Device();
    device.library.save(const Artist(mbid: '00000000-0000-4000-8000-000000000001', title: 'Mine'));
    await device.starter.addToNewInstall();
    expect(device.library.length, 1);
    final upgraded = Device();
    await upgraded.starter.addToNewInstall(isUpgrade: true);
    expect(upgraded.library.isEmpty, isTrue);
  });

  test('removing it keeps what was made one’s own', () async {
    final device = Device();
    await device.starter.addToNewInstall();
    final kept = device.library.items[3];
    device.library.rate(kept.key, 5);
    device.starter.remove();
    expect([for (final item in device.library.items) item.key], [kept.key]);
  });

  test('taking back its removal works with an account too', () async {
    final device = Device();
    await device.starter.addToNewInstall();
    device.db.setMeta('sync.account', {'id': 'x'});
    device.starter.remove();
    expect(device.library.isEmpty && device.library.sets.isEmpty, isTrue);
    await device.starter.add();
    expect((device.library.length, device.library.sets.single.itemKeys.length), (20, 20));
    expect(device.library.items.first.title, 'Stand Off');
  });

  test('two devices that both have it hold one copy, and edits win', () async {
    final a = Device(), b = Device(clock: 1700000000000);
    await a.starter.addToNewInstall();
    await b.starter.addToNewInstall();
    b.library.rate(b.library.items.first.key, 4);
    a.records.merge(b.records.snapshot());
    b.records.merge(a.records.snapshot());
    expect((a.library.length, a.library.sets.length), (20, 1));
    expect(a.library.items.first.rating, 4);
    expect(a.records.sameAs(b.records.snapshot()), isTrue);
    // Deleting on one device deletes on both.
    a.db.setMeta('sync.account', {'id': 'x'});
    a.library.remove([a.library.items[1].key]);
    b.records.merge(a.records.snapshot());
    expect(b.library.length, 19);
  });
}

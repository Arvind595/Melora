import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/sync/desktop_auth.dart';
import 'package:melora/sync/drive_store.dart';
import 'package:melora/sync/sync_service.dart';

import 'fake_google.dart';

/// A clock shared by the devices of a test, moving on a second per reading.
class TestClock {
  int millis = DateTime.utc(2026, 12, 1).millisecondsSinceEpoch;
  int call() => millis += 1000;
}

/// One simulated install of the app.
class Device {
  Device(this.name, this.google, this.clock, {int skew = 0}) {
    records = RecordStore(db, wallMillis: () => clock() + skew);
    library = Library(records);
    settings = SettingsStore(db, records);
    auth = DesktopAuth(client: FakeGoogle.client, secrets: secrets, openBrowser: browse, endpoints: google.endpoints);
    sync = SyncService(
      db: db,
      records: records,
      library: library,
      auth: auth,
      drive: DriveStore(auth, endpoints: google.endpoints),
      deviceName: name,
      quietPeriod: const Duration(hours: 1),
    );
  }

  final String name;
  final FakeGoogle google;
  final TestClock clock;
  final db = MeloraDatabase.memory();
  final secrets = MemorySecrets();
  late final RecordStore records;
  late final Library library;
  late final SettingsStore settings;
  late final DesktopAuth auth;
  late final SyncService sync;

  Future<bool> signIn([JoinChoice choice = JoinChoice.combine]) => sync.signIn(
    onOtherAccount: (_, _, onlyHere) async {
      askedAbout = onlyHere;
      return choice;
    },
  );

  /// Whether the last question about another account warned of a loss.
  bool? askedAbout;

  void dispose() {
    sync.dispose();
    db.close();
  }

  /// Everything a user could see, for comparing devices.
  Map<String, Object?> get visible => {
    for (final item in library.items)
      item.key: [
        item.title,
        item.rating,
        item.notes,
        item.tags,
        [for (final l in item.customLinks) l.url],
        item.addedAt,
      ],
    for (final set in library.sets) set.id: [set.name, set.description, set.group, set.color, set.itemKeys],
  };
}

/// A song with a predictable id.
Song song(int n, {String? title, String credit = 'Queen'}) =>
    Song(mbid: '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}', title: title ?? 'Song $n', credit: credit);

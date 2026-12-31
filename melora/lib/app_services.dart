import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'catalog/api_client.dart';
import 'catalog/catalog.dart';
import 'catalog/request_queue.dart';
import 'core/json.dart';
import 'data/cover_loader.dart';
import 'data/database.dart';
import 'data/legacy_android.dart';
import 'data/library.dart';
import 'data/record_store.dart';
import 'data/settings.dart';
import 'data/starter.dart';
import 'import/import_center.dart';
import 'import/link_reader.dart';
import 'import/matcher.dart';
import 'platform/bridge.dart';
import 'platform/sounds.dart';
import 'sync/android_auth.dart';
import 'sync/desktop_auth.dart';
import 'sync/drive_store.dart';
import 'sync/google_account.dart';
import 'sync/sync_service.dart';
import 'update/updates.dart';

/// Everything behind the screens, created once at start.
class AppServices {
  AppServices({
    required this.db,
    required this.records,
    required this.library,
    required this.settings,
    required this.api,
    required this.catalog,
    required this.covers,
    required this.sync,
    required this.bridge,
    required this.updates,
    this.widgets,
    this.broughtOver = 0,
  }) : starter = Starter(db, records, library) {
    enricher = Enricher(library, catalog, settings);
    imports = ImportCenter(
      library: library,
      matcher: MusicMatcher(catalog),
      links: LinkReader(region: settings.value.region),
    );
  }

  final MeloraDatabase db;
  final RecordStore records;
  final Library library;
  final SettingsStore settings;
  final ApiClient api;
  final Catalog catalog;
  final CoverLoader covers;
  final SyncService sync;
  final PlatformBridge bridge;
  final Starter starter;
  final Updates updates;
  late final Enricher enricher;
  late final ImportCenter imports;

  /// Where the home screen widgets find what they show. Null where there are no
  /// such widgets.
  final Directory? widgets;

  /// Items found in the earlier native Android app, when this is the first run.
  final int broughtOver;

  static Future<AppServices> open(List<String> arguments) async {
    const bridge = PlatformBridge();
    // For trying things out: a separate library, and a stand-in for Google.
    String? option(String name) =>
        kReleaseMode ? null : arguments.where((a) => a.startsWith('--$name=')).firstOrNull?.substring(name.length + 3);

    final environment = Platform.isAndroid ? await bridge.environment() : const <String, Object?>{};
    final data = Directory(
      option('data-dir') ??
          asString(environment['data']) ??
          _join(Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path, 'Melora'),
    )..createSync(recursive: true);
    final cache = asString(environment['cache']) ?? _join(data.path, 'cache');

    final db = MeloraDatabase.open(_join(data.path, 'melora.db'));
    final records = RecordStore(db);
    final library = Library(records);
    final settings = SettingsStore(db, records);
    final broughtOver = _importLegacy(environment, db, library, settings);
    final starter = Starter(db, records, library);
    await starter.addToNewInstall(isUpgrade: broughtOver > 0);

    final local = option('google');
    final endpoints = local == null ? GoogleEndpoints.live : GoogleEndpoints.local(Uri.parse(local));
    // Writes the address down for a script, so that no browser opens in tests.
    final browser = option('browser-file');
    final GoogleAuth auth = Platform.isAndroid
        ? AndroidAuth(
            pickAccount: bridge.pickGoogleAccount,
            loadEmail: () => asString(db.getMeta('google.email')),
            saveEmail: (email) => db.setMeta('google.email', email),
          )
        : DesktopAuth(
            client: local == null
                ? await _googleClient()
                : const DesktopClient('fake-desktop.apps.googleusercontent.com', 'not-a-secret'),
            secrets: WindowsSecretStore(File(_join(data.path, 'google.key'))),
            openBrowser: (uri) async {
              if (browser == null) return bridge.openUrl(uri.toString());
              await File(browser).writeAsString('$uri');
              return true;
            },
            endpoints: endpoints,
          );
    final api = ApiClient(db);
    return AppServices(
      db: db,
      records: records,
      library: library,
      settings: settings,
      api: api,
      catalog: Catalog(api),
      covers: CoverLoader(Directory(_join(cache, 'covers'))),
      sync: SyncService(
        db: db,
        records: records,
        library: library,
        auth: auth,
        drive: DriveStore(auth, endpoints: endpoints),
        deviceName: option('device') ?? asText(environment['device']) ?? Platform.localHostname,
      ),
      bridge: bridge,
      updates: Updates(
        db: db,
        settings: settings,
        folder: Directory(_join(cache, 'updates')),
        fileFor: Platform.isAndroid
            ? (names) => ReleaseFiles.forAndroid(names, asStrings(environment['architectures']))
            : (names) => ReleaseFiles.forWindows(names, installed: _isInstalled),
      ),
      widgets: Platform.isAndroid ? Directory(_join(data.path, 'widgets')) : null,
      broughtOver: broughtOver,
    );
  }

  /// Put there by the installer. A copy from the zip file has no such thing.
  static bool get _isInstalled =>
      File(_join(File(Platform.resolvedExecutable).parent.path, 'unins000.exe')).existsSync();

  static String _join(String a, String b) => '$a${Platform.pathSeparator}$b';

  /// The client comes with the build, as assets/config/google_oauth.json.
  static Future<DesktopClient?> _googleClient() async {
    try {
      return DesktopClient.fromJson(await rootBundle.loadString('assets/config/google_oauth.json'));
    } on FlutterError {
      return null;
    }
  }

  static int _importLegacy(
    Map<String, Object?> environment,
    MeloraDatabase db,
    Library library,
    SettingsStore settings,
  ) {
    if (!Platform.isAndroid || db.getMeta('legacy.imported') == true) return 0;
    var count = 0;
    try {
      final old = asMap(environment['legacySettings']);
      if (old != null && old.isNotEmpty) LegacyAndroid.importSettings(old, settings);
      final path = asString(environment['legacyDatabase']);
      if (path != null) count = LegacyAndroid.importLibrary(path, library);
      db.setMeta('legacy.imported', true);
    } on Exception catch (error) {
      // Tried again next time. The old library is still on the device.
      debugPrint('Could not bring over the earlier library: $error');
    }
    return count;
  }

  /// Work that can wait until the first screen is up.
  void started() {
    sync.start();
    unawaited(sync.syncNow());
    enricher.catchUp();
    updates.start();
    unawaited(covers.tidy());
  }

  /// The little confirmation when something is saved.
  void confirm() {
    if (settings.value.sound) unawaited(bridge.play(saveChime));
    if (Platform.isAndroid) unawaited(HapticFeedback.lightImpact());
  }

  void tick() {
    if (Platform.isAndroid) unawaited(HapticFeedback.selectionClick());
  }
}

/// Looks up genres, exact links and pictures for saved items, one by one in the
/// background.
class Enricher {
  Enricher(this._library, this._catalog, this._settings);

  final Library _library;
  final Catalog _catalog;
  final SettingsStore _settings;

  final _queue = <String>{};
  bool _busy = false;

  void add(Iterable<String> keys) {
    final all = _settings.value.enrichOnSave;
    for (final key in keys) {
      final item = _library.item(key);
      if (item == null || item.enriched || item.entity.manual) continue;
      if (all || item.entity.isStale(DateTime.now())) _queue.add(key);
    }
    unawaited(_run());
  }

  /// A few older or imported items per start, to be easy on the network.
  void catchUp() => add(
    [
      for (final item in _library.items)
        if (!item.enriched && !item.entity.manual) item.key,
    ].take(40),
  );

  Future<void> _run() async {
    if (_busy) return;
    _busy = true;
    while (_queue.isNotEmpty) {
      final key = _queue.first;
      _queue.remove(key);
      final item = _library.item(key);
      if (item == null) continue;
      try {
        _library.enrich(key, await _catalog.enrich(item.entity, _settings.value.wikiLang));
      } on CatalogException catch (error) {
        // Anything left is picked up by [catchUp] on another start.
        if (error.isOffline) _queue.clear();
      } on CancelledException {
        _queue.clear();
      }
    }
    _busy = false;
  }
}

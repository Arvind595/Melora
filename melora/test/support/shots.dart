import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/app.dart';
import 'package:melora/app_services.dart';
import 'package:melora/catalog/api_client.dart';
import 'package:melora/catalog/catalog.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/data/cover_loader.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/platform/bridge.dart';
import 'package:melora/sync/desktop_auth.dart';
import 'package:melora/sync/drive_store.dart';
import 'package:melora/sync/sync_service.dart';
import 'package:melora/ui/app_scope.dart';
import 'package:melora/ui/shell/shell.dart';
import 'package:melora/ui/shell/shell_controller.dart';
import 'package:melora/ui/theme/liquid_glass.dart';
import 'package:melora/update/updates.dart';

import 'fake_google.dart';

/// The app with everything real except the platform and Google, for looking at
/// screens and driving them from tests.
class Stage {
  Stage(this.tester, this.app);
  final WidgetTester tester;
  final AppServices app;

  /// Call once, before the tests. Fonts and shaders outlive a single test.
  static Future<void> load() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Shaders.load();
    for (final (family, file) in const [
      ('Archivo', 'assets/fonts/Archivo.ttf'),
      ('ArchivoExt', 'assets/fonts/ArchivoExt.ttf'),
      ('ArchivoVi', 'assets/fonts/ArchivoVi.ttf'),
    ]) {
      final loader = FontLoader(family)..addFont(File(file).readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
    final config = File('.dart_tool/package_config.json').readAsStringSync();
    final lucide = RegExp(r'"rootUri": "(file:[^"]*lucide_icons_flutter[^"]*)"').firstMatch(config)![1]!;
    final icons = FontLoader('packages/lucide_icons_flutter/Lucide')
      ..addFont(File.fromUri(Uri.parse('$lucide/assets/lucide.ttf')).readAsBytes().then(ByteData.sublistView));
    await icons.load();
    final material = File('${_flutterRoot()}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (material.existsSync()) {
      final loader = FontLoader('MaterialIcons')..addFont(material.readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
    final roboto = FontLoader('Roboto');
    for (final weight in const ['regular', 'medium', 'bold']) {
      final file = File('${_flutterRoot()}/bin/cache/artifacts/material_fonts/roboto-$weight.ttf');
      if (file.existsSync()) roboto.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await roboto.load();
    final segoe = File(r'C:\Windows\Fonts\seguisb.ttf');
    if (segoe.existsSync()) {
      final loader = FontLoader('Segoe UI')..addFont(segoe.readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
  }

  static String _flutterRoot() =>
      Platform.environment['FLUTTER_ROOT'] ?? File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;

  /// Starts the app. [library] is a backup to begin with, [covers] a folder of
  /// pictures, which are fetched into it when missing.
  static Future<Stage> open(
    WidgetTester tester, {
    Size size = const Size(1360, 900),
    double scale = 1,
    TargetPlatform platform = TargetPlatform.windows,
    String? library,
    Directory? covers,
    FakeGoogle? google,
    Settings Function(Settings s)? settings,
    http.Client? client,
    http.Client? coverClient,
  }) async {
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    tester.view
      ..physicalSize = size * scale
      ..devicePixelRatio = scale;
    addTearDown(tester.view.reset);
    final db = MeloraDatabase.memory();
    final records = RecordStore(db);
    final lib = Library(records);
    if (library != null) {
      final backup = Backup.parse(library);
      lib.importAll(backup.items, backup.sets);
    }
    final store = SettingsStore(db, records);
    if (settings != null) store.update(settings);
    final api = ApiClient(db, client: client);
    final auth = DesktopAuth(
      client: google == null ? null : FakeGoogle.client,
      secrets: MemorySecrets(),
      openBrowser: browse,
      endpoints: google?.endpoints,
    );
    const bridge = PlatformBridge();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('melora/platform'),
      // The window is an ordinary one, so the app draws the materials itself.
      (call) async => call.method != 'styleWindow',
    );
    final app = AppServices(
      db: db,
      records: records,
      library: lib,
      settings: store,
      api: api,
      catalog: Catalog(api),
      covers: CoverLoader(covers, client: coverClient),
      sync: SyncService(
        db: db,
        records: records,
        library: lib,
        auth: auth,
        drive: DriveStore(auth, endpoints: google?.endpoints),
        deviceName: 'Test',
      ),
      bridge: bridge,
      updates: Updates(
        db: db,
        settings: store,
        folder: Directory('build/no-updates'),
        fileFor: (_) => null,
        client: MockClient((_) async => http.Response('[]', 200)),
      ),
    );
    await tester.pumpWidget(RepaintBoundary(key: _boundary, child: MeloraApp(app)));
    return Stage(tester, app);
  }

  /// Takes the app down and lets every timer run out. Call at the end of a test.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    app.sync.dispose();
    app.updates.dispose();
    app.catalog.close();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 5));
    app.db.close();
  }

  static final _boundary = GlobalKey();

  BuildContext get context => tester.element(find.byType(Shell));
  ShellController get shell => context.shell;

  /// Lets real time pass, for the network and pictures, then settles motion.
  Future<void> wait([int millis = 400]) async {
    // The network moves on in real time, everything else on the test's clock.
    // Taking turns lets both make progress.
    for (var passed = 0; passed < millis; passed += 40) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> shoot(String path) async {
    final boundary = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: tester.view.devicePixelRatio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }
}

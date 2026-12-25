// Draws the pictures for the website. They show the playlist that comes with
// the app, with drawn sleeves in place of anybody's cover art.
//
//   flutter test tool/shots/site_test.dart --dart-define=OUT=build/site
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/ui/panels/share_panel.dart';

import '../../test/support/shots.dart';

const _out = String.fromEnvironment('OUT', defaultValue: 'build/site');

void main() {
  setUpAll(Stage.load);
  final library = File('assets/starter/must_have.json').readAsStringSync();

  void picture(String name, Size size, double scale, TargetPlatform platform, Future<void> Function(Stage stage) go) =>
      testWidgets(name, (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        final stage = await Stage.open(
          tester,
          size: size,
          scale: scale,
          platform: platform,
          library: library,
          coverClient: MockClient((_) async => http.Response('', 404)),
          client: MockClient((_) async => http.Response('{}', 404)),
          settings: (s) => s.copyWith(material: SurfaceMaterial.glass),
        );
        await stage.wait(1200);
        await go(stage);
        await stage.shoot('$_out/$name.png');
        await stage.close();
        debugDefaultTargetPlatformOverride = null;
      });

  picture('set', const Size(1360, 900), 1.5, TargetPlatform.windows, (s) async {
    s.shell.openSet(s.app.library.sets.first.id);
    await s.wait(1500);
  });
  picture('phone-home', const Size(393, 852), 2, TargetPlatform.android, (s) => s.wait(1500));
  picture('phone-share', const Size(393, 852), 2, TargetPlatform.android, (s) async {
    final set = s.app.library.sets.first;
    s.shell.openSet(set.id);
    await s.wait(900);
    // ignore: unawaited_futures, use_build_context_synchronously
    shareSet(s.context, set, s.app.library.itemsIn(set));
    await s.wait(900);
  });
}

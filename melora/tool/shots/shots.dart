// Draws the app's screens to PNG files, to look at them without starting it.
//
//   flutter test tool/shots --dart-define=OUT=build/shots --dart-define=LIBRARY=some-backup.json
//
// ONLY=phone-home narrows it down. Desktop and phone are separate files so that
// they run side by side.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/ui/shell/mini_window.dart';
import 'package:melora/ui/shell/shell_controller.dart';

import '../../test/support/shots.dart';

const _out = String.fromEnvironment('OUT', defaultValue: 'build/shots');
const _library = String.fromEnvironment('LIBRARY');
const _only = String.fromEnvironment('ONLY');

/// Draws every [of]th screen, starting with number [part].
void drawScreens(String device, {int part = 0, int of = 1}) {
  setUpAll(Stage.load);
  final library = _library.isEmpty ? null : File(_library).readAsStringSync();
  final covers = Directory('$_out/covers');

  for (final (name, size, scale, platform) in const [
    ('desktop', Size(1360, 900), 1.0, TargetPlatform.windows),
    ('phone', Size(393, 852), 2.0, TargetPlatform.android),
  ].where((d) => d.$1 == device)) {
    var number = 0;
    void shot(
      String page,
      Future<void> Function(Stage stage) go, {
      bool empty = false,
      Settings Function(Settings)? settings,
    }) {
      if (number++ % of != part) return;
      if (_only.isNotEmpty && !'$name-$page'.contains(_only)) return;
      testWidgets('$name $page', (tester) async {
        HttpOverrides.global = null;
        debugDefaultTargetPlatformOverride = platform;
        final stage = await Stage.open(
          tester,
          size: size,
          scale: scale,
          platform: platform,
          library: empty ? null : library,
          covers: covers,
          settings: settings,
        );
        await stage.wait(1200);
        await go(stage);
        await stage.shoot('$_out/$name-$page.png');
        await stage.close();
        debugDisableShadows = true;
        debugDefaultTargetPlatformOverride = null;
      });
    }

    shot('welcome', (s) async {}, empty: true);
    shot('home', (s) => s.wait(1500));
    shot('home-light', (s) => s.wait(1500), settings: (s) => s.copyWith(theme: ThemeChoice.light));
    shot('library-grid', (s) async {
      s.shell.go(Section.library);
      await s.wait(2500);
    });
    shot('library-list', (s) async {
      s.shell.go(Section.library);
      await s.wait(1500);
    }, settings: (s) => s.copyWith(libraryView: LibraryView.list));
    shot('library-shelf', (s) async {
      s.shell.go(Section.library);
      await s.wait(2500);
    }, settings: (s) => s.copyWith(libraryView: LibraryView.shelf));
    shot('library-movies', (s) async {
      s.shell.openLibrary(const LibraryFilter(type: ItemType.movie));
      await s.wait(2500);
    });
    shot('sets', (s) async {
      s.shell.go(Section.sets);
      await s.wait(1500);
    });
    shot('set', (s) async {
      s.shell.go(Section.sets);
      await s.wait(300);
      s.shell.openSet(s.app.library.sets.first.id);
      await s.wait(1500);
    });
    shot('song', (s) async {
      final item = s.app.library.items.firstWhere(
        (i) => i.title.contains('Bohemian'),
        orElse: () => s.app.library.items.first,
      );
      s.shell.openEntity(item.entity);
      await s.wait(6000);
    });
    shot('artist', (s) async {
      s.shell.openEntity(s.app.library.items.firstWhere((i) => i.title == 'Queen').entity);
      await s.wait(9000);
    });
    for (final type in [ItemType.movie, ItemType.show]) {
      shot(type.id, (s) async {
        s.shell.openEntity(s.app.library.items.firstWhere((i) => i.type == type).entity);
        await s.wait(5000);
      });
    }
    shot('search', (s) async {
      s.shell.searchFor('radiohead');
      await s.wait(7000);
    });
    shot('settings', (s) async {
      s.shell.go(Section.settings);
      await s.wait(500);
    });
    shot('home-glass', (s) => s.wait(1800), settings: (s) => s.copyWith(material: SurfaceMaterial.glass));
    shot('song-glass', (s) async {
      s.shell.openEntity(s.app.library.items.firstWhere((i) => i.title.contains('Weird')).entity);
      await s.wait(4000);
    }, settings: (s) => s.copyWith(material: SurfaceMaterial.liquidGlass, theme: ThemeChoice.light));
    shot('settings-acrylic', (s) async {
      s.shell.go(Section.settings);
      await s.wait(500);
    }, settings: (s) => s.copyWith(material: SurfaceMaterial.acrylic));
    shot('import', (s) async {
      s.shell.go(Section.import);
      await s.wait(500);
    });
    shot('by-hand', (s) async {
      s.shell.openEntity(const Album(mbid: 'demo', title: 'Demo tape', credit: 'The Garage Band', manual: true));
      await s.wait(800);
    });
    shot('small-window', (s) async {
      s.shell.mini.value = true;
      s.tester.view.physicalSize = Size(MiniWindow.size.width * scale, MiniWindow.size.height * scale);
      await s.wait(1500);
    });
  }
}

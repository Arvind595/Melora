import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:melora/data/cover_loader.dart';
import 'package:melora/data/database.dart';
import 'package:melora/data/library.dart';
import 'package:melora/data/record_store.dart';
import 'package:melora/data/settings.dart';
import 'package:melora/models/music.dart';
import 'package:melora/models/title_ids.dart';
import 'package:melora/ui/home_screen.dart';

import 'support/shots.dart';

void main() {
  late Uint8List cover;
  late Directory folder;
  late Library library;
  late SettingsStore settings;
  late HomeScreen screen;
  var refreshed = 0;
  final offered = <List<String>>[];

  setUpAll(() async {
    await Stage.load();
    cover = await _checks();
  });

  setUp(() {
    folder = Directory.systemTemp.createTempSync('melora-widgets');
    final db = MeloraDatabase.memory();
    final records = RecordStore(db);
    library = Library(records);
    settings = SettingsStore(db, records);
    refreshed = 0;
    offered.clear();
    screen = HomeScreen(
      library: library,
      settings: settings,
      covers: CoverLoader(
        null,
        client: MockClient(
          // Every other album has a cover.
          (request) async => request.url.path.contains(RegExp(r'[02468]/front'))
              ? http.Response.bytes(cover, 200)
              : http.Response('', 404),
        ),
      ),
      folder: folder,
      refresh: () async => refreshed++,
      offerSets: (sets) async => offered.add([for (final s in sets) s.name]),
    );
    addTearDown(() {
      screen.dispose();
      folder.deleteSync(recursive: true);
    });
  });

  Song song(int i) => Song(
    mbid: '00000000-0000-0000-0000-${'$i'.padLeft(12, '0')}',
    title: 'Song $i',
    credit: 'Someone',
    date: '${2000 + i}',
    album: 'Album $i',
    albumMbid: '00000000-0000-0000-0001-${'$i'.padLeft(12, '0')}',
  );
  Map<String, dynamic> written() => jsonDecode(File('${folder.path}/widgets.json').readAsStringSync());
  Set<String> pictures() => {
    for (final f in folder.listSync())
      if (f.path.endsWith('.png')) f.uri.pathSegments.last,
  };

  // Decoding and drawing pictures needs real time.
  testWidgets('lays out records with a picture and a link each', (tester) async {
    await tester.runAsync(() async {
      library.saveAll([for (var i = 0; i < 30; i++) song(i)]);
      await screen.update();
      final content = written();
      final recent = content['recent'] as List, older = content['rediscover'] as List;
      expect(recent, hasLength(8));
      expect(older, hasLength(14));
      expect(recent.first['by'], startsWith('Someone, 20'));
      expect(older.first['link'], startsWith('https://open.spotify.com/'));
      expect(older.first['app'], 'com.spotify.music');
      expect(
        {for (final r in recent) r['key']}.intersection({for (final r in older.take(14)) r['key']}).length,
        lessThan(3),
      );
      expect(pictures(), {
        for (final r in [...recent, ...older]) r['picture'],
      });
      expect(refreshed, 1);
      File('${folder.path}/${older.first['picture']}').copySync('build/widget.png');

      // Nothing new: nothing is drawn or announced again.
      await screen.update();
      expect(refreshed, 1);

      // One removed: its pictures go too.
      library.remove([recent.first['key'] as String]);
      await screen.update();
      expect(refreshed, 2);
      expect((written()['recent'] as List).map((r) => r['key']), isNot(contains(recent.first['key'])));
      expect(pictures(), {
        for (final list in ['recent', 'rediscover'])
          for (final r in written()[list] as List) r['picture'],
      });
    });
  });

  testWidgets('movies and shows stay off the home screen, whose places are for records', (tester) async {
    await tester.runAsync(() async {
      library
        ..save(song(1))
        ..save(ScreenTitle(type: ItemType.movie, mbid: TitleDb.imdb.idFor(1160419), title: 'Dune'));
      await screen.update();
      for (final list in ['recent', 'rediscover']) {
        expect([for (final r in written()[list] as List) r['title']], ['Song 1']);
      }
    });
  });

  testWidgets('links follow the settings', (tester) async {
    await tester.runAsync(() async {
      library.save(song(1));
      settings.update((s) => s.copyWith(preferApps: false, defaultService: 'youtube-music'));
      await screen.update();
      final record = (written()['rediscover'] as List).single as Map;
      expect(record['link'], startsWith('https://music.youtube.com/'));
      expect(record.containsKey('app'), isFalse);
    });
  });

  testWidgets('offers the set of playlist mode first, then the ones used last', (tester) async {
    await tester.runAsync(() async {
      library.save(song(1));
      for (final name in ['A', 'B', 'C', 'D', 'E']) {
        library.createSet(name);
        await Future<void>.delayed(const Duration(milliseconds: 3));
      }
      await screen.update();
      expect(offered.single, ['E', 'D', 'C', 'B']);
      final a = library.sets.firstWhere((s) => s.name == 'A');
      settings.update((s) => s.copyWith(shareSetId: () => a.id));
      await screen.update();
      expect(offered.last, ['A', 'E', 'D', 'C']);
      await screen.update();
      expect(offered, hasLength(2));
    });
  });

  testWidgets('an empty library leaves nothing behind', (tester) async {
    await tester.runAsync(() async {
      final item = library.save(song(1));
      await screen.update();
      library.remove([item.key]);
      await screen.update();
      expect(written()['recent'], isEmpty);
      expect(pictures(), isEmpty);
    });
  });
}

/// A cover to go by: blue and orange fields.
Future<Uint8List> _checks() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(const Color(0xff1f5fd0), BlendMode.src);
  for (var i = 0; i < 32; i++) {
    if ((i + i ~/ 8).isEven) {
      canvas.drawRect(Rect.fromLTWH(i % 8 * 32, i ~/ 8 * 64, 32, 64), Paint()..color = const Color(0xffff8a1f));
    }
  }
  final image = await recorder.endRecording().toImage(256, 256);
  return Uint8List.sublistView((await image.toByteData(format: ui.ImageByteFormat.png))!);
}

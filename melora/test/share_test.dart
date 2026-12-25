import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/core/ids.dart';
import 'package:melora/data/backup.dart';
import 'package:melora/models/music.dart';
import 'package:melora/share/code_reader.dart';
import 'package:melora/share/share_code.dart';
import 'package:melora/ui/widgets/qr_art.dart';

LibraryItem item(MusicEntity entity, {int rating = 0, List<String> tags = const [], String notes = ''}) =>
    LibraryItem(entity: entity, addedAt: 1, updatedAt: 1, rating: rating, tags: tags, notes: notes);

/// A picture of a code the way the app shows it.
Future<Uint8List> picture(String text, {double side = 640, bool mark = true}) async {
  final recorder = ui.PictureRecorder();
  QrPainter(text, ink: const ui.Color(0xff3b1f6b), withMark: mark).paint(ui.Canvas(recorder), ui.Size.square(side));
  final image = await recorder.endRecording().toImage(side.round(), side.round());
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  final starter = Backup.parse(File('assets/starter/must_have.json').readAsStringSync());

  test('base 32 gives back what went in', () {
    final random = math.Random(1);
    for (var length = 0; length < 60; length++) {
      final bytes = [for (var i = 0; i < length; i++) random.nextInt(256)];
      expect(ShareCode.fromBase32(ShareCode.base32(bytes)), bytes);
    }
    expect(ShareCode.fromBase32('AB1'), isNull);
  });

  test('a set fits in one code, songs outside the catalog included', () {
    final packed = SharedMusic.ofSet(starter.sets.single, starter.items).pack();
    final code = ShareCode.single(packed)!;
    printOnFailure('${packed.length} bytes, ${code.length} characters');
    expect(code.length, lessThan(820));
    final music = ShareCode.read(code)!;
    expect((music.title, music.color, music.items.length), ('Must have', starter.sets.single.color, 20));
    final list = music.toLists().single;
    expect(list.items.first.mbid, starter.items.first.entity.mbid);
    final own = list.items[4];
    expect((own.title, own.credit, own.mbid), ('molly (remix)', 'geekavery', null));
    expect(own.asEntity().key, starter.items[4].key, reason: 'it becomes the same item on the other side');
  });

  test('a library keeps its sets, and what is personal only when asked', () {
    final items = [
      for (var i = 0; i < 30; i++)
        item(
          Artist(mbid: newUuid(), title: 'A$i'),
          rating: i % 6,
          tags: [if (i.isEven) 'calm'],
          notes: i == 3 ? 'mine' : '',
        ),
    ];
    MusicSet set(String name, Iterable<LibraryItem> of) =>
        MusicSet(id: name, name: name, createdAt: 1, updatedAt: 1, itemKeys: [for (final i in of) i.key]);
    final sets = [
      set('First', items.take(10)),
      set('Mixed', [items[20], items[2], items[21]]),
    ];
    final open = SharedMusic.unpack(SharedMusic.ofLibrary('All', items, sets).pack())!;
    expect(
      [for (final s in open.sets) s.members],
      [
        [for (var i = 0; i < 10; i++) i],
        [20, 2, 21],
      ],
    );
    expect(open.items.every((i) => i.rating == 0 && i.tags.isEmpty && i.notes.isEmpty), isTrue);
    expect(
      [for (final l in open.toLists()) (l.title, l.items.length)],
      [('First', 10), ('Mixed', 3), ('Not in a set', 18)],
    );
    final full = SharedMusic.unpack(SharedMusic.ofLibrary('All', items, sets, withPersonal: true).pack())!;
    expect((full.items[5].rating, full.items[4].tags.join(), full.items[3].notes), (5, 'calm', 'mine'));
  });

  test('a big library arrives although many codes are missed', () {
    final items = [for (var i = 0; i < 900; i++) item(Artist(mbid: newUuid(), title: 'A$i'))];
    final packed = SharedMusic.ofLibrary('Everything', items, const []).pack();
    expect(ShareCode.single(packed), isNull);
    final stream = CodeStream(packed);
    for (final seed in [1, 2, 3, 4, 5]) {
      final random = math.Random(seed);
      final collector = CodeCollector();
      SharedMusic? music;
      // Starts anywhere, and the camera catches two of three.
      var shown = 0, at = random.nextInt(stream.pieces * 3);
      while (music == null && shown < stream.pieces * 6) {
        if (random.nextInt(3) > 0) music = collector.add(stream.frame(at));
        at++;
        shown++;
      }
      expect(music?.items.length, 900, reason: 'after $shown codes for ${stream.pieces} pieces');
      expect(shown, lessThan(stream.pieces * 1.8 + 12));
    }
  });

  test('a code that asks for billions is read in a moment', () {
    Uint8List pack(Map<String, Object?> json) {
      final words = ZLibEncoder(raw: true).convert(utf8.encode(jsonEncode(json)));
      return Uint8List.fromList([words.length >> 16 & 255, words.length >> 8 & 255, words.length & 255, ...words]);
    }

    final watch = Stopwatch()..start();
    final music = SharedMusic.unpack(
      pack({
        'n': 'x',
        'i': 'R2',
        'm': [
          ['One', 'A'],
          ['Two', 'B'],
        ],
        's': [
          ['a', '', '0-9999999999999999'],
          ['b', '', '-5-1 1'],
          for (var i = 0; i < 20000; i++)
            ['c$i', '', '0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1 0-1'],
        ],
        't': {'calm': '1-99999999999999'},
      }),
    )!;
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    expect(music.sets.first.members, [0, 1]);
    expect(music.items.last.tags, ['calm']);
    expect(music.sets.fold(0, (sum, set) => sum + set.members.length), lessThanOrEqualTo(500000));
  });

  test('patterns that only look like a code don’t stop the reader', () async {
    const size = 220;
    // Three of the corner marks of a code, at all kinds of impossible distances.
    for (final (dx, dy, unit) in const [(24, 24, 3), (30, 200, 1), (190, 190, 1), (60, 21, 3), (195, 14, 2)]) {
      final pixels = Uint8List(size * size * 4)..fillRange(0, size * size * 4, 255);
      void mark(int left, int top) {
        for (var y = 0; y < 7 * unit; y++) {
          for (var x = 0; x < 7 * unit; x++) {
            final column = x ~/ unit, row = y ~/ unit;
            final ring = math.min(math.min(column, row), math.min(6 - column, 6 - row));
            final at = ((top + y) * size + left + x) * 4;
            if (ring != 1 && left + x < size && top + y < size) pixels.fillRange(at, at + 3, 0);
          }
        }
      }

      mark(4, 4);
      mark(4 + dx, 4);
      mark(4, 4 + dy);
      expect(await CodeReader.inFrame(pixels, size, size), isNull, reason: '$dx $dy $unit');
    }
  });

  test('nonsense is refused', () {
    expect(ShareCode.read('https://example.com'), isNull);
    expect(ShareCode.read('$meloraWeb#M1AAAA'), isNull);
    expect(SharedMusic.unpack(Uint8List.fromList([1, 2, 3])), isNull);
    final collector = CodeCollector();
    expect(collector.add('MELORA:AAAAAA:1:99999:0:AAAA'), isNull);
    // Small in the code, but gigabytes when unpacked.
    final bomb = Uint8List.fromList(ZLibEncoder(raw: true).convert(Uint8List(60 * 1024 * 1024)));
    final length = bomb.length;
    expect(SharedMusic.unpack(Uint8List.fromList([length >> 16, length >> 8 & 255, length & 255, ...bomb])), isNull);
  });

  testWidgets('the drawn codes can be read', (tester) async {
    await tester.runAsync(() async {
      final set = ShareCode.single(SharedMusic.ofSet(starter.sets.single, starter.items).pack())!;
      final stream = CodeStream(Uint8List.fromList(List.generate(3000, (i) => i * 37 & 255)));
      for (final (text, mark, side) in [
        ('https://open.spotify.com/track/43nBJsVLjMDqL266IlPKif', true, 300.0),
        ('https://musicbrainz.org/recording/b1a9c0e9-d987-4042-ae91-78d6a3267d69', true, 300.0),
        (set, true, 620.0),
        (stream.frame(3), false, 420.0),
      ]) {
        expect(await CodeReader.inPicture(await picture(text, side: side, mark: mark)), text);
      }
      File('build/qr_set.png').writeAsBytesSync(await picture(set));
      File('build/qr_song.png')
          .writeAsBytesSync(await picture('https://open.spotify.com/track/43nBJsVLjMDqL266IlPKif', side: 420));
      expect(
        await CodeReader.inPicture(File('assets/starter/must_have.json').readAsBytesSync()).catchError((_) => 'no'),
        'no',
      );
    });
  });
}

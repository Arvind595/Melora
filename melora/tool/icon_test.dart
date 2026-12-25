// Draws the Windows icon from the same mark the app shows.
//
//   flutter test tool/icon_test.dart
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:melora/ui/widgets/mark.dart';

const _out = 'windows/runner/resources/app_icon.ico';

void main() => testWidgets('app icon', (tester) async {
  await tester.runAsync(() async {
    final pictures = <(int, Uint8List)>[];
    for (final side in const [16, 20, 24, 32, 40, 48, 64, 128, 256]) {
      final recorder = ui.PictureRecorder();
      MarkPainter().paint(ui.Canvas(recorder), ui.Size.square(side.toDouble()));
      final image = await recorder.endRecording().toImage(side, side);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      pictures.add((side, png!.buffer.asUint8List()));
    }
    // An .ico file is a list of sizes followed by the pictures themselves.
    final head = BytesBuilder()
      ..add([0, 0, 1, 0])
      ..add([pictures.length, 0]);
    var at = 6 + pictures.length * 16;
    for (final (side, png) in pictures) {
      final entry = ByteData(16)
        ..setUint8(0, side == 256 ? 0 : side)
        ..setUint8(1, side == 256 ? 0 : side)
        ..setUint16(4, 1, Endian.little)
        ..setUint16(6, 32, Endian.little)
        ..setUint32(8, png.length, Endian.little)
        ..setUint32(12, at, Endian.little);
      head.add(entry.buffer.asUint8List());
      at += png.length;
    }
    for (final (_, png) in pictures) {
      head.add(png);
    }
    File(_out).writeAsBytesSync(head.toBytes());
  });
});

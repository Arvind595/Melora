import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:zxing2/qrcode.dart';

/// Finds QR codes in pictures, on the device itself.
class CodeReader {
  const CodeReader._();

  /// The text of the code in a picture file, or null when there is none.
  static Future<String?> inPicture(Uint8List file) async {
    final ui.Image image;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(file);
      final description = await ui.ImageDescriptor.encoded(buffer);
      // Photos are far larger than a code needs.
      final most = math.max(description.width, description.height);
      final scale = most > 1400 ? 1400 / most : 1.0;
      final codec = await description.instantiateCodec(targetWidth: (description.width * scale).round());
      image = (await codec.getNextFrame()).image;
      codec.dispose();
    } on Exception {
      throw const FormatException('That is not a picture Melora can open.');
    }
    final width = image.width, height = image.height;
    final rgba = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    return Isolate.run(() => _find(rgba, width, height, careful: true));
  }

  /// The text of the code in a camera picture of 4 bytes per pixel.
  static Future<String?> inFrame(Uint8List pixels, int width, int height) =>
      Isolate.run(() => _find(pixels, width, height, careful: false));

  static String? _find(Uint8List pixels, int width, int height, {required bool careful}) {
    final argb = Int32List(width * height);
    for (var i = 0, p = 0; i < argb.length; i++, p += 4) {
      // Brightness is all that matters, so the order of the colours doesn't.
      argb[i] = 0xff << 24 | pixels[p] << 16 | pixels[p + 1] << 8 | pixels[p + 2];
    }
    final source = RGBLuminanceSource(width, height, argb);
    final hints = DecodeHints();
    if (careful) hints.put(DecodeHintType.tryHarder);
    // One way copes with shadows, the other with small sharp codes. Light codes
    // on a dark background are read inside out.
    for (final attempt in [
      () => HybridBinarizer(source),
      if (careful) () => GlobalHistogramBinarizer(source),
      if (careful) () => HybridBinarizer(InvertedLuminanceSource(source)),
    ]) {
      try {
        return QRCodeReader().decode(BinaryBitmap(attempt()), hints: hints).text;
      } on Object {
        // Usually a ReaderException. Patterns that only look like a code can also
        // make the reader calculate with impossible sizes.
        continue;
      }
    }
    return null;
  }
}

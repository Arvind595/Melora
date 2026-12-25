import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../../share/share_code.dart';
import 'mark.dart';

/// A QR code whose dots flow into each other. The three corner marks and the
/// quiet space around stay as the standard wants them, so any camera reads it.
class QrArt extends StatelessWidget {
  const QrArt(this.text, {this.ink = const Color(0xff1d1430), this.withMark = true, super.key});
  final String text;

  /// Has to be dark. The paper is always white.
  final Color ink;
  final bool withMark;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 1,
    child: CustomPaint(
      painter: QrPainter(text, ink: ink, withMark: withMark),
    ),
  );
}

class QrPainter extends CustomPainter {
  QrPainter(this.text, {required this.ink, this.withMark = true});
  final String text;
  final Color ink;
  final bool withMark;

  static const paper = Color(0xffffffff);

  /// Empty modules around the code.
  static const _quiet = 3.0;

  late final QrImage _code = () {
    final payload = QrPayload();
    final hash = text.indexOf('#M1');
    if (text.startsWith(meloraWeb) && hash > 0) {
      // The address as it is, the data in the dense alphabet of capitals.
      payload
        ..addString(text.substring(0, hash + 1))
        ..addAlphaNumeric(text.substring(hash + 1));
    } else if (CodeStream.isFrame(text)) {
      payload.addAlphaNumeric(text);
    } else {
      payload.addString(text);
    }
    // The mark hides a few dots, which the error correction makes up for.
    return QrImage(
      QrCode(payload: payload, errorCorrectLevel: withMark ? QrErrorCorrectLevel.medium : QrErrorCorrectLevel.low),
    );
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final n = _code.moduleCount;
    final unit = size.shortestSide / (n + _quiet * 2);
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = paper)
      ..save()
      ..scale(unit)
      ..translate(_quiet, _quiet);

    // No larger than a fifth of the width: about 4% of the code.
    final hole = withMark ? (n * 0.19).floorToDouble().clamp(5.0, 13.0) : 0.0;
    final center = n / 2;
    bool corner(int x, int y) => (x < 7 && y < 7) || (x >= n - 7 && y < 7) || (x < 7 && y >= n - 7);
    bool dark(int x, int y) =>
        x >= 0 &&
        y >= 0 &&
        x < n &&
        y < n &&
        !corner(x, y) &&
        !((x + 0.5 - center).abs() < hole / 2 && (y + 0.5 - center).abs() < hole / 2) &&
        _code.isDark(y, x);

    final dots = Path();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!dark(x, y)) continue;
        final at = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
        // Round where the dot stands free, straight where it has a neighbour.
        final up = dark(x, y - 1), down = dark(x, y + 1), left = dark(x - 1, y), right = dark(x + 1, y);
        const r = Radius.circular(0.5), none = Radius.zero;
        dots.addRRect(
          RRect.fromRectAndCorners(
            at.inflate(0.01),
            topLeft: up || left ? none : r,
            topRight: up || right ? none : r,
            bottomLeft: down || left ? none : r,
            bottomRight: down || right ? none : r,
          ),
        );
      }
    }
    final fill = Paint()..color = ink;
    canvas.drawPath(dots, fill);

    for (final (x, y) in [(0.0, 0.0), (n - 7.0, 0.0), (0.0, n - 7.0)]) {
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x + 0.5, y + 0.5, 6, 6), const Radius.circular(1.7)),
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        )
        ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x + 2, y + 2, 3, 3), const Radius.circular(0.9)), fill);
    }

    if (withMark) {
      final side = hole - 1.2;
      canvas.translate(center - side / 2, center - side / 2);
      MarkPainter().paint(canvas, Size.square(side));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(QrPainter old) => old.text != text || old.ink != ink || old.withMark != withMark;
}

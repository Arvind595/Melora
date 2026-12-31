import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/text.dart';
import '../../models/music.dart';
import '../theme/theme.dart';

/// Pairs of printing inks for drawn sleeves.
const _inks = [
  (Color(0xffffe800), Color(0xffff48b0)),
  (Color(0xff82d8d5), Color(0xff3d5588)),
  (Color(0xffff6c2f), Color(0xff3d5588)),
  (Color(0xffff48b0), Color(0xff0078bf)),
  (Color(0xffffb511), Color(0xff914e72)),
  (Color(0xfff15060), Color(0xff00838a)),
  (Color(0xffffe800), Color(0xff0078bf)),
  (Color(0xff82d8d5), Color(0xffff48b0)),
  (Color(0xffff6c2f), Color(0xff00838a)),
  (Color(0xffffb511), Color(0xff3d5588)),
  (Color(0xffff48b0), Color(0xff765ba7)),
  (Color(0xff00a95c), Color(0xff3d5588)),
];

const _paper = Color(0xfff6f4ef);

/// FNV-1a, the same as the web app uses, so an item has the same sleeve in both.
int sleeveHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// The two inks an item's sleeve is printed in.
(Color, Color) sleeveInks(String seed) => _inks[sleeveHash(seed) % _inks.length];

/// A generated two-ink print, used wherever there is no cover art. The same
/// seed always gives the same sleeve.
///
/// Printing one ink over another needs a copy of everything drawn so far, which
/// is slow when a page is full of sleeves. So each sleeve is printed once, and
/// from then on it is a picture like any other.
class SleevePainter extends CustomPainter {
  SleevePainter({required this.seed, required String title, required double pixels})
    : _letters = monogram(title),
      _side = _sides.firstWhere((side) => side >= pixels, orElse: () => _sides.last);

  /// The sleeve of an item. Songs carry the title of their album.
  factory SleevePainter.of(MusicEntity entity, {required double pixels}) => SleevePainter(
    seed: entity.mbid,
    title: switch (entity) {
      Song(:final album?) => album,
      _ => entity.title,
    },
    pixels: pixels,
  );

  final String seed;
  final String _letters;

  /// Width of the print in pixels.
  final int _side;
  static const _sides = [96, 192, 384, 768];

  /// The prints used last. The first is the one used longest ago.
  static final _prints = <(String, String, int), ui.Image>{};
  static int _pixels = 0;
  static const _mostPixels = 12 * 1000 * 1000;

  /// The dots of the print, as points on a 100 by 100 sleeve.
  static final List<Offset> _dots = () {
    final out = <Offset>[];
    final cos = math.cos(math.pi / 6), sin = math.sin(math.pi / 6);
    for (var i = -30; i < 40; i++) {
      for (var j = -30; j < 40; j++) {
        final x = i * 4.2, y = j * 4.2;
        final p = Offset(x * cos - y * sin, x * sin + y * cos);
        if (p.dx > -2 && p.dx < 102 && p.dy > -2 && p.dy < 102) out.add(p);
      }
    }
    return out;
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final key = (seed, _letters, _side);
    final print = _prints.remove(key) ?? _makePrint();
    _prints[key] = print;
    try {
      paintImage(
        canvas: canvas,
        rect: Offset.zero & size,
        image: print,
        fit: BoxFit.cover,
        // On a poster the right side is cut off, since the letters begin on the left.
        alignment: Alignment.centerLeft,
        filterQuality: FilterQuality.medium,
      );
    } on ui.PictureRasterizationException {
      // The graphics chip had no room for it.
      _prints.remove(key);
      _draw(canvas, size);
    }
  }

  ui.Image _makePrint() {
    final recorder = ui.PictureRecorder();
    _draw(Canvas(recorder), Size.square(_side.toDouble()));
    final picture = recorder.endRecording();
    final print = picture.toImageSync(_side, _side);
    picture.dispose();
    _pixels += _side * _side;
    while (_pixels > _mostPixels && _prints.isNotEmpty) {
      final oldest = _prints.keys.first;
      _pixels -= oldest.$3 * oldest.$3;
      _prints.remove(oldest)!.dispose();
    }
    return print;
  }

  void _draw(Canvas canvas, Size size) {
    final hash = sleeveHash(seed);
    final (a, b) = _inks[hash % _inks.length];
    final variant = (hash >> 8) % 4;
    final shift = (hash >> 12) % 30 - 15.0;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(size.width / 100, size.height / 100);
    const all = Rect.fromLTWH(0, 0, 100, 100);
    Paint fill(Color color) => Paint()..color = color;
    Paint overprint(Color color) => Paint()
      ..color = color
      ..blendMode = BlendMode.multiply;
    final letterSize = _letters.length > 1 ? 46.0 : 58.0;

    switch (variant) {
      case 0:
        canvas.drawRect(all, fill(a));
        _drawDots(canvas, b, fade: true);
        final center = Offset(68 + shift / 3, 66);
        canvas.drawCircle(center, 40, overprint(b));
        final groove = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = a.withValues(alpha: 0.35);
        for (final r in const [33.0, 26.0, 19.0]) {
          canvas.drawCircle(center, r, groove);
        }
        canvas.drawCircle(center, 9, fill(_paper));
        _drawLetters(canvas, _letters, 8, 40, letterSize, b);
      case 1:
        canvas
          ..drawRect(all, fill(_paper))
          ..drawPath(
            Path()..addPolygon([
              Offset(0, 60 + shift),
              Offset(100, 30 + shift),
              const Offset(100, 100),
              const Offset(0, 100),
            ], true),
            fill(a),
          );
        _drawDots(canvas, b.withValues(alpha: 0.55));
        _drawLetters(canvas, _letters, 7, 52, letterSize, b);
      case 2:
        canvas.drawRect(all, fill(_paper));
        for (var i = 0; i < 5; i++) {
          canvas.drawRect(Rect.fromLTWH(0, i * 22 - 4, 100, 11), fill(a));
        }
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(Rect.fromLTWH(i * 36 - 6 + shift / 2, 0, 18, 100), overprint(b.withValues(alpha: 0.9)));
        }
        canvas.drawRect(const Rect.fromLTWH(8, 58, 84, 34), fill(_paper));
        _drawLetters(canvas, _letters, 12, 88, letterSize * 0.62, b);
      default:
        canvas.drawRect(all, fill(a));
        _drawLetters(canvas, _letters.characters.first, -6 + shift / 3, 112, 128, b);
        _drawDots(canvas, b.withValues(alpha: 0.8), fade: true);
    }
    canvas.restore();
  }

  void _drawDots(Canvas canvas, Color color, {bool fade = false}) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.3
      ..blendMode = BlendMode.multiply;
    if (fade) {
      paint.shader = ui.Gradient.linear(Offset.zero, const Offset(100, 100), [color.withValues(alpha: 0), color]);
    } else {
      paint.color = color;
    }
    canvas.drawPoints(ui.PointMode.points, _dots, paint);
  }

  void _drawLetters(Canvas canvas, String text, double x, double baseline, double size, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: archivo(size, weight: 850, width: 66, height: 1).copyWith(
          foreground: Paint()
            ..color = color
            ..blendMode = BlendMode.multiply,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final ascent = painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    painter
      ..paint(canvas, Offset(x, baseline - ascent))
      ..dispose();
  }

  @override
  bool shouldRepaint(SleevePainter old) => old.seed != seed || old._letters != _letters || old._side != _side;
}

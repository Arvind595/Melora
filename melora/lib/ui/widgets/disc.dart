import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// A vinyl record seen from above. The label turns with [angle]; the light on
/// the grooves stays where it is, the way it does on a real turntable.
class DiscPainter extends CustomPainter {
  DiscPainter({required this.angle, required this.label, required this.ink}) : super(repaint: angle);

  final Animation<double> angle;

  /// Colours of the paper label and what is printed on it.
  final Color label, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final center = Offset(size.width / 2, size.height / 2);
    final edge = Rect.fromCircle(center: center, radius: r);
    canvas.drawCircle(center, r, Paint()..color = const Color(0xff0c0a10));

    // Grooves, with a few wider gaps between songs.
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, r * 0.0042);
    for (var i = 0; i < 34; i++) {
      final at = 0.38 + 0.59 * i / 34;
      final gap = i == 9 || i == 17 || i == 26;
      groove.color = gap ? const Color(0x4d8f82a8) : const Color(0x1fd9cbf5);
      canvas.drawCircle(center, r * at, groove);
    }

    // Two bands of light across the grooves.
    canvas.drawCircle(
      center,
      r * 0.985,
      Paint()
        ..shader = ui.Gradient.sweep(
          center,
          const [
            Color(0x009d8fb8),
            Color(0x4d9d8fb8),
            Color(0x009d8fb8),
            Color(0x008b7da6),
            Color(0x3d8b7da6),
            Color(0x008b7da6),
            Color(0x008b7da6),
          ],
          const [0.02, 0.11, 0.2, 0.52, 0.61, 0.7, 1],
          TileMode.clamp,
          0,
          math.pi * 2,
          (Matrix4.identity()
                ..translateByDouble(center.dx, center.dy, 0, 1)
                ..rotateZ(-0.6)
                ..translateByDouble(-center.dx, -center.dy, 0, 1))
              .storage,
        ),
    );
    canvas.drawCircle(
      center,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0x40cbbbe6),
    );

    // The label, printed so that its turning can be seen.
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(angle.value);
    final lr = r * 0.335;
    canvas.drawCircle(Offset.zero, lr, Paint()..color = label);
    final print = Paint()
      ..color = ink.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = lr * 0.045;
    canvas
      ..drawCircle(Offset.zero, lr * 0.86, print)
      ..drawArc(
        Rect.fromCircle(center: Offset.zero, radius: lr * 0.86),
        -0.5,
        1,
        true,
        Paint()..color = ink.withValues(alpha: 0.9),
      );
    for (var i = 0; i < 3; i++) {
      final y = lr * (0.36 + i * 0.14);
      canvas.drawLine(
        Offset(-lr * (0.44 - i * 0.1), y),
        Offset(lr * (0.44 - i * 0.1), y),
        print..strokeCap = StrokeCap.round,
      );
    }
    canvas.restore();
    canvas
      ..drawCircle(center, r * 0.045, Paint()..color = const Color(0xff0c0a10))
      ..drawCircle(
        center,
        r * 0.046,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x55ffffff),
      );
    // Keeps the edge from vanishing on a dark page.
    canvas.drawArc(
      edge.deflate(1),
      -2.4,
      1.3,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0x3dffffff),
    );
  }

  @override
  bool shouldRepaint(DiscPainter old) => old.angle != angle || old.label != label || old.ink != ink;
}

/// A record that turns while something loads.
class SpinningDisc extends StatefulWidget {
  const SpinningDisc({this.size = 56, this.label = const Color(0xffc2a9ff), this.message = 'Loading', super.key});
  final double size;
  final Color label;
  final String message;

  @override
  State<SpinningDisc> createState() => _SpinningDiscState();
}

class _SpinningDiscState extends State<SpinningDisc> with SingleTickerProviderStateMixin {
  // 33⅓ turns a minute.
  late final _turn = AnimationController(
    vsync: this,
    upperBound: math.pi * 2,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _turn.stop() : _turn.repeat();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.message,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: DiscPainter(angle: _turn, label: widget.label, ink: const Color(0xff211442)),
      ),
    ),
  );
}

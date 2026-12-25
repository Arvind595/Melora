import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The Melora mark: a record sleeve with a sound wave on it. While [playing] the
/// wave moves, which is how the app shows that it is working on something.
class MeloraMark extends StatefulWidget {
  const MeloraMark({this.size = 34, this.playing = false, super.key});
  final double size;
  final bool playing;

  @override
  State<MeloraMark> createState() => _MeloraMarkState();
}

class _MeloraMarkState extends State<MeloraMark> with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _update();
  }

  @override
  void didUpdateWidget(MeloraMark old) {
    super.didUpdateWidget(old);
    _update();
  }

  void _update() {
    if (widget.playing && !_still) {
      if (!_wave.isAnimating) _wave.repeat();
    } else if (_wave.isAnimating) {
      // Finish the movement instead of freezing halfway.
      _wave.forward();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(widget.size),
      painter: MarkPainter(wave: _wave),
    ),
  );
}

class MarkPainter extends CustomPainter {
  MarkPainter({this.wave}) : super(repaint: wave);
  final Animation<double>? wave;

  static const _heights = [0.24, 0.42, 0.62, 0.42, 0.24];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final box = RRect.fromRectAndRadius(Offset.zero & Size.square(s), Radius.circular(s * 0.28));
    canvas.drawRRect(
      box,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffdec5ff), Color(0xff9b75ed)],
        ).createShader(box.outerRect),
    );
    final bar = Paint()
      ..color = const Color(0xff21153a)
      ..strokeWidth = s * 0.072
      ..strokeCap = StrokeCap.round;
    final t = wave?.value ?? 0;
    for (var i = 0; i < 5; i++) {
      // Zero at both ends of the cycle, so starting and stopping is seamless.
      final swing = math.sin(t * math.pi) * math.sin(t * math.pi * 4 + i * 1.3) * 0.16;
      final half = s * (_heights[i] + swing).clamp(0.12, 0.72) / 2;
      final x = s * (0.5 + (i - 2) * 0.142);
      canvas.drawLine(Offset(x, s / 2 - half), Offset(x, s / 2 + half), bar);
    }
  }

  @override
  bool shouldRepaint(MarkPainter old) => old.wave != wave;
}

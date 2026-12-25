import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'controls.dart';

/// Google's "G", drawn from its official outline as the branding rules ask.
class GoogleLogo extends StatelessWidget {
  const GoogleLogo({this.size = 18, super.key});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(size: Size.square(size), painter: const _LogoPainter()),
  );
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  static final _parts = [
    (
      const Color(0xffea4335),
      _outline(
        'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z',
      ),
    ),
    (
      const Color(0xff4285f4),
      _outline(
        'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z',
      ),
    ),
    (
      const Color(0xfffbbc05),
      _outline(
        'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
      ),
    ),
    (
      const Color(0xff34a853),
      _outline(
        'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z',
      ),
    ),
  ];

  /// Reads the small part of SVG path syntax these outlines use.
  static Path _outline(String data) {
    final path = Path();
    var at = Offset.zero, control = Offset.zero;
    for (final step in RegExp(r'([MLHVCSZmlhvcsz])([^MLHVCSZmlhvcsz]*)').allMatches(data)) {
      final command = step[1]!, relative = command == command.toLowerCase();
      final n = [for (final m in RegExp(r'-?(?:\d+\.\d+|\.\d+|\d+)').allMatches(step[2]!)) double.parse(m[0]!)];
      final origin = relative ? at : Offset.zero;
      Offset point(int i) => origin + Offset(n[i], n[i + 1]);
      switch (command.toUpperCase()) {
        case 'M':
          at = point(0);
          path.moveTo(at.dx, at.dy);
        case 'L':
          at = point(0);
          path.lineTo(at.dx, at.dy);
        case 'H':
          at = Offset((relative ? at.dx : 0) + n[0], at.dy);
          path.lineTo(at.dx, at.dy);
        case 'V':
          at = Offset(at.dx, (relative ? at.dy : 0) + n[0]);
          path.lineTo(at.dx, at.dy);
        case 'C' || 'S':
          final smooth = command.toUpperCase() == 'S';
          final size = smooth ? 4 : 6;
          for (var i = 0; i + size <= n.length; i += size) {
            final from = relative ? at : Offset.zero;
            Offset next(int k) => from + Offset(n[i + k], n[i + k + 1]);
            final first = smooth ? at * 2 - control : next(0);
            control = next(size - 4);
            final end = next(size - 2);
            path.cubicTo(first.dx, first.dy, control.dx, control.dy, end.dx, end.dy);
            at = end;
          }
          continue;
        case 'Z':
          path.close();
      }
      control = at;
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    for (final (color, path) in _parts) {
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_LogoPainter old) => false;
}

/// The sign-in button, in the colours and wording Google prescribes.
class GoogleButton extends StatelessWidget {
  const GoogleButton({required this.onPressed, this.label = 'Sign in with Google', super.key});
  final VoidCallback? onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Pressable(
      onTap: onPressed,
      radius: 23,
      builder: (context, states) => AnimatedContainer(
        duration: context.motion(160),
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: states.hovered ? (dark ? const Color(0xfff0f0f2) : const Color(0xfff7f8fa)) : Colors.white,
          borderRadius: BorderRadius.circular(23),
          border: Border.all(color: dark ? Colors.white : const Color(0xff747775)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const GoogleLogo(size: 19),
            const SizedBox(width: 11),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontFamilyFallback: ['Segoe UI', 'Arial'],
                  fontWeight: FontWeight.w600,
                  fontSize: 14.5,
                  height: 1.2,
                  color: Color(0xff1f1f1f),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// An arc that keeps going round, for the ring of the account picture.
class ArcPainter extends CustomPainter {
  ArcPainter({required this.turn, required this.color, this.width = 2.2}) : super(repaint: turn);
  final Animation<double> turn;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final t = turn.value;
    // The arc stretches and catches up with itself as it goes.
    final sweep = math.pi * (0.35 + 1.05 * (0.5 - 0.5 * math.cos(t * 2 * math.pi)));
    canvas.drawArc(
      (Offset.zero & size).deflate(width / 2),
      t * 4 * math.pi - math.pi / 2,
      sweep,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(ArcPainter old) => old.color != color || old.turn != turn;
}

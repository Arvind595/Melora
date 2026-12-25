import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import 'controls.dart';
import 'sleeve_art.dart';

/// Saves an item, or removes it again. Saving lets off a small burst in the two
/// inks of the item's own sleeve.
class SaveButton extends StatefulWidget {
  const SaveButton(this.entity, {this.size = 40, this.onImage = false, this.labelled = false, super.key});
  final MusicEntity entity;
  final double size;

  /// Sits on top of a cover, so it brings its own background.
  final bool onImage;

  /// A full button with words, for item pages.
  final bool labelled;

  @override
  State<SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<SaveButton> with SingleTickerProviderStateMixin {
  late final _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  void _toggle(bool saved) {
    if (!saved && !context.reducedMotion) _burst.forward(from: 0);
    context.toggleSaved(widget.entity);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final saved = library.savedVersionOf(widget.entity) != null;
        final c = context.colors;
        final (inkA, inkB) = sleeveInks(widget.entity.mbid);
        final icon = AnimatedBuilder(
          animation: _burst,
          builder: (context, _) => CustomPaint(
            painter: _HeartPainter(
              progress: _burst.isAnimating ? _burst.value : 1,
              fill: saved ? 1 : 0,
              color: saved ? c.saved : (widget.onImage ? Colors.white : c.ink2),
              sparks: _burst.isAnimating ? (inkA, inkB) : null,
            ),
            size: const Size.square(20),
          ),
        );
        final words = saved ? 'Saved' : 'Save';
        if (widget.labelled) {
          return Pressable(
            onTap: () => _toggle(saved),
            radius: 23,
            toggled: saved,
            label: saved ? 'Saved to your library' : 'Save to your library',
            builder: (context, states) => AnimatedContainer(
              duration: context.motion(220),
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: saved
                    ? c.saved.withValues(alpha: states.hovered ? 0.24 : 0.16)
                    : Color.alphaBlend(c.onAccent.withValues(alpha: states.hovered ? 0.14 : 0), c.accent),
                borderRadius: BorderRadius.circular(23),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconTheme(
                    data: IconThemeData(color: c.onAccent),
                    child: saved
                        ? icon
                        : CustomPaint(
                            painter: _HeartPainter(progress: 1, fill: 0, color: c.onAccent),
                            size: const Size.square(20),
                          ),
                  ),
                  const SizedBox(width: 9),
                  AnimatedSize(
                    duration: context.motion(220),
                    curve: MeloraCurves.emphasized,
                    child: Text(
                      words,
                      style: MeloraText.label.copyWith(fontSize: 14.5, color: saved ? c.saved : c.onAccent),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final name = '“${widget.entity.title}”';
        return Tooltip(
          message: saved ? 'Remove from library' : 'Save to library',
          excludeFromSemantics: true,
          child: Pressable(
            onTap: () => _toggle(saved),
            radius: widget.size / 2,
            toggled: saved,
            give: 0.84,
            label: saved ? 'Remove $name from your library' : 'Save $name',
            builder: (context, states) => AnimatedContainer(
              duration: context.motion(160),
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.onImage
                    ? Colors.black.withValues(alpha: states.hovered ? 0.72 : 0.5)
                    : (states.hovered ? c.high : c.high.faded(0)),
              ),
              child: icon,
            ),
          ),
        );
      },
    );
  }
}

class _HeartPainter extends CustomPainter {
  const _HeartPainter({required this.progress, required this.fill, required this.color, this.sparks});
  final double progress, fill;
  final Color color;
  final (Color, Color)? sparks;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    if (sparks case (final a, final b)) {
      final t = Curves.easeOutCubic.transform(progress);
      for (var i = 0; i < 10; i++) {
        final angle = i * math.pi / 5 + 0.3;
        final reach = s * (0.5 + 0.75 * t) * (i.isEven ? 1 : 0.8);
        canvas.drawCircle(
          size.center(Offset(math.cos(angle), math.sin(angle)) * reach),
          s * 0.085 * (1 - progress),
          Paint()..color = i.isEven ? a : b,
        );
      }
      canvas.drawCircle(
        size.center(Offset.zero),
        s * 0.95 * t,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.12 * (1 - progress)
          ..color = color.withValues(alpha: 0.7 * (1 - progress)),
      );
    }
    // Overshoots and settles, like a heartbeat.
    final beat = progress >= 1 ? 1.0 : 0.6 + 0.4 * Curves.elasticOut.transform(progress);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(beat * s / 24)
      ..translate(-12, -12);
    final heart = Path()
      ..moveTo(12, 20.3)
      ..cubicTo(8.4, 17.6, 2.6, 13.6, 2.6, 8.9)
      ..cubicTo(2.6, 5.9, 4.9, 3.9, 7.4, 3.9)
      ..cubicTo(9.4, 3.9, 11, 5, 12, 6.7)
      ..cubicTo(13, 5, 14.6, 3.9, 16.6, 3.9)
      ..cubicTo(19.1, 3.9, 21.4, 5.9, 21.4, 8.9)
      ..cubicTo(21.4, 13.6, 15.6, 17.6, 12, 20.3)
      ..close();
    if (fill > 0) canvas.drawPath(heart, Paint()..color = color.withValues(alpha: fill));
    canvas
      ..drawPath(
        heart,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9
          ..strokeJoin = StrokeJoin.round,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_HeartPainter old) =>
      old.progress != progress || old.fill != fill || old.color != color || old.sparks != sparks;
}

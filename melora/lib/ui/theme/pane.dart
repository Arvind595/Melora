import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../data/settings.dart';
import 'liquid_glass.dart';
import 'theme.dart';

enum PaneKind {
  /// Lies on the page and scrolls with it.
  card,

  /// Floats above the page, with things passing underneath: bars, sheets,
  /// dialogs.
  chrome,
}

/// A surface in whatever material the theme is made of.
class Pane extends StatelessWidget {
  const Pane({
    this.child,
    this.radius = 22,
    this.borderRadius,
    this.kind = PaneKind.card,
    this.padding = EdgeInsets.zero,
    this.color,
    this.strength = 1,
    super.key,
  });

  final Widget? child;
  final double radius;

  /// For panes whose corners differ. Those are frosted rather than liquid.
  final BorderRadius? borderRadius;
  final PaneKind kind;
  final EdgeInsetsGeometry padding;

  /// Colour when solid. The theme's surface by default.
  final Color? color;

  /// From 0 to 1, how much of the pane is there. Bars fade in with this.
  final double strength;

  @override
  Widget build(BuildContext context) {
    final material = context.material;
    final c = context.colors;
    final shape = borderRadius ?? BorderRadius.circular(radius);
    final inner = Padding(padding: padding, child: child);
    if (material == SurfaceMaterial.solid) {
      return DecoratedBox(
        decoration: BoxDecoration(color: (color ?? c.surface).faded(strength), borderRadius: shape),
        child: inner,
      );
    }
    final glassy = material == SurfaceMaterial.glass || material == SurfaceMaterial.liquidGlass;
    if (kind == PaneKind.card) {
      // The backdrop is soft already, so cards need no blur of their own.
      return CustomPaint(
        painter: _SheenPainter(colors: c, shape: shape, glassy: glassy),
        child: inner,
      );
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    if (material == SurfaceMaterial.liquidGlass && Shaders.hasLiquidGlass && borderRadius == null) {
      return LiquidGlass(
        radius: radius,
        tint: (dark ? const Color(0xff17141f) : Colors.white).withValues(alpha: (dark ? 0.42 : 0.5) * strength),
        gloss: (dark ? 0.55 : 0.7) * strength,
        bend: 26 * strength,
        blur: 6 * strength,
        child: inner,
      );
    }
    final blur = switch (material) {
      SurfaceMaterial.mica => 30.0,
      SurfaceMaterial.acrylic => 26.0,
      _ => 20.0,
    };
    final veil = Color.alphaBlend(
      dark ? const Color(0x0fffffff) : const Color(0x40ffffff),
      c.canvas,
    ).withValues(alpha: (dark ? 0.62 : 0.66) * strength);
    return ClipRRect(
      borderRadius: shape,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur * strength, sigmaY: blur * strength, tileMode: TileMode.mirror),
        enabled: strength > 0.01,
        child: CustomPaint(
          painter: _SheenPainter(colors: c, shape: shape, glassy: glassy, fill: veil, strength: strength),
          child: inner,
        ),
      ),
    );
  }
}

/// A veil of light with a brighter upper edge, the way a pane catches a lamp.
class _SheenPainter extends CustomPainter {
  const _SheenPainter({required this.colors, required this.shape, required this.glassy, this.fill, this.strength = 1});
  final MeloraColors colors;
  final BorderRadius shape;
  final bool glassy;
  final Color? fill;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final box = shape.toRRect(Offset.zero & size);
    canvas.drawRRect(box, Paint()..color = fill ?? colors.surface);
    if (glassy) {
      canvas.drawRRect(
        box,
        Paint()
          ..shader = ui.Gradient.linear(Offset.zero, Offset(size.width * 0.35, size.height), [
            Colors.white.withValues(alpha: 0.07 * strength),
            Colors.white.withValues(alpha: 0),
          ]),
      );
    }
    // Bars that reach from edge to edge have a line of their own where they end.
    if (shape == BorderRadius.zero) return;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (glassy) {
      edge.shader = ui.Gradient.linear(
        Offset.zero,
        Offset(size.width, size.height),
        [
          Colors.white.withValues(alpha: 0.38 * strength),
          Colors.white.withValues(alpha: 0.07 * strength),
          Colors.white.withValues(alpha: 0.2 * strength),
        ],
        const [0, 0.5, 1],
      );
    } else {
      edge.color = colors.line.faded(strength);
    }
    canvas.drawRRect(box.deflate(0.5), edge);
  }

  @override
  bool shouldRepaint(_SheenPainter old) =>
      old.colors != colors ||
      old.fill != fill ||
      old.shape != shape ||
      old.glassy != glassy ||
      old.strength != strength;
}

import 'package:material_ui/material_ui.dart';

import '../../data/settings.dart';
import '../theme/theme.dart';

/// A highlight that moves like a drop of water. The front edge sets off first
/// and the back edge catches up, so it stretches on the way. Goes in a [Stack].
class StretchHighlight extends StatefulWidget {
  const StretchHighlight({required this.target, required this.child, super.key});

  /// Where it should be. Moving there starts when this changes.
  final Rect target;
  final Widget child;

  @override
  State<StretchHighlight> createState() => _StretchHighlightState();
}

class _StretchHighlightState extends State<StretchHighlight> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 460), value: 1);
  late Rect _from = widget.target;

  static const _front = Cubic(0.1, 0.8, 0.2, 1), _back = Cubic(0.5, 0, 0.15, 1);

  @override
  void didUpdateWidget(StretchHighlight old) {
    super.didUpdateWidget(old);
    if (widget.target == old.target) return;
    // A window being resized moves everything a little at a time. Only a real
    // change of place is worth a stretch.
    final resized = (widget.target.center - old.target.center).distance < 24;
    _from = _rect(_move.value, old.target);
    context.reducedMotion || resized ? _move.value = 1 : _move.forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  Rect _rect(double t, Rect to) {
    if (t >= 1) return to;
    double edge(double a, double b, {required bool leads}) => a + (b - a) * (leads ? _front : _back).transform(t);
    final right = to.left > _from.left, down = to.top > _from.top;
    return Rect.fromLTRB(
      edge(_from.left, to.left, leads: !right),
      edge(_from.top, to.top, leads: !down),
      edge(_from.right, to.right, leads: right),
      edge(_from.bottom, to.bottom, leads: down),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _move,
    builder: (context, child) => Positioned.fromRect(rect: _rect(_move.value, widget.target), child: child!),
    child: widget.child,
  );
}

/// The soft fill behind the chosen section in the navigation.
class SelectionFill extends StatelessWidget {
  const SelectionFill({required this.radius, super.key});
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final glassy = context.material == SurfaceMaterial.glass || context.material == SurfaceMaterial.liquidGlass;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(radius),
        border: glassy ? Border.all(color: Colors.white.withValues(alpha: 0.2)) : null,
        gradient: glassy
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color.alphaBlend(Colors.white.withValues(alpha: 0.2), c.accentSoft), c.accentSoft],
              )
            : null,
      ),
    );
  }
}

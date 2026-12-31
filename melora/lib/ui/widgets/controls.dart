import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import 'stretch.dart';

typedef PressStates = ({bool hovered, bool focused, bool pressed});

/// Anything that can be pressed. Gives under the finger, shows a ring when
/// reached by keyboard, and reports hover for desktop.
class Pressable extends StatefulWidget {
  const Pressable({
    required this.builder,
    required this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.label,
    this.selected,
    this.toggled,
    this.radius = 12,
    this.give = 0.97,
    this.isButton = true,
    super.key,
  });

  final Widget Function(BuildContext context, PressStates states) builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Right click, with the position on screen.
  final void Function(Offset position)? onSecondaryTap;

  /// Replaces what screen readers would read from the child.
  final String? label;
  final bool? selected, toggled;
  final double radius;

  /// How far it shrinks while pressed.
  final double give;
  final bool isButton;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hovered = false, _focused = false, _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final c = context.colors;
    return Semantics(
      button: widget.isButton,
      enabled: enabled,
      selected: widget.selected,
      toggled: widget.toggled,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap?.call()),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) => widget.onTap?.call()),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTapUp: widget.onSecondaryTap == null ? null : (d) => widget.onSecondaryTap!(d.globalPosition),
          onTapDown: enabled ? (_) => _press(true) : null,
          onTapUp: (_) => _press(false),
          onTapCancel: () => _press(false),
          child: AnimatedScale(
            scale: _pressed && !context.reducedMotion ? widget.give : 1,
            duration: context.motion(_pressed ? 90 : 260),
            curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(
                  color: _focused ? c.accent : Colors.transparent,
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: widget.builder(context, (hovered: _hovered, focused: _focused, pressed: _pressed)),
            ),
          ),
        ),
      ),
    );
  }
}

enum ButtonKind { primary, tonal, ghost, danger }

class MeloraButton extends StatelessWidget {
  const MeloraButton(
    this.label, {
    required this.onPressed,
    this.icon,
    this.leading,
    this.kind = ButtonKind.tonal,
    this.expand = false,
    this.small = false,
    this.busy = false,
    super.key,
  });

  final String label;
  final IconData? icon;

  /// A widget in place of an icon.
  final Widget? leading;
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final bool expand, small, busy;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onPressed != null && !busy;
    final (background, foreground) = switch (kind) {
      ButtonKind.primary => (c.accent, c.onAccent),
      ButtonKind.tonal => (c.raised, c.ink),
      ButtonKind.ghost => (Colors.transparent, c.ink2),
      ButtonKind.danger => (c.danger.withValues(alpha: 0.14), c.danger),
    };
    final height = small ? 36.0 : 46.0;
    return Pressable(
      onTap: enabled ? onPressed : null,
      radius: height / 2,
      builder: (context, states) => AnimatedContainer(
        duration: context.motion(160),
        height: height,
        width: expand ? double.infinity : null,
        padding: EdgeInsets.symmetric(horizontal: small ? 14 : 20),
        decoration: BoxDecoration(
          color: states.hovered && enabled
              ? Color.alphaBlend(foreground.withValues(alpha: kind == ButtonKind.primary ? 0.14 : 0.08), background)
              : background,
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: AnimatedOpacity(
          opacity: enabled || busy ? 1 : 0.42,
          duration: context.motion(160),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                Padding(
                  padding: const EdgeInsets.only(right: 9),
                  child: SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(strokeWidth: 2, color: foreground),
                  ),
                )
              else if (leading ?? (icon == null ? null : Icon(icon, size: small ? 15 : 17, color: foreground))
                  case final lead?)
                Padding(
                  padding: EdgeInsets.only(right: small ? 7 : 9),
                  child: lead,
                ),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MeloraText.label.copyWith(color: foreground, fontSize: small ? 13 : 14.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MeloraIconButton extends StatelessWidget {
  const MeloraIconButton(
    this.icon, {
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.selected,
    this.size = 40,
    this.iconSize = 19,
    this.filled = false,
    super.key,
  });

  final IconData icon;

  /// Also what screen readers say.
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final bool? selected;
  final double size, iconSize;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = selected ?? false;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Pressable(
        onTap: onPressed,
        label: tooltip,
        selected: selected,
        radius: size / 2,
        give: 0.9,
        builder: (context, states) => AnimatedContainer(
          duration: context.motion(160),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on
                ? c.accentSoft
                : states.hovered && onPressed != null
                ? c.high
                : (filled ? c.raised : c.raised.faded(0)),
          ),
          child: Icon(
            icon,
            size: iconSize,
            color: (color ?? (on ? c.accent : c.ink2)).withValues(alpha: onPressed == null ? 0.35 : 1),
          ),
        ),
      ),
    );
  }
}

class MeloraChip extends StatelessWidget {
  const MeloraChip(this.label, {this.onTap, this.selected, this.icon, this.dot, this.count, this.onRemove, super.key});

  final String label;
  final VoidCallback? onTap;

  /// Null for a plain chip, otherwise it can be switched on and off.
  final bool? selected;
  final IconData? icon;

  /// A coloured dot, for sets.
  final Color? dot;
  final int? count;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = selected ?? false;
    final tint = dot ?? c.accent;
    final foreground = on ? c.ink : c.ink2;
    Widget body(PressStates states) => AnimatedContainer(
      duration: context.motion(180),
      height: 34,
      padding: EdgeInsets.only(left: 13, right: onRemove == null ? 13 : 4),
      decoration: BoxDecoration(
        color: on ? tint.withValues(alpha: 0.2) : (states.hovered ? c.high : c.raised),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: on ? tint.withValues(alpha: 0.75) : Colors.transparent),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot case final color?)
            AnimatedContainer(
              duration: context.motion(220),
              curve: Curves.easeOutBack,
              width: on ? 11 : 8,
              height: on ? 11 : 8,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          if (icon case final icon?)
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: Icon(icon, size: 14, color: foreground),
            ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MeloraText.label.copyWith(fontSize: 13.5, color: foreground),
            ),
          ),
          if (count case final count?)
            Padding(
              padding: const EdgeInsets.only(left: 7),
              child: Text('$count', style: MeloraText.number.copyWith(fontSize: 12, color: c.ink3)),
            ),
          if (onRemove case final remove?)
            MeloraIconButton(LucideIcons.x, tooltip: 'Remove $label', onPressed: remove, size: 26, iconSize: 13),
        ],
      ),
    );
    if (onTap == null) return body((hovered: false, focused: false, pressed: false));
    return Pressable(onTap: onTap, toggled: selected, radius: 17, builder: (context, states) => body(states));
  }
}

/// A few choices side by side with a pill that slides to the chosen one.
class Segmented<T> extends StatefulWidget {
  const Segmented({required this.options, required this.value, required this.onChanged, this.label, super.key});

  final List<({T value, String label, int? count, IconData? icon})> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Says what is being chosen, for screen readers.
  final String? label;

  @override
  State<Segmented<T>> createState() => _SegmentedState<T>();
}

class _SegmentedState<T> extends State<Segmented<T>> {
  static const _height = 38.0, _padding = 14.0, _inset = 3.0;
  final _scroll = ScrollController();

  /// Where the chosen option was when it was last brought into view. It moves
  /// when another is chosen, and as counts come in.
  (double, double)? _revealed;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// On a phone there is not always room for every option.
  void _reveal(double left, double width) {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    // With a bit of the neighbours, to show that there is more.
    final target = position.pixels
        .clamp(math.min<double>(left - 34, left + width + 34 - position.viewportDimension), left - 34)
        .clamp(0.0, position.maxScrollExtent);
    if (target == position.pixels) return;
    context.reducedMotion
        ? _scroll.jumpTo(target)
        : _scroll.animateTo(target, duration: context.motion(260), curve: MeloraCurves.emphasized);
  }

  @override
  Widget build(BuildContext context) {
    final Segmented(:options, :value, :onChanged, :label) = widget;
    final c = context.colors;
    final scaler = MediaQuery.textScalerOf(context);
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width.ceilToDouble();
    }

    final style = MeloraText.label.copyWith(fontSize: 13.5);
    final countStyle = MeloraText.number.copyWith(fontSize: 12);
    final widths = [
      for (final o in options)
        _padding * 2 +
            (o.icon == null ? 0 : 16 + (o.label.isEmpty ? 0 : 7)) +
            (o.label.isEmpty ? 0 : measure(o.label, style)) +
            (o.count == null ? 0 : 6 + measure('${o.count}', countStyle)),
    ];
    final index = math.max(0, options.indexWhere((o) => o.value == value));
    final left = widths.take(index).fold(0.0, (a, b) => a + b);
    final place = (left, widths[index]);
    if (place != _revealed) {
      _revealed = place;
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(left, widths[index]));
    }
    return Semantics(
      container: true,
      label: label,
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Container(
          height: _height,
          decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(_height / 2)),
          padding: const EdgeInsets.all(_inset),
          child: Stack(
            children: [
              StretchHighlight(
                target: Rect.fromLTWH(left, 0, widths[index], _height - _inset * 2),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(_height / 2)),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, o) in options.indexed)
                    SizedBox(
                      width: widths[i],
                      height: _height - _inset * 2,
                      child: Pressable(
                        onTap: () => onChanged(o.value),
                        selected: i == index,
                        label: o.count == null ? o.label : '${o.label}, ${o.count}',
                        radius: _height / 2,
                        builder: (context, states) {
                          final color = i == index ? c.onAccent : (states.hovered ? c.ink : c.ink2);
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (o.icon case final icon?) Icon(icon, size: 16, color: color),
                              if (o.icon != null && o.label.isNotEmpty) const SizedBox(width: 7),
                              if (o.label.isNotEmpty)
                                AnimatedDefaultTextStyle(
                                  duration: context.motion(200),
                                  style: style.copyWith(color: color),
                                  child: Text(o.label, maxLines: 1, softWrap: false),
                                ),
                              if (o.count case final count?)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(
                                    '$count',
                                    style: countStyle.copyWith(color: color.withValues(alpha: 0.72)),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Zero to five stars. Press a star to rate, the same one again to clear, or
/// slide across them.
class Stars extends StatefulWidget {
  const Stars({required this.value, this.onChanged, this.size = 26, super.key});
  final int value;
  final ValueChanged<int>? onChanged;
  final double size;

  @override
  State<Stars> createState() => _StarsState();
}

class _StarsState extends State<Stars> with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 520), value: 1);
  int? _preview;

  double get _step => widget.size + 11;

  int _at(double x) => (x / _step).floor().clamp(0, 4) + 1;

  void _choose(int stars) {
    setState(() => _preview = null);
    if (!context.reducedMotion) _pop.forward(from: 0);
    widget.onChanged!(stars);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final interactive = widget.onChanged != null;
    final shown = _preview ?? widget.value;
    final row = AnimatedBuilder(
      animation: _pop,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            SizedBox(
              width: interactive ? _step : widget.size + 2,
              height: interactive ? 44 : widget.size,
              child: Transform.scale(
                // Each star answers a moment after the one before it.
                scale: i < shown ? 1 + 0.35 * math.sin(math.pi * ((_pop.value * 1.9 - i * 0.16).clamp(0, 1))) : 1,
                child: Center(
                  child: CustomPaint(
                    painter: _StarPainter(filled: i < shown, color: i < shown ? c.star : c.lineStrong),
                    size: Size.square(widget.size),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final words = widget.value == 0 ? 'Not rated' : '${widget.value} of 5 stars';
    if (!interactive) {
      return Semantics(
        label: words,
        child: ExcludeSemantics(child: row),
      );
    }
    return Semantics(
      slider: true,
      label: 'Your rating',
      value: words,
      increasedValue: '${math.min(5, widget.value + 1)} of 5 stars',
      decreasedValue: '${math.max(0, widget.value - 1)} of 5 stars',
      onIncrease: () => _choose(math.min(5, widget.value + 1)),
      onDecrease: () => _choose(math.max(0, widget.value - 1)),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onHover: (e) => setState(() => _preview = _at(e.localPosition.dx)),
        onExit: (_) => setState(() => _preview = null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final stars = _at(d.localPosition.dx);
            _choose(stars == widget.value ? 0 : stars);
          },
          onHorizontalDragUpdate: (d) =>
              setState(() => _preview = d.localPosition.dx < 2 ? 0 : _at(d.localPosition.dx)),
          onHorizontalDragEnd: (_) => _choose(_preview ?? widget.value),
          child: ExcludeSemantics(child: row),
        ),
      ),
    );
  }
}

class _StarPainter extends CustomPainter {
  const _StarPainter({required this.filled, required this.color});
  final bool filled;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final center = size.center(Offset.zero), outer = side * 0.47, inner = outer * 0.46;
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final angle = -math.pi / 2 + i * math.pi / 5;
      final p = center + Offset(math.cos(angle), math.sin(angle)) * (i.isEven ? outer : inner);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    path.close();
    // The rounded stroke softens the points.
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.09
      ..strokeJoin = StrokeJoin.round;
    if (filled) canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(_StarPainter old) => old.filled != filled || old.color != color;
}

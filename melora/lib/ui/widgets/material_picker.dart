import 'dart:async';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings.dart';
import '../theme/liquid_glass.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import 'controls.dart';

/// The five materials, each shown as a small scene made of the real thing. The
/// pane in it drifts over a turning record, so the difference can be seen.
class MaterialPicker extends StatefulWidget {
  const MaterialPicker({required this.value, required this.accent, required this.onChanged, super.key});
  final SurfaceMaterial value;
  final AccentChoice accent;
  final ValueChanged<SurfaceMaterial> onChanged;

  @override
  State<MaterialPicker> createState() => _MaterialPickerState();
}

class _MaterialPickerState extends State<MaterialPicker> {
  @override
  void initState() {
    super.initState();
    unawaited(
      Shaders.load().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            const gap = 12.0;
            final columns = box.maxWidth >= 640 ? 5 : (box.maxWidth >= 420 ? 3 : 2);
            final width = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 14,
              children: [
                for (final material in SurfaceMaterial.values)
                  SizedBox(
                    width: width,
                    child: _Choice(
                      material: material,
                      accent: widget.accent,
                      selected: widget.value == material,
                      onTap: () => widget.onChanged(material),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: context.motion(220),
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
          child: Text(
            widget.value.about,
            key: ValueKey(widget.value),
            style: MeloraText.body.copyWith(fontSize: 14, color: c.ink3),
          ),
        ),
      ],
    );
  }
}

class _Choice extends StatefulWidget {
  const _Choice({required this.material, required this.accent, required this.selected, required this.onTap});
  final SurfaceMaterial material;
  final AccentChoice accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> with SingleTickerProviderStateMixin {
  late final _drift = AnimationController.unbounded(vsync: this, value: widget.material.index * 0.23);
  bool _hovered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stir();
  }

  @override
  void didUpdateWidget(_Choice old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) _stir();
  }

  /// One slow swing of the pane, then rest.
  void _stir() {
    if (context.reducedMotion) return;
    unawaited(
      _drift.animateTo(_drift.value + 1, duration: const Duration(milliseconds: 5200), curve: Curves.easeInOutSine),
    );
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final brightness = Theme.of(context).brightness;
    return Pressable(
      onTap: widget.onTap,
      selected: widget.selected,
      label: '${widget.material.label}. ${widget.material.about}',
      radius: 18,
      give: 0.97,
      builder: (context, states) {
        if (states.hovered != _hovered) {
          _hovered = states.hovered;
          if (_hovered) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _stir() : null);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: context.motion(200),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: widget.selected ? c.accent : (states.hovered ? c.lineStrong : c.line),
                  width: 2,
                  strokeAlign: BorderSide.strokeAlignInside,
                ),
              ),
              child: AspectRatio(
                aspectRatio: 1.36,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: Theme(
                    data: meloraTheme(brightness, widget.accent, widget.material),
                    child: _Scene(drift: _drift),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Flexible(
                  child: Text(
                    widget.material.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.label.copyWith(color: widget.selected ? c.ink : c.ink2),
                  ),
                ),
                if (widget.selected) ...[const SizedBox(width: 6), Icon(LucideIcons.check, size: 15, color: c.accent)],
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Scene extends StatelessWidget {
  const _Scene({required this.drift});
  final Animation<double> drift;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accent = Theme.of(context).colorScheme.primary;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          final width = size.width * 0.6, height = size.height * 0.42;
          return AnimatedBuilder(
            animation: drift,
            builder: (context, _) {
              final swing = math.sin(drift.value * math.pi * 2);
              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _ScenePainter(
                        turn: drift.value,
                        canvas: c.canvas,
                        accent: accent,
                        dark: dark,
                        // How much of the scene each material lets through.
                        clear: switch (context.material) {
                          SurfaceMaterial.solid => 0,
                          SurfaceMaterial.mica => 0.24,
                          SurfaceMaterial.acrylic => 0.72,
                          _ => 1,
                        },
                      ),
                    ),
                  ),
                  Positioned(
                    left: size.width * 0.2 + swing * size.width * 0.13,
                    top: size.height * 0.29 - swing * size.height * 0.05,
                    width: width,
                    height: height,
                    child: Pane(
                      kind: PaneKind.chrome,
                      radius: 14,
                      child: Padding(
                        padding: EdgeInsets.all(height * 0.24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _line(width * 0.5, c.ink.withValues(alpha: 0.85)),
                            _line(width * 0.32, c.ink.withValues(alpha: 0.4)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  static Widget _line(double width, Color color) => Container(
    width: width,
    height: 5,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
  );
}

/// A record on a coloured table.
class _ScenePainter extends CustomPainter {
  const _ScenePainter({
    required this.turn,
    required this.canvas,
    required this.accent,
    required this.dark,
    required this.clear,
  });
  final double turn, clear;
  final Color canvas, accent;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = this.canvas);
    if (clear == 0) return;
    const warm = Color(0xffff6fb8), cool = Color(0xff72d9d2);
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: clear));
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(accent, this.canvas, dark ? 0.35 : 0.2)!,
            Color.lerp(warm, this.canvas, dark ? 0.3 : 0.25)!,
          ],
        ).createShader(Offset.zero & size),
    );
    final center = Offset(size.width * 0.66, size.height * 0.42);
    final radius = size.height * 0.4;
    canvas
      ..drawCircle(center, radius, Paint()..color = const Color(0xff14121a))
      ..drawCircle(
        center,
        radius * 0.7,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.05
          ..color = Colors.white.withValues(alpha: 0.16),
      )
      ..drawCircle(center, radius * 0.36, Paint()..color = cool)
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(turn * math.pi * 2)
      ..drawRect(
        Rect.fromLTWH(-radius * 0.05, -radius * 0.34, radius * 0.1, radius * 0.24),
        Paint()..color = Colors.white.withValues(alpha: 0.8),
      )
      ..restore()
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * 0.09, size.height * 0.5, size.width * 0.3, size.width * 0.3),
          const Radius.circular(4),
        ),
        Paint()..color = warm,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.turn != turn || old.canvas != canvas || old.accent != accent || old.clear != clear;
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The programs that draw the see-through materials, loaded once.
abstract final class Shaders {
  static ui.FragmentProgram? _glass, _field;
  static Future<void>? _loading;

  /// Where shaders can't filter what is behind them this stays false, and panes
  /// fall back to frosted glass.
  static bool get hasLiquidGlass => _glass != null;

  /// The pools of colour behind the glass. Null until loaded.
  static ui.FragmentShader? field() => _field?.fragmentShader();

  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      _field = await ui.FragmentProgram.fromAsset('shaders/field.frag');
      if (ui.ImageFilter.isShaderFilterSupported) {
        _glass = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
      }
    } on Exception catch (error) {
      debugPrint('Shaders are not available: $error');
    }
  }
}

/// Where the light falls from. On desktop it follows the pointer.
class GlassLight extends InheritedNotifier<ValueNotifier<Offset?>> {
  const GlassLight({required ValueNotifier<Offset?> pointer, required super.child, super.key})
    : super(notifier: pointer);

  static ValueNotifier<Offset?>? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<GlassLight>()?.notifier;
}

/// Bends what is behind [child] like a pane of thick glass.
class LiquidGlass extends SingleChildRenderObjectWidget {
  const LiquidGlass({
    required this.radius,
    required this.tint,
    this.rim = 18,
    this.bend = 26,
    this.blur = 5,
    this.gloss = 0.55,
    this.vivid = 1.25,
    super.child,
    super.key,
  });

  final double radius;

  /// Colour of the glass. Its opacity says how much of it there is.
  final Color tint;

  /// Width of the curved edge, how far it displaces, and the softness of the
  /// middle, all in logical pixels.
  final double rim, bend, blur;
  final double gloss, vivid;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLiquidGlass().._update(this, MediaQuery.devicePixelRatioOf(context), GlassLight.of(context));

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _RenderLiquidGlass)._update(
        this,
        MediaQuery.devicePixelRatioOf(context),
        GlassLight.of(context),
      );
}

class _RenderLiquidGlass extends RenderProxyBox {
  late LiquidGlass _glass;
  double _pixels = 1;
  ValueNotifier<Offset?>? _pointer;
  ui.FragmentShader? _shader;

  void _update(LiquidGlass glass, double pixels, ValueNotifier<Offset?>? pointer) {
    _glass = glass;
    _pixels = pixels;
    if (pointer != _pointer) {
      _pointer?.removeListener(markNeedsPaint);
      _pointer = pointer;
      if (attached) pointer?.addListener(markNeedsPaint);
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _pointer?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _pointer?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final program = Shaders._glass;
    if (program == null || size.isEmpty) {
      super.paint(context, offset);
      return;
    }
    // The shader works in pixels of the whole window, so it has to know where
    // in the window this pane is.
    final origin = localToGlobal(Offset.zero);
    final radius = math.min(_glass.radius, size.shortestSide / 2);
    final center = origin + size.center(Offset.zero);
    final pointer = _pointer?.value;
    final toLight = pointer == null ? const Offset(-0.5, -0.87) : pointer - center;
    final distance = math.max(toLight.distance, 1e-3);
    // Near the pane the light swings round; far away it stays where it was.
    final pull = pointer == null ? 1.0 : (1 - (distance / 900)).clamp(0.0, 1.0);
    final light = Offset.lerp(const Offset(-0.5, -0.87), toLight / distance, pull)!;
    final length = math.max(light.distance, 1e-3);

    final shader = _shader ??= program.fragmentShader();
    final values = [
      origin.dx * _pixels,
      origin.dy * _pixels,
      size.width * _pixels,
      size.height * _pixels,
      radius * _pixels,
      math.min(_glass.rim, size.shortestSide / 2) * _pixels,
      _glass.bend * _pixels,
      _glass.blur * _pixels,
      _glass.tint.r,
      _glass.tint.g,
      _glass.tint.b,
      _glass.tint.a,
      light.dx / length,
      light.dy / length,
      _glass.gloss,
      _glass.vivid,
    ];
    for (final (i, value) in values.indexed) {
      // The first two belong to the engine.
      shader.setFloat(i + 2, value);
    }
    final shape = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    layer = context.pushClipRRect(needsCompositing, offset, Offset.zero & size, shape, (context, offset) {
      context.pushLayer(
        BackdropFilterLayer(filter: ui.ImageFilter.shader(shader, filterQuality: FilterQuality.low)),
        super.paint,
        offset,
      );
    }, oldLayer: layer as ClipRRectLayer?);
  }
}

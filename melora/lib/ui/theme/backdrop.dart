import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../data/settings.dart';
import 'ambience.dart';
import 'liquid_glass.dart';
import 'theme.dart';

/// What everything else lies on. It is made of the theme's material, and it
/// takes on the look of the song, album or set that is open.
///
/// For see-through materials it is a field of soft colour, or the system's own
/// backdrop shining through the window. All of it moves for a while when
/// something happens, and then comes to rest.
class Backdrop extends StatefulWidget {
  const Backdrop({
    required this.ambience,
    required this.darkroom,
    required this.choice,
    required this.systemBackdrop,
    required this.child,
    super.key,
  });

  final Ambience ambience;
  final Darkroom darkroom;
  final DetailBackground choice;

  /// The window itself is see-through, with Mica or Acrylic behind it.
  final bool systemBackdrop;
  final Widget child;

  @override
  State<Backdrop> createState() => _BackdropState();
}

/// One state of the background: at rest, in a colour, or with a picture.
@immutable
class _Look {
  const _Look({this.color, this.photo, this.scene = false});

  /// The theme's accent when null.
  final Color? color;
  final ui.Image? photo;

  /// A page has the room to itself.
  final bool scene;

  @override
  bool operator ==(Object other) =>
      other is _Look && other.color == color && other.photo == photo && other.scene == scene;
  @override
  int get hashCode => Object.hash(color, photo, scene);
}

class _BackdropState extends State<Backdrop> with TickerProviderStateMixin {
  /// Goes on for as long as something happens, then slows down. A screen left
  /// alone doesn't keep the graphics chip busy.
  late final _drift = AnimationController.unbounded(vsync: this);
  late final _blend = AnimationController(vsync: this, duration: _pace, value: 1)..addStatusListener(_arrived);
  final _pointer = ValueNotifier<Offset?>(null);
  ui.FragmentShader? _field;
  _Look _from = const _Look(), _to = const _Look();
  _Look? _next;
  Scene? _following;

  static const _pace = Duration(milliseconds: 1100);

  @override
  void initState() {
    super.initState();
    widget.ambience.addListener(_follow);
    unawaited(
      Shaders.load().then((_) {
        if (mounted) setState(() => _field = Shaders.field());
      }),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(Backdrop old) {
    super.didUpdateWidget(old);
    if (widget.choice == old.choice && widget.systemBackdrop == old.systemBackdrop) return;
    _following = null;
    _follow();
  }

  @override
  void dispose() {
    widget.ambience.removeListener(_follow);
    _drift.dispose();
    _blend.dispose();
    _pointer.dispose();
    _field?.dispose();
    super.dispose();
  }

  void _follow() {
    final asked = widget.ambience.value;
    final plain =
        asked == null ||
        widget.choice == DetailBackground.plain ||
        (asked.quiet && (context.material == SurfaceMaterial.solid || widget.systemBackdrop));
    final scene = plain ? null : asked;
    if (scene == null) {
      _following = null;
      _turnTo(const _Look());
    } else if (scene != _following) {
      _following = scene;
      final wantsPhoto = widget.choice == DetailBackground.cover && scene.covers.isNotEmpty;
      final photo = wantsPhoto ? widget.darkroom.ready(scene.covers) : null;
      _turnTo(_Look(color: scene.color, photo: photo, scene: true));
      if (wantsPhoto && photo == null) unawaited(_addPhoto(scene));
    }
    _stir();
  }

  Future<void> _addPhoto(Scene scene) async {
    final photo = await widget.darkroom.develop(scene.covers);
    if (mounted && photo != null && _following == scene) {
      _turnTo(_Look(color: scene.color, photo: photo, scene: true));
    }
  }

  void _turnTo(_Look look) {
    if (look == (_next ?? _to)) return;
    if (_blend.isAnimating) {
      // Finish what is under way, but hurry.
      _next = look;
      unawaited(_blend.animateTo(1, duration: const Duration(milliseconds: 260)));
      return;
    }
    _next = null;
    setState(() {
      _from = _to;
      _to = look;
    });
    context.reducedMotion ? _blend.value = 1 : unawaited(_blend.forward(from: 0));
  }

  void _arrived(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    final next = _next;
    if (next == null) return;
    _next = null;
    _blend.stop();
    _turnTo(next);
  }

  void _stir() {
    final still = context.material == SurfaceMaterial.solid || widget.systemBackdrop;
    if (context.reducedMotion || (still && _following == null)) {
      _drift.stop();
      return;
    }
    unawaited(_drift.animateTo(_drift.value + 1, duration: const Duration(seconds: 16), curve: Curves.easeOutSine));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final material = context.material;
    final system = widget.systemBackdrop;
    // How strong the pools of colour are and how much of the window they cover,
    // at rest and with something on show.
    final (rest, shown, sheer) = switch (material) {
      SurfaceMaterial.solid => (0.0, 0.62, 1.0),
      SurfaceMaterial.mica => (system ? 0.12 : 0.34, 0.8, system ? 0.3 : 1.0),
      SurfaceMaterial.acrylic => (system ? 0.12 : 0.6, 0.9, system ? 0.48 : 1.0),
      _ => (1.0, 1.0, 1.0),
    };
    return MouseRegion(
      opaque: false,
      onHover: material == SurfaceMaterial.liquidGlass ? (e) => _pointer.value = e.position : null,
      onExit: (_) => _pointer.value = null,
      child: Listener(
        onPointerDown: (_) => _stir(),
        child: GlassLight(
          pointer: _pointer,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: context.motion(500),
                child: RepaintBoundary(
                  key: ValueKey((material, system)),
                  child: CustomPaint(
                    painter: _FieldPainter(
                      shader: _field,
                      drift: _drift,
                      blend: _blend,
                      from: _from,
                      to: _to,
                      accent: Theme.of(context).colorScheme.primary,
                      canvas: c.canvas,
                      rest: rest,
                      shown: shown,
                      sheer: sheer,
                      grain: material == SurfaceMaterial.acrylic ? 0.045 : 0,
                      dark: Theme.of(context).brightness == Brightness.dark,
                    ),
                    size: Size.infinite,
                  ),
                ),
              ),
              widget.child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws the background with shaders/field.frag.
class _FieldPainter extends CustomPainter {
  _FieldPainter({
    required this.shader,
    required this.drift,
    required this.blend,
    required this.from,
    required this.to,
    required this.accent,
    required this.canvas,
    required this.rest,
    required this.shown,
    required this.sheer,
    required this.grain,
    required this.dark,
  }) : super(repaint: Listenable.merge([drift, blend]));

  /// Null until it is loaded.
  final ui.FragmentShader? shader;
  final Animation<double> drift, blend;
  final _Look from, to;
  final Color accent, canvas;
  final double rest, shown, sheer, grain;
  final bool dark;

  // Where each pool rests, how far it wanders, its size, its share of colour,
  // and how far its hue is turned.
  static const _pools = [
    (0.12, 0.04, 0.16, 0.92, 0.55, 0.0),
    (0.92, 0.2, 0.13, 0.78, 0.42, 34.0),
    (0.68, 0.98, 0.18, 0.96, 0.46, -30.0),
    (0.18, 0.86, 0.12, 0.66, 0.3, 66.0),
  ];

  /// Stands in where there is no picture. A shader needs something to look at.
  static final ui.Image _nothing = () {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    return recorder.endRecording().toImageSync(1, 1);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final shader = this.shader;
    final fade = Curves.easeInOut.transform(blend.value.clamp(0, 1));
    double between(double Function(_Look look) of) => ui.lerpDouble(of(from), of(to), fade)!;
    final depth = between((look) => look.scene ? shown : rest);
    final cover = between((look) => look.scene ? math.max(sheer, look.photo == null ? 0.72 : 0.84) : sheer);
    if (shader == null || depth < 0.002) {
      canvas.drawRect(Offset.zero & size, Paint()..color = this.canvas.withValues(alpha: cover));
      return;
    }

    var at = 0;
    void send(double a, double b, double c, double d) {
      for (final value in [a, b, c, d]) {
        shader.setFloat(at++, value);
      }
    }

    final main = Color.lerp(from.color ?? accent, to.color ?? accent, fade)!;
    final span = math.max(size.width, size.height);
    send(this.canvas.r, this.canvas.g, this.canvas.b, grain);
    for (final (i, (x, y, reach, extent, strength, _)) in _pools.indexed) {
      final t = drift.value * 1.9 + i * 1.7;
      send(
        size.width * (x + reach * math.sin(t)),
        size.height * (y + reach * math.cos(t * 0.83)),
        span * extent * 0.62,
        strength * depth * (dark ? 0.95 : 0.9),
      );
    }
    for (final (i, pool) in _pools.indexed) {
      // A page's own colour stays itself. The accent alone would be dull.
      final hsl = HSLColor.fromColor(i == 1 ? Color.lerp(main, accent, 0.35)! : main);
      final ink = hsl
          .withHue((hsl.hue + pool.$6) % 360)
          .withSaturation((hsl.saturation * 0.9).clamp(0, 0.85))
          .withLightness(dark ? 0.36 : 0.76)
          .toColor();
      send(ink.r, ink.g, ink.b, 1);
    }
    send(from.photo == null ? 0 : 1, to.photo == null ? 0 : 1, fade, drift.value * 0.9);
    send(size.width, size.height, cover, dark ? 1 : 0);
    shader
      ..setImageSampler(0, from.photo ?? _nothing, filterQuality: FilterQuality.low)
      ..setImageSampler(1, to.photo ?? _nothing, filterQuality: FilterQuality.low);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_FieldPainter old) =>
      old.shader != shader ||
      old.from != from ||
      old.to != to ||
      old.canvas != canvas ||
      old.rest != rest ||
      old.shown != shown ||
      old.sheer != sheer ||
      old.grain != grain ||
      old.accent != accent ||
      old.dark != dark;
}

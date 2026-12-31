import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../catalog/cover_art.dart';
import '../../data/cover_loader.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../shell/shell_controller.dart' show Mood;
import '../theme/ambience.dart';
import '../theme/theme.dart';
import 'disc.dart';
import 'sleeve_art.dart';

/// Record sleeves have nearly square corners.
double sleeveRadius(double side) => math.min(9, side * 0.045);

/// The picture of an item: its cover, or a drawn sleeve when there is none. The
/// sleeve shows at once and the cover fades in over it. Artists are round.
///
/// It takes up a square. Posters are narrower and stand in the middle of it,
/// unless [full] makes the space as tall as they are.
class Cover extends StatelessWidget {
  const Cover(this.entity, {this.heroTag, this.shadow = false, this.full = false, super.key});
  final MusicEntity entity;

  /// Lets the cover travel to the item's page.
  final Object? heroTag;
  final bool shadow, full;

  /// Width by height.
  static double ratioOf(ItemType type) => type.isMusic ? 1 : 2 / 3;

  @override
  Widget build(BuildContext context) {
    final ratio = ratioOf(entity.type);
    Widget art = AspectRatio(
      aspectRatio: ratio,
      child: _Art(entity, shadow: shadow),
    );
    if (ratio != 1 && !full) art = AspectRatio(aspectRatio: 1, child: Center(child: art));
    if (heroTag == null) return art;
    return Hero(
      tag: heroTag!,
      createRectTween: (begin, end) => MaterialRectCenterArcTween(begin: begin, end: end),
      child: art,
    );
  }
}

class _Art extends StatelessWidget {
  const _Art(this.entity, {required this.shadow});
  final MusicEntity entity;
  final bool shadow;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = box.biggest.shortestSide;
      final c = context.colors;
      final pixels = side * MediaQuery.devicePixelRatioOf(context);
      final urls = coverUrls(entity, size: pixels > 330 ? 500 : 250);
      final radius = BorderRadius.circular(entity.type == ItemType.artist ? side / 2 : sleeveRadius(side));
      final sleeve = CustomPaint(
        painter: SleevePainter.of(entity, pixels: pixels),
        size: Size.infinite,
      );
      return ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: shadow
                ? [
                    BoxShadow(
                      color: c.shadow,
                      blurRadius: side * 0.16,
                      offset: Offset(0, side * 0.07),
                      spreadRadius: -side * 0.04,
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (urls.isEmpty)
                  sleeve
                else
                  Image(
                    image: CoverImage(context.app.covers, urls),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => sleeve,
                    frameBuilder: (context, child, frame, immediate) =>
                        _Developing(ready: frame != null, atOnce: immediate, before: sleeve, child: child),
                  ),
                // A hairline keeps dark covers from melting into the page.
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: c.ink.withValues(alpha: 0.09)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Fades a cover in over the sleeve. Once it is all there the sleeve is taken
/// away, since nobody can see it any more.
class _Developing extends StatefulWidget {
  const _Developing({required this.ready, required this.atOnce, required this.before, required this.child});
  final bool ready, atOnce;
  final Widget before, child;

  @override
  State<_Developing> createState() => _DevelopingState();
}

class _DevelopingState extends State<_Developing> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: widget.ready && widget.atOnce ? 1 : 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(_Developing old) {
    super.didUpdateWidget(old);
    _start();
  }

  void _start() {
    if (!widget.ready || _fade.value == 1) return;
    context.reducedMotion || widget.atOnce ? _fade.value = 1 : _fade.forward();
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _fade,
    builder: (context, child) => switch (_fade.value) {
      0 => widget.before,
      // Pictures with see-through parts get something plain behind them.
      1 => ColoredBox(color: context.colors.popup, child: child),
      final value => Stack(
        fit: StackFit.expand,
        children: [
          widget.before,
          Opacity(opacity: Curves.easeOut.transform(value), child: child),
        ],
      ),
    },
    child: widget.child,
  );
}

/// A cover with its record behind it. [open] from 0 to 1 slides the record out
/// to the right, turning as it goes.
class SleeveWithDisc extends StatelessWidget {
  const SleeveWithDisc({
    required this.entity,
    required this.open,
    this.turn = kAlwaysDismissedAnimation,
    this.reach = 0.42,
    this.heroTag,
    this.tint,
    this.shadow = false,
    super.key,
  });

  final MusicEntity entity;
  final Animation<double> open;

  /// Extra turning of the record, in radians.
  final Animation<double> turn;

  /// How much of the record shows when fully open, as a share of its width.
  final double reach;
  final Object? heroTag;

  /// Colour of the record's label. The sleeve's own ink by default.
  final Color? tint;
  final bool shadow;

  static bool hasDisc(ItemType type) => type.isMusic && type != ItemType.artist;

  @override
  Widget build(BuildContext context) {
    if (!hasDisc(entity.type)) return Cover(entity, heroTag: heroTag, shadow: shadow, full: true);
    final (a, b) = sleeveInks(entity.mbid);
    final label = tint ?? a;
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, box) {
          final side = box.maxWidth;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedBuilder(
                animation: open,
                builder: (context, disc) => Positioned(
                  left: side * 0.03 + side * reach * open.value,
                  top: side * 0.03,
                  width: side * 0.94,
                  height: side * 0.94,
                  // Out of sight behind the sleeve, so there is nothing to paint.
                  child: Visibility(visible: open.value > 0.001, child: disc!),
                ),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: DiscPainter(angle: _Sum(open, turn), label: label, ink: tint == null ? b : inkOn(label)),
                  ),
                ),
              ),
              Positioned.fill(
                child: Cover(entity, heroTag: heroTag, shadow: shadow),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Rolling out of the sleeve turns the record by the distance it moves.
class _Sum extends CompoundAnimation<double> {
  _Sum(Animation<double> open, Animation<double> turn) : super(first: open, next: turn);

  @override
  double get value => first.value * 1.7 + next.value;
}

/// Whether an item's page has the background to itself, or the item is one of
/// several on a page.
enum CoverMood { full, quiet }

/// Gives [builder] the main colour of an item's cover, easing over to it once it
/// is known. Until then it is the ink of the drawn sleeve.
class CoverTint extends StatefulWidget {
  const CoverTint({required this.entity, required this.builder, this.mood, super.key});
  final MusicEntity entity;

  /// Also sets the background of the whole app.
  final CoverMood? mood;
  final Widget Function(BuildContext context, Color tint) builder;

  @override
  State<CoverTint> createState() => _CoverTintState();
}

class _CoverTintState extends State<CoverTint> {
  Color? _found;
  String? _for;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _look();
  }

  @override
  void didUpdateWidget(CoverTint old) {
    super.didUpdateWidget(old);
    _look();
  }

  Future<void> _look() async {
    final urls = coverUrls(widget.entity);
    final id = '${widget.entity.key} ${urls.firstOrNull}';
    if (id == _for) return;
    _for = id;
    _found = null;
    final tint = await context.app.covers.tint(urls);
    if (mounted && _for == id && tint != null) setState(() => _found = tint);
  }

  @override
  Widget build(BuildContext context) {
    final color = _found ?? sleeveInks(widget.entity.mbid).$1;
    final tinted = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: context.motion(600),
      curve: Curves.easeOut,
      builder: (context, color, _) => widget.builder(context, color!),
    );
    if (widget.mood == null) return tinted;
    final urls = coverUrls(widget.entity);
    return Mood(
      scene: Scene(color, covers: [if (urls.isNotEmpty) urls], quiet: widget.mood == CoverMood.quiet),
      child: tinted,
    );
  }
}

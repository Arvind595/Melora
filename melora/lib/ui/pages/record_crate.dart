import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/cover.dart';

/// A row of records to flick through. The one in front faces you with its disc
/// halfway out, turning until friction stops it. Swipe, drag, use the arrow
/// keys, or press a record at the side to bring it forward.
class RecordCrate extends StatefulWidget {
  const RecordCrate({required this.items, super.key});
  final List<LibraryItem> items;

  @override
  State<RecordCrate> createState() => _RecordCrateState();
}

class _RecordCrateState extends State<RecordCrate> with TickerProviderStateMixin {
  /// Which record is in front. Between two while moving.
  late final _position = AnimationController.unbounded(vsync: this)..addListener(_moved);
  late final _turn = AnimationController.unbounded(vsync: this);
  late final _arrive = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  int _front = 0;
  double _step = 1;
  bool _focused = false;

  /// With enough records the row goes round without an end.
  bool _endless = false;

  static final _spring = SpringDescription.withDampingRatio(mass: 1, stiffness: 170, ratio: 0.92);

  int get _count => widget.items.length;
  int get _last => _count - 1;

  /// The record at a place in the row, which may lie several rounds along.
  LibraryItem _at(int place) => widget.items[place % _count];

  bool _reachable(int place) => _endless || (place >= 0 && place <= _last);
  int _within(int place) => _endless ? place : place.clamp(0, _last);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_arrive.value > 0) return;
    if (context.reducedMotion) {
      _arrive.value = 1;
    } else {
      _arrive.forward();
      _spin();
    }
  }

  @override
  void didUpdateWidget(RecordCrate old) {
    super.didUpdateWidget(old);
    if (_reachable(_front)) return;
    _front = _within(_front);
    _position.value = _front.toDouble();
  }

  @override
  void dispose() {
    _position.dispose();
    _turn.dispose();
    _arrive.dispose();
    super.dispose();
  }

  void _moved() {
    final front = _within(_position.value.round());
    if (front == _front) return;
    context.app.tick();
    setState(() => _front = front);
  }

  /// A push of the record that friction brings to rest after a few seconds.
  void _spin() {
    if (context.reducedMotion) return;
    _turn.animateWith(FrictionSimulation(0.42, _turn.value, 5.2));
  }

  void _goTo(int index, [double velocity = 0]) {
    final target = _within(index).toDouble();
    if (context.reducedMotion) {
      _position.value = target;
      return;
    }
    _position.animateWith(SpringSimulation(_spring, _position.value, target, velocity, snapToEnd: true)).then((_) {
      if (mounted) _spin();
    });
  }

  void _drag(DragUpdateDetails details) {
    var next = _position.value - details.primaryDelta! / _step;
    // Past the ends it gives, but less and less.
    if (!_endless && (next < 0 || next > _last)) next = _position.value - details.primaryDelta! / _step * 0.3;
    _position.value = next;
  }

  void _release(DragEndDetails details) {
    final velocity = -(details.primaryVelocity ?? 0) / _step;
    _goTo((_position.value + velocity * 0.16).round(), velocity);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _goTo(_front - 1);
      case LogicalKeyboardKey.arrowRight:
        _goTo(_front + 1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.space:
        _open();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _open() {
    final entity = _at(_front).entity;
    context.shell.openEntity(entity, heroTag: 'crate/${entity.key}');
  }

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(compact ? 232.0 : 296.0, box.maxWidth * 0.6);
        _step = side * 0.5;
        _endless = _count >= _around(side, box.maxWidth) * 2 + 1;
        final item = _at(_within(_front));
        String? nameAt(int place) => _reachable(place) ? _at(place).entity.fullName : null;
        return CoverTint(
          entity: item.entity,
          mood: CoverMood.quiet,
          builder: (context, _) => Column(
            children: [
              Semantics(
                container: true,
                label: 'Recently added',
                value: '${item.entity.fullName}, ${_within(_front) % _count + 1} of $_count',
                hint: 'Opens the item',
                increasedValue: nameAt(_front + 1),
                decreasedValue: nameAt(_front - 1),
                onIncrease: _reachable(_front + 1) ? () => _goTo(_front + 1) : null,
                onDecrease: _reachable(_front - 1) ? () => _goTo(_front - 1) : null,
                onTap: _open,
                child: ExcludeSemantics(
                  child: Focus(
                    onKeyEvent: _onKey,
                    onFocusChange: (on) => setState(
                      () => _focused = on && FocusManager.instance.highlightMode == FocusHighlightMode.traditional,
                    ),
                    child: Listener(
                      onPointerSignal: (event) {
                        // Sideways on a touchpad or a tilting wheel. Up and down
                        // stays with the page.
                        if (event is PointerScrollEvent && event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()) {
                          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
                            _goTo(_front + event.scrollDelta.dx.sign.toInt());
                          });
                        }
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: (_) => _position.stop(),
                        onHorizontalDragUpdate: _drag,
                        onHorizontalDragEnd: _release,
                        child: SizedBox(
                          height: side + 56,
                          width: double.infinity,
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              AnimatedBuilder(
                                animation: Listenable.merge([_position, _arrive]),
                                builder: (context, _) => _records(side, box.maxWidth),
                              ),
                              if (!compact) ...[
                                Positioned(
                                  left: 14,
                                  child: _arrow(
                                    LucideIcons.chevronLeft,
                                    'Previous',
                                    _reachable(_front - 1) ? -1 : null,
                                  ),
                                ),
                                Positioned(
                                  right: 14,
                                  child: _arrow(LucideIcons.chevronRight, 'Next', _reachable(_front + 1) ? 1 : null),
                                ),
                              ],
                              if (_focused)
                                Positioned(
                                  bottom: 0,
                                  child: Container(
                                    width: side * 0.4,
                                    height: 3,
                                    decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(2)),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _Caption(item: item, onOpen: _open),
            ],
          ),
        );
      },
    );
  }

  Widget _arrow(IconData icon, String tooltip, int? step) => AnimatedOpacity(
    opacity: step == null ? 0 : 1,
    duration: context.motion(160),
    child: MeloraIconButton(
      icon,
      tooltip: tooltip,
      filled: true,
      size: 44,
      onPressed: step == null ? null : () => _goTo(_front + step),
    ),
  );

  /// How many records fit on either side of the one in front.
  static int _around(double side, double width) => (width / 2 / (side * 0.3)).ceil();

  Widget _records(double side, double width) {
    final at = _position.value;
    final around = _around(side, width);
    // The furthest first, so the one in front ends up on top.
    final order = [
      for (var i = at.round() - around; i <= at.round() + around; i++)
        if (_reachable(i)) i,
    ]..sort((a, b) => (b - at).abs().compareTo((a - at).abs()));
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [for (final i in order) _record(i, i - at, side, around)],
    );
  }

  Widget _record(int index, double offset, double side, int around) {
    // Records fan out from the middle as the page opens.
    final arrived = MeloraCurves.enter.transform(_arrive.value);
    final near = offset.clamp(-1.0, 1.0);
    final x = (near * side * 0.7 + (offset - near) * side * 0.3) * arrived;
    final front = 1 - (offset.abs() * 1.7).clamp(0.0, 1.0);
    final fade = (1 - (offset.abs() - around + 1.5).clamp(0.0, 1.0)) * arrived;
    final entity = _at(index).entity;
    // Makes room for the disc, so the pair is centred and not just the sleeve.
    final shift = SleeveWithDisc.hasDisc(entity.type) ? -side * 0.17 * front * arrived : 0.0;
    final transform = Matrix4.identity()
      ..setEntry(3, 2, 0.0011)
      ..translateByDouble(x + shift, 0, near.abs() * side * 0.34, 1)
      ..rotateY(-near * 0.92 * arrived);
    return Transform(
      key: ValueKey(_at(index).key),
      alignment: Alignment.center,
      transform: transform,
      child: Opacity(
        opacity: fade,
        child: GestureDetector(
          onTap: index == _front ? _open : () => _goTo(index),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: SizedBox.square(
              dimension: side,
              child: Center(
                child: AspectRatio(
                  aspectRatio: Cover.ratioOf(entity.type),
                  child: Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      SleeveWithDisc(
                        entity: entity,
                        open: AlwaysStoppedAnimation(front * arrived),
                        turn: index == _front ? _turn : kAlwaysDismissedAnimation,
                        reach: 0.36,
                        heroTag: index == _front ? 'crate/${entity.key}' : null,
                        shadow: true,
                      ),
                      // Records at the side stand in the shade.
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              entity.type == ItemType.artist
                                  ? side / 2
                                  : sleeveRadius(side * Cover.ratioOf(entity.type)),
                            ),
                            color: context.colors.canvas.withValues(alpha: (offset.abs() * 0.26).clamp(0, 0.55)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Title and actions of the record in front. The title widens into place.
class _Caption extends StatelessWidget {
  const _Caption({required this.item, required this.onOpen});
  final LibraryItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = context.isCompact ? 25.0 : 32.0;
    return Column(
      children: [
        AnimatedSwitcher(
          duration: context.motion(300),
          switchInCurve: Curves.easeOut,
          switchOutCurve: const Interval(0.5, 1),
          layoutBuilder: (current, previous) =>
              Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: Column(
            key: ValueKey(item.key),
            children: [
              TweenAnimationBuilder(
                tween: Tween(begin: context.reducedMotion ? 1.0 : 0.0, end: 1.0),
                duration: context.motion(620),
                curve: MeloraCurves.enter,
                builder: (context, t, _) => SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(size) * 1.25,
                  child: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: archivo(size, weight: 740, width: 78 + 36 * t, height: 1.2, spacing: -0.6, color: c.ink),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                describe(item.entity),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MeloraText.body.copyWith(color: c.ink3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 10,
          children: [
            Flexible(child: PlayButton(item.entity)),
            MeloraButton('Details', onPressed: onOpen),
          ],
        ),
      ],
    );
  }
}

/// Opens an item in the user's main player, or shows where a movie or show can
/// be watched. A long press or right click offers the others.
class PlayButton extends StatelessWidget {
  const PlayButton(this.entity, {super.key});
  final MusicEntity entity;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.app.settings,
    builder: (context, _) {
      final prefs = context.app.settings.value.links;
      final players = prefs.enabled(players: true);
      final main = players.where((s) => s.id == prefs.defaultService).firstOrNull ?? players.firstOrNull;
      return GestureDetector(
        onLongPress: () => context.showPlayers(entity),
        onSecondaryTapUp: (d) => context.showPlayers(entity, at: d.globalPosition),
        child: MeloraButton(
          !entity.type.isMusic
              ? 'Where to watch'
              : main == null
              ? 'Choose a player'
              : 'Open in ${main.name}',
          icon: LucideIcons.play,
          kind: ButtonKind.primary,
          onPressed: () => context.openIn(entity),
        ),
      );
    },
  );
}

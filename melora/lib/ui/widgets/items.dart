import 'package:flutter/gestures.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/music.dart';
import '../../players/regions.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import 'controls.dart';
import 'cover.dart';
import 'heart.dart';
import 'menu.dart';
import 'watch.dart';

/// Lets a list or grid be picked from instead of opened.
class ItemSelection {
  const ItemSelection({required this.selected, required this.onToggle});
  final bool selected;
  final VoidCallback onToggle;
}

/// An item in a grid.
class EntityCard extends StatefulWidget {
  const EntityCard(
    this.entity, {
    required this.place,
    this.selection,
    this.onLongPress,
    this.onTap,
    this.menuExtra = const [],
    this.tall = false,
    super.key,
  });

  final MusicEntity entity;

  /// Whether it is in a grid with room for posters.
  final bool tall;

  /// Names the grid it is in. One item can be on a page several times, and each
  /// needs its own hero tag.
  final String place;
  final ItemSelection? selection;
  final VoidCallback? onLongPress;

  /// Comes first when pressed. Returning true means it took care of it.
  final bool Function()? onTap;
  final List<MenuEntry> menuExtra;

  @override
  State<EntityCard> createState() => _EntityCardState();
}

class _EntityCardState extends State<EntityCard> with SingleTickerProviderStateMixin {
  late final _peek = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final _open = CurvedAnimation(parent: _peek, curve: MeloraCurves.enter, reverseCurve: Curves.easeIn);

  @override
  void dispose() {
    _open.dispose();
    _peek.dispose();
    super.dispose();
  }

  void _hover(bool over) {
    if (context.reducedMotion) return;
    over ? _peek.forward() : _peek.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final entity = widget.entity, selection = widget.selection;
    final c = context.colors;
    final tag = '${widget.place}/${entity.key}';
    final round = entity.type == ItemType.artist;
    final touch = context.isCompact;
    void open() {
      if (widget.onTap?.call() ?? false) return;
      selection == null ? context.shell.openEntity(entity, heroTag: tag) : selection.onToggle();
    }

    Widget art(PressStates states) {
      final art = Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedScale(
            scale: selection?.selected ?? false ? 0.9 : 1,
            duration: context.motion(240),
            curve: MeloraCurves.emphasized,
            child: SleeveWithDisc(entity: entity, open: _open, reach: 0.17, heroTag: tag),
          ),
          if (selection != null)
            Positioned(left: 8, top: 8, child: SelectionMark(selection.selected))
          else ...[
            if (entity is ScreenTitle) Positioned(left: 6, top: 6, child: WatchMarks(entity, onImage: true)),
            Positioned(
              right: round ? 2 : 6,
              bottom: round ? 2 : 6,
              child: _CardSave(entity: entity, visible: touch || states.hovered || states.focused),
            ),
          ],
        ],
      );
      if (entity.type.isMusic || widget.tall) return art;
      // Among square covers a poster stands in the middle of a square.
      return AspectRatio(
        aspectRatio: 1,
        child: Center(
          child: AspectRatio(aspectRatio: Cover.ratioOf(entity.type), child: art),
        ),
      );
    }

    return DragItem(
      entity: entity,
      enabled: selection == null,
      child: MouseRegion(
        onEnter: (_) => _hover(true),
        onExit: (_) => _hover(false),
        child: Pressable(
          onTap: open,
          onLongPress: widget.onLongPress ?? () => context.showItemMenu(entity, extra: widget.menuExtra),
          onSecondaryTap: (at) => context.showItemMenu(entity, at: at, extra: widget.menuExtra),
          selected: selection?.selected,
          radius: 10,
          give: 0.965,
          builder: (context, states) => Column(
            crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              art(states),
              const SizedBox(height: 10),
              Text(
                entity.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MeloraText.title.copyWith(fontSize: 14.5, color: c.ink),
              ),
              const SizedBox(height: 2),
              Text(
                _subtitle(entity),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MeloraText.meta.copyWith(color: c.ink3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _subtitle(MusicEntity entity) => switch (entity) {
    Artist(:final artistType, :final country, :final area) => [?artistType, ?(countryName(country) ?? area)].join(', '),
    _ => [entity.credit, if (entity.year case final year?) '$year'].where((s) => s.isNotEmpty).join(', '),
  };

  static double heightFor(BuildContext context, double width, {bool tall = false}) =>
      (tall ? width / Cover.ratioOf(ItemType.movie) : width) +
      10 +
      MediaQuery.textScalerOf(context).scale(20) +
      2 +
      MediaQuery.textScalerOf(context).scale(19);
}

/// On a card, the heart is there when saved, and otherwise when it can be used.
class _CardSave extends StatelessWidget {
  const _CardSave({required this.entity, required this.visible});
  final MusicEntity entity;
  final bool visible;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.app.library,
    builder: (context, child) {
      final show = visible || context.app.library.savedVersionOf(entity) != null;
      return IgnorePointer(
        ignoring: !show,
        child: ExcludeSemantics(
          excluding: !show,
          child: AnimatedOpacity(opacity: show ? 1 : 0, duration: context.motion(160), child: child),
        ),
      );
    },
    child: SaveButton(entity, size: 36, onImage: true),
  );
}

class SelectionMark extends StatelessWidget {
  const SelectionMark(this.selected, {super.key});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: context.motion(180),
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? c.accent : Colors.black.withValues(alpha: 0.45),
        border: Border.all(color: selected ? c.accent : Colors.white.withValues(alpha: 0.8), width: 1.8),
      ),
      child: AnimatedScale(
        scale: selected ? 1 : 0,
        duration: context.motion(260),
        curve: Curves.easeOutBack,
        child: Icon(Icons.check_rounded, size: 17, color: c.onAccent),
      ),
    );
  }
}

/// A grid of cards that fits as many columns as there is room for.
class CardGrid extends StatelessWidget {
  const CardGrid({required this.count, required this.builder, this.tall = false, super.key});
  final int count;
  final Widget Function(BuildContext context, int index) builder;

  /// Makes room for posters. For a grid without square covers.
  final bool tall;

  static const _gap = 18.0, rowGap = 24.0;

  /// Columns and the height of a row for a grid [width] wide.
  static ({int columns, double height}) layout(BuildContext context, double width, {bool tall = false}) {
    final target = width < 560 ? 158.0 : 172.0;
    final columns = (width / (target + _gap)).ceil().clamp(2, 12);
    final tile = (width - _gap * (columns - 1)) / columns;
    return (columns: columns, height: _EntityCardState.heightFor(context, tile, tall: tall));
  }

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final (:columns, :height) = layout(context, constraints.crossAxisExtent, tall: tall);
      return SliverGrid(
        delegate: SliverChildBuilderDelegate(builder, childCount: count),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: _gap,
          mainAxisSpacing: rowGap,
          mainAxisExtent: height,
        ),
      );
    },
  );
}

/// A single line of cards that scrolls sideways.
class CardStrip extends StatelessWidget {
  const CardStrip({required this.count, required this.builder, this.tile = 156, this.inset = 0, super.key});
  final int count;
  final Widget Function(BuildContext context, int index) builder;
  final double tile;

  /// Space before the first card, so it lines up with the page while the rest
  /// run off the edge.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final strip = SizedBox(
      height: _EntityCardState.heightFor(context, tile) + 4,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: inset),
        clipBehavior: Clip.none,
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, i) => SizedBox(width: tile, child: builder(context, i)),
      ),
    );
    return inset > 0 ? strip : ClipRect(clipper: const _SidesOnly(), child: strip);
  }
}

/// Cuts off at the sides and leaves room above and below, where cards rise when
/// the pointer is over them.
class _SidesOnly extends CustomClipper<Rect> {
  const _SidesOnly();
  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, -40, size.width, size.height + 40);
  @override
  bool shouldReclip(_SidesOnly old) => false;
}

/// An item in a list.
class EntityRow extends StatelessWidget {
  const EntityRow(
    this.entity, {
    required this.place,
    this.number,
    this.trailing,
    this.selection,
    this.onLongPress,
    this.onTap,
    this.menuExtra = const [],
    this.showAlbum = true,
    this.handle,
    super.key,
  });

  final MusicEntity entity;
  final String place;

  /// A track number or rank, shown in place of the cover.
  final String? number;

  /// Shown instead of the year, such as a play count.
  final String? trailing;
  final ItemSelection? selection;
  final VoidCallback? onLongPress;

  /// Comes first when pressed. Returning true means it took care of it.
  final bool Function()? onTap;
  final List<MenuEntry> menuExtra;
  final bool showAlbum;

  /// Something to drag the row by.
  final Widget? handle;

  static const height = 66.0;

  @override
  Widget build(BuildContext context) {
    final entity = this.entity;
    final c = context.colors;
    final tag = '$place/${entity.key}';
    final compact = context.isCompact;
    final versions = entity is Song ? entity.versionIds.length : 0;
    final length = switch (entity) {
      Song(:final lengthMs) => formatDuration(lengthMs),
      ScreenTitle(:final minutes?) => '$minutes min',
      _ => '',
    };
    final subtitle = switch (entity) {
      Artist() => describe(entity),
      Album() => [entity.credit, entity.kind].where((s) => s.isNotEmpty).join(', '),
      Song() => entity.credit,
      // Phones have no column for the year, which tells remakes apart.
      ScreenTitle() => compact ? describe(entity) : entity.credit,
    };
    void menu([Offset? at]) => context.showItemMenu(entity, at: at, extra: menuExtra);

    return DragItem(
      entity: entity,
      enabled: selection == null && handle == null,
      child: Pressable(
        onTap: () {
          if (onTap?.call() ?? false) return;
          selection == null
              ? context.shell.openEntity(entity, heroTag: number == null ? tag : null)
              : selection!.onToggle();
        },
        onLongPress: onLongPress ?? menu,
        onSecondaryTap: menu,
        selected: selection?.selected,
        radius: 14,
        give: 0.985,
        builder: (context, states) => AnimatedContainer(
          duration: context.motion(140),
          height: height,
          padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 10),
          decoration: BoxDecoration(
            color: selection?.selected ?? false
                ? c.accentSoft
                : (states.hovered || states.pressed ? c.raised : c.raised.faded(0)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              ?handle,
              if (number case final number?)
                SizedBox(
                  width: 34,
                  child: Text(
                    number,
                    textAlign: TextAlign.center,
                    style: MeloraText.number.copyWith(fontSize: 14, color: c.ink3),
                  ),
                )
              else
                SizedBox.square(
                  dimension: 48,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Cover(entity, heroTag: tag),
                      if (selection != null) Center(child: SelectionMark(selection!.selected)),
                    ],
                  ),
                ),
              SizedBox(width: number == null ? 14 : 8),
              Expanded(
                flex: 5,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              text: entity.title,
                              children: [
                                if (entity.disambiguation case final note? when entity is! Artist)
                                  TextSpan(
                                    text: '  $note',
                                    style: MeloraText.meta.copyWith(color: c.ink3),
                                  ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MeloraText.title.copyWith(color: c.ink),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              subtitle,
                              if (versions > 1) '$versions versions',
                              if (compact && entity is Song) length,
                            ].where((s) => s.isNotEmpty).join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MeloraText.meta.copyWith(color: c.ink3),
                          ),
                        ],
                      ),
                    ),
                    if (entity is ScreenTitle) WatchMarks(entity),
                  ],
                ),
              ),
              if (!compact) ...[
                if (showAlbum)
                  Expanded(
                    flex: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        entity is Song ? entity.album ?? '' : entity.type.one,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MeloraText.meta.copyWith(color: c.ink3),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 58,
                  child: Text(
                    trailing ?? '${entity.year ?? ''}',
                    textAlign: TextAlign.right,
                    style: MeloraText.number.copyWith(color: c.ink3),
                  ),
                ),
                SizedBox(
                  width: 62,
                  child: Text(
                    length,
                    textAlign: TextAlign.right,
                    style: MeloraText.number.copyWith(color: c.ink3),
                  ),
                ),
                const SizedBox(width: 10),
              ] else if (trailing case final trailing?)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(trailing, style: MeloraText.number.copyWith(color: c.ink3)),
                ),
              if (selection == null) ...[
                SaveButton(entity),
                if (!compact)
                  MeloraIconButton(
                    LucideIcons.play,
                    tooltip: entity.type.isMusic ? 'Open in your player' : 'Where to watch',
                    onPressed: () => context.openIn(entity),
                  ),
                Builder(
                  builder: (context) => MeloraIconButton(
                    LucideIcons.ellipsis,
                    tooltip: 'More for “${entity.title}”',
                    onPressed: () => context.showItemMenu(entity, extra: menuExtra),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Lets the mouse pick an item up and drop it on a set in the sidebar. Touch is
/// left alone, since there the same movement scrolls.
class DragItem extends StatelessWidget {
  const DragItem({required this.entity, required this.child, this.enabled = true, super.key});
  final MusicEntity entity;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled || context.isCompact) return child;
    final c = context.colors;
    return _MouseDraggable(
      data: entity,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Transform.translate(
        offset: const Offset(12, 8),
        child: Material(
          color: c.raised,
          elevation: 10,
          shadowColor: c.shadow,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 38, child: Cover(entity)),
                const SizedBox(width: 11),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                    entity.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.title.copyWith(color: c.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}

class _MouseDraggable extends Draggable<MusicEntity> {
  const _MouseDraggable({
    required MusicEntity super.data,
    required super.feedback,
    required super.child,
    super.dragAnchorStrategy,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      ImmediateMultiDragGestureRecognizer(supportedDevices: const {PointerDeviceKind.mouse})..onStart = onStart;
}

import 'package:material_ui/material_ui.dart';

import '../../catalog/cover_art.dart';
import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/items.dart';
import '../widgets/sleeve_art.dart';

/// Records side by side on shelves, showing only their spines. More fit on a
/// screen this way than in any other view.
class ShelfView extends StatelessWidget {
  const ShelfView({
    required this.items,
    required this.selectionOf,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });

  final List<LibraryItem> items;
  final ItemSelection? Function(LibraryItem item) selectionOf;

  /// Returns true when it took care of the press.
  final bool Function(int index) onTap;
  final void Function(int index) onLongPress;

  static double spineWidth(BuildContext context) => context.isCompact ? 44 : 40;
  static double rowHeight(BuildContext context) => context.isCompact ? 214 : 252;
  static const gap = 26.0;

  static int columnsFor(BuildContext context, double width) => (width / spineWidth(context)).floor().clamp(1, 200);

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, box) {
      final columns = columnsFor(context, box.crossAxisExtent);
      return SliverGrid.builder(
        // The last shelf is as long as the others, with room for more.
        itemCount: (items.length / columns).ceil() * columns,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: rowHeight(context),
          mainAxisSpacing: gap,
        ),
        itemBuilder: (context, i) => i >= items.length
            ? const Align(alignment: Alignment.bottomCenter, child: _Board())
            : _Spine(
                items[i].entity,
                key: ValueKey(items[i].key),
                selection: selectionOf(items[i]),
                onTap: () => onTap(i),
                onLongPress: () => onLongPress(i),
              ),
      );
    },
  );
}

/// A piece of the board the records stand on. Neighbours join into one.
class _Board extends StatelessWidget {
  const _Board();

  @override
  Widget build(BuildContext context) => Transform.scale(
    // A touch wider than its place, so no seam shows between two pieces.
    scaleX: 1.04,
    child: Container(
      height: 9,
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.colors.high,
        border: Border(top: BorderSide(color: Color.lerp(context.colors.high, context.colors.lineStrong, 0.5)!)),
      ),
    ),
  );
}

class _Spine extends StatefulWidget {
  const _Spine(this.entity, {required this.selection, required this.onTap, required this.onLongPress, super.key});
  final MusicEntity entity;
  final ItemSelection? selection;
  final bool Function() onTap;
  final VoidCallback onLongPress;

  @override
  State<_Spine> createState() => _SpineState();
}

class _SpineState extends State<_Spine> {
  Color? _tint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final tint = await context.app.covers.tint(coverUrls(widget.entity));
      if (mounted && tint != null) setState(() => _tint = tint);
    });
  }

  @override
  Widget build(BuildContext context) {
    final entity = widget.entity;
    final (inkA, inkB) = sleeveInks(entity.mbid);
    final color = _tint ?? Color.lerp(inkA, const Color(0xff17121f), 0.12)!;
    final ink = inkOn(color);
    // No two records on a shelf are quite the same height.
    final uneven = (sleeveHash(entity.mbid) >> 5) % 5 * 4.0;
    final selected = widget.selection?.selected ?? false;
    return Pressable(
      onTap: () {
        if (!widget.onTap()) context.shell.openEntity(entity);
      },
      onLongPress: widget.onLongPress,
      onSecondaryTap: (at) => context.showItemMenu(entity, at: at),
      selected: widget.selection?.selected,
      label: entity.fullName,
      radius: 4,
      give: 0.99,
      builder: (context, states) {
        final out = states.hovered || states.pressed || states.focused || selected;
        return Tooltip(
          message: [entity.title, describe(entity)].join('\n'),
          excludeFromSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedContainer(
                duration: context.motion(240),
                curve: MeloraCurves.emphasized,
                height: 20 + uneven - (out ? 18 : 0),
              ),
              Expanded(
                child: AnimatedContainer(
                  duration: context.motion(420),
                  margin: const EdgeInsets.only(right: 1.5),
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                    gradient: LinearGradient(
                      colors: [
                        Color.lerp(color, Colors.white, 0.16)!,
                        color,
                        color,
                        Color.lerp(color, Colors.black, 0.24)!,
                      ],
                      stops: const [0, 0.16, 0.78, 1],
                    ),
                  ),
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      if (widget.selection != null)
                        SelectionMark(selected)
                      else
                        Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            shape: entity.type == ItemType.artist ? BoxShape.circle : BoxShape.rectangle,
                            color: _tint == null ? inkB : ink.withValues(alpha: 0.5),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: RotatedBox(
                          quarterTurns: 1,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 12),
                            // One line of text, so a long title pushes the
                            // artist out rather than the other way round.
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text.rich(
                                TextSpan(
                                  text: entity.title,
                                  children: [
                                    if (entity.credit.isNotEmpty)
                                      TextSpan(
                                        text: '    ${entity.credit}',
                                        style: MeloraText.spine.copyWith(
                                          fontSize: 12.5,
                                          color: ink.withValues(alpha: 0.74),
                                        ),
                                      ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: MeloraText.spine.copyWith(fontSize: 14.5, color: ink),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const _Board(),
            ],
          ),
        );
      },
    );
  }
}

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../shell/account_button.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import 'controls.dart';
import 'states.dart';

const _contentWidth = 1240.0;

/// Space on both sides of a page, which keeps wide windows readable.
double pageGutter(double width) => math.max(width < 600 ? 18 : (width < 900 ? 26 : 36), (width - _contentWidth) / 2);

class PageGutter extends InheritedWidget {
  const PageGutter({required this.gutter, required super.child, super.key});
  final double gutter;

  static double of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PageGutter>()!.gutter;

  @override
  bool updateShouldNotify(PageGutter old) => old.gutter != gutter;
}

/// A section of a page, inside the gutters.
class PageSection extends StatelessWidget {
  const PageSection({required this.child, this.bottom = 36, super.key});
  final Widget child;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final gutter = PageGutter.of(context);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, bottom),
      sliver: SliverToBoxAdapter(child: child),
    );
  }
}

/// The same for something that is a sliver already.
class SliverSection extends StatelessWidget {
  const SliverSection({required this.sliver, this.bottom = 36, super.key});
  final Widget sliver;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final gutter = PageGutter.of(context);
    return SliverPadding(padding: EdgeInsets.fromLTRB(gutter, 0, gutter, bottom), sliver: sliver);
  }
}

/// A scrolling page with a large title that settles into a slim bar.
class MeloraPage extends StatefulWidget {
  const MeloraPage({
    required this.title,
    required this.slivers,
    this.actions = const [],
    this.topRequests,
    this.controller,
    this.showTitle = true,
    super.key,
  });

  final String title;
  final List<Widget> slivers;
  final List<Widget> actions;

  /// Scrolls to the top when it fires.
  final Listenable? topRequests;
  final ScrollController? controller;

  /// Off for pages that draw their own opening. The slim bar still has the title.
  final bool showTitle;

  @override
  State<MeloraPage> createState() => _MeloraPageState();
}

class _MeloraPageState extends State<MeloraPage> {
  late final _scroll = widget.controller ?? ScrollController();

  @override
  void initState() {
    super.initState();
    widget.topRequests?.addListener(_toTop);
  }

  @override
  void dispose() {
    widget.topRequests?.removeListener(_toTop);
    if (widget.controller == null) _scroll.dispose();
    super.dispose();
  }

  void _toTop() {
    if (!_scroll.hasClients) return;
    context.reducedMotion
        ? _scroll.jumpTo(0)
        : _scroll.animateTo(0, duration: context.motion(480), curve: MeloraCurves.emphasized);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => PageGutter(
      gutter: pageGutter(box.maxWidth),
      child: AppearScope(
        child: Scrollbar(
          controller: _scroll,
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              _TitleBar(title: widget.title, actions: widget.actions, large: widget.showTitle),
              const SliverToBoxAdapter(child: SizedBox(height: 14)),
              ...widget.slivers,
              // Room for the bottom bar and for toasts.
              SliverToBoxAdapter(child: SizedBox(height: 56 + MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.title, required this.actions, required this.large});
  final String title;
  final List<Widget> actions;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final size = compact ? 38.0 : 52.0;
    final textScale = (MediaQuery.textScalerOf(context).scale(size) / size).clamp(1.0, 1.6);
    final canPop = Navigator.of(context).canPop();
    return SliverPersistentHeader(
      pinned: true,
      delegate: compact
          ? _MorphingTitle(
              title: title,
              size: size,
              top: MediaQuery.paddingOf(context).top,
              gutter: PageGutter.of(context),
              opened: large ? 24 * textScale : 0,
              back: canPop,
              actions: [...actions, if (!canPop) const AccountButton()],
            )
          : _LeavingTitle(
              title: title,
              size: size,
              gutter: PageGutter.of(context),
              opened: large ? 78 * textScale : 0,
              actions: actions,
            ),
    );
  }
}

/// On phones the large title shrinks and narrows into the bar above the page,
/// in one movement tied to the scroll.
class _MorphingTitle extends SliverPersistentHeaderDelegate {
  _MorphingTitle({
    required this.title,
    required this.size,
    required this.top,
    required this.gutter,
    required this.opened,
    required this.back,
    required this.actions,
  });

  final String title;
  final double size, top, gutter;

  /// How much taller the bar is at the top of the page. Zero for pages that
  /// draw their own opening, where the title only fades in.
  final double opened;
  final bool back;
  final List<Widget> actions;

  static const _bar = 60.0;

  @override
  double get minExtent => top + _bar;
  @override
  double get maxExtent => top + _bar + opened;

  /// The size at which the title fits beside the buttons, so that it never has
  /// to be cut off while it is large.
  double _fitting(BuildContext context, double room) {
    final painter = TextPainter(
      text: TextSpan(text: title, style: MeloraText.display(size)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + 2;
    painter.dispose();
    return width <= room ? size : math.max(24, size * room / width);
  }

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final open = opened == 0 ? 0.0 : (1 - shrinkOffset / opened).clamp(0.0, 1.0);
    final settled = opened == 0 ? (shrinkOffset / 40).clamp(0.0, 1.0) : 1 - open;
    final left = gutter + (back ? 44 : 0), right = gutter + 46.0 * actions.length;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned.fill(child: _BarSurface(_passed(shrinkOffset, opened))),
          if (back)
            Positioned(
              left: gutter - 10,
              top: top + (_bar - 40) / 2,
              child: MeloraIconButton(
                LucideIcons.arrowLeft,
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          Positioned(
            right: gutter - 4,
            top: top + opened * 0.5 * open,
            height: _bar,
            child: Row(spacing: 4, children: actions),
          ),
          Positioned(
            left: left,
            right: right,
            bottom: lerpDouble((_bar - 24) / 2, 16, open),
            child: IgnorePointer(
              child: Opacity(
                opacity: opened == 0 ? settled : 1,
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.display(
                      open == 0 ? size : _fitting(context, box.maxWidth - left - right),
                      open: open,
                    ).copyWith(color: context.colors.ink),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_MorphingTitle old) => true;
}

/// On desktop the search field has the top row. The large title scrolls away
/// under it, and a small one appears beside the field.
class _LeavingTitle extends SliverPersistentHeaderDelegate {
  _LeavingTitle({
    required this.title,
    required this.size,
    required this.gutter,
    required this.opened,
    required this.actions,
  });

  final String title;
  final double size, gutter, opened;
  final List<Widget> actions;

  @override
  double get minExtent => topRowHeight;
  @override
  double get maxExtent => topRowHeight + opened;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final c = context.colors;
    final distance = opened == 0 ? 60.0 : opened;
    final settled = (shrinkOffset / distance).clamp(0.0, 1.0);
    final small = ((settled - 0.55) / 0.45).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, box) {
        final beside = gutter + searchFieldWidth(box.maxWidth) + 26;
        final reserved = gutter + 46.0 * actions.length;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(child: _BarSurface(_passed(shrinkOffset, opened))),
            if (opened > 0)
              Positioned(
                left: gutter,
                right: gutter,
                top: topRowHeight + 10 - shrinkOffset,
                child: Opacity(
                  opacity: (1 - settled * 1.5).clamp(0, 1),
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MeloraText.display(size).copyWith(color: c.ink),
                    ),
                  ),
                ),
              ),
            if (box.maxWidth - beside - reserved > 90)
              Positioned(
                left: beside,
                right: reserved,
                top: 0,
                height: topRowHeight,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    excluding: opened > 0,
                    child: Opacity(
                      opacity: small,
                      child: Transform.translate(
                        offset: Offset(0, 10 * (1 - small)),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MeloraText.display(size, open: 0).copyWith(color: c.ink),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(
              right: gutter - 4,
              top: 0,
              height: topRowHeight,
              child: Row(spacing: 4, children: actions),
            ),
          ],
        );
      },
    );
  }

  @override
  bool shouldRebuild(_LeavingTitle old) => true;
}

/// Height of the row that holds the search field on desktop.
const topRowHeight = 74.0;

/// Room for the back button and the search field in a page [width] wide.
double searchFieldWidth(double width) => math.min(560, (width - pageGutter(width) * 2) * 0.62);

/// How far the page has gone under a bar that is [opened] taller at first, from
/// 0 to 1. While the bar still shrinks, the page only moves along with it.
double _passed(double scrolled, double opened) => ((scrolled - opened) / 28).clamp(0.0, 1.0);

/// What a bar is made of once the page has scrolled under it.
class _BarSurface extends StatelessWidget {
  const _BarSurface(this.strength);
  final double strength;

  @override
  Widget build(BuildContext context) {
    if (strength < 0.01) return const SizedBox.shrink();
    final c = context.colors;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line.faded(strength))),
      ),
      child: Pane(
        kind: PaneKind.chrome,
        borderRadius: BorderRadius.zero,
        color: c.canvas.withValues(alpha: 0.97),
        strength: strength,
        child: const SizedBox.expand(),
      ),
    );
  }
}

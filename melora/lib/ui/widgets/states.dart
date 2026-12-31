import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/pane.dart';
import '../theme/theme.dart';
import 'controls.dart';

/// A section title with an optional link on the right.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {this.action, this.onAction, this.trailing, super.key});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: MeloraText.heading.copyWith(color: context.colors.ink)),
          ),
        ),
        ?trailing,
        if (action case final action?) MeloraButton(action, onPressed: onAction, kind: ButtonKind.ghost, small: true),
      ],
    ),
  );
}

/// What to do when there is nothing to show yet.
class EmptyState extends StatelessWidget {
  const EmptyState({required this.title, required this.text, this.icon, this.actions = const [], super.key});
  final String title, text;
  final IconData? icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pane(
      radius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (icon case final icon?)
            Center(
              child: Container(
                width: 60,
                height: 60,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(color: c.accentSoft, shape: BoxShape.circle),
                child: Icon(icon, color: c.accent, size: 26),
              ),
            ),
          Text(
            title,
            textAlign: TextAlign.center,
            style: MeloraText.heading.copyWith(color: c.ink, fontSize: 22),
          ),
          const SizedBox(height: 8),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: MeloraText.body.copyWith(color: c.ink3),
              ),
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 22),
            Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: actions),
          ],
        ],
      ),
    );
  }
}

class ErrorNote extends StatelessWidget {
  const ErrorNote(this.message, {this.onRetry, this.icon = LucideIcons.cloudOff, super.key});
  final String message;
  final IconData icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      child: Pane(
        radius: 16,
        padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c.warn),
            const SizedBox(width: 13),
            Expanded(
              child: Text(message, style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2)),
            ),
            if (onRetry != null) MeloraButton('Try again', onPressed: onRetry, small: true),
          ],
        ),
      ),
    );
  }
}

/// Grey shapes with light moving over them, in the layout of what is loading.
class Skeleton extends StatefulWidget {
  const Skeleton({required this.child, super.key});
  final Widget child;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    context.reducedMotion ? _sweep.stop() : _sweep.repeat();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: 'Loading',
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _sweep,
          builder: (context, child) => ShaderMask(
            // Replaces the shapes' own grey, also where colours are see-through.
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) {
              final x = -1.4 + 3.8 * _sweep.value;
              return LinearGradient(
                begin: Alignment(x - 0.7, -0.2),
                end: Alignment(x + 0.7, 0.2),
                colors: [c.raised, c.high, c.raised],
              ).createShader(bounds);
            },
            child: child,
          ),
          child: widget.child,
        ),
      ),
    );
  }

  static Widget block({double? width, double? height, double radius = 6, BoxShape shape = BoxShape.rectangle}) =>
      Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xff808080),
          shape: shape,
          borderRadius: shape == BoxShape.circle ? null : BorderRadius.circular(radius),
        ),
      );
}

class RowSkeletons extends StatelessWidget {
  const RowSkeletons({this.count = 5, this.covers = true, super.key});
  final int count;
  final bool covers;

  @override
  Widget build(BuildContext context) => Skeleton(
    child: Column(
      children: [
        for (var i = 0; i < count; i++)
          SizedBox(
            height: 66,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  if (covers)
                    _SkeletonState.block(width: 48, height: 48, radius: 4)
                  else
                    _SkeletonState.block(width: 18, height: 12),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SkeletonState.block(width: 150.0 + (i * 53) % 110, height: 12),
                        const SizedBox(height: 9),
                        _SkeletonState.block(width: 90.0 + (i * 37) % 70, height: 10),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// Stands for a title and the line under it.
class LineSkeletons extends StatelessWidget {
  const LineSkeletons({super.key});

  @override
  Widget build(BuildContext context) => Skeleton(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [_SkeletonState.block(width: 150, height: 13), _SkeletonState.block(width: 96, height: 10)],
    ),
  );
}

class CardSkeletons extends StatelessWidget {
  const CardSkeletons({this.count = 6, this.round = false, this.tall = false, super.key});
  final int count;
  final bool round;

  /// For posters.
  final bool tall;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fit = (box.maxWidth / 176).ceil().clamp(2, count);
      final tile = (box.maxWidth - 18 * (fit - 1)) / fit;
      return Skeleton(
        child: Row(
          spacing: 18,
          children: [
            for (var i = 0; i < fit; i++)
              SizedBox(
                width: tile,
                child: Column(
                  crossAxisAlignment: round ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                  children: [
                    _SkeletonState.block(
                      width: tile,
                      height: tall ? tile * 1.5 : tile,
                      radius: 7,
                      shape: round ? BoxShape.circle : BoxShape.rectangle,
                    ),
                    const SizedBox(height: 13),
                    _SkeletonState.block(width: tile * 0.72, height: 12),
                    const SizedBox(height: 9),
                    _SkeletonState.block(width: tile * 0.46, height: 10),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Lets the first items of a page arrive one after another. What is scrolled to
/// later just appears.
class Appear extends StatefulWidget {
  const Appear({required this.child, this.index = 0, super.key});
  final Widget child;
  final int index;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  AnimationController? _arrive;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_arrive != null) return;
    final settled = AppearScope._isSettled(context);
    final controller = _arrive = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
    if (settled || context.reducedMotion || widget.index > 14) {
      controller.value = 1;
    } else {
      Future<void>.delayed(Duration(milliseconds: 34 * widget.index), () {
        if (mounted) controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _arrive?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _arrive!, curve: MeloraCurves.enter);
    return FadeTransition(
      opacity: _arrive!,
      child: AnimatedBuilder(
        animation: curve,
        builder: (context, child) => Transform.translate(offset: Offset(0, 18 * (1 - curve.value)), child: child),
        child: widget.child,
      ),
    );
  }
}

/// Marks when a page opened, so [Appear] knows what is still arriving.
class AppearScope extends StatefulWidget {
  const AppearScope({required this.child, super.key});
  final Widget child;

  static bool _isSettled(BuildContext context) {
    final opened = context.getInheritedWidgetOfExactType<_AppearTime>()?.opened;
    return opened == null || DateTime.now().difference(opened) > const Duration(milliseconds: 700);
  }

  @override
  State<AppearScope> createState() => _AppearScopeState();
}

class _AppearScopeState extends State<AppearScope> {
  final _opened = DateTime.now();

  @override
  Widget build(BuildContext context) => _AppearTime(opened: _opened, child: widget.child);
}

class _AppearTime extends InheritedWidget {
  const _AppearTime({required this.opened, required super.child});
  final DateTime opened;

  @override
  bool updateShouldNotify(_AppearTime old) => false;
}

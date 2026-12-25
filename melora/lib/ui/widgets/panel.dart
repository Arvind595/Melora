import 'package:material_ui/material_ui.dart';

import '../theme/pane.dart';
import '../theme/theme.dart';

/// Shows [builder] in a sheet from the bottom on phones and in a dialog in the
/// middle on larger windows.
Future<T?> showPanel<T>(BuildContext context, {required WidgetBuilder builder, double maxWidth = 480}) {
  final c = context.colors;
  if (context.isCompact) {
    return showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      sheetAnimationStyle: AnimationStyle(
        duration: context.motion(380),
        reverseDuration: context.motion(240),
        curve: MeloraCurves.enter,
      ),
      builder: (context) => Pane(
        kind: PaneKind.chrome,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 12, bottom: 18),
                  decoration: BoxDecoration(color: c.lineStrong, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              Flexible(child: builder(context)),
            ],
          ),
        ),
      ),
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.5),
    transitionDuration: context.motion(260),
    pageBuilder: (context, _, _) => SafeArea(
      minimum: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              boxShadow: [BoxShadow(color: c.shadow, blurRadius: 60, offset: const Offset(0, 24))],
            ),
            child: Pane(
              kind: PaneKind.chrome,
              radius: 26,
              padding: const EdgeInsets.only(top: 24),
              child: Material(type: MaterialType.transparency, child: builder(context)),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      final curve = CurvedAnimation(parent: animation, curve: MeloraCurves.enter, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween(begin: 0.95, end: 1.0).animate(curve), child: child),
      );
    },
  );
}

/// The usual inside of a panel: a title, something that scrolls, and buttons
/// that stay in reach.
class PanelBody extends StatelessWidget {
  const PanelBody({required this.title, required this.child, this.subtitle, this.actions = const [], super.key});

  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Semantics(
            header: true,
            child: Text(title, style: MeloraText.heading.copyWith(color: c.ink, fontSize: 22)),
          ),
        ),
        if (subtitle case final subtitle?)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
            child: Text(subtitle, style: MeloraText.body.copyWith(color: c.ink3, fontSize: 14.5)),
          ),
        Flexible(
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 18, 24, 20), child: child),
        ),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 8,
              children: [for (final action in actions) Flexible(child: action)],
            ),
          ),
      ],
    );
  }
}

/// A caption above a form control.
class Labelled extends StatelessWidget {
  const Labelled(this.label, {required this.child, this.trailing, super.key});
  final String label;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: MeloraText.label.copyWith(fontSize: 13.5, color: context.colors.ink2)),
            ),
            ?trailing,
          ],
        ),
      ),
      child,
    ],
  );
}

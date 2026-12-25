import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// Pages rise into place while the one below steps back a little. Covers fly
/// between them as heroes, so the movement itself is kept small.
class MeloraRoute<T> extends PageRoute<T> {
  MeloraRoute(this._builder);
  final WidgetBuilder _builder;

  bool get _still => navigator != null && MediaQuery.disableAnimationsOf(navigator!.context);

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => _still ? Duration.zero : const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration => _still ? Duration.zero : const Duration(milliseconds: 300);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      Semantics(scopesRoute: true, explicitChildNodes: true, child: _builder(context));

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enter = CurvedAnimation(
      parent: animation,
      curve: MeloraCurves.enter,
      reverseCurve: MeloraCurves.exit.flipped,
    );
    final cover = CurvedAnimation(parent: secondaryAnimation, curve: MeloraCurves.emphasized);
    return FadeTransition(
      opacity: ReverseAnimation(CurvedAnimation(parent: secondaryAnimation, curve: const Interval(0, 0.45))),
      child: ScaleTransition(
        scale: Tween(begin: 1.0, end: 0.975).animate(cover),
        child: FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: const Interval(0.1, 0.7, curve: Curves.easeOut),
          ),
          child: AnimatedBuilder(
            animation: enter,
            builder: (context, child) => Transform.translate(offset: Offset(0, 36 * (1 - enter.value)), child: child),
            child: child,
          ),
        ),
      ),
    );
  }
}

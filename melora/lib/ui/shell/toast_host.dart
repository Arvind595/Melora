import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import 'shell_controller.dart';

/// Short messages at the bottom of the window, most of them with an Undo.
class ToastHost extends StatefulWidget {
  const ToastHost({super.key});

  @override
  State<ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<ToastHost> {
  late final ValueNotifier<ToastData?> _toast = context.shell.toast;
  Timer? _timer;
  bool _held = false;

  @override
  void initState() {
    super.initState();
    _toast.addListener(_changed);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _toast.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    setState(() {});
    _restart();
  }

  void _restart() {
    _timer?.cancel();
    final toast = _toast.value;
    if (toast == null || _held) return;
    // People using a screen reader or switch need longer to reach the button.
    final patient = MediaQuery.accessibleNavigationOf(context);
    final seconds = (toast.onAction == null ? 4 : 7) * (patient ? 4 : 1);
    _timer = Timer(Duration(seconds: seconds), () => _toast.value = null);
  }

  void _hold(bool held) {
    _held = held;
    _restart();
  }

  @override
  Widget build(BuildContext context) {
    final toast = _toast.value;
    final c = context.colors;
    return AnimatedSwitcher(
      duration: context.motion(360),
      reverseDuration: context.motion(200),
      switchInCurve: MeloraCurves.enter,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.6), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: toast == null
          ? const SizedBox.shrink()
          : Dismissible(
              key: ObjectKey(toast),
              direction: DismissDirection.horizontal,
              onDismissed: (_) => _toast.value = null,
              child: MouseRegion(
                onEnter: (_) => _hold(true),
                onExit: (_) => _hold(false),
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 460, minHeight: 50),
                    padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
                    decoration: BoxDecoration(
                      color: c.ink,
                      borderRadius: BorderRadius.circular(25),
                      boxShadow: [BoxShadow(color: c.shadow, blurRadius: 28, offset: const Offset(0, 10))],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (toast.isError)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Icon(LucideIcons.circleAlert, size: 17, color: c.canvas),
                          ),
                        Flexible(
                          child: Text(
                            toast.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: MeloraText.label.copyWith(color: c.canvas),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (toast.onAction case final action?)
                          Pressable(
                            onTap: () {
                              _toast.value = null;
                              action();
                            },
                            radius: 18,
                            builder: (context, states) => Container(
                              height: 38,
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(horizontal: 15),
                              decoration: BoxDecoration(
                                color: c.canvas.withValues(alpha: states.hovered ? 0.18 : 0.1),
                                borderRadius: BorderRadius.circular(19),
                              ),
                              child: Text(
                                toast.actionLabel ?? 'Undo',
                                style: MeloraText.label.copyWith(color: c.canvas, fontWeight: FontWeight.w700),
                              ),
                            ),
                          )
                        else
                          const SizedBox(width: 6),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

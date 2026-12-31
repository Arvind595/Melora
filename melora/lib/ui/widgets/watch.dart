import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/music.dart';
import '../app_scope.dart';
import '../theme/theme.dart';

/// The two marks a movie or a show can have.
enum WatchMark {
  wanted('Want to watch', LucideIcons.bookmark),
  watched('Watched', LucideIcons.eye);

  const WatchMark(this.label, this.icon);
  final String label;
  final IconData icon;

  bool isOn(Watch watch) => this == wanted ? watch.wanted : watch.on != null;

  /// Sets the mark, or takes it away again.
  Watch flip(Watch watch) => switch (this) {
    wanted => watch.want(wanted: !watch.wanted),
    watched => watch.on == null ? watch.watched(dayOf(DateTime.now())) : watch.notWatched(),
  };
}

/// Shows which marks a movie or a show has in the library.
class WatchMarks extends StatelessWidget {
  const WatchMarks(this.title, {this.onImage = false, super.key});
  final ScreenTitle title;

  /// Sits on top of a cover, so it brings its own background.
  final bool onImage;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.app.library,
    builder: (context, _) {
      final watch = context.app.library.savedVersionOf(title)?.watch ?? const Watch();
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 5,
        children: [
          for (final mark in WatchMark.values)
            if (mark.isOn(watch))
              Container(
                padding: onImage ? const EdgeInsets.all(6) : EdgeInsets.zero,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: onImage ? Colors.black.withValues(alpha: 0.6) : null,
                ),
                child: Icon(
                  mark.icon,
                  size: 15,
                  color: onImage ? Colors.white : context.colors.ink3,
                  semanticLabel: mark.label,
                ),
              ),
        ],
      );
    },
  );
}

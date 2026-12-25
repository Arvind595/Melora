import 'package:material_ui/material_ui.dart';

import '../../models/music.dart';
import '../theme/theme.dart';
import 'cover.dart';

/// A set, drawn as a small crate in the set's colour with its first records
/// standing in it. With [lift] they rise a little.
class CrateArt extends StatelessWidget {
  const CrateArt({required this.color, required this.items, this.lift = 0, super.key});
  final Color color;

  /// Only the first three are drawn.
  final List<LibraryItem> items;

  /// 0 to 1.
  final double lift;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = items.take(3).toList();
    final front = Color.lerp(color, Colors.black, 0.08)!;
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(
          builder: (context, box) {
            final s = box.maxWidth;
            // Left behind, right behind, then the one in front.
            const places = [(0.5, 0.17, 0.56, 0.0), (0.27, 0.11, 0.48, -0.07), (0.73, 0.12, 0.48, 0.08)];
            Widget record(int i) {
              final (x, y, size, turn) = places[i];
              return AnimatedPositioned(
                duration: context.motion(340 + i * 40),
                curve: MeloraCurves.emphasized,
                left: s * (x - size / 2),
                top: s * (y - 0.055 * lift * (i == 0 ? 1.2 : 0.8)),
                width: s * size,
                height: s * size,
                child: Transform.rotate(angle: turn, child: Cover(shown[i].entity)),
              );
            }

            return ClipRRect(
              borderRadius: BorderRadius.circular(s * 0.075),
              child: ColoredBox(
                color: Color.alphaBlend(color.withValues(alpha: 0.2), c.surface),
                child: Stack(
                  children: [
                    for (final i in [2, 1, 0])
                      if (i < shown.length) record(i),
                    // The front of the crate, with the slot to carry it by.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: s * 0.43,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [color, front],
                          ),
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.32), blurRadius: s * 0.07)],
                        ),
                        child: Align(
                          alignment: const Alignment(0, -0.42),
                          child: Container(
                            width: s * 0.3,
                            height: s * 0.075,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(s * 0.04),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: s * 0.425,
                      height: s * 0.012,
                      child: ColoredBox(color: Colors.white.withValues(alpha: 0.35)),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

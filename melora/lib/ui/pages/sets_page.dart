import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/library.dart';
import '../app_scope.dart';
import '../panels/set_form.dart';
import '../shell/shell_controller.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/crate_art.dart';
import '../widgets/page.dart';
import '../widgets/states.dart';
import 'home_page.dart' show SetCard;

class SetsPage extends StatelessWidget {
  const SetsPage({super.key});

  Future<void> _create(BuildContext context) async {
    final shell = context.shell;
    final set = await showSetForm(context);
    if (set != null) shell.openSet(set.id);
  }

  void _addMoods(BuildContext context) {
    final added = context.app.library.createMoodSets();
    if (added > 0) context.app.confirm();
    context.shell.say(added > 0 ? 'Added ${plural(added, 'mood set')}' : 'You have all the mood sets already');
  }

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final groups = library.groupedSets;
        final hasMoods = groups.any((g) => g.group.toLowerCase() == 'mood');
        return MeloraPage(
          title: 'Sets',
          topRequests: context.shell.topRequests(Section.sets),
          actions: [
            if (library.sets.isNotEmpty)
              context.isCompact
                  ? MeloraIconButton(LucideIcons.plus, tooltip: 'New set', onPressed: () => _create(context))
                  : MeloraButton(
                      'New set',
                      icon: LucideIcons.plus,
                      small: true,
                      kind: ButtonKind.primary,
                      onPressed: () => _create(context),
                    ),
          ],
          slivers: [
            if (library.sets.isEmpty)
              PageSection(
                child: EmptyState(
                  icon: LucideIcons.layers,
                  title: 'Sort your library your way',
                  text:
                      'A set holds songs, albums, artists, movies and TV shows together: a mood, a trip, a language. '
                      'One item can be in as many sets as you like.',
                  actions: [
                    MeloraButton(
                      'New set',
                      icon: LucideIcons.plus,
                      kind: ButtonKind.primary,
                      onPressed: () => _create(context),
                    ),
                  ],
                ),
              ),
            if (!hasMoods) PageSection(child: _MoodOffer(onAdd: () => _addMoods(context))),
            for (final (:group, :sets) in groups) ...[
              if (groups.length > 1 || group.isNotEmpty)
                PageSection(bottom: 0, child: SectionTitle(group.isEmpty ? 'Other sets' : group)),
              SliverSection(
                bottom: 40,
                sliver: SliverLayoutBuilder(
                  builder: (context, box) {
                    final width = box.crossAxisExtent;
                    final columns = (width / 190).ceil().clamp(2, 8);
                    final tile = (width - 20 * (columns - 1)) / columns;
                    return SliverGrid.builder(
                      itemCount: sets.length,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 20,
                        mainAxisSpacing: 26,
                        mainAxisExtent: tile + 12 + MediaQuery.textScalerOf(context).scale(39),
                      ),
                      itemBuilder: (context, i) => Appear(
                        index: i,
                        child: SetCard(sets[i], place: 'sets', key: ValueKey(sets[i].id)),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MoodOffer extends StatelessWidget {
  const _MoodOffer({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Start with moods', style: MeloraText.heading.copyWith(color: c.ink)),
        const SizedBox(height: 5),
        Text(
          '${joinList(Library.moodPresets.take(5).toList())} and more. Rename or delete any of them later.',
          style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink3),
        ),
        const SizedBox(height: 16),
        MeloraButton('Add mood sets', icon: LucideIcons.sparkles, small: true, onPressed: onAdd),
      ],
    );
    final crates = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        for (final color in Library.setColors.take(3))
          SizedBox(
            width: 74,
            child: CrateArt(color: Color(color), items: const []),
          ),
      ],
    );
    return Pane(
      padding: const EdgeInsets.all(22),
      child: context.isCompact
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 18, children: [crates, words])
          : Row(
              spacing: 26,
              children: [
                crates,
                Expanded(child: words),
              ],
            ),
    );
  }
}

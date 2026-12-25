import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/crate_art.dart';
import '../widgets/panel.dart';
import 'set_form.dart';

/// Files items into sets. Ones that aren't saved yet are saved first.
Future<void> showSetPicker(BuildContext context, List<MusicEntity> entities) =>
    showPanel<void>(context, builder: (_) => _SetPicker(entities: entities));

class _SetPicker extends StatefulWidget {
  const _SetPicker({required this.entities});
  final List<MusicEntity> entities;

  @override
  State<_SetPicker> createState() => _SetPickerState();
}

class _SetPickerState extends State<_SetPicker> {
  late final _services = context.app;

  List<String> _savedKeys() {
    final library = _services.library;
    final keys = [for (final entity in widget.entities) ?library.savedVersionOf(entity)?.key];
    if (keys.length == widget.entities.length) return keys;
    final fresh = library.saveAll([
      for (final entity in widget.entities)
        if (library.savedVersionOf(entity) == null) entity,
    ]);
    _services.enricher.add(fresh);
    return [...keys, ...fresh];
  }

  void _toggle(MusicSet set, bool on) {
    final keys = _savedKeys();
    if (on) {
      _services.library.removeFromSet(set.id, keys);
    } else {
      _services.library.addToSet(set.id, keys);
      _services.confirm();
    }
  }

  Future<void> _create() async {
    final set = await showSetForm(context);
    if (set != null) _services.library.addToSet(set.id, _savedKeys());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final library = _services.library;
    final one = widget.entities.length == 1 ? widget.entities.single : null;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final keys = {for (final entity in widget.entities) ?library.savedVersionOf(entity)?.key};
        return PanelBody(
          title: 'Add to set',
          subtitle: one == null ? plural(widget.entities.length, 'item') : one.fullName,
          actions: [
            MeloraButton('New set', icon: LucideIcons.plus, onPressed: _create),
            MeloraButton('Done', kind: ButtonKind.primary, onPressed: () => Navigator.of(context).pop()),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (library.sets.isEmpty)
                Text(
                  'You have no sets yet. Make one for a mood, a trip or anything else, and this goes straight in.',
                  style: MeloraText.body.copyWith(color: c.ink3),
                ),
              for (final (:group, :sets) in library.groupedSets) ...[
                if (library.groupedSets.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: Text(group.isEmpty ? 'Other sets' : group, style: MeloraText.meta.copyWith(color: c.ink3)),
                  ),
                for (final set in sets)
                  Builder(
                    builder: (context) {
                      final on =
                          keys.length == widget.entities.length && keys.every(set.itemKeys.contains) && keys.isNotEmpty;
                      return Pressable(
                        onTap: () => _toggle(set, on),
                        toggled: on,
                        label: '${set.name}, ${plural(set.itemKeys.length, 'item')}',
                        radius: 14,
                        give: 0.985,
                        builder: (context, states) => AnimatedContainer(
                          duration: context.motion(160),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: on
                                ? Color(set.color).withValues(alpha: 0.14)
                                : (states.hovered ? c.raised : c.raised.faded(0)),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 44,
                                child: CrateArt(color: Color(set.color), items: library.itemsIn(set), lift: on ? 1 : 0),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      set.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: MeloraText.title.copyWith(color: c.ink),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      plural(set.itemKeys.length, 'item'),
                                      style: MeloraText.meta.copyWith(color: c.ink3),
                                    ),
                                  ],
                                ),
                              ),
                              Checkbox(value: on, onChanged: (_) => _toggle(set, on)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

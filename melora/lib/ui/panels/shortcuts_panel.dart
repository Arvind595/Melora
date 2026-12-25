import 'package:material_ui/material_ui.dart';

import '../shell/search_field.dart' show KeyCap;
import '../theme/theme.dart';
import '../widgets/panel.dart';

const _shortcuts = [
  ('Search', 'Ctrl K'),
  ('Go to Home, Search, Library…', 'Ctrl 1 to 6'),
  ('Back', 'Esc'),
  ('Small window on top of others', 'Ctrl M'),
  ('Sync now', 'F5'),
  ('Settings', 'Ctrl ,'),
  ('Import a copied link, list or code', 'Ctrl V'),
  ('Select several in the library', 'Ctrl click'),
  ('More options for an item', 'Right click'),
  ('File into a set', 'Drag to the sidebar'),
  ('This list', '?'),
];

Future<void> showShortcuts(BuildContext context) => showPanel<void>(
  context,
  maxWidth: 440,
  builder: (context) => PanelBody(
    title: 'Shortcuts',
    child: Column(
      children: [
        for (final (what, keys) in _shortcuts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(what, style: MeloraText.body.copyWith(fontSize: 14.5, color: context.colors.ink2)),
                ),
                Semantics(label: keys, child: KeyCap(keys)),
              ],
            ),
          ),
      ],
    ),
  ),
);

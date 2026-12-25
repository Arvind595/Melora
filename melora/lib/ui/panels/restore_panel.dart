import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/backup.dart';
import '../../data/exporters.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/panel.dart';

/// Asks whether to add a backup to the library or to replace it, and does so.
Future<void> restoreBackup(BuildContext context, Backup backup) async {
  final app = context.app, shell = context.shell;
  final merge = await showPanel<bool>(context, builder: (_) => _ImportChoice(backup));
  if (merge == null) return;
  final summary = app.library.importAll(backup.items, backup.sets, replace: !merge);
  if (backup.settings case final settings?) app.settings.applyBackup(settings);
  app.enricher.catchUp();
  shell.say(
    merge
        ? 'Added ${summary.added}, updated ${summary.updated}'
        : 'Restored ${plural(backup.items.length, 'item')} and ${plural(backup.sets.length, 'set')}',
  );
}

class _ImportChoice extends StatelessWidget {
  const _ImportChoice(this.backup);
  final Backup backup;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final made = backup.exportedAt;
    return PanelBody(
      title: 'Restore this backup?',
      subtitle: [
        '${plural(backup.items.length, 'item')} and ${plural(backup.sets.length, 'set')}',
        if (made != null) 'from ${formatDay(made.toLocal())}',
      ].join(' '),
      actions: [
        // A file with unreadable entries must not wipe what is here.
        MeloraButton(
          'Replace my library',
          kind: ButtonKind.danger,
          onPressed: backup.skipped > 0 ? null : () => Navigator.of(context).pop(false),
        ),
        MeloraButton('Add to mine', kind: ButtonKind.primary, onPressed: () => Navigator.of(context).pop(true)),
      ],
      child: Text(
        [
          'Adding keeps everything you have. Where an item is in both, the newer edit wins and tags are combined. '
              'Replacing makes this backup your whole library${context.app.sync.isSignedIn ? ', on all your devices' : ''}.',
          if (backup.skipped > 0)
            '${plural(backup.skipped, 'entry', 'entries')} in this file can’t be read, so it can only be added.',
        ].join('\n\n'),
        style: MeloraText.body.copyWith(color: c.ink2),
      ),
    );
  }
}

/// Lets the user save the whole library as a file.
Future<void> saveBackup(BuildContext context) async {
  final app = context.app, shell = context.shell;
  final day = DateTime.now().toIso8601String().split('T').first;
  final saved = await app.bridge.saveText(
    name: 'melora-backup-$day.json',
    mime: ExportFormat.backup.mime,
    text: Backup.ofLibrary(app.library, settings: app.settings.value),
  );
  if (saved) shell.say('Backed up ${plural(app.library.length, 'item')}');
}

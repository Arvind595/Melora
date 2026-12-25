import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/api_client.dart' show appVersion;
import '../../core/format.dart';
import '../../update/updates.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/panel.dart';

/// What is new in the version that was found, and the way to get it.
Future<void> showUpdate(BuildContext context) =>
    showPanel<void>(context, maxWidth: 520, builder: (_) => const _UpdatePanel());

/// Hands the downloaded version to the system. On Windows the app has to close
/// for it, and comes back by itself.
Future<void> installUpdate(BuildContext context) async {
  final app = context.app, shell = context.shell;
  final file = app.updates.file;
  if (file == null) return;
  switch (await app.bridge.install(file)) {
    case 'started' when Platform.isWindows:
      await ServicesBinding.instance.exitApplication(AppExitType.required);
    case 'started':
      break;
    case 'permission':
      shell.say('Allow Melora to install updates, then press Install again.');
    default:
      shell.say('The update can’t be started. Get it from the download page instead.', isError: true);
  }
}

class _UpdatePanel extends StatelessWidget {
  const _UpdatePanel();

  @override
  Widget build(BuildContext context) {
    final updates = context.app.updates;
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final c = context.colors;
        final release = updates.release;
        if (release == null) {
          return PanelBody(
            title: 'Melora is up to date',
            actions: [MeloraButton('Close', onPressed: () => Navigator.of(context).pop())],
            child: Text('You have version $appVersion.', style: MeloraText.body.copyWith(color: c.ink2)),
          );
        }
        final loading = updates.status == UpdateStatus.downloading;
        return PanelBody(
          title: release.title,
          subtitle: [
            'Version ${release.version}',
            if (release.version.isBeta) 'beta',
            if (release.date case final date?) formatDay(date.toLocal()),
          ].join(', '),
          actions: [
            MeloraButton(
              loading ? 'Stop' : 'Later',
              kind: ButtonKind.ghost,
              onPressed: loading
                  ? updates.stop
                  : () {
                      updates.skip();
                      Navigator.of(context).pop();
                    },
            ),
            if (release.file == null)
              MeloraButton(
                'Open the download page',
                icon: LucideIcons.externalLink,
                kind: ButtonKind.primary,
                onPressed: () => context.openWeb('${release.page}'),
              )
            else if (updates.status == UpdateStatus.ready)
              MeloraButton(
                Platform.isWindows ? 'Restart and update' : 'Install',
                icon: LucideIcons.packageCheck,
                kind: ButtonKind.primary,
                onPressed: () => installUpdate(context),
              )
            else
              MeloraButton(
                loading ? '${(updates.progress * 100).round()}%' : 'Download, ${formatBytes(release.file!.size)}',
                icon: LucideIcons.download,
                kind: ButtonKind.primary,
                busy: loading,
                onPressed: updates.download,
              ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (loading)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: updates.progress, minHeight: 6),
                  ),
                ),
              if (updates.problem case final problem?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Text(problem, style: MeloraText.body.copyWith(color: c.warn)),
                ),
              ReleaseNotes(release.notes),
            ],
          ),
        );
      },
    );
  }
}

/// The little Markdown that release notes use: headings, lists and paragraphs.
class ReleaseNotes extends StatelessWidget {
  const ReleaseNotes(this.text, {super.key});
  final String text;

  static String _plain(String line) => line
      .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'(\*\*|__|`)(.+?)\1'), (m) => m[2]!)
      .trim();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lines = [
      for (final line in text.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '').split('\n'))
        if (line.trim().isNotEmpty) line.trimRight(),
    ];
    if (lines.isEmpty) {
      return Text('Small improvements.', style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, line) in lines.indexed)
          if (RegExp(r'^#{1,6}\s+(.*)$').firstMatch(line) case final heading?)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 14, bottom: 6),
              child: Text(_plain(heading[1]!), style: MeloraText.title.copyWith(color: c.ink)),
            )
          else if (RegExp(r'^\s*[-*+]\s+(.*)$').firstMatch(line) case final point?)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(top: 9, left: 2, right: 12),
                    decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                  ),
                  Expanded(
                    child: Text(_plain(point[1]!), style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2)),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_plain(line), style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2)),
            ),
      ],
    );
  }
}

/// One line for Settings on how things stand.
String updateLine(Updates updates) => switch (updates.status) {
  UpdateStatus.checking => 'Looking for updates…',
  UpdateStatus.downloading => 'Downloading ${updates.release?.version}, ${(updates.progress * 100).round()}%',
  UpdateStatus.failed => updates.problem ?? 'That didn’t work.',
  UpdateStatus.available || UpdateStatus.ready => 'Version ${updates.release?.version} is here',
  UpdateStatus.idle || UpdateStatus.upToDate => switch (updates.lastCheck) {
    final last? => 'Up to date. Checked ${relativeTime(last.millisecondsSinceEpoch)}.',
    null => 'Not checked yet',
  },
};

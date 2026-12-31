import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/exporters.dart';
import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/panel.dart';

/// Turns items into a playlist file, a page of links, a spreadsheet or a backup.
Future<void> showExportPanel(
  BuildContext context, {
  required String name,
  required List<LibraryItem> items,
  MusicSet? set,
}) => showPanel<void>(
  context,
  maxWidth: 520,
  builder: (_) => _ExportPanel(name: name, items: items, set: set),
);

class _ExportPanel extends StatefulWidget {
  const _ExportPanel({required this.name, required this.items, required this.set});
  final String name;
  final List<LibraryItem> items;
  final MusicSet? set;

  @override
  State<_ExportPanel> createState() => _ExportPanelState();
}

class _ExportPanelState extends State<_ExportPanel> {
  static const _groups = [
    ('For another app', [ExportFormat.xspf, ExportFormat.m3u, ExportFormat.text, ExportFormat.jspf]),
    ('To share', [ExportFormat.html, ExportFormat.links]),
    ('To keep', [ExportFormat.csv, ExportFormat.backup]),
  ];

  // Without songs a playlist would be empty.
  late ExportFormat _format = widget.items.any((i) => i.type == ItemType.song) ? ExportFormat.xspf : ExportFormat.html;
  late String _service = context.app.settings.value.defaultService;
  bool _busy = false;

  String _build() => Exporter(
    name: widget.name,
    items: widget.items,
    set: widget.set,
    prefs: context.app.settings.value.links,
    serviceId: _service,
  ).build(_format);

  Future<void> _save() async {
    final shell = context.shell, navigator = Navigator.of(context);
    setState(() => _busy = true);
    final file = '${safeFileName(widget.name)}.${_format.extension}';
    final saved = await context.app.bridge.saveText(name: file, mime: _format.mime, text: _build());
    if (!mounted) return;
    setState(() => _busy = false);
    if (!saved) return;
    navigator.pop();
    shell.say('Saved $file');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final players = context.app.settings.value.links.enabled(players: true);
    final service = players.where((s) => s.id == _service).firstOrNull ?? players.firstOrNull;
    final songs = widget.items.where((i) => i.type == ItemType.song).length;
    final left = _format.songsOnly ? widget.items.length - songs : 0;
    final empty = _format.songsOnly ? songs == 0 : widget.items.isEmpty;
    return PanelBody(
      title: 'Export',
      subtitle: '${widget.name}, ${plural(widget.items.length, 'item')}',
      actions: [
        if (_format.copyable)
          MeloraButton(
            'Copy',
            icon: LucideIcons.copy,
            onPressed: empty ? null : () => context.copyText(_build(), 'Copied'),
          ),
        MeloraButton(
          'Save file',
          icon: LucideIcons.download,
          kind: ButtonKind.primary,
          busy: _busy,
          onPressed: empty ? null : _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 20,
        children: [
          for (final (title, formats) in _groups)
            Labelled(
              title,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final format in formats)
                    MeloraChip(
                      format.label,
                      selected: format == _format,
                      onTap: () => setState(() => _format = format),
                    ),
                ],
              ),
            ),
          AnimatedSize(
            duration: context.motion(220),
            curve: MeloraCurves.emphasized,
            alignment: Alignment.topCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(16)),
              child: Text(
                [
                  _format.help(service?.name ?? 'music service'),
                  if (empty)
                    'There ${_format.songsOnly ? 'are no songs' : 'is nothing'} to put in it yet.'
                  else if (left > 0)
                    'Playlists hold songs only, so ${plural(left, 'other item')} will be left out.',
                ].join(' '),
                style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2),
              ),
            ),
          ),
          if (_format.usesService && players.length > 1 && widget.items.any((i) => i.type.isMusic))
            Labelled(
              'Links go to',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final player in players)
                    MeloraChip(
                      player.name,
                      dot: Color(player.color),
                      selected: player.id == service?.id,
                      onTap: () => setState(() => _service = player.id),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/api_client.dart' show catalogMessage;
import '../../catalog/request_queue.dart';
import '../../core/format.dart';
import '../../import/import_job.dart';
import '../../import/link_reader.dart';
import '../../models/described.dart';
import '../../models/music.dart';
import '../../share/share_code.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../shell/shell_controller.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/cover.dart';
import '../widgets/disc.dart';
import '../widgets/menu.dart';
import '../widgets/panel.dart';
import 'set_form.dart';

/// Takes in something shared from another app. A song or movie goes straight into
/// a set when one was picked in the share sheet, or when the user turned that on.
/// Everything else is shown first.
Future<void> receiveShared(BuildContext context, String text, {String? subject, String? setId}) async {
  final app = context.app, shell = context.shell;
  if (ShareCode.read(text) case final music?) return receiveMusic(context, music);
  if (LinkReader.linkIn(text) == null || LinkReader.isListOfLinks(text)) {
    // Words without a link are something to look for, or a list.
    if (text.trim().contains('\n')) {
      unawaited(app.imports.openText(text));
      shell.go(Section.import);
    } else if (text.trim().isNotEmpty) {
      shell.searchFor(text.trim());
    }
    return;
  }
  final set = app.library.set(setId ?? app.settings.value.shareSetId ?? '');
  if (set == null) {
    await showPanel<void>(
      context,
      builder: (_) => _IncomingPanel(text: text, subject: subject),
    );
    return;
  }

  shell.say('Adding to ${set.name}…');
  try {
    final list = await app.imports.peek(text, subject: subject);
    if (list.isPlaylist) {
      // Many songs at once deserve a look before they are saved.
      app.imports.start([list], into: set);
      shell.go(Section.import);
      return;
    }
    final row = await app.imports.lookUp(list);
    final entity = row.entity;
    if (entity == null || !row.include || row.certainty == Certainty.likely) {
      if (!context.mounted) return;
      await showPanel<void>(
        context,
        builder: (_) => _IncomingPanel(text: text, found: row),
      );
      return;
    }
    final saved = app.library.savedVersionOf(entity) ?? app.library.save(entity);
    final added = app.library.addToSet(set.id, [saved.key]) > 0;
    app.enricher.add([saved.key]);
    if (added) app.confirm();
    shell.say(
      added ? 'Added “${saved.title}” to ${set.name}' : '“${saved.title}” is already in ${set.name}',
      action: added ? 'Undo' : 'Show',
      onAction: added ? () => app.library.removeFromSet(set.id, [saved.key]) : () => shell.openSet(set.id),
    );
  } on Object catch (error) {
    shell.say(error is LinkException ? error.message : catalogMessage(error), isError: true);
  }
}

/// Takes in a set or library from another Melora, after asking.
Future<void> receiveMusic(BuildContext context, SharedMusic music) =>
    showPanel<void>(context, builder: (_) => _MusicPanel(music));

class _MusicPanel extends StatelessWidget {
  const _MusicPanel(this.music);
  final SharedMusic music;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    int count(ItemType type) => music.items.where((i) => i.entity.type == type).length;
    return PanelBody(
      title: music.title,
      subtitle: 'Shared from Melora',
      actions: [
        MeloraButton('Not now', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop()),
        MeloraButton(
          'Import it',
          icon: LucideIcons.listMusic,
          kind: ButtonKind.primary,
          onPressed: () {
            final app = context.app, shell = context.shell;
            Navigator.of(context).pop();
            app.imports.openShared(music);
            shell.go(Section.import);
          },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          if (music.about.isNotEmpty) Text(music.about, style: MeloraText.body.copyWith(color: c.ink2)),
          Text(
            [
              for (final type in ItemType.values)
                if (count(type) > 0) plural(count(type), type.word),
              if (music.sets.isNotEmpty) plural(music.sets.length, 'set'),
            ].join(', '),
            style: MeloraText.body.copyWith(color: c.ink),
          ),
          if (music.sets.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final set in music.sets.take(12)) MeloraChip(set.name, dot: Color(set.color))],
            ),
          Text('You can look through everything before it is saved.', style: MeloraText.meta.copyWith(color: c.ink3)),
        ],
      ),
    );
  }
}

class _IncomingPanel extends StatefulWidget {
  const _IncomingPanel({required this.text, this.subject, this.found});
  final String text;
  final String? subject;

  /// When it has been looked up already.
  final ImportRow? found;

  @override
  State<_IncomingPanel> createState() => _IncomingPanelState();
}

class _IncomingPanelState extends State<_IncomingPanel> {
  final _cancel = CancelToken();
  late final _from = LinkReader.nameOf(LinkReader.linkIn(widget.text) ?? '');
  DescribedList? _list;
  late ImportRow? _row = widget.found;
  String? _problem;
  final _sets = <String>{};
  bool _always = false;

  @override
  void initState() {
    super.initState();
    if (_row == null) unawaited(_read());
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    final imports = context.app.imports;
    try {
      final list = await imports.peek(widget.text, subject: widget.subject, cancel: _cancel);
      if (!mounted) return;
      setState(() => _list = list);
      if (list.isPlaylist) return;
      final row = await imports.lookUp(list, cancel: _cancel);
      if (mounted) setState(() => _row = row);
    } on CancelledException {
      return;
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        if (_list case final list? when !list.isPlaylist && list.items.first.title.isNotEmpty) {
          // The catalog can't be reached, but what the app said is enough.
          _row = ImportRow(list.items.first, list)..done = true;
        } else {
          _problem = error is LinkException ? error.message : catalogMessage(error);
        }
      });
    }
  }

  void _save() {
    final app = context.app, shell = context.shell;
    final entity = _row!.entity!;
    final item = app.library.savedVersionOf(entity) ?? app.library.save(entity);
    for (final id in _sets) {
      app.library.addToSet(id, [item.key]);
    }
    if (_always && _sets.length == 1) app.settings.update((s) => s.copyWith(shareSetId: () => _sets.first));
    app
      ..enricher.add([item.key])
      ..confirm();
    Navigator.of(context).pop();
    final names = [for (final id in _sets) ?app.library.set(id)?.name];
    shell.say(
      names.isEmpty ? 'Saved “${item.title}”' : 'Saved “${item.title}” to ${names.join(', ')}',
      action: 'Show',
      onAction: () => shell.openEntity(item.entity),
    );
  }

  void _review() {
    final app = context.app, shell = context.shell;
    app.imports.start([_list!]);
    Navigator.of(context).pop();
    shell.go(Section.import);
  }

  @override
  Widget build(BuildContext context) {
    final row = _row, list = _list;
    return AnimatedSize(
      duration: context.motion(260),
      curve: MeloraCurves.emphasized,
      alignment: Alignment.topCenter,
      child: _problem != null
          ? PanelBody(
              title: list == null ? 'Couldn’t read that link' : 'Couldn’t look it up',
              actions: [MeloraButton('Close', onPressed: () => Navigator.of(context).pop())],
              child: Text(_problem!, style: MeloraText.body.copyWith(color: context.colors.ink2)),
            )
          : list != null && list.isPlaylist
          ? _playlist(context, list)
          : row != null
          ? _single(context, row)
          : PanelBody(
              title: 'From $_from',
              child: Row(
                children: [
                  const SpinningDisc(size: 46),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      list == null || list.items.first.title.isEmpty
                          ? 'Reading the link'
                          : 'Looking up ${list.items.first.fullName}',
                      style: MeloraText.body.copyWith(color: context.colors.ink2),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _playlist(BuildContext context, DescribedList list) {
    final c = context.colors;
    return PanelBody(
      title: list.title ?? 'A playlist',
      subtitle: '${plural(list.total ?? list.items.length, 'song')} on ${list.source}',
      actions: [
        MeloraButton('Not now', kind: ButtonKind.ghost, onPressed: () => Navigator.of(context).pop()),
        MeloraButton('Import it', icon: LucideIcons.listMusic, kind: ButtonKind.primary, onPressed: _review),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          for (final one in list.items.take(5))
            Text(
              one.fullName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2),
            ),
          if (list.items.length > 5)
            Text('and ${list.items.length - 5} more', style: MeloraText.meta.copyWith(color: c.ink3)),
        ],
      ),
    );
  }

  Widget _single(BuildContext context, ImportRow row) {
    final c = context.colors;
    final library = context.app.library;
    final entity = row.entity!;
    final saved = library.savedVersionOf(entity);
    final note = switch (row.certainty) {
      Certainty.sure => null,
      Certainty.likely => 'Is this the one? $_from calls it “${row.source.fullName}”.',
      Certainty.asWritten => 'The music database doesn’t know this one, so it is saved the way $_from describes it.',
    };
    return PanelBody(
      title: saved == null ? 'Save to Melora' : 'Already in your library',
      actions: [
        MeloraButton(
          'Details',
          kind: ButtonKind.ghost,
          onPressed: () {
            final shell = context.shell;
            Navigator.of(context).pop();
            shell.openEntity(saved?.entity ?? entity);
          },
        ),
        MeloraButton(
          saved == null ? 'Save' : 'Done',
          icon: saved == null ? LucideIcons.heart : LucideIcons.check,
          kind: ButtonKind.primary,
          onPressed: _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 18,
        children: [
          Row(
            children: [
              SizedBox(width: 84, child: Cover(entity, full: true)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MeloraText.heading.copyWith(color: c.ink),
                    ),
                    const SizedBox(height: 3),
                    Text(describe(entity), style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink3)),
                    if (row.candidates.length > 1)
                      Builder(
                        builder: (context) => Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: MeloraButton(
                            'Not this one?',
                            small: true,
                            onPressed: () =>
                                showCandidates(context, row, (choice) => setState(() => row.choice = choice)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (note != null) Text(note, style: MeloraText.body.copyWith(fontSize: 14, color: c.ink2)),
          Labelled(
            'Add to sets',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final set in library.sets.reversed)
                  MeloraChip(
                    set.name,
                    dot: Color(set.color),
                    selected: _sets.contains(set.id) || (saved != null && set.itemKeys.contains(saved.key)),
                    onTap: () => setState(() => _sets.contains(set.id) ? _sets.remove(set.id) : _sets.add(set.id)),
                  ),
                MeloraChip(
                  'New set',
                  icon: LucideIcons.plus,
                  onTap: () async {
                    final set = await showSetForm(context);
                    if (set != null && mounted) setState(() => _sets.add(set.id));
                  },
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: context.motion(220),
            alignment: Alignment.topCenter,
            child: _sets.length != 1
                ? const SizedBox(width: double.infinity)
                : MergeSemantics(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _always = !_always),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Playlist mode', style: MeloraText.title.copyWith(color: c.ink)),
                                const SizedBox(height: 2),
                                Text(
                                  'What you share next goes straight into ${library.set(_sets.first)?.name}.',
                                  style: MeloraText.meta.copyWith(color: c.ink3, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Switch(value: _always, onChanged: (on) => setState(() => _always = on)),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The other possible matches, and the way out: keeping what the source said.
Future<void> showCandidates(BuildContext context, ImportRow row, ValueChanged<int> onChoose) => showMeloraMenu(
  context,
  entries: [
    for (final (i, candidate) in row.candidates.indexed)
      MenuEntry(
        null,
        candidate.entity.title,
        () => onChoose(i),
        leading: SizedBox.square(dimension: 34, child: Cover(candidate.entity)),
        about: [
          describe(candidate.entity),
          ?candidate.entity.disambiguation,
          if (candidate.entity case Song(:final lengthMs?)) formatDuration(lengthMs),
        ].join(', '),
        checked: i == row.choice,
      ),
    if (row.source.title.isNotEmpty)
      MenuEntry(LucideIcons.textQuote, 'Keep it as written', () => onChoose(-1), checked: row.choice < 0),
  ],
);

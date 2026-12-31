import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/text.dart';
import '../../import/import_center.dart';
import '../../import/import_job.dart';
import '../../import/link_reader.dart';
import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../panels/import_guide.dart';
import '../panels/incoming_panel.dart';
import '../panels/restore_panel.dart';
import '../shell/shell_controller.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/cover.dart';
import '../widgets/disc.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/states.dart';
import 'scan_page.dart';

/// Brings things in from other apps: a link, a list, or a file. Whatever it is,
/// the matches can be checked before anything is saved.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key});

  @override
  State<ImportPage> createState() => _ImportPageState();
}

/// Lets the user pick a file and starts importing it.
Future<void> importFile(BuildContext context) async {
  final app = context.app, shell = context.shell;
  try {
    final file = await app.bridge.openFile(
      kind: 'Lists',
      extensions: const ['csv', 'txt', 'json', 'zip', 'xml', 'm3u', 'm3u8', 'pls', 'xspf', 'jspf', 'wpl', 'tsv'],
    );
    if (file == null || !context.mounted) return;
    if (isPicture(file)) return await takePicture(context, file);
    final backup = app.imports.openFile(file.name, file.bytes, order: app.settings.value.importOrder);
    if (backup != null && context.mounted) await restoreBackup(context, backup);
  } on PlatformException catch (error) {
    shell.say(error.message ?? 'That file can’t be opened.', isError: true);
  }
}

class _ImportPageState extends State<ImportPage> {
  final _text = TextEditingController();
  ItemType _type = ItemType.song;

  late final ImportCenter _imports = context.app.imports;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _isLink => LinkReader.isLink(_text.text);

  int get _count =>
      _isLink ? 1 : parseImportText(_text.text, order: _type.hasCredit ? LineOrder.artistTitle : null).length;

  void _start() {
    unawaited(_imports.openText(_text.text, type: _type, order: context.app.settings.value.importOrder));
    _text.clear();
    setState(() {});
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted || text.isEmpty) return;
    setState(() => _text.text = text);
    // A link says all there is to say.
    if (_isLink) _start();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([context.app.settings, context.app.library, _imports]),
    builder: (context, _) {
      final job = _imports.job;
      return MeloraPage(
        title: job == null ? 'Import' : 'Check the list',
        topRequests: context.shell.topRequests(Section.import),
        slivers: job != null
            ? [ImportReview(job, key: ObjectKey(job))]
            : _imports.readingFrom != null
            ? [_reading(context)]
            : _sources(context),
      );
    },
  );

  Widget _reading(BuildContext context) => PageSection(
    child: Pane(
      padding: const EdgeInsets.all(26),
      child: Row(
        children: [
          const SpinningDisc(size: 58),
          const SizedBox(width: 20),
          Expanded(
            child: Text(
              'Reading from ${_imports.readingFrom}',
              style: MeloraText.title.copyWith(color: context.colors.ink),
            ),
          ),
          MeloraButton('Cancel', small: true, onPressed: _imports.clear),
        ],
      ),
    ),
  );

  List<Widget> _sources(BuildContext context) {
    final c = context.colors;
    final settings = context.app.settings;
    final phone = Theme.of(context).platform == TargetPlatform.android;
    final set = context.app.library.set(settings.value.shareSetId ?? '');
    final count = _text.text.trim().isEmpty ? 0 : _count;
    final isList = count > 0 && !_isLink;
    final oneTitle = switch (_type) {
      ItemType.movie => 'One movie per line, with the year if you know it: Dune\u00a0(2021)',
      ItemType.show => 'One TV show per line, with the year if you know it: Severance\u00a0(2022)',
      _ => null,
    };
    return [
      PageSection(
        bottom: 22,
        child: Text(
          phone
              ? 'Share a song or playlist from any music app, or a movie or TV show from IMDb, and choose Melora. '
                    'Or start here.'
              : 'Paste a link to a song, playlist, movie or TV show, or a list of them, '
                    'or drop a file anywhere in this window.',
          style: MeloraText.body.copyWith(fontSize: 16.5, color: c.ink2),
        ),
      ),
      if (_imports.problem case final problem?)
        PageSection(bottom: 18, child: ErrorNote(problem, icon: LucideIcons.unlink)),
      if (set != null)
        PageSection(
          bottom: 18,
          child: Pane(
            radius: 18,
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: Color(set.color), borderRadius: BorderRadius.circular(4)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Playlist mode is on. What you share goes straight into ${set.name}.',
                    style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink),
                  ),
                ),
                const SizedBox(width: 10),
                MeloraButton(
                  'Turn off',
                  small: true,
                  onPressed: () => settings.update((s) => s.copyWith(shareSetId: () => null)),
                ),
              ],
            ),
          ),
        ),
      PageSection(
        bottom: 30,
        child: Pane(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _text,
                minLines: isList ? 6 : 3,
                maxLines: 14,
                autocorrect: false,
                onChanged: (_) {
                  _imports.forgetProblem();
                  setState(() {});
                },
                style: MeloraText.body.copyWith(color: c.ink, height: 1.6),
                decoration: InputDecoration(
                  hintText:
                      oneTitle ??
                      (phone
                          ? 'Paste a link or a list'
                          : 'https://open.spotify.com/playlist/…\nor one song per line: Queen - Bohemian Rhapsody\n'
                                'or one movie per line: Dune (2021)'),
                  hintMaxLines: 3,
                  contentPadding: const EdgeInsets.all(18),
                ),
              ),
              AnimatedSize(
                duration: context.motion(240),
                curve: MeloraCurves.emphasized,
                alignment: Alignment.topCenter,
                child: !isList
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Wrap(
                          spacing: 14,
                          runSpacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Segmented<ItemType>(
                              label: 'What the list holds',
                              value: _type,
                              onChanged: (type) => setState(() => _type = type),
                              options: [
                                for (final type in ItemType.values)
                                  (value: type, label: type.many, count: null, icon: null),
                              ],
                            ),
                            if (_type.hasCredit)
                              Segmented<LineOrder>(
                                label: 'Order on each line',
                                value: settings.value.importOrder,
                                onChanged: (order) => settings.update((s) => s.copyWith(importOrder: order)),
                                options: [
                                  for (final order in LineOrder.values)
                                    (value: order, label: order.label, count: null, icon: null),
                                ],
                              ),
                            // The field is full by now, so its hint can't be seen.
                            if (oneTitle != null) Text(oneTitle, style: MeloraText.meta.copyWith(color: c.ink3)),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (count == 0)
                    MeloraButton('Paste', icon: LucideIcons.clipboardPaste, kind: ButtonKind.primary, onPressed: _paste)
                  else
                    MeloraButton(
                      isList ? 'Look up ${plural(count, _type.word)}' : 'Read the link',
                      icon: isList ? LucideIcons.search : LucideIcons.link,
                      kind: ButtonKind.primary,
                      onPressed: _start,
                    ),
                  MeloraButton('Choose a file', icon: LucideIcons.fileMusic, onPressed: () => importFile(context)),
                  MeloraButton('Scan a code', icon: LucideIcons.scanQrCode, onPressed: () => showScanner(context)),
                ],
              ),
            ],
          ),
        ),
      ),
      PageSection(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('From your other apps'),
            LayoutBuilder(
              builder: (context, box) {
                const gap = 10.0;
                final columns = (box.maxWidth / 210).floor().clamp(2, 5);
                final width = (box.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final guide in ImportGuide.all)
                      SizedBox(
                        width: width,
                        child: Pressable(
                          onTap: () => showImportGuide(context, guide),
                          radius: 16,
                          builder: (context, states) => Pane(
                            radius: 16,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                            child: Row(
                              children: [
                                AnimatedScale(
                                  scale: states.hovered ? 1.1 : 1,
                                  duration: context.motion(160),
                                  child: GuideBadge(guide),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    guide.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MeloraText.label.copyWith(color: c.ink),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ];
  }
}

enum _Show { all, check, missing }

/// What to call the rows together: "song", or "item" when they are of several kinds.
String _wordFor(Iterable<ImportRow> rows) {
  final types = {for (final row in rows) row.entity?.type ?? row.source.type};
  return types.length == 1 ? types.single.word : 'item';
}

/// The matches of an import, to look over and correct before they are saved.
class ImportReview extends StatefulWidget {
  const ImportReview(this.job, {super.key});
  final ImportJob job;

  @override
  State<ImportReview> createState() => _ImportReviewState();
}

class _ImportReviewState extends State<ImportReview> {
  final _tag = TextEditingController();
  late final _names = {for (final list in _job.lists) list: TextEditingController(text: list.title ?? '')};
  _Show _show = _Show.all;
  late bool _makeSets = _job.hasPlaylists && _job.target == null;
  String? _setId;

  ImportJob get _job => widget.job;

  @override
  void dispose() {
    _tag.dispose();
    for (final name in _names.values) {
      name.dispose();
    }
    super.dispose();
  }

  void _save() {
    final app = context.app, shell = context.shell;
    final word = _wordFor(_job.ready);
    final result = _job.save(
      app.library,
      tags: parseTags(_tag.text),
      makeSets: _makeSets,
      names: {
        for (final MapEntry(key: list, value: name) in _names.entries)
          if (name.text.trim().isNotEmpty) list: name.text.trim(),
      },
      into: _setId,
    );
    app
      ..confirm()
      ..enricher.add(result.keys)
      ..imports.clear();
    final sets = result.sets;
    final saved = 'Saved ${plural(result.keys.length, word)}';
    shell.say(
      switch (sets) {
        [] => saved,
        [final set] => '$saved to ${set.name}',
        _ => '$saved in ${plural(sets.length, 'set')}',
      },
      action: 'Show',
      onAction: () => switch (sets.length) {
        0 => shell.openLibrary(const LibraryFilter()),
        1 => shell.openSet(sets.single.id),
        _ => shell.go(Section.sets),
      },
    );
    if (sets.length == 1) shell.openSet(sets.single.id);
  }

  bool _isShown(ImportRow row) => switch (_show) {
    _Show.all => true,
    _Show.check => row.done && row.certainty == Certainty.likely,
    _Show.missing => row.done && row.certainty == Certainty.asWritten,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _job,
    builder: (context, _) {
      final rows = [
        for (final row in _job.rows)
          if (_isShown(row)) row,
      ];
      final several = _job.lists.length > 1;
      return SliverMainAxisGroup(
        slivers: [
          PageSection(bottom: 18, child: _head(context)),
          SliverSection(
            bottom: 26,
            sliver: SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, i) {
                final row = rows[i];
                final first = several && (i == 0 || rows[i - 1].list != row.list);
                return Column(
                  key: ObjectKey(row),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (first)
                      Padding(
                        padding: EdgeInsets.fromLTRB(4, i == 0 ? 0 : 20, 4, 12),
                        child: Text(
                          row.list.title ?? 'Songs',
                          style: MeloraText.heading.copyWith(color: context.colors.ink),
                        ),
                      ),
                    _Row(job: _job, row: row),
                  ],
                );
              },
            ),
          ),
          PageSection(child: _finish(context)),
        ],
      );
    },
  );

  Widget _head(BuildContext context) {
    final c = context.colors;
    final all = _job.rows.length, done = _job.done;
    final running = _job.isRunning;
    final list = _job.lists.length == 1 ? _job.lists.single : null;
    int count(_Show show) => show == _Show.all
        ? all
        : _job.rows
              .where((r) => r.done && r.certainty == (show == _Show.check ? Certainty.likely : Certainty.asWritten))
              .length;
    final words = running
        ? 'Looked up $done of $all, about ${_time(_job.secondsLeft)} left'
        : _job.ready.length == all
        ? 'All ${plural(all, _wordFor(_job.rows))} ready'
        : '${_job.ready.length} of $all ready';
    final left = _job.target == null ? null : 'New since last time, for ${_job.target!.name}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (list?.title ?? left case final title?)
          Text(
            [title, if (list?.source case final source? when left == null && source != title) 'from $source'].join(' '),
            style: MeloraText.body.copyWith(fontSize: 16.5, color: c.ink2),
          ),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder(
            tween: Tween(end: all == 0 ? 1.0 : done / all),
            duration: context.motion(500),
            curve: Curves.easeOut,
            builder: (context, value, _) => LinearProgressIndicator(value: value, minHeight: 6),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: !running,
                child: Text(words, style: MeloraText.body.copyWith(color: c.ink2)),
              ),
            ),
            if (running)
              MeloraButton('Stop', small: true, onPressed: _job.stop)
            else ...[
              if (_job.failed > 0 || done < all)
                MeloraButton(done < all ? 'Go on' : 'Try again', small: true, onPressed: _job.run),
              const SizedBox(width: 8),
              MeloraButton('Discard', small: true, kind: ButtonKind.ghost, onPressed: context.app.imports.clear),
            ],
          ],
        ),
        if (list != null && list.isCut) ...[
          const SizedBox(height: 14),
          ErrorNote(
            list.source == 'Spotify'
                ? 'Spotify shows the first ${list.items.length} of ${list.total} songs. To get all of them, select them '
                      'in Spotify on a computer with Ctrl+A, copy with Ctrl+C, and paste here.'
                : '${list.source} shows the first ${list.items.length} of ${list.total} songs. '
                      'Export the playlist as a file to get all of them.',
            icon: LucideIcons.info,
          ),
        ],
        if (count(_Show.check) + count(_Show.missing) > 0) ...[
          const SizedBox(height: 16),
          Segmented<_Show>(
            label: 'What to show',
            value: _show,
            onChanged: (show) => setState(() => _show = show),
            options: [
              (value: _Show.all, label: 'All', count: all, icon: null),
              if (count(_Show.check) > 0 || _show == _Show.check)
                (value: _Show.check, label: 'To check', count: count(_Show.check), icon: null),
              if (count(_Show.missing) > 0 || _show == _Show.missing)
                (value: _Show.missing, label: 'Not found', count: count(_Show.missing), icon: null),
            ],
          ),
        ],
      ],
    );
  }

  static String _time(int seconds) => seconds < 90 ? plural(seconds, 'second') : '${(seconds / 60).round()} minutes';

  Widget _finish(BuildContext context) {
    final library = context.app.library;
    final ready = _job.ready.length;
    final playlists = _job.lists.where((l) => l.isPlaylist).toList();
    return Pane(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 20,
        children: [
          if (playlists.isNotEmpty && _job.target == null)
            Segmented<bool>(
              label: 'Where they go',
              value: _makeSets,
              onChanged: (make) => setState(() => _makeSets = make),
              options: [
                (value: true, label: playlists.length == 1 ? 'Make a set' : 'Make a set each', count: null, icon: null),
                (value: false, label: 'Library only', count: null, icon: null),
              ],
            ),
          if (_makeSets && playlists.length == 1)
            Labelled(
              'Name of the set',
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: TextField(
                  controller: _names[playlists.single],
                  decoration: const InputDecoration(hintText: 'Imported'),
                ),
              ),
            ),
          if (!_makeSets && _job.target == null && library.sets.isNotEmpty)
            Labelled(
              'Put them in a set (optional)',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final set in library.sets)
                    MeloraChip(
                      set.name,
                      dot: Color(set.color),
                      selected: _setId == set.id,
                      onTap: () => setState(() => _setId = _setId == set.id ? null : set.id),
                    ),
                ],
              ),
            ),
          Labelled(
            'Tag them (optional)',
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: TextField(
                controller: _tag,
                decoration: const InputDecoration(hintText: 'road trip'),
              ),
            ),
          ),
          MeloraButton(
            ready == 0 ? 'Nothing to save' : 'Save ${plural(ready, 'item')}',
            icon: LucideIcons.heart,
            kind: ButtonKind.primary,
            onPressed: ready == 0 ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.job, required this.row});
  final ImportJob job;
  final ImportRow row;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final entity = row.entity;
    final source = row.source, type = source.type;
    // With the year for movies and shows.
    final said = source.title.isEmpty ? source.url ?? 'Unknown ${type.word}' : source.asEntity().fullName;
    final about = row.done && entity != null
        ? [describe(entity), if (entity case Song(:final album?)) album].join(', ')
        : type.isMusic
        ? source.credit
        : source.date ?? '';
    final saved = entity != null && row.done && context.app.library.savedVersionOf(entity) != null;
    final (icon, note, color) = switch (row) {
      ImportRow(done: false) => (null, null, c.ink3),
      ImportRow(:final problem?) => (LucideIcons.circleAlert, problem, c.warn),
      ImportRow(certainty: Certainty.likely) => (LucideIcons.circleHelp, 'Is this “$said”?', c.warn),
      ImportRow(certainty: Certainty.asWritten) => (
        LucideIcons.textQuote,
        'Not found. ${row.include ? 'Saved as written.' : 'Left out.'}',
        c.ink3,
      ),
      _ when saved => (LucideIcons.heart, 'Already in your library', c.saved),
      _ => (null, null, c.good),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedOpacity(
        duration: context.motion(200),
        opacity: row.done && !row.include ? 0.6 : 1,
        child: Pane(
          radius: 16,
          padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
          child: Row(
            children: [
              Checkbox(
                value: row.include,
                semanticLabel: 'Import $said',
                onChanged: !row.done || entity == null ? null : (value) => job.include(row, value: value ?? false),
              ),
              SizedBox.square(
                dimension: 48,
                child: AnimatedSwitcher(
                  duration: context.motion(300),
                  child: row.done && entity != null
                      ? Cover(entity, key: ValueKey(entity.key))
                      : AspectRatio(
                          aspectRatio: Cover.ratioOf(type),
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(5)),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              // A code from another Melora holds only numbers. The catalog has the names.
              if (!row.done && source.title.isEmpty && source.url == null)
                const Expanded(child: LineSkeletons())
              else
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.done && entity != null
                            ? entity.title
                            : source.title.isEmpty
                            ? said
                            : source.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MeloraText.title.copyWith(color: row.done ? c.ink : c.ink2),
                      ),
                      if (about.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            about,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MeloraText.meta.copyWith(color: c.ink3),
                          ),
                        ),
                      if (note != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1.5),
                                child: Icon(icon, size: 13, color: color),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  note,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: MeloraText.meta.copyWith(fontSize: 12.5, color: c.ink2),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              if (row.candidates.length > 1 || (row.candidates.isNotEmpty && row.choice < 0))
                Builder(
                  builder: (context) => MeloraButton(
                    'Change',
                    small: true,
                    kind: ButtonKind.ghost,
                    onPressed: () => showCandidates(context, row, (choice) => job.choose(row, choice)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

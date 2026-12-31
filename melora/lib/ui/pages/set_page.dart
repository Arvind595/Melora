import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/cover_art.dart';
import '../../core/format.dart';
import '../../import/link_reader.dart';
import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../panels/export_panel.dart';
import '../panels/set_form.dart';
import '../panels/share_panel.dart';
import '../shell/shell_controller.dart';
import '../theme/ambience.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/crate_art.dart';
import '../widgets/items.dart';
import '../widgets/menu.dart';
import '../widgets/page.dart';
import '../widgets/states.dart';

class SetPage extends StatefulWidget {
  const SetPage({required this.id, this.heroTag, super.key});
  final String id;
  final Object? heroTag;

  @override
  State<SetPage> createState() => _SetPageState();
}

class _SetPageState extends State<SetPage> {
  bool _ordering = false, _checking = false;

  /// Reads the playlist this set came from again.
  Future<void> _checkForNew(MusicSet set, String link) async {
    final imports = context.app.imports, shell = context.shell;
    final from = LinkReader.nameOf(link);
    setState(() => _checking = true);
    await imports.openLink(link, into: set);
    if (!mounted) return;
    setState(() => _checking = false);
    if (imports.problem case final problem?) {
      imports.clear();
      shell.say(problem, isError: true);
    } else if (imports.job?.rows.isEmpty ?? true) {
      imports.clear();
      shell.say('Nothing new on $from');
    } else {
      shell.go(Section.import);
    }
  }

  void _delete(MusicSet set) {
    final library = context.app.library, shell = context.shell;
    Navigator.of(context).pop();
    library.deleteSet(set.id);
    shell.say('Deleted “${set.name}”', action: 'Undo', onAction: () => library.restoreSet(set));
  }

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final set = library.set(widget.id);
        if (set == null) {
          return const MeloraPage(
            title: 'Set',
            slivers: [
              PageSection(
                child: EmptyState(
                  icon: LucideIcons.layers,
                  title: 'This set is gone',
                  text: 'It was deleted, perhaps on another device.',
                ),
              ),
            ],
          );
        }
        final items = library.itemsIn(set);
        final color = Color(set.color);
        final covers = [
          for (final item in items)
            if (coverUrls(item.entity) case final urls when urls.isNotEmpty) urls,
        ];
        return Mood(
          scene: Scene(color, covers: covers.take(4).toList()),
          child: MeloraPage(
            title: set.name,
            showTitle: false,
            slivers: [
              PageSection(bottom: 26, child: _header(context, set, items)),
              if (items.isEmpty)
                PageSection(
                  child: EmptyState(
                    icon: LucideIcons.listPlus,
                    title: 'Nothing in here yet',
                    text: context.isCompact
                        ? 'Open anything in your library and press this set under Yours, or select several and add them together.'
                        : 'Drag anything onto this set in the sidebar, or press it under Yours on any item’s page.',
                    actions: [
                      MeloraButton(
                        'Go to library',
                        kind: ButtonKind.primary,
                        onPressed: () => context.shell.openLibrary(const LibraryFilter()),
                      ),
                    ],
                  ),
                )
              else
                SliverSection(
                  sliver: SliverReorderableList(
                    itemCount: items.length,
                    itemExtent: EntityRow.height,
                    onReorderItem: (from, to) {
                      // Positions are counted among the items that are shown.
                      final keys = set.itemKeys;
                      library.moveInSet(set.id, keys.indexOf(items[from].key), keys.indexOf(items[to].key));
                      context.app.tick();
                    },
                    onReorderStart: (_) => context.app.tick(),
                    proxyDecorator: (child, _, animation) => AnimatedBuilder(
                      animation: animation,
                      builder: (context, child) => Material(
                        color: context.colors.raised,
                        elevation: 12 * animation.value,
                        shadowColor: context.colors.shadow,
                        borderRadius: BorderRadius.circular(14),
                        child: child,
                      ),
                      child: child,
                    ),
                    itemBuilder: (context, i) => EntityRow(
                      items[i].entity,
                      key: ValueKey(items[i].key),
                      place: 'set',
                      handle: _ordering
                          ? ReorderableDragStartListener(
                              index: i,
                              child: Semantics(
                                label: 'Move “${items[i].title}”',
                                child: const MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(4, 18, 14, 18),
                                    child: Icon(LucideIcons.gripVertical, size: 18),
                                  ),
                                ),
                              ),
                            )
                          : null,
                      menuExtra: [
                        MenuEntry(LucideIcons.listX, 'Remove from this set', () {
                          final removal = library.removeFromSet(set.id, [items[i].key]);
                          context.shell.say(
                            'Removed “${items[i].title}” from ${set.name}',
                            action: 'Undo',
                            onAction: () => library.restore(removal),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, MusicSet set, List<LibraryItem> items) {
    final c = context.colors;
    final compact = context.isCompact;
    final length = items.fold(
      0,
      (sum, item) =>
          sum +
          switch (item.entity) {
            Song(:final lengthMs?) => lengthMs,
            _ => 0,
          },
    );
    final art = SizedBox(
      width: compact ? 168 : 220,
      child: widget.heroTag == null
          ? CrateArt(color: Color(set.color), items: items, lift: 1)
          : Hero(
              tag: widget.heroTag!,
              child: CrateArt(color: Color(set.color), items: items, lift: 1),
            ),
    );
    final align = compact ? TextAlign.center : TextAlign.start;
    final words = Column(
      crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(set.group.isEmpty ? 'Set' : '${set.group} set', style: MeloraText.label.copyWith(color: c.ink2)),
        const SizedBox(height: 6),
        Semantics(
          header: true,
          child: Text(
            set.name,
            textAlign: align,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: MeloraText.display(compact ? 36 : 54).copyWith(color: c.ink),
          ),
        ),
        if (set.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              set.description,
              textAlign: align,
              style: MeloraText.body.copyWith(color: c.ink2),
            ),
          ),
        const SizedBox(height: 10),
        Text(
          [
            items.isEmpty ? 'Empty' : describeCount(items),
            if (length > 0) '${formatTotalDuration(length)} of songs',
          ].join('  ·  '),
          textAlign: align,
          style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: compact ? WrapAlignment.center : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (set.link case final link?)
              MeloraButton(
                'Check for new songs',
                icon: LucideIcons.refreshCw,
                busy: _checking,
                onPressed: () => _checkForNew(set, link),
              ),
            MeloraButton(
              'Share',
              icon: LucideIcons.qrCode,
              kind: ButtonKind.primary,
              onPressed: items.isEmpty ? null : () => shareSet(context, set, items),
            ),
            MeloraButton(
              _ordering ? 'Done' : 'Reorder',
              icon: _ordering ? LucideIcons.check : LucideIcons.arrowUpDown,
              onPressed: items.length < 2 ? null : () => setState(() => _ordering = !_ordering),
            ),
            Builder(
              builder: (context) => MeloraIconButton(
                LucideIcons.ellipsis,
                tooltip: 'Set options',
                size: 46,
                filled: true,
                onPressed: () => showMeloraMenu(
                  context,
                  entries: [
                    if (items.isNotEmpty)
                      MenuEntry(
                        LucideIcons.fileDown,
                        'Export as a file',
                        () => showExportPanel(this.context, name: set.name, items: items, set: set),
                      ),
                    MenuEntry(
                      LucideIcons.pencil,
                      'Edit set',
                      () => showSetForm(this.context, set: set, preview: items),
                    ),
                    if (set.link case final link?)
                      MenuEntry(
                        LucideIcons.externalLink,
                        'Open on ${LinkReader.nameOf(link)}',
                        () => this.context.openWeb(link),
                      ),
                    MenuEntry(LucideIcons.trash2, 'Delete set', () => _delete(set), danger: true),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
    return compact
        ? Column(spacing: 22, children: [art, words])
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              spacing: 40,
              children: [
                art,
                Expanded(child: words),
              ],
            ),
          );
  }
}

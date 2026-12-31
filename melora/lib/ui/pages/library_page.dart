import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/text.dart';
import '../../data/library.dart';
import '../../data/settings.dart';
import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../panels/export_panel.dart';
import '../panels/share_panel.dart';
import '../panels/tags_panel.dart';
import '../shell/shell_controller.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/items.dart';
import '../widgets/menu.dart';
import '../widgets/page.dart';
import '../widgets/panel.dart';
import '../widgets/states.dart';
import '../widgets/watch.dart';
import 'shelf_view.dart';

/// The items [filter] lets through, in the order of [sort].
List<LibraryItem> arrange(Library library, LibraryFilter filter, LibrarySort sort) {
  final inSet = filter.setId == null ? null : library.set(filter.setId!)?.itemKeys.toSet() ?? const <String>{};
  final filed = filter.unsorted ? {for (final set in library.sets) ...set.itemKeys} : const <String>{};
  final items = [
    for (final item in library.items)
      if ((filter.type == null || item.type == filter.type) &&
          (inSet == null || inSet.contains(item.key)) &&
          !(filter.unsorted && filed.contains(item.key)) &&
          item.rating >= filter.minRating &&
          filter.tags.every(item.tags.contains) &&
          (filter.watch?.isOn(item.watch) ?? true) &&
          (filter.decade == null ||
              (item.type != ItemType.artist && (item.entity.year ?? 0) ~/ 10 * 10 == filter.decade)) &&
          (filter.text.trim().isEmpty || containsWords(library.searchText(item), filter.text)))
        item,
  ];
  int byYear(LibraryItem a, LibraryItem b, int direction) => switch ((a.entity.year, b.entity.year)) {
    (null, null) => 0,
    (null, _) => 1,
    (_, null) => -1,
    (final x?, final y?) => x.compareTo(y) * direction,
  };
  switch (sort) {
    case LibrarySort.addedNewest:
      break;
    case LibrarySort.addedOldest:
      return items.reversed.toList();
    case LibrarySort.title || LibrarySort.artist:
      final keys = {for (final item in items) item: sortKey(item, sort)};
      items.sort((a, b) => keys[a]!.compareTo(keys[b]!));
    case LibrarySort.releaseNewest:
      items.sort((a, b) => byYear(a, b, -1));
    case LibrarySort.releaseOldest:
      items.sort((a, b) => byYear(a, b, 1));
    case LibrarySort.rating:
      final order = {for (final (i, item) in items.indexed) item: i};
      items.sort((a, b) => b.rating != a.rating ? b.rating.compareTo(a.rating) : order[a]!.compareTo(order[b]!));
  }
  return items;
}

String sortKey(LibraryItem item, LibrarySort sort) {
  final entity = item.entity;
  if (sort == LibrarySort.title) return normalize(entity.title);
  if (entity is Artist) return normalize(entity.sortName ?? entity.title);
  return '${normalize(entity.credit)} ${normalize(entity.title)}';
}

String _letterOf(String key) {
  final first = key.isEmpty ? '#' : key[0].toUpperCase();
  return RegExp('[A-Z]').hasMatch(first) ? first : '#';
}

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _scroll = ScrollController();
  final _list = GlobalKey();
  late final ShellController _shell = context.shell;
  late final _text = TextEditingController(text: _shell.filter.value.text);
  final _selected = <String>{};
  bool _selecting = false;
  int? _anchor;
  List<LibraryItem> _shown = const [];

  /// Whether the grid shows nothing but posters.
  bool get _tall => _shown.isNotEmpty && _shown.every((item) => !item.type.isMusic);

  @override
  void initState() {
    super.initState();
    _shell.filter.addListener(_follow);
  }

  @override
  void dispose() {
    _shell.filter.removeListener(_follow);
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  void _follow() {
    if (_text.text != _shell.filter.value.text) _text.text = _shell.filter.value.text;
  }

  void _filter(LibraryFilter Function(LibraryFilter current) change) =>
      _shell.filter.value = change(_shell.filter.value);

  // -------------------------------------------------------------- selecting

  void _toggle(int index) {
    final key = _shown[index].key;
    setState(() {
      _selecting = true;
      if (!_selected.remove(key)) _selected.add(key);
      _anchor = index;
    });
    context.app.tick();
  }

  /// Ctrl or shift with a click selects, the way it does in a file list.
  bool _pressed(int index) {
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed && _anchor != null) {
      final from = _anchor! < index ? _anchor! : index, to = _anchor! < index ? index : _anchor!;
      setState(() {
        _selecting = true;
        for (var i = from; i <= to && i < _shown.length; i++) {
          _selected.add(_shown[i].key);
        }
      });
      return true;
    }
    if (keys.isControlPressed || _selecting) {
      _toggle(index);
      return true;
    }
    _anchor = index;
    return false;
  }

  void _stopSelecting() => setState(() {
    _selecting = false;
    _selected.clear();
  });

  ItemSelection? _selectionOf(LibraryItem item) => _selecting
      ? ItemSelection(selected: _selected.contains(item.key), onToggle: () => _toggle(_shown.indexOf(item)))
      : null;

  // ---------------------------------------------------------------- jumping

  void _jumpTo(int index) {
    final sliver = _list.currentContext?.findRenderObject();
    if (sliver is! RenderSliver || !_scroll.hasClients) return;
    final width = sliver.constraints.crossAxisExtent;
    final double offset;
    switch (context.app.settings.value.libraryView) {
      case LibraryView.list:
        offset = index * EntityRow.height;
      case LibraryView.grid:
        final (:columns, :height) = CardGrid.layout(context, width, tall: _tall);
        offset = index ~/ columns * (height + CardGrid.rowGap);
      case LibraryView.shelf:
        offset = index ~/ ShelfView.columnsFor(context, width) * (ShelfView.rowHeight(context) + ShelfView.gap);
    }
    final target = sliver.constraints.precedingScrollExtent + offset - (context.isCompact ? 118 : 72);
    _scroll.jumpTo(target.clamp(0, _scroll.position.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final library = context.app.library, settings = context.app.settings;
    return ListenableBuilder(
      listenable: Listenable.merge([library, settings, _shell.filter]),
      builder: (context, _) {
        final filter = _shell.filter.value;
        final sort = settings.value.librarySort, view = settings.value.libraryView;
        _shown = arrange(library, filter, sort);
        _selected.removeWhere((key) => !library.contains(key));
        final letters = <String, int>{};
        if (sort.isAlphabetical && _shown.length > 24) {
          for (final (i, item) in _shown.indexed) {
            letters.putIfAbsent(_letterOf(sortKey(item, sort)), () => i);
          }
        }
        return Stack(
          children: [
            MeloraPage(
              title: 'Library',
              controller: _scroll,
              topRequests: _shell.topRequests(Section.library),
              actions: library.isEmpty
                  ? const []
                  : [
                      if (_selecting)
                        MeloraButton('Done', small: true, onPressed: _stopSelecting)
                      else
                        MeloraIconButton(
                          LucideIcons.squareCheckBig,
                          tooltip: 'Select',
                          onPressed: () => setState(() => _selecting = true),
                        ),
                      Builder(
                        builder: (context) => MeloraIconButton(
                          LucideIcons.ellipsis,
                          tooltip: 'Library options',
                          onPressed: () => _showOptions(context, filter),
                        ),
                      ),
                    ],
              slivers: library.isEmpty ? [_nothingSaved(context)] : _content(context, library, filter, sort, view),
            ),
            if (letters.isNotEmpty)
              Positioned(
                right: 2,
                top: 0,
                bottom: 0,
                child: Center(
                  child: _LetterRail(letters: letters.keys.toSet(), onLetter: (letter) => _jumpTo(letters[letter]!)),
                ),
              ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: AnimatedSwitcher(
                  duration: context.motion(320),
                  switchInCurve: MeloraCurves.enter,
                  transitionBuilder: (child, animation) => SlideTransition(
                    position: Tween(begin: const Offset(0, 1.4), end: Offset.zero).animate(animation),
                    child: child,
                  ),
                  child: _selecting && _selected.isNotEmpty ? _selectionBar(context, library) : const SizedBox.shrink(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _nothingSaved(BuildContext context) => PageSection(
    child: EmptyState(
      icon: LucideIcons.heart,
      title: 'Nothing saved yet',
      text: 'Press the heart on any song, album, artist, movie or TV show and it lands here.',
      actions: [
        MeloraButton('Search', icon: LucideIcons.search, kind: ButtonKind.primary, onPressed: _shell.focusSearch),
        MeloraButton('Paste a list', onPressed: () => _shell.go(Section.import)),
        Builder(builder: (context) => MeloraButton('Add by hand', onPressed: context.addByHand)),
      ],
    ),
  );

  List<Widget> _content(
    BuildContext context,
    Library library,
    LibraryFilter filter,
    LibrarySort sort,
    LibraryView view,
  ) {
    final c = context.colors;
    final settings = context.app.settings;
    int count(ItemType type) => library.items.where((i) => i.type == type).length;
    final types = Segmented<ItemType?>(
      label: 'Kind of item',
      value: filter.type,
      // Music has no such marks, so nothing would be left of it.
      onChanged: (type) =>
          _filter((f) => f.copyWith(type: () => type, watch: type?.isMusic ?? false ? () => null : null)),
      options: [
        (value: null, label: 'All', count: library.length, icon: null),
        for (final type in ItemType.values) (value: type, label: type.many, count: count(type), icon: null),
      ],
    );
    final views = Segmented<LibraryView>(
      label: 'Layout',
      value: view,
      onChanged: (v) => settings.update((s) => s.copyWith(libraryView: v)),
      options: const [
        (value: LibraryView.grid, label: '', count: null, icon: LucideIcons.layoutGrid),
        (value: LibraryView.list, label: '', count: null, icon: LucideIcons.list),
        (value: LibraryView.shelf, label: '', count: null, icon: LucideIcons.libraryBig),
      ],
    );
    final field = SizedBox(
      height: 42,
      child: TextField(
        controller: _text,
        onChanged: (value) => _filter((f) => f.copyWith(text: value)),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Filter by title, ${filter.type?.isMusic ?? true ? 'artist, ' : ''}tag or note',
          prefixIcon: Icon(LucideIcons.listFilter, size: 17, color: c.ink3),
          suffixIcon: filter.text.isEmpty
              ? null
              : MeloraIconButton(
                  LucideIcons.x,
                  tooltip: 'Clear',
                  size: 32,
                  iconSize: 16,
                  onPressed: () => _filter((f) => f.copyWith(text: '')),
                ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        ),
      ),
    );
    final more = Builder(
      builder: (context) => MeloraButton(
        filter.activeCount == 0 ? 'Filters' : 'Filters, ${filter.activeCount} on',
        icon: LucideIcons.slidersHorizontal,
        small: true,
        onPressed: () => showPanel<void>(context, builder: (_) => const _FilterPanel()),
      ),
    );
    final order = Builder(
      builder: (context) => MeloraButton(
        sort.label,
        icon: LucideIcons.arrowUpDown,
        small: true,
        onPressed: () => showMeloraMenu(
          context,
          entries: [
            for (final option in LibrarySort.values)
              MenuEntry(
                null,
                option.label,
                () => settings.update((s) => s.copyWith(librarySort: option)),
                checked: option == sort,
              ),
          ],
        ),
      ),
    );
    final chips = _activeChips(context, library, filter);
    final titles = library.items.where((i) => !i.type.isMusic && (filter.type == null || i.type == filter.type));
    final marks = [
      if (titles.isNotEmpty)
        for (final mark in WatchMark.values)
          MeloraChip(
            mark.label,
            icon: mark.icon,
            count: titles.where((i) => mark.isOn(i.watch)).length,
            selected: filter.watch == mark,
            onTap: () => _filter((f) => f.copyWith(watch: () => f.watch == mark ? null : mark)),
          ),
    ];
    final tall = _tall;
    return [
      PageSection(
        bottom: 14,
        child: context.isCompact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  types,
                  field,
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Align(alignment: Alignment.centerLeft, child: order),
                      ),
                      MeloraIconButton(
                        LucideIcons.slidersHorizontal,
                        tooltip: filter.activeCount == 0 ? 'Filters' : 'Filters, ${filter.activeCount} on',
                        filled: true,
                        selected: filter.activeCount > 0,
                        size: 38,
                        iconSize: 17,
                        onPressed: () => showPanel<void>(context, builder: (_) => const _FilterPanel()),
                      ),
                      views,
                    ],
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  Row(
                    children: [
                      Flexible(child: types),
                      const SizedBox(width: 16),
                      views,
                    ],
                  ),
                  Row(
                    children: [
                      Flexible(
                        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: field),
                      ),
                      const SizedBox(width: 10),
                      order,
                      const SizedBox(width: 8),
                      more,
                    ],
                  ),
                ],
              ),
      ),
      if (marks.isNotEmpty || chips.isNotEmpty)
        PageSection(
          bottom: 14,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...marks,
              ...chips,
              if (chips.isNotEmpty)
                MeloraButton(
                  'Clear all',
                  kind: ButtonKind.ghost,
                  small: true,
                  onPressed: () => _filter((f) => f.cleared()),
                ),
            ],
          ),
        ),
      PageSection(
        bottom: 12,
        child: Semantics(
          liveRegion: true,
          child: Text(
            _selecting ? '${_selected.length} of ${_shown.length} selected' : plural(_shown.length, 'item'),
            style: MeloraText.meta.copyWith(color: c.ink3),
          ),
        ),
      ),
      if (_shown.isEmpty)
        PageSection(
          child: EmptyState(
            icon: LucideIcons.listFilter,
            title: 'Nothing matches',
            text: 'Try another word, or clear the filters.',
            actions: [MeloraButton('Clear filters', onPressed: () => _filter((f) => f.cleared()))],
          ),
        )
      else
        SliverSection(
          bottom: 72,
          sliver: KeyedSubtree(
            key: _list,
            child: switch (view) {
              LibraryView.grid => CardGrid(
                count: _shown.length,
                tall: tall,
                builder: (context, i) => Appear(
                  index: i,
                  child: EntityCard(
                    _shown[i].entity,
                    key: ValueKey(_shown[i].key),
                    place: 'library',
                    tall: tall,
                    selection: _selectionOf(_shown[i]),
                    onTap: () => _pressed(i),
                    onLongPress: () => _toggle(i),
                  ),
                ),
              ),
              LibraryView.list => SliverFixedExtentList.builder(
                itemExtent: EntityRow.height,
                itemCount: _shown.length,
                itemBuilder: (context, i) => EntityRow(
                  _shown[i].entity,
                  key: ValueKey(_shown[i].key),
                  place: 'library',
                  selection: _selectionOf(_shown[i]),
                  onTap: () => _pressed(i),
                  onLongPress: () => _toggle(i),
                ),
              ),
              LibraryView.shelf => ShelfView(
                items: _shown,
                selectionOf: _selectionOf,
                onTap: _pressed,
                onLongPress: _toggle,
              ),
            },
          ),
        ),
    ];
  }

  List<Widget> _activeChips(BuildContext context, Library library, LibraryFilter filter) => [
    for (final tag in filter.tags)
      MeloraChip(
        tag,
        icon: LucideIcons.tag,
        selected: true,
        onRemove: () => _filter((f) => f.copyWith(tags: {...f.tags}..remove(tag))),
      ),
    if (filter.minRating > 0)
      MeloraChip(
        filter.minRating == 5 ? '5 stars' : '${filter.minRating} stars or more',
        icon: LucideIcons.star,
        selected: true,
        onRemove: () => _filter((f) => f.copyWith(minRating: 0)),
      ),
    if (filter.decade case final decade?)
      MeloraChip(
        '${decade}s',
        icon: LucideIcons.calendar,
        selected: true,
        onRemove: () => _filter((f) => f.copyWith(decade: () => null)),
      ),
    if (library.set(filter.setId ?? '') case final set?)
      MeloraChip(
        set.name,
        dot: Color(set.color),
        selected: true,
        onRemove: () => _filter((f) => f.copyWith(setId: () => null)),
      ),
    if (filter.unsorted)
      MeloraChip(
        'In no set',
        icon: LucideIcons.layers,
        selected: true,
        onRemove: () => _filter((f) => f.copyWith(unsorted: false)),
      ),
  ];

  void _showOptions(BuildContext context, LibraryFilter filter) => showMeloraMenu(
    context,
    entries: [
      for (final type in typesByHand)
        MenuEntry(LucideIcons.plus, 'Add a ${type.word} by hand', () => this.context.addByHand(type: type)),
      MenuEntry(LucideIcons.clipboardPaste, 'Import a list or playlist', () => _shell.go(Section.import)),
      MenuEntry(LucideIcons.qrCode, 'Share your library', () => shareLibrary(this.context)),
      MenuEntry(LucideIcons.tags, 'Manage tags', () => showTagsPanel(this.context)),
      MenuEntry(
        LucideIcons.fileDown,
        filter.isActive || filter.type != null ? 'Export these ${_shown.length}' : 'Export all',
        () => showExportPanel(this.context, name: 'Melora library', items: _shown),
      ),
    ],
  );

  Widget _selectionBar(BuildContext context, Library library) {
    final c = context.colors;
    final items = [
      for (final item in _shown)
        if (_selected.contains(item.key)) item,
    ];
    final all = items.length == _shown.length;
    return Material(
      color: c.raised,
      elevation: 16,
      shadowColor: c.shadow,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            MeloraButton(
              all ? 'None' : 'All',
              small: true,
              kind: ButtonKind.ghost,
              onPressed: () => setState(() {
                all ? _selected.clear() : _selected.addAll([for (final item in _shown) item.key]);
              }),
            ),
            MeloraIconButton(
              LucideIcons.listPlus,
              tooltip: 'Add to set',
              onPressed: () => context.addToSets([for (final item in items) item.entity]),
            ),
            MeloraIconButton(
              LucideIcons.tag,
              tooltip: 'Add tags',
              onPressed: () => showTagItems(context, [for (final item in items) item.key]),
            ),
            MeloraIconButton(
              LucideIcons.share,
              tooltip: 'Export',
              onPressed: () => showExportPanel(context, name: 'Melora selection', items: items),
            ),
            MeloraIconButton(
              LucideIcons.trash2,
              tooltip: 'Remove from library',
              color: c.danger,
              onPressed: () {
                context.removeItems([for (final item in items) item.key], plural(items.length, 'item'));
                _stopSelecting();
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Tags, rating and sets to narrow the library by.
class _FilterPanel extends StatelessWidget {
  const _FilterPanel();

  @override
  Widget build(BuildContext context) {
    final library = context.app.library, filters = context.shell.filter;
    return ValueListenableBuilder(
      valueListenable: filters,
      builder: (context, filter, _) => PanelBody(
        title: 'Filters',
        actions: [
          MeloraButton(
            'Clear all',
            kind: ButtonKind.ghost,
            onPressed: filter.isActive ? () => filters.value = filter.cleared() : null,
          ),
          MeloraButton('Done', kind: ButtonKind.primary, onPressed: () => Navigator.of(context).pop()),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 24,
          children: [
            Labelled(
              'Rated at least',
              child: Stars(
                value: filter.minRating,
                onChanged: (stars) => filters.value = filter.copyWith(minRating: stars),
              ),
            ),
            if (library.sets.isNotEmpty)
              Labelled(
                'Set',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final set in library.sets)
                      MeloraChip(
                        set.name,
                        dot: Color(set.color),
                        selected: filter.setId == set.id,
                        onTap: () => filters.value = filter.copyWith(
                          setId: () => filter.setId == set.id ? null : set.id,
                          unsorted: false,
                        ),
                      ),
                    MeloraChip(
                      'In no set',
                      selected: filter.unsorted,
                      onTap: () => filters.value = filter.copyWith(setId: () => null, unsorted: !filter.unsorted),
                    ),
                  ],
                ),
              ),
            Labelled(
              'Tags',
              child: library.tags.isEmpty
                  ? Text(
                      'Tags you add to what you saved appear here.',
                      style: MeloraText.meta.copyWith(color: context.colors.ink3),
                    )
                  : Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (:tag, :count) in library.tags.take(40))
                          MeloraChip(
                            tag,
                            count: count,
                            selected: filter.tags.contains(tag),
                            onTap: () => filters.value = filter.copyWith(
                              tags: filter.tags.contains(tag) ? ({...filter.tags}..remove(tag)) : {...filter.tags, tag},
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A to Z along the edge. Slide over it to move through a long library.
class _LetterRail extends StatefulWidget {
  const _LetterRail({required this.letters, required this.onLetter});
  final Set<String> letters;
  final ValueChanged<String> onLetter;

  @override
  State<_LetterRail> createState() => _LetterRailState();
}

class _LetterRailState extends State<_LetterRail> {
  static const _all = '#ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  String? _held;

  void _at(double y, double height) {
    final letter = _all[(y / height * _all.length).floor().clamp(0, _all.length - 1)];
    if (letter == _held) return;
    setState(() => _held = letter);
    if (!widget.letters.contains(letter)) return;
    context.app.tick();
    widget.onLetter(letter);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final height = (box.maxHeight - 160).clamp(200.0, 520.0);
        return ExcludeSemantics(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragDown: (d) => _at(d.localPosition.dy, height),
              onVerticalDragUpdate: (d) => _at(d.localPosition.dy, height),
              onVerticalDragEnd: (_) => setState(() => _held = null),
              onVerticalDragCancel: () => setState(() => _held = null),
              child: SizedBox(
                width: 24,
                height: height,
                child: Column(
                  children: [
                    for (final letter in _all.characters)
                      Expanded(
                        child: Center(
                          child: AnimatedScale(
                            scale: letter == _held ? 1.7 : 1,
                            alignment: Alignment.centerRight,
                            duration: context.motion(110),
                            child: Text(
                              letter,
                              textScaler: TextScaler.noScaling,
                              style: archivo(
                                10.5,
                                weight: 640,
                                width: 88,
                                height: 1,
                                color: letter == _held
                                    ? c.accent
                                    : (widget.letters.contains(letter) ? c.ink2 : c.ink3.withValues(alpha: 0.35)),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

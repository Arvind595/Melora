import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/mb_mapping.dart';
import '../../core/text.dart';
import '../../models/music.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../shell/catalog_search.dart';
import '../shell/search_field.dart';
import '../shell/shell_controller.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/items.dart';
import '../widgets/page.dart';
import '../widgets/states.dart';

class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.app, shell = context.shell;
    final search = shell.search;
    return ListenableBuilder(
      listenable: Listenable.merge([search, app.library, app.settings]),
      builder: (context, _) => MeloraPage(
        title: 'Search',
        topRequests: shell.topRequests(Section.search),
        slivers: [
          if (context.isCompact) const PageSection(bottom: 16, child: SearchField()),
          if (search.text.isEmpty) ..._start(context) else ..._results(context, search),
        ],
      ),
    );
  }

  List<Widget> _start(BuildContext context) {
    final app = context.app, shell = context.shell;
    final recent = app.settings.value.recentSearches;
    return [
      if (recent.isNotEmpty)
        PageSection(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionTitle(
                'Recent searches',
                action: 'Clear',
                onAction: () => app.settings.update((s) => s.copyWith(recentSearches: const [])),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final text in recent)
                    MeloraChip(
                      text,
                      icon: LucideIcons.history,
                      onTap: () => shell.searchFor(text),
                      onRemove: () => app.settings.update(
                        (s) => s.copyWith(
                          recentSearches: [
                            for (final r in s.recentSearches)
                              if (r != text) r,
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      PageSection(
        child: EmptyState(
          icon: LucideIcons.search,
          title: 'What are you looking for?',
          text:
              'Type a song, an album, an artist, a movie or a TV show. '
              'To find one song exactly, put the artist first: Queen - Bohemian Rhapsody.',
          actions: [
            MeloraButton(
              'Try that one',
              kind: ButtonKind.primary,
              onPressed: () => shell.searchFor('Queen - Bohemian Rhapsody'),
            ),
            Builder(builder: (context) => MeloraButton('Add by hand', onPressed: context.addByHand)),
          ],
        ),
      ),
    ];
  }

  List<Widget> _results(BuildContext context, CatalogSearch search) {
    final app = context.app;
    final tab = search.tab;
    int? count(ItemType type) => search[type].status == ResultStatus.done ? search[type].total : null;
    final here = [
      for (final item in app.library.items)
        if (containsWords(app.library.searchText(item), search.text)) item,
    ];
    final nothing = here.isEmpty && ItemType.values.every((type) => search[type].isEmpty);
    final keyed = app.catalog.titles.withKeys;
    final refusal = keyed.map((source) => source.refusal).nonNulls.firstOrNull;
    return [
      PageSection(
        bottom: 26,
        child: Segmented<ItemType?>(
          label: 'Kind of result',
          value: tab,
          onChanged: search.show,
          options: [
            (value: null, label: 'All', count: null, icon: null),
            for (final type in ItemType.values) (value: type, label: type.many, count: count(type), icon: null),
          ],
        ),
      ),
      if (_understood(search) case final words?)
        PageSection(
          bottom: 20,
          child: Text(words, style: MeloraText.body.copyWith(color: context.colors.ink3)),
        ),
      if (tab == null) ...[
        if (here.isNotEmpty)
          ..._section(
            context,
            'In your library',
            SliverList.builder(
              itemCount: here.length.clamp(0, 4),
              itemBuilder: (context, i) => EntityRow(here[i].entity, place: 'found', key: ValueKey(here[i].key)),
            ),
            more: here.length > 4 ? 'All ${here.length}' : null,
            onMore: () => context.shell.openLibrary(LibraryFilter(text: search.text)),
          ),
        if (nothing)
          PageSection(
            child: EmptyState(
              icon: LucideIcons.searchX,
              title: 'Nothing found for “${search.text}”',
              text: 'Check the spelling or try fewer words. What no database knows, you can still add yourself.',
              actions: [
                Builder(
                  builder: (context) =>
                      MeloraButton('Add it by hand', onPressed: () => context.addByHand(title: search.text)),
                ),
              ],
            ),
          ),
        for (final type in CatalogSearch.order)
          if (!search[type].isEmpty) ..._preview(context, search, type),
      ] else ...[
        if (!tab.isMusic && (refusal != null || !keyed.any((source) => source.isReady)))
          PageSection(
            bottom: 20,
            child: Wrap(
              spacing: 14,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  refusal ?? 'A free key from TMDB or OMDb finds more.',
                  style: MeloraText.body.copyWith(color: context.colors.ink3),
                ),
                MeloraButton(
                  refusal == null ? 'Add a key' : 'Check the key',
                  small: true,
                  onPressed: () => context.shell.go(Section.settings),
                ),
              ],
            ),
          ),
        ..._all(context, search, tab),
      ],
    ];
  }

  /// How "Artist - Title" was read.
  static String? _understood(CatalogSearch search) {
    for (final type in [ItemType.song, ItemType.album]) {
      final query = search[type].query;
      if (query?.artist case final artist?) return 'Looking for ${query!.title ?? 'anything'} by $artist';
    }
    return null;
  }

  static List<Widget> _section(
    BuildContext context,
    String title,
    Widget sliver, {
    String? more,
    VoidCallback? onMore,
  }) => [
    PageSection(
      bottom: 0,
      child: SectionTitle(title, action: more, onAction: onMore),
    ),
    SliverSection(sliver: sliver, bottom: 38),
  ];

  List<MusicEntity> _items(BuildContext context, ResultList results, ItemType type) =>
      type == ItemType.song && !context.app.settings.value.showAllVersions
      ? mergeVersions(results.items.cast<Song>())
      : results.items;

  /// The first few of one kind, on the All tab.
  List<Widget> _preview(BuildContext context, CatalogSearch search, ItemType type) {
    final results = search[type];
    final items = _items(context, results, type);
    final Widget sliver;
    if (results.status == ResultStatus.failed) {
      sliver = SliverToBoxAdapter(child: ErrorNote(results.error!, onRetry: () => search.retry(type)));
    } else if (results.status != ResultStatus.done) {
      sliver = SliverToBoxAdapter(
        child: type == ItemType.song
            ? const RowSkeletons()
            : CardSkeletons(count: 7, round: type == ItemType.artist, tall: !type.isMusic),
      );
    } else if (type == ItemType.song) {
      sliver = SliverList.builder(
        itemCount: items.length.clamp(0, 6),
        itemBuilder: (context, i) => Appear(
          index: i,
          child: EntityRow(items[i], place: 'songs', key: ValueKey(items[i].key)),
        ),
      );
    } else {
      sliver = SliverLayoutBuilder(
        builder: (context, box) {
          final columns = (box.crossAxisExtent / 176).ceil().clamp(2, 12);
          return CardGrid(
            // One full line on desktop, two on a phone.
            count: items.length.clamp(0, columns < 4 ? columns * 2 : columns),
            tall: !type.isMusic,
            builder: (context, i) => Appear(
              index: i,
              child: EntityCard(items[i], place: type.id, tall: !type.isMusic, key: ValueKey(items[i].key)),
            ),
          );
        },
      );
    }
    return _section(
      context,
      type.many,
      sliver,
      more: results.status == ResultStatus.done && results.total > 6 ? 'See all' : null,
      onMore: () => search.show(type),
    );
  }

  List<Widget> _all(BuildContext context, CatalogSearch search, ItemType type) {
    final results = search[type];
    final settings = context.app.settings;
    final items = _items(context, results, type);
    if (results.status == ResultStatus.failed) {
      return [PageSection(child: ErrorNote(results.error!, onRetry: () => search.retry(type)))];
    }
    if (results.status != ResultStatus.done) {
      return [
        PageSection(
          child: type == ItemType.song
              ? const RowSkeletons(count: 9)
              : CardSkeletons(count: 7, round: type == ItemType.artist, tall: !type.isMusic),
        ),
      ];
    }
    if (items.isEmpty) {
      return [
        PageSection(
          child: EmptyState(
            icon: LucideIcons.searchX,
            title: 'No ${type.words} found',
            text: 'Try fewer words, or look under another kind.',
            actions: [
              if (typesByHand.contains(type))
                MeloraButton(
                  'Add it by hand',
                  onPressed: () => context.addByHand(type: type, title: search.text),
                ),
            ],
          ),
        ),
      ];
    }
    return [
      if (type == ItemType.song)
        PageSection(
          bottom: 12,
          child: Align(
            alignment: Alignment.centerLeft,
            child: MeloraChip(
              'Every version',
              icon: LucideIcons.copyPlus,
              selected: settings.value.showAllVersions,
              onTap: () => settings.update((s) => s.copyWith(showAllVersions: !s.showAllVersions)),
            ),
          ),
        ),
      SliverSection(
        bottom: 24,
        sliver: type == ItemType.song
            ? SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) => EntityRow(items[i], place: 'all', key: ValueKey(items[i].key)),
              )
            : CardGrid(
                count: items.length,
                tall: !type.isMusic,
                builder: (context, i) =>
                    EntityCard(items[i], place: 'all', tall: !type.isMusic, key: ValueKey(items[i].key)),
              ),
      ),
      if (results.error case final error?)
        PageSection(child: ErrorNote(error, onRetry: () => search.loadMore(type)))
      else if (results.next != null)
        PageSection(
          child: Center(
            child: MeloraButton('Show more', busy: results.loadingMore, onPressed: () => search.loadMore(type)),
          ),
        ),
    ];
  }
}

import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/library.dart';
import '../../models/music.dart';
import '../../sync/sync_service.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../panels/account_panel.dart';
import '../panels/update_panel.dart';
import '../shell/shell_controller.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/column_chart.dart';
import '../widgets/controls.dart';
import '../widgets/cover.dart';
import '../widgets/crate_art.dart';
import '../widgets/disc.dart';
import '../widgets/page.dart';
import '../widgets/states.dart';
import 'record_crate.dart';
import 'scan_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) => library.isEmpty ? const _Welcome() : _Collection(library),
    );
  }
}

// ------------------------------------------------------------ with a library

class _Collection extends StatelessWidget {
  const _Collection(this.library);
  final Library library;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final facts = LibraryFacts(library.items);
    final wide = context.isExpanded;
    final decades = facts.decades.length > 1
        ? _Card(
            title: 'By decade',
            child: ColumnChart(
              data: [
                for (final (decade, count) in facts.decades)
                  ColumnDatum(label: '’${'$decade'.substring(2)}', name: '${decade}s', value: count),
              ],
              onSelected: (i) => context.shell.openLibrary(LibraryFilter(decade: facts.decades[i].$1)),
            ),
          )
        : null;
    final artists = facts.artists.length > 1
        ? _Card(title: 'Artists you keep coming back to', child: _TopArtists(facts.artists))
        : null;
    return MeloraPage(
      title: 'Your collection',
      actions: const [_ScanButton()],
      topRequests: context.shell.topRequests(Section.home),
      slivers: [
        PageSection(
          bottom: 26,
          child: Text(facts.summary, style: MeloraText.body.copyWith(fontSize: 16.5, color: c.ink2)),
        ),
        const SliverToBoxAdapter(child: _UpdateNote()),
        if (context.app.starter.isNew) const PageSection(bottom: 26, child: _StarterNote()),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 48),
            child: RecordCrate(items: library.items.take(24).toList()),
          ),
        ),
        if (library.length > 3) PageSection(child: _Rediscover(library.items)),
        if (library.sets.isNotEmpty) ...[
          PageSection(
            bottom: 0,
            child: SectionTitle('Your sets', action: 'All sets', onAction: () => context.shell.go(Section.sets)),
          ),
          SliverToBoxAdapter(
            child: Padding(padding: const EdgeInsets.only(bottom: 40), child: _SetStrip(library)),
          ),
        ],
        if (decades != null || artists != null)
          PageSection(
            child: wide && decades != null && artists != null
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 20,
                      children: [
                        Expanded(child: decades),
                        Expanded(child: artists),
                      ],
                    ),
                  )
                : Column(spacing: 20, children: [?decades, ?artists]),
          ),
        if (library.tags.isNotEmpty)
          PageSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('Your tags'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (:tag, :count) in library.tags.take(24))
                      MeloraChip(
                        tag,
                        count: count,
                        onTap: () => context.shell.openLibrary(LibraryFilter(tags: {tag})),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A word about a new version, until it is installed or waved away.
class _UpdateNote extends StatelessWidget {
  const _UpdateNote();

  @override
  Widget build(BuildContext context) {
    final updates = context.app.updates;
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final c = context.colors;
        return AnimatedSize(
          duration: context.motion(320),
          curve: MeloraCurves.emphasized,
          alignment: Alignment.topCenter,
          child: !updates.isNews
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: EdgeInsets.fromLTRB(PageGutter.of(context), 0, PageGutter.of(context), 26),
                  child: Pane(
                    radius: 20,
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                    child: Row(
                      children: [
                        Icon(LucideIcons.sparkles, size: 19, color: c.accent),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'Melora ${updates.release!.version} is here',
                            style: MeloraText.title.copyWith(color: c.ink),
                          ),
                        ),
                        MeloraButton('See what’s new', small: true, onPressed: () => showUpdate(context)),
                        MeloraIconButton(LucideIcons.x, tooltip: 'Not now', size: 36, onPressed: updates.skip),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _ScanButton extends StatelessWidget {
  const _ScanButton();

  @override
  Widget build(BuildContext context) =>
      MeloraIconButton(LucideIcons.scanQrCode, tooltip: 'Scan a code', onPressed: () => showScanner(context));
}

/// Asks whether the playlist that came with the app should stay.
class _StarterNote extends StatelessWidget {
  const _StarterNote();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = context.app, shell = context.shell;
    final set = app.library.sets.where((s) => s.id.startsWith('starter-')).firstOrNull;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Something to start with', style: MeloraText.title.copyWith(color: c.ink)),
        const SizedBox(height: 4),
        Text(
          '${set == null ? 'This music' : 'The playlist “${set.name}”'} came with Melora, so you can look around. '
          'Keep it, or start with an empty shelf.',
          style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2),
        ),
      ],
    );
    final buttons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        MeloraButton('Keep it', icon: LucideIcons.check, small: true, onPressed: app.starter.keep),
        MeloraButton(
          'Remove it',
          small: true,
          kind: ButtonKind.ghost,
          onPressed: () {
            app.starter.remove();
            shell.say('Removed the example', action: 'Undo', onAction: app.starter.add);
          },
        ),
      ],
    );
    return Pane(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(22, 18, 18, 18),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < 620
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [words, buttons])
            : Row(
                spacing: 24,
                children: [
                  Expanded(child: words),
                  buttons,
                ],
              ),
      ),
    );
  }
}

/// What a library says about its owner.
class LibraryFacts {
  LibraryFacts(List<LibraryItem> items) {
    final perDecade = <int, int>{};
    final perArtist = <String, ({Artist artist, int count})>{};
    void credit(Artist artist) {
      final known = perArtist[artist.mbid];
      perArtist[artist.mbid] = (
        artist: known == null || (known.artist.imageUrl == null && artist.imageUrl != null) ? artist : known.artist,
        count: (known?.count ?? 0) + 1,
      );
    }

    for (final item in items) {
      final entity = item.entity;
      if (entity is Artist) {
        credit(entity);
        continue;
      }
      if (entity.year case final year?) perDecade.update(year ~/ 10 * 10, (n) => n + 1, ifAbsent: () => 1);
      for (final artist in entity.artists) {
        credit(Artist(mbid: artist.id, title: artist.name));
      }
    }
    if (perDecade.isNotEmpty) {
      // Decades in between count too, even when they are empty. At most nine,
      // so one wax cylinder from 1910 doesn't squeeze the rest.
      final last = perDecade.keys.reduce(math.max);
      final first = math.max(perDecade.keys.reduce(math.min), last - 80);
      decades = [for (var d = first; d <= last; d += 10) (d, perDecade[d] ?? 0)];
    }
    artists = perArtist.values.toList()
      ..sort((a, b) => b.count != a.count ? b.count.compareTo(a.count) : a.artist.title.compareTo(b.artist.title));

    final dated = perDecade.values.fold(0, (a, b) => a + b);
    final top = perDecade.entries.fold<MapEntry<int, int>?>(null, (m, e) => m == null || e.value > m.value ? e : m);
    summary = [
      '${describeCount(items)} so far.',
      if (top != null && dated >= 4 && top.value / dated >= 0.35) 'Most of it is from the ${top.key}s.',
      if (artists.isNotEmpty && artists.first.count >= 3) '${artists.first.artist.title} turns up most often.',
    ].join(' ');
  }

  List<(int decade, int count)> decades = const [];
  late final List<({Artist artist, int count})> artists;
  late final String summary;
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Pane(
    padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [SectionTitle(title), child]),
  );
}

class _TopArtists extends StatelessWidget {
  const _TopArtists(this.artists);
  final List<({Artist artist, int count})> artists;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        for (final (:artist, :count) in artists.take(5))
          Pressable(
            onTap: () => context.shell.openEntity(artist, heroTag: 'top/${artist.key}'),
            radius: 12,
            give: 0.985,
            builder: (context, states) => AnimatedContainer(
              duration: context.motion(140),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: c.raised.faded(states.hovered ? 1 : 0),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  SizedBox.square(dimension: 36, child: Cover(artist, heroTag: 'top/${artist.key}')),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      artist.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MeloraText.title.copyWith(color: c.ink),
                    ),
                  ),
                  Text(plural(count, 'item'), style: MeloraText.number.copyWith(color: c.ink3)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One record from further back, to be reminded of.
class _Rediscover extends StatefulWidget {
  const _Rediscover(this.items);
  final List<LibraryItem> items;

  @override
  State<_Rediscover> createState() => _RediscoverState();
}

class _RediscoverState extends State<_Rediscover> with SingleTickerProviderStateMixin {
  final _random = math.Random();
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  String? _key;

  List<LibraryItem> get _pool {
    final music = widget.items.where((i) => i.type != ItemType.artist).toList();
    // The newest are in the crate above already.
    return music.length > 10 ? music.sublist(6) : music;
  }

  void _pick() {
    final pool = _pool.where((i) => i.key != _key).toList();
    if (pool.isEmpty) return;
    setState(() => _key = pool[_random.nextInt(pool.length)].key);
    if (!context.reducedMotion) _open.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    final pool = _pool;
    if (pool.isNotEmpty) _key = pool[_random.nextInt(pool.length)].key;
    _open.value = 1;
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.items.where((i) => i.key == _key).firstOrNull ?? _pool.firstOrNull;
    if (item == null) return const SizedBox.shrink();
    final c = context.colors;
    final compact = context.isCompact;
    final art = compact ? 96.0 : 148.0;
    return CoverTint(
      entity: item.entity,
      builder: (context, tint) => AnimatedContainer(
        duration: context.motion(420),
        padding: EdgeInsets.all(compact ? 18 : 24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color.alphaBlend(tint.withValues(alpha: 0.3), c.surface),
              Color.alphaBlend(tint.withValues(alpha: 0.07), c.surface),
            ],
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: art * Cover.ratioOf(item.type),
              child: SleeveWithDisc(
                entity: item.entity,
                open: CurvedAnimation(parent: _open, curve: MeloraCurves.enter),
                reach: 0.3,
                heroTag: 'rediscover/${item.key}',
                shadow: true,
              ),
            ),
            SizedBox(width: (SleeveWithDisc.hasDisc(item.type) ? art * 0.3 : 0) + (compact ? 14 : 28)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Rediscover', style: MeloraText.meta.copyWith(color: c.ink2)),
                  const SizedBox(height: 5),
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.display(compact ? 20 : 30).copyWith(color: c.ink, height: 1.12),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    describe(item.entity),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2),
                  ),
                  if (item.notes.isNotEmpty && !compact)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '“${item.notes}”',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2),
                      ),
                    ),
                  SizedBox(height: compact ? 12 : 18),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      MeloraButton(
                        'Open',
                        small: true,
                        kind: ButtonKind.primary,
                        onPressed: () => context.shell.openEntity(item.entity, heroTag: 'rediscover/${item.key}'),
                      ),
                      MeloraButton('Another', icon: LucideIcons.shuffle, small: true, onPressed: _pick),
                    ],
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

class _SetStrip extends StatelessWidget {
  const _SetStrip(this.library);
  final Library library;

  @override
  Widget build(BuildContext context) {
    final sets = library.sets.reversed.toList();
    const tile = 138.0;
    return SizedBox(
      height: tile + 50 * MediaQuery.textScalerOf(context).scale(1),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: EdgeInsets.symmetric(horizontal: PageGutter.of(context)),
        itemCount: sets.length,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, i) => SizedBox(
          width: tile,
          child: SetCard(sets[i], place: 'home'),
        ),
      ),
    );
  }
}

/// A set in a grid or strip.
class SetCard extends StatelessWidget {
  const SetCard(this.set, {required this.place, super.key});
  final MusicSet set;
  final String place;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final library = context.app.library;
    return Pressable(
      onTap: () => context.shell.openSet(set.id, heroTag: '$place/${set.id}'),
      radius: 14,
      builder: (context, states) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Hero(
            tag: '$place/${set.id}',
            child: CrateArt(
              color: Color(set.color),
              items: library.itemsIn(set),
              lift: states.hovered || states.pressed ? 1 : 0,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            set.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MeloraText.title.copyWith(fontSize: 14.5, color: c.ink),
          ),
          const SizedBox(height: 2),
          Text(plural(set.itemKeys.length, 'item'), style: MeloraText.meta.copyWith(color: c.ink3)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- first visit

const _suggestions = ['Bohemian Rhapsody', 'Kesariya', 'Daft Punk', 'A.R. Rahman', '3 Idiots', 'Breaking Bad'];

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final compact = context.isCompact;
    return MeloraPage(
      title: 'Melora',
      actions: const [_ScanButton()],
      showTitle: false,
      topRequests: context.shell.topRequests(Section.home),
      slivers: [
        PageSection(
          bottom: 32,
          child: Appear(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: Theme.of(context).brightness == Brightness.dark
                        ? const [Color(0xff21162c), Color(0xff412a52)]
                        : [c.surface, const Color(0xffdccbf3)],
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: compact ? -64 : -40,
                      top: compact ? -78 : -30,
                      bottom: compact ? null : -30,
                      child: SizedBox.square(dimension: compact ? 236 : 470, child: const _RollingIn()),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 24 : 52,
                        compact ? 178 : 66,
                        compact ? 24 : 52,
                        compact ? 28 : 66,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                'Find your next favourite',
                                style: MeloraText.display(compact ? 40 : 64).copyWith(color: c.ink),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Look up any song, album, artist, movie or TV show, keep the ones you love, and open them in the apps you already use.',
                              style: MeloraText.body.copyWith(fontSize: 16.5, color: c.ink2),
                            ),
                            const SizedBox(height: 26),
                            MeloraButton(
                              'Search',
                              icon: LucideIcons.search,
                              kind: ButtonKind.primary,
                              onPressed: context.shell.focusSearch,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        PageSection(
          child: Appear(
            index: 3,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text('Try', style: MeloraText.body.copyWith(color: c.ink3)),
                ),
                for (final term in _suggestions) MeloraChip(term, onTap: () => context.shell.searchFor(term)),
              ],
            ),
          ),
        ),
        PageSection(
          child: Appear(
            index: 5,
            child: LayoutBuilder(
              builder: (context, box) {
                final cards = [
                  ListenableBuilder(
                    listenable: context.app.sync,
                    builder: (context, _) => context.app.sync.status == SyncStatus.signedOut
                        ? _StartCard(
                            icon: LucideIcons.refreshCw,
                            title: 'Bring your library here',
                            text: 'Sign in with Google to get what you saved on another device.',
                            onTap: () => showAccountPanel(context),
                          )
                        : _StartCard(
                            icon: LucideIcons.cloud,
                            title: 'You’re signed in',
                            text: 'What you save here shows up on your other devices.',
                            onTap: () => showAccountPanel(context),
                          ),
                  ),
                  _StartCard(
                    icon: LucideIcons.clipboardPaste,
                    title: 'Bring it from another app',
                    text: 'Playlists from Spotify, Apple Music, YouTube Music and more, by link or as a file.',
                    onTap: () => context.shell.go(Section.import),
                  ),
                  _StartCard(
                    icon: LucideIcons.listMusic,
                    title: 'Start with an example',
                    text: 'A playlist to look around in. It goes away in one press.',
                    onTap: context.app.starter.add,
                  ),
                ];
                return box.maxWidth < 760
                    ? Column(spacing: 12, children: cards)
                    : IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 16,
                          children: [for (final card in cards) Expanded(child: card)],
                        ),
                      );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({required this.icon, required this.title, required this.text, required this.onTap});
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      radius: 20,
      give: 0.98,
      builder: (context, states) => Pane(
        radius: 20,
        color: states.hovered ? c.raised : null,
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, size: 21, color: c.accent),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: MeloraText.title.copyWith(color: c.ink)),
                  const SizedBox(height: 4),
                  Text(text, style: MeloraText.meta.copyWith(color: c.ink3, height: 1.4)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The record that rolls into the welcome banner and comes to rest.
class _RollingIn extends StatefulWidget {
  const _RollingIn();

  @override
  State<_RollingIn> createState() => _RollingInState();
}

class _RollingInState extends State<_RollingIn> with SingleTickerProviderStateMixin {
  late final _roll = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_roll.value == 0) context.reducedMotion ? _roll.value = 1 : _roll.forward();
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _roll, curve: Curves.easeOutQuart);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: curve,
        builder: (context, disc) => Transform.translate(offset: Offset(260 * (1 - curve.value), 0), child: disc),
        child: RepaintBoundary(
          child: CustomPaint(
            painter: DiscPainter(
              angle: Tween(begin: 4.4, end: -0.5).animate(curve),
              label: const Color(0xffc2a9ff),
              ink: const Color(0xff3a2466),
            ),
          ),
        ),
      ),
    );
  }
}

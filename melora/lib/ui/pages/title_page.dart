import 'dart:async';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/catalog.dart';
import '../../catalog/titles.dart';
import '../../core/format.dart';
import '../../models/music.dart';
import '../../models/title_ids.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/menu.dart';
import '../widgets/states.dart';
import 'detail_page.dart';

/// A movie or a TV show.
class TitlePage extends StatefulWidget {
  const TitlePage({required this.title, this.heroTag, super.key});
  final ScreenTitle title;
  final Object? heroTag;

  @override
  State<TitlePage> createState() => _TitlePageState();
}

class _TitlePageState extends State<TitlePage> with Fetching {
  Fetched<TitleDetails> _details = const Fetched.loading();

  /// A saved copy knows more than a search result.
  late final _known = (context.app.library.savedVersionOf(widget.title)?.entity ?? widget.title) as ScreenTitle;

  /// One that was added by hand is in no database, unless a link says otherwise.
  late final _isListed = _known.numbers.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_isListed) unawaited(_load());
  }

  Future<void> _load() => fetch<TitleDetails>(
    () => context.app.catalog.titles.details(_known, language: context.app.settings.value.wikiLang, cancel: cancel),
    (result) => _details = result,
  );

  @override
  Widget build(BuildContext context) {
    final details = _details.value, found = details?.title;
    // What was taken for a movie can turn out to be a show.
    final title = found == null ? _known : _known.copyWith(type: found.type).enrichedBy(found) as ScreenTitle;
    final isShow = title.type == ItemType.show;
    final length = formatTotalDuration((title.minutes ?? 0) * 60000);
    return DetailPage(
      entity: title,
      kind: title.type.one,
      heroTag: widget.heroTag,
      facts: [
        if (title.year case final year?) '$year',
        if (length.isNotEmpty) isShow ? '$length an episode' : length,
        if (title.genres.isNotEmpty) title.genres.take(3).join(', '),
      ],
      warning: _details.error,
      side: [YoursCard(title)],
      main: [
        if (isShow && _isListed && _details.error == null)
          details == null
              ? const DetailCard(title: _Seasons.name, padded: false, child: RowSkeletons(covers: false))
              : _Seasons(title, details),
        if (details != null && details.about.isNotEmpty)
          WikiCard(
            WikiSummary(extract: details.about, url: details.source.url),
            link: 'From ${details.source.label}',
          ),
        OpenInCard(title),
        if (details != null && details.cast.isNotEmpty) _Cast(details.cast),
        FactsCard(
          entity: title,
          web: [
            ?details?.source,
            for (final MapEntry(key: db, value: number) in title.numbers.entries)
              if (db.label != details?.source.label) (label: db.label, url: db.pageOf(title.type, number)),
            ...?details?.web,
          ],
          facts: [
            if (title.credit.isNotEmpty) (isShow ? 'Channel' : 'Directed by', title.credit),
            if (title.date != null) (isShow ? 'First aired' : 'Released', formatDate(title.date)),
            ...?details?.facts,
            if (title.manual) ('Source', 'Added by hand'),
          ],
        ),
      ],
    );
  }
}

class _Cast extends StatelessWidget {
  const _Cast(this.cast);
  final List<({String name, String role})> cast;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DetailCard(
      title: 'Cast',
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = (box.maxWidth / MediaQuery.textScalerOf(context).scale(150)).floor().clamp(1, 4);
          return Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final (:name, :role) in cast)
                SizedBox(
                  width: (box.maxWidth - 14 * (columns - 1)) / columns,
                  child: MergeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(name, style: MeloraText.title.copyWith(fontSize: 14.5, color: c.ink)),
                        if (role.isNotEmpty) Text(role, style: MeloraText.meta.copyWith(color: c.ink3)),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The episodes of a show, season by season, each with a tick for having seen it.
class _Seasons extends StatefulWidget {
  const _Seasons(this.title, this.details);
  final ScreenTitle title;
  final TitleDetails details;

  static const name = 'Seasons and episodes';

  @override
  State<_Seasons> createState() => _SeasonsState();
}

class _SeasonsState extends State<_Seasons> with Fetching {
  /// Specials, which are season 0, come last and don't count towards the show.
  late final _regular = widget.details.seasons.where((s) => s.number > 0).toList();
  late final _all = [..._regular, ...widget.details.seasons.where((s) => s.number == 0)];
  late Season? _shown = _all.firstOrNull;

  /// What was asked for so far, by the number of the season.
  final _lists = <int, Fetched<List<Episode>>>{};

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  /// Opens the first season with something left to see, or else the last one
  /// that is more than an announcement.
  Future<void> _start() async {
    // It has sent all of them along. From the others each season is a request.
    if (widget.details.source.label == TitleDb.tvmaze.label) await Future.wait(_regular.map(_load));
    for (final season in _regular) {
      if (!mounted || _isSeen(season, _watch)) continue;
      await _show(season);
      // How many episodes are out is only certain once it is loaded.
      // shortcut: OMDb tells no lengths, so there it looks through the seasons
      // seen one after another. Load them side by side if that ever takes long.
      if (!mounted || _shown != season || !_isSeen(season, _watch)) return;
    }
    final known = _regular.where((s) => (_lists[s.number]?.value?.length ?? s.count) != 0);
    if (known.lastOrNull ?? _shown case final season? when mounted) await _show(season);
  }

  Future<void> _show(Season season) async {
    setState(() => _shown = season);
    if (_lists[season.number]?.value == null) await _load(season);
  }

  Future<void> _load(Season season) => fetch<List<Episode>>(season.load, (result) => _lists[season.number] = result);

  Watch get _watch => context.app.library.savedVersionOf(widget.title)?.watch ?? const Watch();

  /// How many episodes of a season are out and how many of them were seen. Until
  /// it is loaded that comes from its length, which not every database tells.
  ({int seen, int? out}) _count(Season season, Watch watch) {
    final today = dayOf(DateTime.now());
    if (_lists[season.number]?.value case final episodes?) {
      final out = episodes.where((e) => e.isOut(today)).toList();
      return (seen: out.where((e) => watch.saw(e.id, e.date)).length, out: out.length);
    }
    final length = (season.date ?? '').compareTo(today) > 0 ? 0 : season.count;
    final ticks = [
      for (final MapEntry(:key, :value) in watch.episodes.entries)
        if (key.startsWith('${season.number}x')) value,
    ];
    // No episode has an empty id, so this only asks whether the whole show was
    // marked after the season began.
    final seen = length != null && watch.saw('', season.date)
        ? length - ticks.where((seen) => !seen).length
        : ticks.where((seen) => seen).length;
    return (seen: seen, out: length);
  }

  bool _isSeen(Season season, Watch watch) {
    final (:seen, :out) = _count(season, watch);
    return out != null && seen >= out;
  }

  /// Ticks [episodes] or takes their ticks away. The last one that was missing
  /// marks the whole show as watched.
  void _tick(List<Episode> episodes, {required bool seen, String? done}) {
    final library = context.app.library, title = widget.title;
    var before = const Watch();
    var message = done;
    context.setWatch(title, (now) {
      before = now;
      final next = now.tick([for (final e in episodes) e.id], seen: seen);
      // Ticking again what the day of the mark stands for doesn't move that day.
      final marked = Watch(on: now.on);
      final isNews = seen && episodes.any((e) => e.season > 0 && !marked.saw(e.id, e.date));
      if (!isNews || !_regular.every((season) => _isSeen(season, next))) return next;
      message = 'You’ve seen all of “${title.title}”, so it’s marked as watched';
      return next.watched(dayOf(DateTime.now()));
    });
    if (message case final message?) {
      context.shell.say(
        message,
        action: 'Undo',
        onAction: () {
          if (library.savedVersionOf(title) case final item?) library.setWatch(item.key, before);
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) {
      return DetailCard(
        title: _Seasons.name,
        child: Text(
          '${widget.details.source.label} has no list of the episodes.',
          style: MeloraText.body.copyWith(color: context.colors.ink3),
        ),
      );
    }
    return ListenableBuilder(
      listenable: context.app.library,
      builder: (context, _) {
        final watch = _watch;
        final counts = [for (final season in _regular) _count(season, watch)];
        final seen = counts.fold(0, (sum, count) => sum + count.seen);
        final out = counts.any((count) => count.out == null) ? null : counts.fold(0, (sum, count) => sum + count.out!);
        final list = _lists[shown.number] ?? const Fetched.loading();
        final today = dayOf(DateTime.now());
        final open = [...?list.value?.where((e) => e.isOut(today))];
        final left = open.where((e) => !watch.saw(e.id, e.date)).toList();
        return DetailCard(
          title: _Seasons.name,
          padded: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_regular.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                  child: Text(_progress(seen, out), style: MeloraText.meta.copyWith(color: context.colors.ink3)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _seasonButton(shown, watch),
                    if (open.isNotEmpty)
                      _button(
                        left.isEmpty ? 'Unmark season' : 'Mark season watched',
                        onPressed: () => left.isEmpty
                            ? _tick(open, seen: false, done: 'Unmarked ${shown.label}')
                            : _tick(left, seen: true, done: 'Marked ${shown.label} as watched'),
                      ),
                  ],
                ),
              ),
              if (list.error case final error?)
                ErrorNote(error, onRetry: () => _load(shown))
              else if (list.value?.isEmpty ?? false)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                  child: Text(
                    'No episodes are known yet.',
                    style: MeloraText.body.copyWith(color: context.colors.ink3),
                  ),
                )
              else if (list.value case final episodes?)
                _Episodes(
                  episodes,
                  key: ValueKey(shown.number),
                  watch: watch,
                  today: today,
                  onTick: (episode, seen) => _tick([episode], seen: seen),
                )
              else
                RowSkeletons(count: math.min(shown.count ?? 6, 8), covers: false),
            ],
          ),
        );
      },
    );
  }

  static String _progress(int seen, int? out) => switch (out) {
    null => '${formatNumber(seen)} watched',
    0 => 'Not out yet',
    _ => '${formatNumber(seen)} of ${formatNumber(out)} watched',
  };

  Widget _seasonButton(Season shown, Watch watch) => Builder(
    builder: (context) => _button(
      shown.label,
      icon: LucideIcons.chevronsUpDown,
      onPressed: () => showMeloraMenu(
        context,
        entries: [
          for (final season in _all)
            MenuEntry(
              null,
              season.label,
              () => unawaited(_show(season)),
              about: switch (_count(season, watch)) {
                (:final seen, :final out) => _progress(seen, out),
              },
              checked: season == shown,
            ),
        ],
      ),
    ),
  );

  /// Small, so that two fit beside each other on a phone, but high enough for a thumb there.
  Widget _button(String label, {required VoidCallback onPressed, IconData? icon}) => SizedBox(
    height: context.isCompact ? 48 : null,
    child: MeloraButton(label, icon: icon, small: true, onPressed: onPressed),
  );
}

/// The episodes of one season. A long one scrolls on its own, since a list as
/// tall as all of its rows would have to build every one of them.
class _Episodes extends StatefulWidget {
  const _Episodes(this.episodes, {required this.watch, required this.today, required this.onTick, super.key});
  final List<Episode> episodes;
  final Watch watch;
  final String today;
  final void Function(Episode episode, bool seen) onTick;

  @override
  State<_Episodes> createState() => _EpisodesState();
}

class _EpisodesState extends State<_Episodes> {
  static const _many = 40;
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Widget _row(Episode episode, double height, {int lines = 1}) {
    final isOut = episode.isOut(widget.today), seen = widget.watch.saw(episode.id, episode.date);
    return _EpisodeRow(
      episode,
      height: height,
      lines: lines,
      seen: isOut && seen,
      onTap: isOut ? () => widget.onTick(episode, !seen) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.episodes;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle style) => scaler.scale(style.fontSize!) * style.height!;
    final height = math.max(56.0, line(MeloraText.title) + line(MeloraText.meta) + 20);
    if (episodes.length <= _many) return Column(children: [for (final e in episodes) _row(e, height, lines: 2)]);
    final room = math.min(MediaQuery.sizeOf(context).height * 0.6, height * 9.5);
    // It begins just above the first one that is left to see.
    final next = episodes.indexWhere((e) => !widget.watch.saw(e.id, e.date));
    _scroll ??= ScrollController(
      initialScrollOffset: ((next - 1) * height).clamp(0, height * episodes.length - room).toDouble(),
    );
    return SizedBox(
      height: room,
      child: ListView.builder(
        controller: _scroll,
        padding: EdgeInsets.zero,
        itemExtent: height,
        itemCount: episodes.length,
        itemBuilder: (context, i) => _row(episodes[i], height),
      ),
    );
  }
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow(this.episode, {required this.height, required this.lines, required this.seen, required this.onTap});
  final Episode episode;

  /// With a name of one line. With more [lines] it can get taller.
  final double height;
  final int lines;
  final bool seen;

  /// Null while it isn't out yet.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isOut = onTap != null;
    final notes = [
      if (episode.date != null) '${isOut ? '' : 'Airs '}${formatDate(episode.date)}',
      if (episode.minutes case final minutes? when minutes > 0) formatTotalDuration(minutes * 60000),
    ].join(', ');
    return Semantics(
      checked: seen,
      child: Pressable(
        onTap: onTap,
        isButton: false,
        label: ['Episode ${episode.number}', episode.title, if (notes.isNotEmpty) notes].join(', '),
        radius: 14,
        give: 0.985,
        builder: (context, states) => AnimatedContainer(
          duration: context.motion(140),
          constraints: BoxConstraints(minHeight: height),
          padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
          decoration: BoxDecoration(
            color: states.hovered || states.pressed ? c.raised : c.raised.faded(0),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                child: Text(
                  '${episode.number}',
                  textAlign: TextAlign.center,
                  style: MeloraText.number.copyWith(fontSize: 14, color: c.ink3),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      episode.title,
                      maxLines: lines,
                      overflow: TextOverflow.ellipsis,
                      style: MeloraText.title.copyWith(color: isOut ? c.ink : c.ink3),
                    ),
                    if (notes.isNotEmpty)
                      Text(
                        notes,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MeloraText.meta.copyWith(color: c.ink3),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (isOut)
                AnimatedContainer(
                  duration: context.motion(180),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: seen ? c.accent : c.accent.faded(0),
                    border: Border.all(color: seen ? c.accent : c.ink3, width: 1.8),
                  ),
                  child: AnimatedScale(
                    scale: seen ? 1 : 0,
                    duration: context.motion(260),
                    curve: Curves.easeOutBack,
                    child: Icon(Icons.check_rounded, size: 16, color: c.onAccent),
                  ),
                )
              else
                Icon(LucideIcons.calendarClock, size: 18, color: c.ink3),
            ],
          ),
        ),
      ),
    );
  }
}

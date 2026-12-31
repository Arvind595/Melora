import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../catalog/api_client.dart';
import '../../catalog/catalog.dart';
import '../../catalog/mb_mapping.dart' show WebLink;
import '../../catalog/request_queue.dart';
import '../../core/format.dart';
import '../../core/json.dart';
import '../../data/cover_loader.dart';
import '../../models/music.dart';
import '../../players/services.dart';
import '../actions.dart';
import '../app_scope.dart';
import '../panels/share_panel.dart';
import '../panels/tags_panel.dart';
import '../theme/pane.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/cover.dart';
import '../widgets/heart.dart';
import '../widgets/page.dart';
import '../widgets/service_badge.dart';
import '../widgets/states.dart';
import '../widgets/watch.dart';
import 'record_crate.dart' show PlayButton;

/// Something being fetched: not there yet, there, or failed.
class Fetched<T> {
  const Fetched.loading() : value = null, error = null;
  const Fetched.done(this.value) : error = null;
  const Fetched.failed(this.error) : value = null;
  final T? value;
  final String? error;

  bool get isLoading => value == null && error == null;
}

/// Fetching for a page, stopped when the page closes.
mixin Fetching<W extends StatefulWidget> on State<W> {
  final cancel = CancelToken();

  @override
  void dispose() {
    cancel.cancel();
    super.dispose();
  }

  /// Runs [request], reporting to [report] inside [setState].
  Future<T?> fetch<T>(Future<T> Function() request, void Function(Fetched<T> result) report) async {
    if (mounted) setState(() => report(const Fetched.loading()));
    try {
      final value = await request();
      if (!mounted) return null;
      setState(() => report(Fetched.done(value)));
      return value;
    } on CancelledException {
      return null;
    } on Object catch (error) {
      if (mounted) setState(() => report(Fetched.failed(catalogMessage(error))));
      return null;
    }
  }
}

/// The opening shared by the pages of all kinds of items, with the page's own
/// sections below it.
class DetailPage extends StatefulWidget {
  const DetailPage({
    required this.entity,
    required this.kind,
    required this.facts,
    required this.main,
    this.side = const [],
    this.heroTag,
    this.onArtist = true,
    this.warning,
    super.key,
  });

  final MusicEntity entity;

  /// "Song", "Live album"…
  final String kind;

  /// Short facts on one line under the title.
  final List<String> facts;

  /// Sections in the wide column and in the narrow one beside it.
  final List<Widget> main, side;
  final Object? heroTag;

  /// Shows who it is by.
  final bool onArtist;
  final String? warning;

  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> with TickerProviderStateMixin {
  final _scroll = ScrollController();
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  late final _spin = AnimationController.unbounded(vsync: this);
  late final _shown = _Opening(_open, _scroll);
  late final _turn = _Turning(_spin, _scroll);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_open.value > 0 || _open.isAnimating) return;
    if (context.reducedMotion) {
      _open.value = 1;
      return;
    }
    // The cover lands first, then the record comes out.
    Future<void>.delayed(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      _open.forward();
      _spin.animateWith(FrictionSimulation(0.34, 0, 4.4));
    });
  }

  @override
  void dispose() {
    _shown.dispose();
    _turn.dispose();
    _open.dispose();
    _spin.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CoverTint(
    entity: widget.entity,
    mood: CoverMood.full,
    builder: (context, tint) => MeloraPage(
      title: widget.entity.title,
      showTitle: false,
      controller: _scroll,
      slivers: [
        PageSection(
          bottom: 34,
          child: LayoutBuilder(
            builder: (context, box) => box.maxWidth < 720 ? _tall(context, box.maxWidth, tint) : _wide(context, tint),
          ),
        ),
        if (widget.warning case final warning?) PageSection(bottom: 24, child: ErrorNote(warning)),
        SliverToBoxAdapter(
          child: LayoutBuilder(
            builder: (context, box) {
              final gutter = PageGutter.of(context);
              final width = box.maxWidth - gutter * 2;
              List<Widget> column(List<Widget> parts) => [
                for (final (i, part) in parts.indexed) Appear(index: i + 3, child: part),
              ];
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: width < 860
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 20,
                        children: column([...widget.side, ...widget.main]),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 24,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 20,
                              children: column(widget.main),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 20,
                              children: column(widget.side),
                            ),
                          ),
                        ],
                      ),
              );
            },
          ),
        ),
      ],
    ),
  );

  Widget _art(double side, Color tint) {
    // A poster is taller and narrower than a sleeve, for about the same area.
    final ratio = Cover.ratioOf(widget.entity.type), height = ratio == 1 ? side : side * 1.2;
    return SizedBox(
      width: height * ratio,
      height: height,
      child: SleeveWithDisc(
        entity: widget.entity,
        open: _shown,
        turn: _turn,
        heroTag: widget.heroTag,
        tint: tint,
        shadow: true,
      ),
    );
  }

  bool get _hasDisc => SleeveWithDisc.hasDisc(widget.entity.type);

  Widget _tall(BuildContext context, double width, Color tint) {
    final side = math.min(width * 0.62, 270.0);
    return Column(
      children: [
        const SizedBox(height: 8),
        // Sleeve and record are centred together, so the sleeve makes way.
        AnimatedBuilder(
          animation: _shown,
          builder: (context, child) =>
              Transform.translate(offset: Offset(_hasDisc ? -side * 0.2 * _shown.value : 0, 0), child: child),
          child: _art(side, tint),
        ),
        const SizedBox(height: 28),
        ..._words(context, centered: true),
      ],
    );
  }

  Widget _wide(BuildContext context, Color tint) {
    final side = context.isExpanded ? 270.0 : 216.0;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        children: [
          _art(side, tint),
          AnimatedBuilder(
            animation: _shown,
            builder: (context, _) => SizedBox(width: 40 + (_hasDisc ? side * 0.4 * _shown.settled : 0)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: _words(context, centered: false)),
          ),
        ],
      ),
    );
  }

  List<Widget> _words(BuildContext context, {required bool centered}) {
    final c = context.colors;
    final entity = widget.entity;
    final align = centered ? TextAlign.center : TextAlign.start;
    final long = entity.title.length;
    final size = centered ? (long > 26 ? 28.0 : 35.0) : (long > 44 ? 34.0 : (long > 24 ? 44.0 : 56.0));
    return [
      Text(
        widget.kind,
        textAlign: align,
        style: MeloraText.label.copyWith(color: c.ink2),
      ),
      const SizedBox(height: 8),
      // The title stretches to its full width as the record slides out.
      TweenAnimationBuilder(
        tween: Tween(begin: context.reducedMotion ? 1.0 : 0.0, end: 1.0),
        duration: context.motion(900),
        curve: MeloraCurves.enter,
        builder: (context, t, _) => Semantics(
          header: true,
          child: Text(
            entity.title,
            textAlign: align,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: archivo(size, weight: 770, width: 84 + 32 * t, height: 1.06, spacing: -size * 0.026, color: c.ink),
          ),
        ),
      ),
      const SizedBox(height: 12),
      // What it is called where it comes from.
      if (entity case ScreenTitle(disambiguation: final original?))
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            original,
            textAlign: align,
            style: MeloraText.body.copyWith(fontSize: 16, color: c.ink2),
          ),
        ),
      if (widget.onArtist && entity.credit.isNotEmpty) ArtistLinks(entity, align: align),
      if (widget.facts.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            widget.facts.join('  ·  '),
            textAlign: align,
            style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink2),
          ),
        ),
      const SizedBox(height: 22),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: centered ? WrapAlignment.center : WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PlayButton(entity),
          // Together, so that a narrow phone doesn't leave one of them alone on a line.
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              _HeaderSave(entity),
              MeloraIconButton(
                LucideIcons.qrCode,
                tooltip: 'Share',
                size: 46,
                filled: true,
                onPressed: () => shareEntity(context, entity),
              ),
              Builder(
                builder: (context) => MeloraIconButton(
                  LucideIcons.ellipsis,
                  tooltip: 'More',
                  size: 46,
                  filled: true,
                  onPressed: () => context.showItemMenu(entity),
                ),
              ),
            ],
          ),
        ],
      ),
    ];
  }
}

/// The save button beside the play button. Quieter once saved.
class _HeaderSave extends StatelessWidget {
  const _HeaderSave(this.entity);
  final MusicEntity entity;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: context.colors.raised, shape: BoxShape.circle),
    child: SaveButton(entity, size: 46),
  );
}

/// How far the record is out: driven by the page opening, then by scrolling,
/// which rolls it back into its sleeve.
class _Opening extends Animation<double> with AnimationWithParentMixin<double> {
  _Opening(this.parent, this._scroll) {
    _scroll.addListener(_scrolled);
  }

  @override
  final AnimationController parent;
  final ScrollController _scroll;
  final _listeners = <VoidCallback>[];

  double get settled => MeloraCurves.enter.transform(parent.value);
  double get _scrolledBy => _scroll.hasClients ? _scroll.offset.clamp(0.0, 260.0) : 0;

  @override
  double get value => settled * (1 - _scrolledBy / 260);

  void _scrolled() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  void addListener(VoidCallback listener) {
    _listeners.add(listener);
    parent.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
    parent.removeListener(listener);
  }

  void dispose() => _scroll.removeListener(_scrolled);
}

/// Turning from the push at the start, plus what scrolling adds.
class _Turning extends Animation<double> with AnimationWithParentMixin<double> {
  _Turning(this.parent, this._scroll);
  @override
  final AnimationController parent;
  final ScrollController _scroll;

  @override
  double get value => parent.value - (_scroll.hasClients ? _scroll.offset * 0.012 : 0);

  void dispose() {}
}

/// The people behind an item, each leading to their page.
class ArtistLinks extends StatelessWidget {
  const ArtistLinks(this.entity, {this.align = TextAlign.start, super.key});
  final MusicEntity entity;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = MeloraText.title.copyWith(fontSize: 18, color: c.ink);
    if (entity.artists.isEmpty) return Text(entity.credit, textAlign: align, style: style);
    return Wrap(
      alignment: align == TextAlign.center ? WrapAlignment.center : WrapAlignment.start,
      spacing: 6,
      children: [
        for (final (i, artist) in entity.artists.indexed)
          Pressable(
            onTap: () => context.shell.openArtist(artist),
            radius: 6,
            builder: (context, states) => Text(
              '${artist.name}${i < entity.artists.length - 1 ? ',' : ''}',
              style: style.copyWith(
                decoration: states.hovered ? TextDecoration.underline : null,
                decorationColor: c.ink3,
              ),
            ),
          ),
      ],
    );
  }
}

/// A titled card on an item page.
class DetailCard extends StatelessWidget {
  const DetailCard({required this.title, required this.child, this.trailing, this.padded = true, super.key});
  final String title;
  final Widget child;
  final Widget? trailing;

  /// Off for lists, whose rows bring their own space.
  final bool padded;

  @override
  Widget build(BuildContext context) => Pane(
    padding: EdgeInsets.fromLTRB(padded ? 22 : 12, 20, padded ? 22 : 12, padded ? 22 : 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: padded ? 0 : 10),
          child: SectionTitle(title, trailing: trailing),
        ),
        child,
      ],
    ),
  );
}

/// Every service the item can be opened in. Exact links come out ahead.
class OpenInCard extends StatelessWidget {
  const OpenInCard(this.entity, {super.key});
  final MusicEntity entity;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: context.app.settings,
    builder: (context, _) {
      final prefs = context.app.settings.value.links;
      final links = [...linksFor(entity, prefs, players: true), ...linksFor(entity, prefs, players: false)];
      if (links.isEmpty) return const SizedBox.shrink();
      return DetailCard(
        title: 'Open in',
        child: LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 190).floor().clamp(1, 4);
            final width = (box.maxWidth - 8 * (columns - 1)) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final link in links) SizedBox(width: width, child: _ServiceTile(link, entity))],
            );
          },
        ),
      );
    },
  );
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile(this.link, this.entity);
  final ServiceLink link;
  final MusicEntity entity;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: () => context.openIn(entity, link),
      label: '${link.service.name}, ${link.exact ? 'exact link' : 'search'}',
      radius: 14,
      builder: (context, states) => AnimatedContainer(
        duration: context.motion(140),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: states.hovered ? c.high : c.raised, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            ServiceBadge(link.service, size: 30),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    link.service.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MeloraText.label.copyWith(fontSize: 13.5, color: c.ink),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    link.exact ? 'Exact link' : 'Search',
                    style: MeloraText.meta.copyWith(fontSize: 12, color: link.exact ? c.good : c.ink3),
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

/// What the user adds to a saved item, or an invitation to save it.
class YoursCard extends StatelessWidget {
  const YoursCard(this.entity, {super.key});
  final MusicEntity entity;

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final item = library.savedVersionOf(entity);
        final c = context.colors;
        final marks = switch (entity) {
          final ScreenTitle title => _Marks(title, item?.watch ?? const Watch()),
          _ => null,
        };
        return AnimatedSize(
          duration: context.motion(340),
          curve: MeloraCurves.emphasized,
          alignment: Alignment.topCenter,
          child: item == null
              ? DetailCard(
                  title: 'Make it yours',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 18,
                    children: [
                      ?marks,
                      Text(
                        '${marks == null ? 'Save' : 'Mark or save'} this ${entity.type.word} to rate it, tag it, '
                        'write notes and file it in your sets.',
                        style: MeloraText.body.copyWith(color: c.ink2),
                      ),
                      SaveButton(entity, labelled: true),
                    ],
                  ),
                )
              : DetailCard(
                  title: 'Yours',
                  trailing: Text('Saved ${relativeTime(item.addedAt)}', style: MeloraText.meta.copyWith(color: c.ink3)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 20,
                    children: [
                      ?marks,
                      Transform.translate(
                        offset: const Offset(-4, 0),
                        child: Stars(
                          value: item.rating,
                          size: 28,
                          onChanged: (stars) {
                            context.app.tick();
                            library.rate(item.key, stars);
                          },
                        ),
                      ),
                      _Field('Sets', _SetChips(item)),
                      _Field('Tags', TagEditor(item)),
                      _Field('Notes', _NotesField(item, key: ValueKey(item.key))),
                      _Field('Your links', _CustomLinks(item)),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// The marks of a movie or a show. They can be set before it is saved, which
/// saves it.
class _Marks extends StatelessWidget {
  const _Marks(this.title, this.watch);
  final ScreenTitle title;
  final Watch watch;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final beside = box.maxWidth >= MediaQuery.textScalerOf(context).scale(290);
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final mark in WatchMark.values)
            SizedBox(width: beside ? (box.maxWidth - 8) / 2 : box.maxWidth, child: _tile(context, mark)),
        ],
      );
    },
  );

  Widget _tile(BuildContext context, WatchMark mark) {
    final c = context.colors;
    final on = mark.isOn(watch);
    final day = mark == WatchMark.watched && on ? formatDate(watch.on) : null;
    return Semantics(
      checked: on,
      child: Pressable(
        onTap: () => context.setWatch(title, mark.flip),
        isButton: false,
        label: [mark.label, ?day].join(', '),
        radius: 14,
        builder: (context, states) => AnimatedContainer(
          duration: context.motion(180),
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: on ? c.accent.withValues(alpha: 0.2) : (states.hovered ? c.high : c.raised),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? c.accent.withValues(alpha: 0.75) : Colors.transparent),
          ),
          child: Row(
            children: [
              Icon(mark.icon, size: 18, color: on ? c.accent : c.ink2),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mark.label, style: MeloraText.label.copyWith(color: on ? c.ink : c.ink2)),
                    if (day != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(day, style: MeloraText.meta.copyWith(fontSize: 12.5, color: c.ink2)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.child);
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 9,
    children: [
      Text(label, style: MeloraText.label.copyWith(fontSize: 13.5, color: context.colors.ink2)),
      child,
    ],
  );
}

class _SetChips extends StatelessWidget {
  const _SetChips(this.item);
  final LibraryItem item;

  @override
  Widget build(BuildContext context) {
    final library = context.app.library;
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final (group: _, :sets) in library.groupedSets)
          for (final set in sets)
            MeloraChip(
              set.name,
              dot: Color(set.color),
              selected: set.itemKeys.contains(item.key),
              onTap: () {
                if (library.toggleInSet(set.id, item.key)) context.app.confirm();
              },
            ),
        MeloraChip(
          library.sets.isEmpty ? 'Add to a set' : 'New set',
          icon: LucideIcons.plus,
          onTap: () => context.addToSets([item.entity]),
        ),
      ],
    );
  }
}

/// Notes save themselves shortly after the last key.
class _NotesField extends StatefulWidget {
  const _NotesField(this.item, {super.key});
  final LibraryItem item;

  @override
  State<_NotesField> createState() => _NotesFieldState();
}

class _NotesFieldState extends State<_NotesField> {
  late final _library = context.app.library;
  late final _text = TextEditingController(text: widget.item.notes);
  final _focus = FocusNode();
  Timer? _timer;
  bool _justSaved = false;

  @override
  void didUpdateWidget(_NotesField old) {
    super.didUpdateWidget(old);
    // Changed on another device while nobody is typing here.
    if (!_focus.hasFocus && _timer == null && _text.text != widget.item.notes) _text.text = widget.item.notes;
  }

  @override
  void dispose() {
    if (_timer?.isActive ?? false) {
      _timer!.cancel();
      // The page is closing: save after this frame, when listeners may rebuild.
      final key = widget.item.key, text = _text.text;
      scheduleMicrotask(() => _library.setNotes(key, text));
    }
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _timer?.cancel();
    if (_justSaved) setState(() => _justSaved = false);
    _timer = Timer(const Duration(milliseconds: 700), () {
      _timer = null;
      _library.setNotes(widget.item.key, text);
      if (mounted) setState(() => _justSaved = true);
    });
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    focusNode: _focus,
    onChanged: _typed,
    minLines: 2,
    maxLines: 10,
    maxLength: 5000,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(
      hintText: widget.item.type.isMusic
          ? 'Where you first heard it, the best version…'
          : 'Who told you about it, the best scene…',
      counterText: '',
      suffixIcon: _justSaved
          ? Tooltip(
              message: 'Saved',
              child: Icon(LucideIcons.check, size: 16, color: context.colors.good),
            )
          : null,
    ),
  );
}

class _CustomLinks extends StatefulWidget {
  const _CustomLinks(this.item);
  final LibraryItem item;

  @override
  State<_CustomLinks> createState() => _CustomLinksState();
}

class _CustomLinksState extends State<_CustomLinks> {
  final _url = TextEditingController(), _label = TextEditingController();
  bool _adding = false;

  @override
  void dispose() {
    _url.dispose();
    _label.dispose();
    super.dispose();
  }

  void _add() {
    if (!isWebUrl(_url.text)) return;
    context.app.library.setCustomLinks(widget.item.key, [
      ...widget.item.customLinks,
      CustomLink(url: _url.text.trim(), label: _label.text.trim()),
    ]);
    _url.clear();
    _label.clear();
    setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final links = widget.item.customLinks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (links.isNotEmpty)
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final link in links)
                MeloraChip(
                  link.text,
                  icon: LucideIcons.link,
                  onTap: () => context.openWeb(link.url),
                  onRemove: () => context.app.library.setCustomLinks(widget.item.key, [
                    for (final l in links)
                      if (l != link) l,
                  ]),
                ),
            ],
          ),
        if (!_adding)
          MeloraChip('Add a link', icon: LucideIcons.plus, onTap: () => setState(() => _adding = true))
        else ...[
          TextField(
            controller: _url,
            autofocus: true,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'https://…'),
            onChanged: (_) => setState(() {}),
          ),
          TextField(
            controller: _label,
            maxLength: 60,
            decoration: InputDecoration(
              hintText: 'Name, such as ${widget.item.type.isMusic ? 'Live at Wembley' : 'Trailer'} (optional)',
              counterText: '',
            ),
            onSubmitted: (_) => _add(),
          ),
          Row(
            spacing: 8,
            children: [
              MeloraButton(
                'Add link',
                small: true,
                kind: ButtonKind.primary,
                onPressed: isWebUrl(_url.text) ? _add : null,
              ),
              MeloraButton(
                'Cancel',
                small: true,
                kind: ButtonKind.ghost,
                onPressed: () => setState(() => _adding = false),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class WikiCard extends StatelessWidget {
  const WikiCard(this.wiki, {this.link = 'Read more on Wikipedia', super.key});
  final WikiSummary wiki;

  /// Says where the text is from and leads there.
  final String link;

  @override
  Widget build(BuildContext context) {
    if (wiki.extract.isEmpty) return const SizedBox.shrink();
    return DetailCard(
      title: 'About',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (wiki.image case final image? when !context.isCompact)
                Padding(
                  padding: const EdgeInsets.only(right: 20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image(
                      image: CoverImage(context.app.covers, [image]),
                      width: 150,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  wiki.extract,
                  style: MeloraText.body.copyWith(fontSize: 15.5, height: 1.6, color: context.colors.ink2),
                ),
              ),
            ],
          ),
          MeloraButton(link, small: true, icon: LucideIcons.externalLink, onPressed: () => context.openWeb(wiki.url)),
        ],
      ),
    );
  }
}

/// Facts in two columns, genres, and links to other sites.
class FactsCard extends StatelessWidget {
  const FactsCard({required this.entity, required this.facts, this.web = const [], super.key});
  final MusicEntity entity;
  final List<(String, String)> facts;
  final List<WebLink> web;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DetailCard(
      title: 'Details',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 18,
        children: [
          if (facts.isNotEmpty)
            Column(
              spacing: 10,
              children: [
                for (final (name, value) in facts)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 124,
                        child: Text(name, style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink3)),
                      ),
                      Expanded(
                        child: SelectableText(value, style: MeloraText.body.copyWith(fontSize: 14.5, color: c.ink)),
                      ),
                    ],
                  ),
              ],
            ),
          if (entity.genres.isNotEmpty)
            Wrap(spacing: 7, runSpacing: 7, children: [for (final genre in entity.genres) MeloraChip(genre)]),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final link in web.take(14))
                MeloraChip(link.label, icon: LucideIcons.externalLink, onTap: () => context.openWeb(link.url)),
              if (entity.type.isMusic && !entity.manual)
                MeloraChip('MusicBrainz', icon: LucideIcons.externalLink, onTap: () => context.openWeb(entity.pageUrl)),
            ],
          ),
        ],
      ),
    );
  }
}

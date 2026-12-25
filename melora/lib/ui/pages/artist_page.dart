import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../catalog/api_client.dart';
import '../../catalog/catalog.dart';
import '../../catalog/mb_mapping.dart';
import '../../catalog/request_queue.dart';
import '../../core/format.dart';
import '../../models/music.dart';
import '../../players/regions.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/controls.dart';
import '../widgets/items.dart';
import '../widgets/states.dart';
import 'detail_page.dart';

class ArtistPage extends StatefulWidget {
  const ArtistPage({required this.artist, this.heroTag, super.key});
  final Artist artist;
  final Object? heroTag;

  @override
  State<ArtistPage> createState() => _ArtistPageState();
}

class _ArtistPageState extends State<ArtistPage> with Fetching {
  Fetched<ArtistDetails> _details = const Fetched.loading();
  Fetched<WikiSummary?> _wiki = const Fetched.loading();
  Fetched<List<Song>> _popular = const Fetched.loading();

  final _albums = <Album>[];
  int? _next = 0;
  int _total = 0;
  bool _loadingAlbums = false;
  String? _albumsError;

  @override
  void initState() {
    super.initState();
    // Nothing is known about one that was added by hand.
    if (!widget.artist.manual) unawaited(_load());
  }

  Future<void> _load() async {
    final app = context.app;
    unawaited(
      fetch<List<Song>>(() => app.catalog.popularSongs(widget.artist, cancel: cancel), (result) => _popular = result),
    );
    final details = await fetch(
      () => app.catalog.artist(widget.artist.mbid, cancel: cancel),
      (result) => _details = result,
    );
    unawaited(_loadAlbums());
    if (details == null) return;
    await fetch<WikiSummary?>(
      () => app.catalog.wiki(details.relations, app.settings.value.wikiLang, cancel: cancel),
      (result) => _wiki = result,
    );
  }

  Future<void> _loadAlbums() async {
    final from = _next;
    if (from == null || _loadingAlbums || !mounted) return;
    setState(() {
      _loadingAlbums = true;
      _albumsError = null;
    });
    try {
      final page = await context.app.catalog.discography(widget.artist.mbid, offset: from, cancel: cancel);
      _albums.addAll(page.albums);
      _next = page.next;
      _total = page.total;
    } on CancelledException {
      return;
    } on Object catch (error) {
      _albumsError = catalogMessage(error);
    }
    if (mounted) setState(() => _loadingAlbums = false);
  }

  @override
  Widget build(BuildContext context) {
    final details = _details.value, wiki = _wiki.value;
    final artist = (widget.artist.enrichedBy(details?.artist ?? widget.artist) as Artist).copyWith(
      imageUrl: wiki?.image,
    );
    final place = countryName(artist.country) ?? artist.area;
    final begin = yearOf(artist.begin), end = yearOf(artist.end);
    final popular = _popular.value ?? const [];
    final sections = <DiscographySection, List<Album>>{};
    for (final album in _albums) {
      (sections[DiscographySection.of(album)] ??= []).add(album);
    }
    for (final list in sections.values) {
      list.sort((a, b) => (b.date ?? '').compareTo(a.date ?? ''));
    }
    return DetailPage(
      entity: artist,
      kind: artist.artistType ?? ItemType.artist.one,
      heroTag: widget.heroTag,
      onArtist: false,
      facts: [
        ?place,
        if (artist.beginArea case final from? when from != place) 'From $from',
        if (begin != null) end != null ? '$begin to $end' : (artist.ended ? '$begin' : 'Since $begin'),
        ?artist.disambiguation,
      ],
      warning: _details.error,
      side: [YoursCard(artist), OpenInCard(artist)],
      main: [
        if (!artist.manual && (_popular.isLoading || popular.isNotEmpty))
          DetailCard(
            title: 'Popular songs',
            padded: false,
            trailing: Text('Plays on ListenBrainz', style: MeloraText.meta.copyWith(color: context.colors.ink3)),
            child: _popular.isLoading
                ? const RowSkeletons(covers: false)
                : Column(
                    children: [
                      for (final (i, song) in popular.take(8).indexed)
                        EntityRow(
                          song,
                          number: '${i + 1}',
                          place: 'popular',
                          trailing: song.listens == null ? '' : formatCompact(song.listens!),
                          showAlbum: false,
                        ),
                    ],
                  ),
          ),
        if (wiki != null) WikiCard(wiki),
        for (final section in DiscographySection.values)
          if (sections[section] case final albums?) _Discography(section, albums),
        if (_loadingAlbums && _albums.isEmpty)
          const DetailCard(title: 'Albums', child: CardSkeletons(count: 5))
        else if (_albumsError case final error?)
          ErrorNote(error, onRetry: _loadAlbums)
        else if (_next != null && _albums.isNotEmpty)
          Center(
            child: MeloraButton(
              'Load more releases, ${_albums.length} of $_total',
              busy: _loadingAlbums,
              onPressed: _loadAlbums,
            ),
          ),
        FactsCard(
          entity: artist,
          web: details?.web ?? const [],
          facts: [
            if (artist.begin != null) (artist.artistType == 'Person' ? 'Born' : 'Started', formatDate(artist.begin)),
            if (artist.end != null) (artist.artistType == 'Person' ? 'Died' : 'Ended', formatDate(artist.end)),
            if (artist.sortName case final name? when name != artist.title) ('Sorted as', name),
            if (artist.manual) ('Source', 'Added by hand'),
          ],
        ),
      ],
    );
  }
}

/// One kind of release, as a line of covers that opens into a grid.
class _Discography extends StatefulWidget {
  const _Discography(this.section, this.albums);
  final DiscographySection section;
  final List<Album> albums;

  @override
  State<_Discography> createState() => _DiscographyState();
}

class _DiscographyState extends State<_Discography> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final albums = widget.albums;
    // The artist's name under every cover would only repeat the page title.
    Album quiet(Album a) => Album(
      mbid: a.mbid,
      title: a.title,
      date: a.date,
      primaryType: a.primaryType,
      secondaryTypes: a.secondaryTypes,
      artists: a.artists,
      releaseMbid: a.releaseMbid,
    );
    EntityCard card(int i) => EntityCard(quiet(albums[i]), place: widget.section.name, key: ValueKey(albums[i].key));
    return DetailCard(
      title: widget.section.label,
      trailing: albums.length > 4
          ? MeloraButton(
              _all ? 'Show fewer' : 'All ${albums.length}',
              small: true,
              kind: ButtonKind.ghost,
              onPressed: () => setState(() => _all = !_all),
            )
          : null,
      child: _all
          ? LayoutBuilder(
              builder: (context, box) {
                final columns = (box.maxWidth / 150).floor().clamp(2, 8);
                final tile = (box.maxWidth - 16 * (columns - 1)) / columns;
                return Wrap(
                  spacing: 16,
                  runSpacing: 20,
                  children: [for (var i = 0; i < albums.length; i++) SizedBox(width: tile, child: card(i))],
                );
              },
            )
          : CardStrip(tile: 138, count: albums.length, builder: (context, i) => card(i)),
    );
  }
}

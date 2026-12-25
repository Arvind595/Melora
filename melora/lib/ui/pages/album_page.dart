import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../catalog/catalog.dart';
import '../../core/format.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../theme/theme.dart';
import '../widgets/items.dart';
import '../widgets/states.dart';
import 'detail_page.dart';

class AlbumPage extends StatefulWidget {
  const AlbumPage({required this.album, this.heroTag, super.key});
  final Album album;
  final Object? heroTag;

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> with Fetching {
  Fetched<AlbumDetails> _details = const Fetched.loading();
  Fetched<ReleaseDetails> _release = const Fetched.loading();
  Fetched<WikiSummary?> _wiki = const Fetched.loading();

  @override
  void initState() {
    super.initState();
    // Nothing is known about one that was added by hand.
    if (!widget.album.manual) unawaited(_load());
  }

  Future<void> _load() async {
    final app = context.app;
    final details = await fetch(
      () => app.catalog.album(widget.album.mbid, cancel: cancel),
      (result) => _details = result,
    );
    if (details == null) return;
    unawaited(_loadTracks(details.album));
    unawaited(
      fetch<WikiSummary?>(
        () => app.catalog.wiki(details.relations, app.settings.value.wikiLang, cancel: cancel),
        (result) => _wiki = result,
      ),
    );
  }

  Future<void> _loadTracks(Album album) =>
      fetch<ReleaseDetails>(() => context.app.catalog.release(album, cancel: cancel), (result) => _release = result);

  @override
  Widget build(BuildContext context) {
    final details = _details.value, release = _release.value;
    // An album opened from a list may carry a note in place of its artist.
    final album = details == null
        ? widget.album
        : details.album.withLinks({...?release?.links, ...widget.album.links, ...details.album.links});
    final discs = release?.discs ?? const <Disc>[];
    final songs = [
      for (final disc in discs)
        for (final track in disc.tracks) track.song,
    ];
    final length = songs.fold(0, (sum, song) => sum + (song.lengthMs ?? 0));
    return DetailPage(
      entity: album,
      kind: [album.primaryType ?? ItemType.album.one, ...album.secondaryTypes.map((t) => t.toLowerCase())].join(', '),
      heroTag: widget.heroTag,
      facts: [
        if (album.year case final year?) '$year',
        if (songs.isNotEmpty) plural(songs.length, 'track'),
        if (length > 0) formatTotalDuration(length),
        ?release?.label,
      ],
      warning: _details.error,
      side: [YoursCard(album), OpenInCard(album)],
      main: [
        if (!album.manual && _details.error == null)
          DetailCard(title: 'Tracks', padded: false, child: _tracks(context, album, discs)),
        if (_wiki.value case final wiki?) WikiCard(wiki),
        FactsCard(
          entity: album,
          web: {...?details?.web, ...?release?.web}.toList(),
          facts: [
            if (album.date != null) ('First released', formatDate(album.date)),
            if (release?.label case final label?) ('Label', [label, ?release?.catalogNumber].join(', ')),
            if (album.releaseCount case final count?) ('Editions', '$count on MusicBrainz'),
            if (album.manual) ('Source', 'Added by hand'),
          ],
        ),
      ],
    );
  }

  Widget _tracks(BuildContext context, Album album, List<Disc> discs) {
    if (_release.error case final error?) {
      return ErrorNote(error, onRetry: () => _loadTracks(album));
    }
    if (_release.isLoading) return const RowSkeletons(count: 8, covers: false);
    if (discs.every((disc) => disc.tracks.isEmpty)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
        child: Text(
          'MusicBrainz has no track list for this album yet.',
          style: MeloraText.body.copyWith(color: context.colors.ink3),
        ),
      );
    }
    var place = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final disc in discs) ...[
          if (discs.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
              child: Text(
                ['Disc ${disc.position}', ?disc.title].join(': '),
                style: MeloraText.label.copyWith(color: context.colors.ink2),
              ),
            ),
          for (final track in disc.tracks)
            EntityRow(track.song, number: track.number, place: 'track${place++}', showAlbum: false),
        ],
      ],
    );
  }
}

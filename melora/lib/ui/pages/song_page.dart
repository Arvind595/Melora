import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../catalog/catalog.dart';
import '../../core/format.dart';
import '../../models/music.dart';
import '../app_scope.dart';
import '../widgets/items.dart';
import '../widgets/states.dart';
import 'detail_page.dart';

class SongPage extends StatefulWidget {
  const SongPage({required this.song, this.heroTag, super.key});
  final Song song;
  final Object? heroTag;

  @override
  State<SongPage> createState() => _SongPageState();
}

class _SongPageState extends State<SongPage> with Fetching {
  Fetched<SongDetails> _details = const Fetched.loading();

  @override
  void initState() {
    super.initState();
    if (!widget.song.manual) unawaited(_load());
  }

  Future<void> _load() => fetch<SongDetails>(
    () => context.app.catalog.song(widget.song.mbid, cancel: cancel),
    (result) => _details = result,
  );

  @override
  Widget build(BuildContext context) {
    final details = _details.value;
    final song = widget.song.enrichedBy(details?.song ?? widget.song) as Song;
    final appearances = details?.appearances ?? const [];
    return DetailPage(
      entity: song,
      kind: ItemType.song.one,
      heroTag: widget.heroTag,
      facts: [
        ?song.album,
        if (song.year case final year?) '$year',
        if (song.lengthMs != null) formatDuration(song.lengthMs),
        ?song.disambiguation,
      ],
      warning: _details.error,
      side: [YoursCard(song)],
      main: [
        OpenInCard(song),
        if (!widget.song.manual && _details.isLoading)
          const DetailCard(title: 'Appears on', child: CardSkeletons(count: 5))
        else if (appearances.isNotEmpty)
          DetailCard(
            title: 'Appears on',
            child: CardStrip(
              tile: 124,
              count: appearances.length.clamp(0, 20),
              builder: (context, i) =>
                  EntityCard(_named(appearances[i]), place: 'appears', key: ValueKey(appearances[i].album.key)),
            ),
          ),
        FactsCard(
          entity: song,
          web: details?.web ?? const [],
          facts: [
            if (song.date != null) ('First released', formatDate(song.date)),
            if (song.lengthMs != null) ('Length', formatDuration(song.lengthMs)),
            if (song.isrcs.isNotEmpty) ('ISRC', song.isrcs.join(', ')),
            if (song.manual) ('Source', 'Added by hand'),
          ],
        ),
      ],
    );
  }

  /// On this page the kind and year of an album say more than its artist.
  static Album _named(Appearance appearance) => Album(
    mbid: appearance.album.mbid,
    title: appearance.album.title,
    credit: appearance.note,
    artists: appearance.album.artists,
    releaseMbid: appearance.album.releaseMbid,
  );
}

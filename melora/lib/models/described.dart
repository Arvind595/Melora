import '../core/ids.dart';
import '../core/text.dart';
import '../players/services.dart' show serviceIdForUrl;
import 'music.dart';

/// A song, album, artist, movie or show the way another app or a file describes
/// it. The more of it is known, the surer Melora finds the same in the catalog.
class Described {
  const Described({
    required this.title,
    this.type = ItemType.song,
    this.artists = const [],
    this.hints = const [],
    this.album,
    this.date,
    this.lengthMs,
    this.isrc,
    this.mbid,
    this.url,
    this.raw,
    this.rating = 0,
    this.tags = const [],
    this.notes = '',
  });

  final ItemType type;
  final String title;

  /// Who it is by, the main one first. One entry can hold several names when the
  /// source doesn't tell them apart.
  final List<String> artists;

  /// Words of which one may be the artist, such as the rest of a video's title.
  final List<String> hints;
  final String? album, date;
  final int? lengthMs;

  /// The code a recording has everywhere.
  final String? isrc;

  /// Set when it comes from the catalog itself.
  final String? mbid;

  /// Where it is in the app it comes from.
  final String? url;

  /// The line it was read from.
  final String? raw;

  /// What somebody added to it in their Melora, when they share that too.
  final int rating;
  final List<String> tags;
  final String notes;

  String get credit => artists.join(', ');
  String get fullName => credit.isEmpty ? title : '$credit - $title';

  /// For what the catalog doesn't know: saved the way it was described. The same
  /// description always gives the same item, on every device.
  MusicEntity asEntity() {
    // Movies of the same name are told apart by their year.
    final own = [type.id, normalize(title), normalize(credit), if (!type.isMusic) ?date].join('/');
    final id = mbid ?? uuidFor(url ?? own);
    final service = url == null ? null : serviceIdForUrl(url!);
    final links = {?service: ?url};
    return switch (type) {
      ItemType.song => Song(
        mbid: id,
        title: title,
        credit: credit,
        album: album,
        date: date,
        lengthMs: lengthMs,
        isrcs: [?isrc],
        links: links,
        manual: true,
      ),
      ItemType.album => Album(mbid: id, title: title, credit: credit, date: date, links: links, manual: true),
      ItemType.artist => Artist(mbid: id, title: title, links: links, manual: true),
      ItemType.movie || ItemType.show => ScreenTitle(
        type: type,
        mbid: id,
        title: title,
        credit: credit,
        date: date,
        minutes: switch (lengthMs) {
          final ms? => ms ~/ 60000,
          null => null,
        },
        manual: true,
      ),
    };
  }
}

/// Several of those: a playlist, the songs of an album, or a file.
class DescribedList {
  const DescribedList(this.items, {this.title, this.source, this.url, this.total, this.isPlaylist = true});

  final List<Described> items;
  final String? title;

  /// "Spotify", or the name of a file.
  final String? source;

  /// Where the list can be read again.
  final String? url;

  /// How long it really is, when the source shows only the beginning.
  final int? total;

  /// False for a single song and for loose lists.
  final bool isPlaylist;

  bool get isCut => total != null && total! > items.length;
}

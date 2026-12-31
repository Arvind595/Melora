import '../core/json.dart';
import 'title_ids.dart';

/// The app's data model, shared by catalog results and the saved library.

enum ItemType {
  song('recording', 'Song', 'Songs'),
  album('release-group', 'Album', 'Albums'),
  artist('artist', 'Artist', 'Artists'),
  movie('movie', 'Movie', 'Movies'),
  show('tv', 'TV show', 'TV shows');

  const ItemType(this.id, this.one, this.many);

  /// MusicBrainz' name for this kind of thing, or TMDB's. Also used in item keys.
  final String id;
  final String one, many;

  static const music = [song, album, artist];

  bool get isMusic => this != movie && this != show;

  /// Whether lists name an artist along with it.
  bool get hasCredit => this == song || this == album;

  /// For the middle of a sentence: "song", "TV show".
  String get word => this == show ? one : one.toLowerCase();
  String get words => this == show ? many : many.toLowerCase();

  static ItemType? parse(Object? value) {
    for (final type in values) {
      if (type.id == value) return type;
    }
    return null;
  }
}

class ArtistRef {
  const ArtistRef(this.id, this.name);
  final String id, name;

  Map<String, Object?> toJson() => {'id': id, 'name': name};

  static List<ArtistRef> listFrom(Object? json) => [
    for (final entry in asList(json))
      if (asMap(entry) case {'id': final String id, 'name': final String name}) ArtistRef(id, name),
  ];
}

/// Something in the catalog: a [Song], an [Album], an [Artist], or a movie or
/// show, which is a [ScreenTitle].
sealed class MusicEntity {
  const MusicEntity({
    required this.mbid,
    required this.title,
    this.disambiguation,
    this.genres = const [],
    this.links = const {},
    this.manual = false,
  });

  /// MusicBrainz id, one made by [TitleDb], or a UUID of our own for what the
  /// catalog doesn't have.
  final String mbid;
  final String title;
  final String? disambiguation;
  final List<String> genres;

  /// Exact links to this item found in the catalog, by service id.
  final Map<String, String> links;

  /// Added by hand or from another app, and not in the catalog.
  final bool manual;

  ItemType get type;

  /// Who it is credited to: the artist, the director of a movie, or the channel
  /// of a show. Empty for artists.
  String get credit => '';
  List<ArtistRef> get artists => const [];

  /// First release (or, for artists, the year they started).
  String? get date => null;

  int? get year => yearOf(date);

  String get key => '${type.id}:$mbid';

  /// Its page in the database it comes from.
  String get pageUrl => 'https://musicbrainz.org/${type.id}/$mbid';

  /// Whether it is time to look it up again.
  bool isStale(DateTime now) => false;

  /// "Artist - Title", or the artist's name.
  String get fullName => credit.isEmpty ? title : '$credit - $title';

  MusicEntity withLinks(Map<String, String> links);

  Map<String, Object?> toJson() => {
    'type': type.id,
    'mbid': mbid,
    'title': title,
    if (disambiguation != null) 'disambiguation': disambiguation,
    if (genres.isNotEmpty) 'genres': genres,
    if (links.isNotEmpty) 'links': links,
    if (manual) 'manual': true,
  };

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  /// Reads an entity from storage, a backup or another device. Returns null
  /// when the essentials are missing or malformed.
  static MusicEntity? fromJson(Object? raw) {
    final json = asMap(raw);
    final type = ItemType.parse(json?['type']);
    final mbid = asString(json?['mbid'])?.toLowerCase();
    final title = asText(json?['title']);
    if (json == null || type == null || mbid == null || title == null) return null;
    if (!_uuid.hasMatch(mbid)) return null;

    final disambiguation = asText(json['disambiguation']);
    final genres = asStrings(json['genres']);
    final manual = json['manual'] == true;
    final links = <String, String>{};
    asMap(json['links'])?.forEach((service, url) {
      if (url is String && isWebUrl(url)) links[service] = url;
    });

    switch (type) {
      case ItemType.song:
        return Song(
          mbid: mbid,
          title: title,
          disambiguation: disambiguation,
          genres: genres,
          links: links,
          manual: manual,
          credit: asString(json['artistCredit']) ?? '',
          artists: ArtistRef.listFrom(json['artists']),
          album: asText(json['album']),
          albumMbid: asText(json['albumMbid']),
          releaseMbid: asText(json['releaseMbid']),
          albumType: asText(json['albumType']),
          date: asText(json['date']),
          lengthMs: switch (asInt(json['lengthMs'])) {
            final ms? when ms > 0 => ms,
            _ => null,
          },
          isrcs: asStrings(json['isrcs']),
        );
      case ItemType.album:
        return Album(
          mbid: mbid,
          title: title,
          disambiguation: disambiguation,
          genres: genres,
          links: links,
          manual: manual,
          credit: asString(json['artistCredit']) ?? '',
          artists: ArtistRef.listFrom(json['artists']),
          primaryType: asText(json['primaryType']),
          secondaryTypes: asStrings(json['secondaryTypes']),
          date: asText(json['date']),
          releaseCount: asInt(json['releaseCount']),
          releaseMbid: asText(json['releaseMbid']),
        );
      case ItemType.artist:
        final life = asMap(json['lifeSpan']);
        final image = asString(json['imageUrl']);
        return Artist(
          mbid: mbid,
          title: title,
          disambiguation: disambiguation,
          genres: genres,
          links: links,
          manual: manual,
          sortName: asText(json['sortName']),
          artistType: asText(json['artistType']),
          country: asText(json['country']),
          area: asText(json['area']),
          beginArea: asText(json['beginArea']),
          begin: asText(life?['begin']),
          end: asText(life?['end']),
          ended: life?['ended'] == true,
          imageUrl: image != null && isWebUrl(image) ? image : null,
        );
      case ItemType.movie || ItemType.show:
        final image = asString(json['imageUrl']);
        return ScreenTitle(
          type: type,
          mbid: mbid,
          title: title,
          disambiguation: disambiguation,
          genres: genres,
          links: links,
          manual: manual,
          credit: asString(json['artistCredit']) ?? '',
          date: asText(json['date']),
          imageUrl: image != null && isWebUrl(image) ? image : null,
          minutes: switch (asInt(json['minutes'])) {
            final minutes? when minutes > 0 => minutes,
            _ => null,
          },
          checked: isoDay(json['checked']),
        );
    }
  }

  /// [incoming] on top of this, keeping details that [incoming] lacks. Search
  /// results are sparser than what a full lookup stored earlier.
  ///
  /// The id stays too. A catalog answers with another one when it has merged two
  /// entries, and an item is saved under the id it came with.
  MusicEntity enrichedBy(MusicEntity incoming) {
    if (incoming.type != type) return this;
    final merged = toJson();
    incoming.toJson().forEach((name, value) {
      final empty = value == null || value == '' || (value is List && value.isEmpty);
      if (!empty) merged[name] = value;
    });
    merged['mbid'] = mbid;
    if (links.isNotEmpty) merged['links'] = {...links, ...incoming.links};
    return fromJson(merged) ?? incoming;
  }
}

int? yearOf(String? date) {
  if (date == null || date.length < 4) return null;
  final year = int.tryParse(date.substring(0, 4));
  return year != null && year > 0 ? year : null;
}

class Song extends MusicEntity {
  const Song({
    required super.mbid,
    required super.title,
    super.disambiguation,
    super.genres,
    super.links,
    super.manual,
    this.credit = '',
    this.artists = const [],
    this.album,
    this.albumMbid,
    this.releaseMbid,
    this.albumType,
    this.date,
    this.lengthMs,
    this.isrcs = const [],
    this.video = false,
    this.score = 0,
    this.versionIds = const [],
    this.listens,
  });

  @override
  final String credit;
  @override
  final List<ArtistRef> artists;
  final String? album;

  /// Release group of the representative release, used for cover art.
  final String? albumMbid;
  final String? releaseMbid;
  final String? albumType;
  @override
  final String? date;
  final int? lengthMs;
  final List<String> isrcs;

  // The rest describe a search result and are never stored.
  final bool video;
  final int score;

  /// Ids of near-identical recordings merged into this result.
  final List<String> versionIds;

  /// Plays on ListenBrainz.
  final int? listens;

  @override
  ItemType get type => ItemType.song;

  Song copyWith({
    Map<String, String>? links,
    String? date,
    List<String>? versionIds,
    String? album,
    String? albumMbid,
    String? releaseMbid,
  }) => Song(
    mbid: mbid,
    title: title,
    disambiguation: disambiguation,
    genres: genres,
    links: links ?? this.links,
    manual: manual,
    credit: credit,
    artists: artists,
    album: album ?? this.album,
    albumMbid: albumMbid ?? this.albumMbid,
    releaseMbid: releaseMbid ?? this.releaseMbid,
    albumType: albumType,
    date: date ?? this.date,
    lengthMs: lengthMs,
    isrcs: isrcs,
    video: video,
    score: score,
    versionIds: versionIds ?? this.versionIds,
    listens: listens,
  );

  @override
  Song withLinks(Map<String, String> links) => copyWith(links: links);

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'artistCredit': credit,
    if (artists.isNotEmpty) 'artists': [for (final a in artists) a.toJson()],
    if (album != null) 'album': album,
    if (albumMbid != null) 'albumMbid': albumMbid,
    if (releaseMbid != null) 'releaseMbid': releaseMbid,
    if (albumType != null) 'albumType': albumType,
    if (date != null) 'date': date,
    if (lengthMs != null) 'lengthMs': lengthMs,
    if (isrcs.isNotEmpty) 'isrcs': isrcs,
  };
}

class Album extends MusicEntity {
  const Album({
    required super.mbid,
    required super.title,
    super.disambiguation,
    super.genres,
    super.links,
    super.manual,
    this.credit = '',
    this.artists = const [],
    this.primaryType,
    this.secondaryTypes = const [],
    this.date,
    this.releaseCount,
    this.releaseMbid,
  });

  @override
  final String credit;
  @override
  final List<ArtistRef> artists;
  final String? primaryType;
  final List<String> secondaryTypes;
  @override
  final String? date;
  final int? releaseCount;
  final String? releaseMbid;

  @override
  ItemType get type => ItemType.album;

  /// "Album", "EP", "Live"…
  String get kind => secondaryTypes.firstOrNull ?? primaryType ?? ItemType.album.one;

  @override
  Album withLinks(Map<String, String> links) => copyWith(links: links);

  Album copyWith({Map<String, String>? links, String? releaseMbid}) => Album(
    mbid: mbid,
    title: title,
    disambiguation: disambiguation,
    genres: genres,
    links: links ?? this.links,
    manual: manual,
    credit: credit,
    artists: artists,
    primaryType: primaryType,
    secondaryTypes: secondaryTypes,
    date: date,
    releaseCount: releaseCount,
    releaseMbid: releaseMbid ?? this.releaseMbid,
  );

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'artistCredit': credit,
    if (artists.isNotEmpty) 'artists': [for (final a in artists) a.toJson()],
    if (primaryType != null) 'primaryType': primaryType,
    if (secondaryTypes.isNotEmpty) 'secondaryTypes': secondaryTypes,
    if (date != null) 'date': date,
    if (releaseCount != null) 'releaseCount': releaseCount,
    if (releaseMbid != null) 'releaseMbid': releaseMbid,
  };
}

class Artist extends MusicEntity {
  const Artist({
    required super.mbid,
    required super.title,
    super.disambiguation,
    super.genres,
    super.links,
    super.manual,
    this.sortName,
    this.artistType,
    this.country,
    this.area,
    this.beginArea,
    this.begin,
    this.end,
    this.ended = false,
    this.imageUrl,
  });

  final String? sortName;

  /// "Person", "Group"…
  final String? artistType;
  final String? country;
  final String? area, beginArea;
  final String? begin, end;
  final bool ended;

  /// Photo from Wikipedia, filled in after saving.
  final String? imageUrl;

  @override
  ItemType get type => ItemType.artist;

  @override
  String? get date => begin;

  @override
  Artist withLinks(Map<String, String> links) => copyWith(links: links);

  Artist copyWith({Map<String, String>? links, String? imageUrl}) => Artist(
    mbid: mbid,
    title: title,
    disambiguation: disambiguation,
    genres: genres,
    links: links ?? this.links,
    manual: manual,
    sortName: sortName,
    artistType: artistType,
    country: country,
    area: area,
    beginArea: beginArea,
    begin: begin,
    end: end,
    ended: ended,
    imageUrl: imageUrl ?? this.imageUrl,
  );

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    if (sortName != null) 'sortName': sortName,
    if (artistType != null) 'artistType': artistType,
    if (country != null) 'country': country,
    if (area != null) 'area': area,
    if (beginArea != null) 'beginArea': beginArea,
    if (begin != null || end != null || ended)
      'lifeSpan': {if (begin != null) 'begin': begin, if (end != null) 'end': end, if (ended) 'ended': true},
    if (imageUrl != null) 'imageUrl': imageUrl,
  };
}

/// A movie or a TV show.
class ScreenTitle extends MusicEntity {
  const ScreenTitle({
    required this.type,
    required super.mbid,
    required super.title,
    super.disambiguation,
    super.genres,
    super.links,
    super.manual,
    this.credit = '',
    this.date,
    this.imageUrl,
    this.minutes,
    this.checked,
  });

  @override
  final ItemType type;
  @override
  final String credit;
  @override
  final String? date;

  /// The poster.
  final String? imageUrl;

  /// How long the movie, or usually an episode, is.
  final int? minutes;

  /// The day this was last heard from a database.
  final String? checked;

  /// "Dune (2021)": many share a name.
  @override
  String get fullName => year == null ? title : '$title ($year)';

  @override
  String get pageUrl => switch (TitleDb.ofId(mbid)) {
    (:final db, :final number) => db.pageOf(type, number),
    null => links.values.firstOrNull ?? '',
  };

  /// Its number in every database that is known to have it.
  Map<TitleDb, int> get numbers => {
    for (final link in links.values)
      if (TitleDb.ofPage(link) case (:final db, :final number, type: _)?) db: number,
    if (TitleDb.ofId(mbid) case (:final db, :final number)?) db: number,
  };

  /// TMDB lets apps keep what it says for six months. This asks again before.
  static const keepFor = Duration(days: 150);

  @override
  bool isStale(DateTime now) => !manual && (checked == null || now.difference(DateTime.parse(checked!)) > keepFor);

  @override
  ScreenTitle withLinks(Map<String, String> links) => copyWith(links: links);

  ScreenTitle copyWith({ItemType? type, String? mbid, Map<String, String>? links}) => ScreenTitle(
    type: type ?? this.type,
    mbid: mbid ?? this.mbid,
    title: title,
    disambiguation: disambiguation,
    genres: genres,
    links: links ?? this.links,
    manual: manual,
    credit: credit,
    date: date,
    imageUrl: imageUrl,
    minutes: minutes,
    checked: checked,
  );

  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    'artistCredit': credit,
    'date': ?date,
    'imageUrl': ?imageUrl,
    'minutes': ?minutes,
    'checked': ?checked,
  };
}

/// [value] when it is a day such as "2026-12-31".
String? isoDay(Object? value) =>
    value is String && RegExp(r'^\d{4}-(0[1-9]|1[0-2])-(0[1-9]|[12]\d|3[01])$').hasMatch(value) ? value : null;

String dayOf(DateTime time) => time.toIso8601String().substring(0, 10);

/// What the user has seen of a movie or a show, and wants to see.
class Watch {
  const Watch({this.wanted = false, this.on, this.episodes = const {}});

  /// On the list of what to watch.
  final bool wanted;

  /// The day it was marked as watched, such as "2026-12-31".
  final String? on;

  /// Episodes that were ticked or unticked one by one, by [Episode.id].
  final Map<String, bool> episodes;

  bool get isEmpty => !wanted && on == null && episodes.isEmpty;

  /// Whether an episode has been seen. A show marked as watched stands for all
  /// that was out by then, so that later episodes still show up as new.
  bool saw(String episode, String? airDate) =>
      episodes[episode] ?? (on != null && (airDate == null || airDate.compareTo(on!) <= 0));

  Watch want({required bool wanted}) => Watch(wanted: wanted, on: on, episodes: episodes);

  /// All of it, as of [day]. That takes it off the list, and episodes that were
  /// unticked count again.
  Watch watched(String day) => Watch(
    on: day,
    episodes: {
      for (final MapEntry(:key, :value) in episodes.entries)
        if (value) key: value,
    },
  );
  Watch notWatched() => Watch(wanted: wanted, episodes: episodes);

  Watch tick(Iterable<String> ids, {required bool seen}) =>
      Watch(wanted: wanted, on: on, episodes: {...episodes, for (final id in ids) id: seen});

  static final _episode = RegExp(r'^\d{1,5}x\d{1,5}$');
  static bool isEpisode(String id) => _episode.hasMatch(id);

  Map<String, Object?> toJson() => {
    if (wanted) 'wantToWatch': true,
    'watchedOn': ?on,
    if (episodes.isNotEmpty) 'episodes': episodes,
  };

  static Watch fromJson(Map<String, Object?> json) => Watch(
    wanted: json['wantToWatch'] == true,
    on: isoDay(json['watchedOn']),
    episodes: {
      for (final MapEntry(:key, :value) in (asMap(json['episodes']) ?? const {}).entries)
        if (value is bool && isEpisode(key)) key: value,
    },
  );
}

/// A link the user added by hand, such as one particular live video.
class CustomLink {
  const CustomLink({required this.url, this.label = ''});
  final String url, label;

  /// The label, or a readable version of the address.
  String get text {
    if (label.isNotEmpty) return label;
    final short = url.replaceFirst(RegExp(r'^https?://(www\.)?'), '');
    return short.length > 48 ? '${short.substring(0, 48)}…' : short;
  }

  Map<String, Object?> toJson() => {'label': label, 'url': url};

  static List<CustomLink> listFrom(Object? json) => [
    for (final entry in asList(json))
      if (asMap(entry) case {'url': final String url} && final map when isWebUrl(url))
        CustomLink(url: url.trim(), label: asString(map['label'])?.trim() ?? ''),
  ];
}

/// A saved item: a catalog entity plus everything the user added to it.
class LibraryItem {
  const LibraryItem({
    required this.entity,
    required this.addedAt,
    required this.updatedAt,
    this.tags = const [],
    this.rating = 0,
    this.notes = '',
    this.customLinks = const [],
    this.enriched = false,
    this.watch = const Watch(),
  });

  final MusicEntity entity;

  /// Milliseconds since 1970.
  final int addedAt, updatedAt;
  final List<String> tags;

  /// 0 when not rated, otherwise 1 to 5.
  final int rating;
  final String notes;
  final List<CustomLink> customLinks;

  /// Whether genres, links and photos have been fetched already.
  final bool enriched;

  /// Only for movies and shows.
  final Watch watch;

  String get key => entity.key;
  ItemType get type => entity.type;
  String get title => entity.title;
}

/// A set: the user's own category, such as a mood, an activity or a playlist.
class MusicSet {
  const MusicSet({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.description = '',
    this.group = '',
    this.color = defaultColor,
    this.itemKeys = const [],
    this.link,
  });

  final String id, name, description;

  /// Gathers sets of one kind ("Mood"). Empty when ungrouped.
  final String group;

  /// 0xAARRGGBB.
  final int color;

  /// Keys of the items in this set, in the user's order. Only saved items.
  final List<String> itemKeys;

  /// The playlist it was imported from, to look for new songs there.
  final String? link;
  final int createdAt, updatedAt;

  static const defaultColor = 0xff7048e8;

  MusicSet withItems(List<String> itemKeys) => MusicSet(
    id: id,
    name: name,
    createdAt: createdAt,
    updatedAt: updatedAt,
    description: description,
    group: group,
    color: color,
    itemKeys: itemKeys,
    link: link,
  );
}

String colorToHex(int argb) => '#${(argb & 0xffffff).toRadixString(16).padLeft(6, '0')}';

/// Accepts "#rrggbb" and the integer colours used by the native Android app.
int? colorFromJson(Object? raw) {
  if (raw is int) return raw & 0xffffff | 0xff000000;
  if (raw is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(raw)) return null;
  return int.parse(raw.substring(1), radix: 16) | 0xff000000;
}

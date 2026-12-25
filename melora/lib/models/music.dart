import '../core/json.dart';

/// The app's data model, shared by catalog results and the saved library.

enum ItemType {
  song('recording', 'Song', 'Songs'),
  album('release-group', 'Album', 'Albums'),
  artist('artist', 'Artist', 'Artists');

  const ItemType(this.id, this.one, this.many);

  /// MusicBrainz' name for this kind of thing. Also used in item keys.
  final String id;
  final String one, many;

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

/// Something in the music catalog: a [Song], an [Album] or an [Artist].
sealed class MusicEntity {
  const MusicEntity({
    required this.mbid,
    required this.title,
    this.disambiguation,
    this.genres = const [],
    this.links = const {},
    this.manual = false,
  });

  /// MusicBrainz id, or a UUID of our own for what the catalog doesn't have.
  final String mbid;
  final String title;
  final String? disambiguation;
  final List<String> genres;

  /// Exact links to this item found on MusicBrainz, by service id.
  final Map<String, String> links;

  /// Added by hand or from another app, and not in the catalog.
  final bool manual;

  ItemType get type;

  /// Who it is credited to. Empty for artists.
  String get credit => '';
  List<ArtistRef> get artists => const [];

  /// First release (or, for artists, the year they started).
  String? get date => null;

  int? get year => yearOf(date);

  String get key => '${type.id}:$mbid';

  String get musicBrainzUrl => 'https://musicbrainz.org/${type.id}/$mbid';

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
    }
  }

  /// [incoming] on top of this, keeping details that [incoming] lacks. Search
  /// results are sparser than what a full lookup stored earlier.
  MusicEntity enrichedBy(MusicEntity incoming) {
    if (incoming.type != type) return this;
    final merged = toJson();
    incoming.toJson().forEach((name, value) {
      final empty = value == null || value == '' || (value is List && value.isEmpty);
      if (!empty) merged[name] = value;
    });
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

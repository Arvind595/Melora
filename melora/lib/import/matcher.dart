import 'dart:math' as math;

import '../catalog/api_client.dart' show CatalogException;
import '../catalog/catalog.dart';
import '../catalog/mb_mapping.dart';
import '../catalog/mb_query.dart';
import '../catalog/request_queue.dart';
import '../catalog/titles.dart' show splitYear;
import '../core/json.dart';
import '../core/text.dart';
import '../core/titles.dart';
import '../models/described.dart';
import '../models/music.dart';
import '../players/services.dart' show serviceIdForUrl;

/// Finds in the catalog what other apps and files describe.
class MusicMatcher {
  MusicMatcher(this._catalog);
  final Catalog _catalog;

  /// From here on a match needs no second look, or is at least worth offering.
  static const sure = 0.86, likely = 0.62;

  static const _batch = 40;

  /// Recognises those that can be told for certain, by their link or recording
  /// code. Takes a few requests for a whole list, where [find] needs one each.
  Future<Map<Described, MusicEntity>> recognise(List<Described> wanted, {CancelToken? cancel}) async {
    final found = <Described, MusicEntity>{};
    for (final type in ItemType.values) {
      final ids = <Described, String>{
        for (final one in wanted)
          if (one.type == type && one.mbid != null) one: one.mbid!,
      };
      final linked = {
        for (final one in wanted)
          if (type.isMusic && one.type == type && one.mbid == null)
            if (one.url case final url? when serviceIdForUrl(url) != null) url: one,
      };
      for (final urls in _chunks(linked.keys.toList())) {
        final known = await _quietly(() => _catalog.idsByLink(type, urls, cancel: cancel));
        known?.forEach((url, id) {
          if (linked[url] case final one?) ids[one] = id;
        });
      }
      if (ids.isEmpty) continue;
      final entities = <String, MusicEntity>{};
      for (final part in _chunks(ids.values.toSet().toList())) {
        entities.addAll(await _quietly(() => _catalog.byIds(type, part, cancel: cancel)) ?? const {});
      }
      ids.forEach((one, id) {
        // A link that was put on the wrong song in the catalog doesn't count.
        final entity = entities[id];
        if (entity != null && (one.mbid != null || rate(one, entity) > 0.5)) found[one] = _linked(entity, one);
      });
    }

    final coded = [
      for (final one in wanted)
        if (one.type == ItemType.song && one.isrc != null && !found.containsKey(one)) one,
    ];
    for (final part in _chunks(coded)) {
      final rows = await _quietly(
        () => _catalog.rows(
          ItemType.song,
          'isrc:(${[for (final one in part) escapeLucene(one.isrc!)].join(' OR ')})',
          limit: 100,
          cancel: cancel,
        ),
      );
      final byCode = <String, List<(Song, double)>>{};
      for (final row in rows ?? const <Json>[]) {
        final song = songFrom(row);
        if (song == null) continue;
        for (final code in asStrings(row['isrcs'])) {
          (byCode[code.toUpperCase()] ??= []).add((song, _standing(row, song)));
        }
      }
      for (final one in part) {
        // One code can be on several entries of the same recording.
        final same = byCode[one.isrc!.toUpperCase()] ?? const [];
        final ranked = [for (final (song, standing) in same) (song, rate(one, song) + standing)]
          ..sort((a, b) => b.$2.compareTo(a.$2));
        if (ranked.isNotEmpty && rate(one, ranked.first.$1) > 0.4) found[one] = _linked(ranked.first.$1, one);
      }
    }
    return found;
  }

  static List<List<T>> _chunks<T>(List<T> all) => [
    for (var i = 0; i < all.length; i += _batch) all.sublist(i, math.min(i + _batch, all.length)),
  ];

  /// These lookups only save time. When one fails, the search that follows
  /// still finds the song.
  static Future<T?> _quietly<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on CatalogException catch (error) {
      if (error.isOffline) rethrow;
      return null;
    }
  }

  /// The best matches for one, most likely first.
  Future<List<MatchCandidate>> find(Described wanted, {CancelToken? cancel}) async {
    if (wanted.title.isEmpty) {
      // It came as an id alone, and nobody knows that id.
      if (wanted.type.isMusic) throw const CatalogException('This is no longer in the music database.', status: 404);
      // Or somebody was busy. Asking again tells which it was.
      final title = ScreenTitle(type: wanted.type, mbid: wanted.mbid ?? '', title: '');
      return [MatchCandidate((await _catalog.titles.details(title, cancel: cancel)).title, 1)];
    }
    if (!wanted.type.isMusic) return _findTitle(wanted, cancel);
    final found = <String, ({MusicEntity entity, double confidence, double order})>{};
    double best() => found.values.fold(0, (most, one) => math.max(most, one.confidence));
    Future<void> ask(String query, {bool simple = false, int limit = 20}) async {
      final rows = await _catalog.rows(wanted.type, query, simple: simple, limit: limit, cancel: cancel);
      for (final row in rows) {
        final entity = Catalog.entityFrom(wanted.type, row);
        if (entity == null || found.containsKey(entity.key)) continue;
        final confidence = rate(wanted, entity);
        found[entity.key] = (
          entity: entity,
          confidence: confidence,
          order: confidence + (entity is Song ? _standing(row, entity) : (asInt(row['score']) ?? 0) / 4000),
        );
      }
    }

    final title = SongTitle.parse(wanted.title);
    final words = wanted.type == ItemType.song ? title.searchText : wanted.title;
    final who = [
      ...wanted.artists.take(1).expand(splitNames).take(3),
      if (wanted.artists.isEmpty) ...wanted.hints.take(8),
    ];
    final by = who.isEmpty ? '' : ' AND artist:(${who.map(_phrase).join(' OR ')})';
    switch (wanted.type) {
      case ItemType.artist:
        await ask('artist:(${escapeLucene(words)})', limit: 8);
      case ItemType.album:
        await ask('releasegroup:(${escapeLucene(words)})$by', limit: 12);
      case ItemType.song:
        final length = wanted.lengthMs;
        if (length != null && by.isNotEmpty) {
          final near = 'dur:[${math.max(0, length - 6000)} TO ${length + 6000}]';
          await ask('recording:(${escapeLucene(words)})$by AND $near', limit: 12);
        }
        if (best() < sure) await ask('recording:(${escapeLucene(words)})$by', limit: by.isEmpty ? 12 : 25);
        // The name alone, for titles with something odd behind them.
        if (best() < likely && title.short != words && title.short.isNotEmpty) {
          await ask('recording:(${escapeLucene(title.short)})$by', limit: 15);
        }
      case ItemType.movie || ItemType.show:
        break;
    }
    // Last, the way the search box of the website does it.
    if (best() < likely && wanted.type != ItemType.artist) {
      await ask([title.base, wanted.artists.firstOrNull ?? ''].join(' ').trim(), simple: true, limit: 12);
    }
    final all = found.values.toList()..sort((a, b) => b.order.compareTo(a.order));
    return [for (final one in all.take(8)) MatchCandidate(_linked(one.entity, wanted), one.confidence)];
  }

  /// The databases of movies and shows do the finding themselves.
  Future<List<MatchCandidate>> _findTitle(Described wanted, CancelToken? cancel) async {
    final page = await _catalog.titles.search(wanted.type, wanted.title, cancel: cancel);
    final found = [for (final title in page.items) MatchCandidate(title, rate(wanted, title))]
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    return found.take(8).toList();
  }

  static String _phrase(String name) => '"${escapeLucene(name)}"';

  /// Keeps the link it came with, which opens exactly this in that app.
  static MusicEntity _linked(MusicEntity entity, Described from) {
    final service = from.url == null ? null : serviceIdForUrl(from.url!);
    if (service == null || entity.links.containsKey(service)) return entity;
    return entity.withLinks({...entity.links, service: from.url!});
  }

  // ----------------------------------------------------------------- rating

  /// How likely [found] is what [wanted] describes, from 0 to 1.
  static double rate(Described wanted, MusicEntity found) {
    if (found.type != wanted.type) return 0;
    if (found is Artist) {
      return math.max(similarity(wanted.title, found.title), similarity(wanted.title, found.sortName ?? '') * 0.97);
    }
    if (found is ScreenTitle) {
      double fit(String title, int? year) {
        final same = math.max(similarity(title, found.title), similarity(title, found.disambiguation ?? ''));
        // Remakes have the same name. Without a year nothing tells them apart.
        if (year == null || found.year == null) return same * 0.8;
        return (year - found.year!).abs() <= 1 ? same : same * 0.5;
      }

      final asWritten = fit(wanted.title, yearOf(wanted.date));
      final dated = wanted.date == null ? splitYear(wanted.title) : null;
      return dated == null ? asWritten : math.max(asWritten, fit(dated.name, dated.year));
    }
    final title = SongTitle.parse(wanted.title);
    final other = SongTitle.parse(found.title, found.disambiguation);
    final words = found is Song ? title.similarityTo(other) : _albumSimilarity(wanted.title, found.title);
    var who = _artistScore(wanted, title, found);
    var bonus = 0.0;
    if (found case Song(:final lengthMs?) when wanted.lengthMs != null) {
      final apart = (lengthMs - wanted.lengthMs!).abs() / 1000;
      bonus += switch (apart) {
        <= 2 => 0.05,
        <= 6 => 0.02,
        <= 15 => 0,
        <= 45 => -0.07,
        _ => -0.16,
      };
      // The same name at the same length, by an artist written in another script.
      if (who != null && who < 0.5 && words > 0.97 && apart <= 2 && !_sameScript(wanted.credit, found.credit)) {
        who = 0.5;
      }
    }
    if (found case Song(:final album?) when wanted.album != null) {
      if (_albumSimilarity(wanted.album!, album) >= 0.8) bonus += 0.03;
    }
    final score = who == null ? words * 0.8 : words * 0.56 + who * 0.44;
    // A perfect name can't make up for the wrong artist, or the other way round.
    final weakest = who == null ? words : math.min(words, who);
    return (score + bonus - (weakest < 0.45 ? (0.45 - weakest) * 0.6 : 0)).clamp(0, 1);
  }

  static final _latin = RegExp(r'[a-zA-Z]');
  static bool _sameScript(String a, String b) => _latin.hasMatch(a) == _latin.hasMatch(b);

  static double _albumSimilarity(String a, String b) {
    String plain(String s) =>
        s.replaceAll(RegExp(r'\s*[(\[].*?[)\]]|\s+[-–—]\s+(single|ep)$', caseSensitive: false), '').trim();
    final x = plain(a), y = plain(b);
    return math.max(similarity(a, b), x.isEmpty || y.isEmpty ? 0 : similarity(x, y) * 0.97);
  }

  /// Null when nothing is known about who it is by.
  static double? _artistScore(Described wanted, SongTitle title, MusicEntity found) {
    final names = [for (final artist in found.artists) artist.name, ...splitNames(found.credit), found.credit];
    double nearest(String name) => names.fold(0, (most, other) => math.max(most, similarity(name, other)));
    if (wanted.artists.isEmpty) {
      if (wanted.hints.isEmpty) return null;
      final hint = wanted.hints.fold(0.0, (most, hint) => math.max(most, nearest(hint)));
      return hint > 0.8 ? hint : 0.3;
    }
    final lead = nearest(wanted.artists.first);
    final others = {...wanted.artists.skip(1), ...title.guests}.toList();
    final guests = SongTitle.parse(found.title).guests;
    final rest = others.isEmpty
        ? 1.0
        : others.fold(0.0, (sum, name) {
                final onTitle = guests.fold(0.0, (most, other) => math.max(most, similarity(name, other)));
                return sum + math.max(nearest(name), onTitle);
              }) /
              others.length;
    // Sources that don't separate names, and duos whose name has an "and" in it.
    final whole = similarity(wanted.credit, found.credit);
    return math.max(whole, lead * 0.78 + rest * 0.22);
  }

  /// Between two that fit equally well, the one most people mean: on many
  /// releases, on a proper album, and the earliest.
  static double _standing(Json row, Song song) {
    var points = math.min(maps(row['releases']).length, 25) / 25;
    if (song.albumType == 'Album') points += 0.4;
    if (row['video'] == true) points -= 1.5;
    if (song.year case final year?) points += (2030 - year).clamp(0, 80) / 100;
    return points * 0.03;
  }
}

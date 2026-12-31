import 'dart:async';

import 'package:flutter/foundation.dart';

import '../catalog/api_client.dart' show catalogMessage;
import '../catalog/catalog.dart' show MatchCandidate;
import '../catalog/request_queue.dart';
import '../data/library.dart';
import '../models/described.dart';
import '../models/music.dart';
import 'link_reader.dart';
import 'matcher.dart';

/// How well a row was recognised.
enum Certainty {
  /// Needs no second look.
  sure,

  /// Probably right, better check.
  likely,

  /// Not in the catalog, so it is kept the way it was described.
  asWritten,
}

/// One line of an import and what became of it.
class ImportRow {
  ImportRow(this.source, this.list);
  Described source;

  /// The list it belongs to.
  final DescribedList list;

  /// Best first. Exact matches are alone.
  List<MatchCandidate> candidates = const [];

  /// Which candidate was taken, or -1 for none: the description itself.
  int choice = -1;
  bool include = false;
  bool done = false;

  /// Why it could not be looked up.
  String? problem;

  MusicEntity? get entity => choice >= 0
      ? candidates[choice].entity
      : source.title.isEmpty
      ? null
      : source.asEntity();

  Certainty get certainty => choice < 0
      ? Certainty.asWritten
      : candidates[choice].confidence >= MusicMatcher.sure
      ? Certainty.sure
      : Certainty.likely;
}

class ImportResult {
  const ImportResult(this.keys, {required this.added, required this.sets});

  /// Everything that was saved, in order, whether or not it was new.
  final List<String> keys;
  final int added;
  final List<MusicSet> sets;
}

/// Looks up everything in one or more lists, in the background. It goes on while the user
/// is somewhere else in the app.
class ImportJob extends ChangeNotifier {
  ImportJob(this.lists, {required this.matcher, required this.links, this.target})
    : rows = [
        for (final list in lists)
          for (final one in list.items) ImportRow(one, list),
      ];

  final List<DescribedList> lists;

  /// The set to add to, when new songs are fetched for one that exists.
  final MusicSet? target;
  final MusicMatcher matcher;
  final LinkReader links;
  final List<ImportRow> rows;

  /// MusicBrainz answers one request a second. More than one at a time only
  /// makes up for slow answers.
  static const _atOnce = 3;

  CancelToken? _running;
  bool _disposed = false;

  bool get isRunning => _running != null;
  int get done => rows.where((r) => r.done).length;
  int get failed => rows.where((r) => r.problem != null).length;
  List<ImportRow> get ready => [
    for (final row in rows)
      if (row.include && row.entity != null) row,
  ];

  /// Seconds until the rest is looked up.
  int get secondsLeft => ((rows.length - done) * 1.3).ceil();

  @override
  void dispose() {
    _disposed = true;
    _running?.cancel();
    super.dispose();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  void stop() {
    _running?.cancel();
    _running = null;
    _tell();
  }

  void include(ImportRow row, {required bool value}) {
    row.include = value;
    _tell();
  }

  void includeAll({required bool value}) {
    for (final row in rows) {
      if (row.entity != null) row.include = value;
    }
    _tell();
  }

  void choose(ImportRow row, int choice) {
    row
      ..choice = choice
      ..include = true;
    _tell();
  }

  /// Looks up what has not been, and tries again where it failed.
  Future<void> run() async {
    if (isRunning) return;
    final cancel = _running = CancelToken();
    _tell();
    try {
      final open = rows.where((r) => !r.done || r.problem != null).toList();
      for (final row in open) {
        row
          ..done = false
          ..problem = null;
      }
      Future<void> recognise(List<ImportRow> rows) async {
        final known = await matcher.recognise([for (final row in rows) row.source], cancel: cancel);
        for (final row in rows) {
          if (known[row.source] case final entity?) settle(row, [MatchCandidate(entity, 1)]);
        }
      }

      await recognise([
        for (final row in open)
          if (row.source.type.isMusic) row,
      ]);
      _tell();
      await _each(open.where((r) => !r.done), cancel, (row) async {
        // Only a link so far. Its page says what it is.
        if (row.source case Described(title: '', mbid: null, :final url?)) {
          row.source = (await links.read(url, cancel: cancel)).items.first;
        }
        // Every movie takes a lookup of its own, so those show up one by one.
        if (row.source.mbid != null) await recognise([row]);
        if (!row.done) settle(row, await matcher.find(row.source, cancel: cancel));
      });
    } on CancelledException {
      // Stopped. What was found so far stays.
    } on Object catch (error) {
      for (final row in rows.where((r) => !r.done)) {
        _fail(row, error);
      }
    }
    if (_running == cancel) _running = null;
    _tell();
  }

  Future<void> _each(Iterable<ImportRow> rows, CancelToken cancel, Future<void> Function(ImportRow row) work) async {
    final waiting = rows.toList().reversed.toList();
    Future<void> worker() async {
      while (waiting.isNotEmpty && !cancel.isCancelled) {
        final row = waiting.removeLast();
        try {
          await work(row);
        } on CancelledException {
          return;
        } on Object catch (error) {
          _fail(row, error);
        }
        _tell();
      }
    }

    await Future.wait([for (var i = 0; i < _atOnce; i++) worker()]);
  }

  static void _fail(ImportRow row, Object error) => row
    ..done = true
    ..problem = error is LinkException ? error.message : catalogMessage(error)
    // Nothing gets lost: without the catalog it can still be saved as it is.
    ..include = row.source.title.isNotEmpty;

  /// Puts what was found into [row] and decides what to do with it.
  static void settle(ImportRow row, List<MatchCandidate> found) {
    final good = found.isNotEmpty && found.first.confidence >= MusicMatcher.likely;
    row
      ..candidates = found
      ..choice = good ? 0 : -1
      ..done = true
      ..problem = null
      // A line that is neither known nor says who it is by may not be a song.
      // In a table or a code a movie is one, whoever it is by.
      ..include =
          good ||
          row.source.artists.isNotEmpty ||
          row.source.url != null ||
          (!row.source.type.isMusic && row.source.raw == null);
  }

  /// Whether any of it is a playlist, and so wants to become a set.
  bool get hasPlaylists => lists.any((l) => l.isPlaylist);

  /// Saves what is ticked. With [makeSets] every playlist becomes a set of its
  /// own, called [names] or what it was called. Otherwise everything goes into
  /// the set with the id [into], if there is one.
  ImportResult save(
    Library library, {
    List<String> tags = const [],
    bool makeSets = false,
    Map<DescribedList, String> names = const {},
    String? into,
  }) {
    final taken = ready;
    // The same song may be in the library as another recording of it.
    final entities = {for (final row in taken) row: library.savedVersionOf(row.entity!)?.entity ?? row.entity!};
    final before = library.length;
    final keys = library.saveAll(entities.values, tags: tags);
    entities.forEach((row, entity) {
      final Described(:rating, tags: extra, :notes) = row.source;
      final item = library.item(entity.key)!;
      if (rating > 0 && item.rating == 0) library.rate(item.key, rating);
      if (extra.isNotEmpty) library.addTags([item.key], extra);
      if (notes.isNotEmpty && item.notes.isEmpty) library.setNotes(item.key, notes);
    });
    final sets = <MusicSet>[];
    if (makeSets) {
      for (final list in lists.where((l) => l.isPlaylist)) {
        final inside = [
          for (final row in taken)
            if (row.list == list) entities[row]!.key,
        ];
        if (inside.isEmpty) continue;
        sets.add(
          library.createSet(
            names[list] ?? list.title ?? 'Imported',
            group: 'Playlist',
            itemKeys: inside,
            link: list.url,
          ),
        );
      }
    } else if (library.set(into ?? target?.id ?? '') case final set?) {
      library.addToSet(set.id, keys);
      sets.add(set);
    }
    return ImportResult(keys, added: library.length - before, sets: sets);
  }
}

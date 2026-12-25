import 'dart:async';

import 'package:flutter/foundation.dart';

import '../catalog/catalog.dart' show MatchCandidate;
import '../catalog/request_queue.dart';
import '../core/text.dart';
import '../data/backup.dart';
import '../data/library.dart';
import '../models/described.dart';
import '../models/music.dart';
import 'file_reader.dart';
import 'import_job.dart';
import 'link_reader.dart';
import 'matcher.dart';
import '../share/share_code.dart';

/// Everything that comes in from other apps: links, lists and files. There is
/// one import at a time, and it carries on while the user looks around.
class ImportCenter extends ChangeNotifier {
  ImportCenter({required this.library, required this.matcher, required this.links});

  final Library library;
  final MusicMatcher matcher;
  final LinkReader links;

  ImportJob? _job;
  CancelToken? _reading;
  String? _readingFrom, _problem;

  /// What is being looked up or waits to be checked.
  ImportJob? get job => _job;

  /// The service a link is being read from right now.
  String? get readingFrom => _readingFrom;

  /// Why the last link or file could not be read.
  String? get problem => _problem;

  @override
  void dispose() {
    _reading?.cancel();
    _job?.dispose();
    super.dispose();
  }

  /// Starts over.
  void clear() {
    _reading?.cancel();
    _reading = null;
    _readingFrom = null;
    _problem = null;
    _job?.dispose();
    _job = null;
    notifyListeners();
  }

  void forgetProblem() {
    if (_problem == null) return;
    _problem = null;
    notifyListeners();
  }

  /// Pasted text: a link, or one song per line.
  Future<void> openText(String text, {ItemType type = ItemType.song, LineOrder order = LineOrder.artistTitle}) async {
    if (LinkReader.isLink(text)) return openLink(text);
    final list = FileReader(order: order).fromLines(text, type: type);
    start([list]);
  }

  /// Music from somebody else's Melora.
  void openShared(SharedMusic music) => start(music.toLists());

  Future<void> openLink(String text, {MusicSet? into}) async {
    clear();
    final cancel = _reading = CancelToken();
    final link = LinkReader.linkIn(text) ?? '';
    _readingFrom = LinkReader.nameOf(link);
    notifyListeners();
    try {
      var list = await links.read(text, cancel: cancel);
      if (into != null) list = _newIn(list, into);
      if (_reading != cancel) return;
      _readingFrom = null;
      start([list], into: into);
    } on CancelledException {
      return;
    } on Object catch (error) {
      if (_reading != cancel) return;
      _readingFrom = null;
      _problem = error is LinkException ? error.message : 'This link can’t be read.';
      notifyListeners();
    }
  }

  /// Returns the backup when the file is a Melora library, which is restored
  /// and not imported.
  Backup? openFile(String name, Uint8List bytes, {LineOrder order = LineOrder.artistTitle}) {
    clear();
    try {
      final content = FileReader(order: order).read(name, bytes);
      if (content.backup != null) return content.backup;
      start(content.lists);
    } on FormatException catch (error) {
      _problem = error.message;
      notifyListeners();
    }
    return null;
  }

  void start(List<DescribedList> lists, {MusicSet? into}) {
    _job?.dispose();
    final job = _job = ImportJob(lists, matcher: matcher, links: links, target: into);
    notifyListeners();
    unawaited(job.run());
  }

  /// Leaves out what the set has already. The link alone doesn't tell: the same
  /// recording has one on every release it is on.
  DescribedList _newIn(DescribedList list, MusicSet set) {
    final items = [for (final item in library.itemsIn(set)) item.entity];
    final links = {
      for (final item in items)
        for (final link in item.links.values) LinkReader.plain(link),
    };
    bool isKnown(Described one) =>
        (one.url != null && links.contains(LinkReader.plain(one.url!))) ||
        items.any((item) => MusicMatcher.rate(one, item) >= MusicMatcher.sure);
    return DescribedList(
      [
        for (final one in list.items)
          if (!isKnown(one)) one,
      ],
      title: list.title,
      source: list.source,
      url: list.url,
      total: list.total,
      isPlaylist: false,
    );
  }

  /// Looks up a single song that was shared, without touching the import that
  /// may be under way.
  Future<DescribedList> peek(String text, {String? subject, CancelToken? cancel}) =>
      links.read(text, subject: subject, cancel: cancel);

  Future<ImportRow> lookUp(DescribedList list, {CancelToken? cancel}) async {
    final row = ImportRow(list.items.first, list);
    final known = await matcher.recognise([row.source], cancel: cancel);
    ImportJob.settle(
      row,
      known.isEmpty ? await matcher.find(row.source, cancel: cancel) : [MatchCandidate(known.values.first, 1)],
    );
    return row;
  }
}

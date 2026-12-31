import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../catalog/api_client.dart';
import '../../catalog/catalog.dart';
import '../../catalog/mb_query.dart';
import '../../catalog/request_queue.dart';
import '../../data/settings.dart';
import '../../models/music.dart';

enum ResultStatus { idle, loading, done, failed }

/// Results of one kind for the current search.
class ResultList {
  const ResultList({
    this.status = ResultStatus.idle,
    this.items = const [],
    this.total = 0,
    this.next,
    this.query,
    this.error,
    this.loadingMore = false,
  });

  final ResultStatus status;
  final List<MusicEntity> items;
  final int total;
  final int? next;
  final SearchQuery? query;
  final String? error;
  final bool loadingMore;

  bool get isLoading => status == ResultStatus.loading;
  bool get isEmpty => status == ResultStatus.done && items.isEmpty;
}

/// The catalog search: what was typed, and what came back so far. Lives outside
/// the search page, because the desktop search field is always on screen.
class CatalogSearch extends ChangeNotifier {
  CatalogSearch(this._catalog, this._settings);

  final Catalog _catalog;
  final SettingsStore _settings;

  /// The requests for music run in this order, one a second. Movies and shows
  /// come from elsewhere and don't wait for them.
  static const order = [ItemType.song, ItemType.artist, ItemType.album, ItemType.movie, ItemType.show];

  String _text = '';
  ItemType? _tab;
  final _results = {for (final type in ItemType.values) type: const ResultList()};
  CancelToken _cancel = CancelToken();
  Timer? _typing, _settled;

  /// The search the results belong to.
  String get text => _text;

  /// Null shows a few of everything.
  ItemType? get tab => _tab;
  ResultList operator [](ItemType type) => _results[type]!;

  /// While the user is typing. Waits for a pause before asking the catalog.
  void type(String input) {
    _typing?.cancel();
    if (input.trim() == _text) return;
    _typing = Timer(const Duration(milliseconds: 420), () => _start(input));
  }

  void submit(String input) {
    _typing?.cancel();
    if (input.trim() != _text) _start(input);
    _settings.rememberSearch(input);
  }

  void show(ItemType? tab) {
    if (tab == _tab) return;
    _tab = tab;
    _fill();
    notifyListeners();
  }

  /// Searches once more. For when a key came or went, as other databases answer then.
  void again() => _start(_text);

  void _start(String input) {
    _cancel.cancel();
    _cancel = CancelToken();
    _settled?.cancel();
    _text = input.trim();
    for (final type in ItemType.values) {
      _results[type] = const ResultList();
    }
    if (_text.isNotEmpty) {
      final text = _text;
      _settled = Timer(const Duration(seconds: 3), () => _settings.rememberSearch(text));
      _fill();
    }
    notifyListeners();
  }

  void _fill() {
    if (_text.isEmpty) return;
    for (final type in order) {
      if ((_tab == null || _tab == type) && _results[type]!.status == ResultStatus.idle) unawaited(_load(type));
    }
  }

  void retry(ItemType type) {
    if (_results[type]!.items.isNotEmpty) {
      unawaited(loadMore(type));
    } else {
      unawaited(_load(type));
    }
  }

  Future<void> _load(ItemType type) async {
    final cancel = _cancel;
    _results[type] = const ResultList(status: ResultStatus.loading);
    notifyListeners();
    try {
      final page = await _catalog.search(type, _text, cancel: cancel);
      _results[type] = ResultList(
        status: ResultStatus.done,
        items: page.items,
        total: page.total,
        next: page.nextOffset,
        query: page.query,
      );
    } on CancelledException {
      return;
    } on Object catch (error) {
      if (cancel.isCancelled) return;
      _results[type] = ResultList(status: ResultStatus.failed, error: catalogMessage(error));
    }
    notifyListeners();
  }

  Future<void> loadMore(ItemType type) async {
    final before = _results[type]!;
    final next = before.next, cancel = _cancel;
    if (next == null || before.loadingMore) return;
    ResultList changed({List<MusicEntity>? items, int? next, String? error, bool loading = false}) => ResultList(
      status: ResultStatus.done,
      items: items ?? before.items,
      total: before.total,
      next: next,
      query: before.query,
      error: error,
      loadingMore: loading,
    );
    _results[type] = changed(next: next, loading: true);
    notifyListeners();
    try {
      final page = await _catalog.search(type, _text, offset: next, query: before.query, cancel: cancel);
      final seen = {for (final item in before.items) item.key};
      _results[type] = changed(
        items: [
          ...before.items,
          for (final item in page.items)
            if (seen.add(item.key)) item,
        ],
        next: page.nextOffset,
      );
    } on CancelledException {
      return;
    } on Object catch (error) {
      if (cancel.isCancelled) return;
      _results[type] = changed(next: next, error: catalogMessage(error));
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _settled?.cancel();
    _cancel.cancel();
    super.dispose();
  }
}

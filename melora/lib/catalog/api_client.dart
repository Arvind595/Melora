import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/fetch.dart';
import '../data/database.dart';
import 'request_queue.dart';

/// Set by the release workflow from the tag.
const appVersion = String.fromEnvironment('MELORA_VERSION', defaultValue: '1.0.0');

/// MusicBrainz asks every app to say who it is and turns away those that don't.
const userAgent = 'Melora/$appVersion (https://github.com/Arvind595/Melora)';

/// A failed lookup, with a message that can be shown as it is.
class CatalogException implements Exception {
  const CatalogException(this.message, {this.status, this.retryAfter});
  final String message;
  final int? status;

  /// When the server says how long to wait.
  final Duration? retryAfter;

  bool get isOffline => status == null;

  /// Too many people are asking at once. It passes within seconds.
  bool get isBusy => status == 429 || status == 503;

  @override
  String toString() => message;
}

String catalogMessage(Object error) =>
    error is CatalogException ? error.message : 'Something went wrong while loading this. Try again.';

/// Fetches JSON through a [RequestQueue], with retries and a two-level cache:
/// recent answers in memory, the rest in SQLite so they survive a restart.
class ApiClient {
  ApiClient(this._db, {http.Client? client, this.retryDelay = const Duration(milliseconds: 1500)})
    : _http = client ?? http.Client() {
    _db.raw.execute('DELETE FROM cache WHERE expires < ?', [_now]);
  }

  final MeloraDatabase _db;
  final http.Client _http;

  /// Wait before the first retry. Doubles each time.
  final Duration retryDelay;

  static const _patience = 5;

  /// Oldest entry first.
  final _memory = <String, ({Object? value, int expires})>{};
  static const _memoryLimit = 200;

  int get _now => DateTime.now().millisecondsSinceEpoch;

  /// [getJson], answered from the cache while the last answer is fresh.
  Future<Object?> getCached(
    RequestQueue queue,
    Uri uri, {
    required Duration keepFor,
    int priority = 0,
    int retries = 3,
    CancelToken? cancel,
  }) async {
    final key = uri.toString();
    final hit = _read(key);
    if (hit != null) return hit.value;
    final value = await getJson(queue, uri, priority: priority, retries: retries, cancel: cancel);
    final expires = _now + keepFor.inMilliseconds;
    _remember(key, value, expires);
    _db.raw.execute('INSERT OR REPLACE INTO cache (key, value, expires) VALUES (?, ?, ?)', [
      key,
      jsonEncode(value),
      expires,
    ]);
    return value;
  }

  ({Object? value})? _read(String key) {
    final recent = _memory[key];
    if (recent != null && recent.expires > _now) return (value: recent.value);
    final rows = _db.raw.select('SELECT value, expires FROM cache WHERE key = ?', [key]);
    if (rows.isEmpty || (rows.first['expires'] as int) <= _now) return null;
    final value = jsonDecode(rows.first['value'] as String);
    _remember(key, value, rows.first['expires'] as int);
    return (value: value);
  }

  void _remember(String key, Object? value, int expires) {
    _memory
      ..remove(key)
      ..[key] = (value: value, expires: expires);
    if (_memory.length > _memoryLimit) _memory.remove(_memory.keys.first);
  }

  Future<Object?> getJson(RequestQueue queue, Uri uri, {int priority = 0, int retries = 2, CancelToken? cancel}) async {
    for (var attempt = 0; ; attempt++) {
      try {
        // Retries move up the queue so they aren't stuck behind newer work.
        return await queue.schedule(() => _fetch(uri, cancel), priority: priority + attempt, cancel: cancel);
      } on CatalogException catch (error) {
        cancel?.throwIfCancelled();
        final status = error.status;
        final temporary = status == null || error.isBusy || status >= 500;
        // A busy server turns away some requests at random, so it is worth
        // asking a few more times.
        if (!temporary || attempt >= (error.isBusy ? retries + _patience : retries)) rethrow;
        queue.backOff(error.retryAfter ?? retryDelay * (1 << math.min(attempt, 3)));
      }
    }
  }

  Future<Object?> _fetch(Uri uri, CancelToken? cancel) async {
    try {
      final response = await fetchWithin(
        _http,
        const Duration(seconds: 15),
        'GET',
        uri,
        headers: const {'User-Agent': userAgent, 'Accept': 'application/json'},
        cancel: cancel?.whenCancelled,
      );
      if (response.statusCode != 200) {
        final seconds = int.tryParse(response.headers['retry-after'] ?? '');
        throw CatalogException(
          _describe(response.statusCode),
          status: response.statusCode,
          retryAfter: seconds == null ? null : Duration(milliseconds: seconds.clamp(1, 60) * 1000 + 250),
        );
      }
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on http.RequestAbortedException {
      throw const CancelledException();
    } on CatalogException {
      rethrow;
    } on FormatException {
      throw const CatalogException('The music database sent an answer Melora can’t read.', status: 502);
    } on Exception catch (error) {
      if (cancel?.isCancelled ?? false) throw const CancelledException();
      if (error is SocketException ||
          error is TimeoutException ||
          error is http.ClientException ||
          error is IOException) {
        throw const CatalogException('Can’t reach the music database. Check your connection.');
      }
      rethrow;
    }
  }

  static String _describe(int status) => switch (status) {
    400 => 'The music database couldn’t read that search. Try simpler words.',
    404 => 'This is no longer in the music database.',
    429 || 503 => 'The music database is busy. Try again in a moment.',
    >= 500 => 'The music database had a problem. Try again in a moment.',
    _ => 'The music database turned the request down ($status).',
  };

  int get cachedCount => _db.raw.select('SELECT count(*) AS n FROM cache').first['n'] as int;

  void clearCache() {
    _memory.clear();
    _db.raw.execute('DELETE FROM cache');
  }

  void close() => _http.close();
}

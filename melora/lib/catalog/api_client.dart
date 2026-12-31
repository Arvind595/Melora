import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/fetch.dart';
import '../core/json.dart';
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

  /// The user's own key for a database that wants one. It stays on this device:
  /// neither sync nor backups contain it.
  String? key(String service) => asText(_db.getMeta('key.$service'));
  void setKey(String service, String? key) => _db.setMeta('key.$service', key);

  /// [getJson], answered from the cache while the last answer is fresh.
  ///
  /// An address with a key in it needs another name for the cache, [cacheKey].
  /// [pick] takes what is needed out of a large answer, and only that is kept.
  Future<Object?> getCached(
    RequestQueue queue,
    Uri uri, {
    required Duration keepFor,
    int priority = 0,
    int retries = 3,
    CancelToken? cancel,
    Map<String, String> headers = const {},
    String? cacheKey,
    Object? Function(Object? answer)? pick,
  }) async {
    final key = cacheKey ?? uri.toString();
    final hit = _read(key);
    if (hit != null) return hit.value;
    var value = await getJson(queue, uri, priority: priority, retries: retries, cancel: cancel, headers: headers);
    if (pick != null) value = pick(value);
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

  /// With no [retries] at all it gives up at the first trouble, and sooner. That
  /// is for when somebody else can be asked instead.
  Future<Object?> getJson(
    RequestQueue queue,
    Uri uri, {
    int priority = 0,
    int retries = 2,
    CancelToken? cancel,
    Map<String, String> headers = const {},
  }) async {
    final limit = Duration(seconds: retries == 0 ? 8 : 15);
    for (var attempt = 0; ; attempt++) {
      try {
        // Retries move up the queue so they aren't stuck behind newer work.
        return await queue.schedule(
          () => _fetch(uri, headers, limit, queue.source, cancel),
          priority: priority + attempt,
          cancel: cancel,
        );
      } on CatalogException catch (error) {
        cancel?.throwIfCancelled();
        final status = error.status;
        final temporary = status == null || error.isBusy || status >= 500;
        // A busy server turns away some requests at random, so it is worth
        // asking a few more times.
        if (!temporary || attempt >= (error.isBusy && retries > 0 ? retries + _patience : retries)) rethrow;
        queue.backOff(error.retryAfter ?? retryDelay * (1 << math.min(attempt, 3)));
      }
    }
  }

  Future<Object?> _fetch(
    Uri uri,
    Map<String, String> headers,
    Duration limit,
    String source,
    CancelToken? cancel,
  ) async {
    try {
      final response = await fetchWithin(
        _http,
        limit,
        'GET',
        uri,
        headers: {'User-Agent': userAgent, 'Accept': 'application/json', ...headers},
        cancel: cancel?.whenCancelled,
      );
      if (response.statusCode != 200) {
        final seconds = int.tryParse(response.headers['retry-after'] ?? '');
        throw CatalogException(
          _describe(response.statusCode, source),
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
      throw CatalogException('$source sent an answer Melora can’t read.', status: 502);
    } on Exception catch (error) {
      if (cancel?.isCancelled ?? false) throw const CancelledException();
      if (error is SocketException ||
          error is TimeoutException ||
          error is http.ClientException ||
          error is IOException) {
        throw CatalogException('Can’t reach ${_within(source)}. Check your connection.');
      }
      rethrow;
    }
  }

  static String _within(String source) => source.replaceFirst(RegExp('^The '), 'the ');

  static String _describe(int status, String source) => switch (status) {
    400 => '$source couldn’t read that search. Try simpler words.',
    401 => '$source didn’t accept your key. It may be wrong, or used up for today.',
    404 => 'This is no longer in ${_within(source)}.',
    429 || 503 => '$source is busy. Try again in a moment.',
    >= 500 => '$source had a problem. Try again in a moment.',
    _ => '$source turned the request down ($status).',
  };

  int get cachedCount => _db.raw.select('SELECT count(*) AS n FROM cache').first['n'] as int;

  void clearCache() {
    _memory.clear();
    _db.raw.execute('DELETE FROM cache');
  }

  void close() => _http.close();
}

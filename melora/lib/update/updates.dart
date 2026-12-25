import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../catalog/api_client.dart' show appVersion, userAgent;
import '../core/json.dart';
import '../data/database.dart';
import '../data/settings.dart';
import 'version.dart';

/// A file that belongs to a release.
class ReleaseFile {
  const ReleaseFile(this.name, this.url, this.size, this.sha256);
  final String name;
  final Uri url;
  final int size;

  /// What GitHub calculated when the file was uploaded.
  final String? sha256;
}

class Release {
  const Release({
    required this.version,
    required this.title,
    required this.notes,
    required this.page,
    this.date,
    this.file,
  });
  final Version version;
  final String title, notes;
  final Uri page;
  final DateTime? date;

  /// The one for this device. Null when there is none, or none that could be
  /// checked: then the page is opened instead.
  final ReleaseFile? file;
}

enum UpdateStatus { idle, checking, upToDate, available, downloading, ready, failed }

/// Looks for new versions among the project's releases on GitHub, once a day
/// and when asked.
///
/// Finished versions make up the stable channel. The beta channel also takes
/// those marked as a pre-release there.
class Updates extends ChangeNotifier {
  Updates({
    required this._db,
    required this._settings,
    required this._folder,
    required this.fileFor,
    http.Client? client,
    Version? current,
    DateTime Function()? now,
  }) : _http = client ?? http.Client(),
       current = current ?? Version.parse(appVersion)!,
       _now = now ?? DateTime.now {
    // An update that was carried out needs no reminder.
    if (_folder.existsSync()) unawaited(_folder.delete(recursive: true).then((_) {}, onError: (_) {}));
  }

  final MeloraDatabase _db;
  final SettingsStore _settings;
  final Directory _folder;
  final http.Client _http;
  final DateTime Function() _now;
  final Version current;

  /// Picks the file for this device from the names in a release.
  final String? Function(List<String> names) fileFor;

  static const repository = 'Arvind595/Melora';
  static final releasesPage = Uri.https('github.com', '/$repository/releases');
  static final _api = Uri.https('api.github.com', '/repos/$repository/releases', {'per_page': '30'});
  static const every = Duration(days: 1);
  static const _checkedKey = 'update.checked', _skippedKey = 'update.skipped';

  UpdateStatus _status = UpdateStatus.idle;
  Release? _release;
  File? _file;
  double _progress = 0;
  String? _problem;
  Timer? _timer;
  bool _disposed = false, _stopped = false;

  UpdateStatus get status => _status;

  /// The newer version that was found.
  Release? get release => _release;

  /// How much of it is downloaded, from 0 to 1.
  double get progress => _progress;
  String? get problem => _problem;

  /// The downloaded and checked file.
  File? get file => _file;

  DateTime? get lastCheck => switch (asInt(_db.getMeta(_checkedKey))) {
    final ms? => DateTime.fromMillisecondsSinceEpoch(ms),
    null => null,
  };

  /// Worth a word on the first page: found, and not waved away.
  bool get isNews =>
      _release != null && _status != UpdateStatus.checking && _db.getMeta(_skippedKey) != '${_release!.version}';

  /// Checks now if the last time was a day ago, and keeps an eye on the clock
  /// for as long as the app is open.
  void start() {
    _timer ??= Timer.periodic(const Duration(hours: 1), (_) => unawaited(checkIfDue()));
    unawaited(checkIfDue());
  }

  Future<void> checkIfDue() async {
    if (!_settings.value.checkForUpdates) return;
    final last = lastCheck;
    // A clock that was set back must not stop the checks for good.
    final since = last == null ? null : _now().difference(last);
    if (since != null && !since.isNegative && since < every) return;
    await check(quiet: true);
  }

  /// With [quiet] a failure goes unmentioned and is tried again later.
  Future<void> check({bool quiet = false}) async {
    if (_status == UpdateStatus.checking || _status == UpdateStatus.downloading) return;
    final before = _status;
    _set(UpdateStatus.checking);
    try {
      final response = await _http
          .get(_api, headers: const {'User-Agent': userAgent, 'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw HttpException('GitHub answered with ${response.statusCode}');
      final newest = pick(jsonDecode(utf8.decode(response.bodyBytes)), _settings.value.updateChannel);
      _db.setMeta(_checkedKey, _now().millisecondsSinceEpoch);
      if (newest?.version != _release?.version) _file = null;
      _release = newest;
      _set(newest == null ? UpdateStatus.upToDate : (_file == null ? UpdateStatus.available : UpdateStatus.ready));
    } on Exception {
      if (quiet) {
        _set(before == UpdateStatus.checking ? UpdateStatus.idle : before);
      } else {
        _set(UpdateStatus.failed, problem: 'Can’t reach GitHub to look for updates. Check your connection.');
      }
    }
  }

  /// The newest release of [channel] that is newer than this app.
  @visibleForTesting
  Release? pick(Object? releases, UpdateChannel channel) {
    Release? best;
    for (final entry in asList(releases).map(asMap)) {
      final version = Version.parse(asString(entry?['tag_name']) ?? '');
      final page = Uri.tryParse(asString(entry?['html_url']) ?? '');
      if (entry == null || version == null || page == null || entry['draft'] == true) continue;
      if (channel == UpdateChannel.stable && (entry['prerelease'] == true || version.isBeta)) continue;
      if (!(version > current) || (best != null && !(version > best.version))) continue;
      final files = [
        for (final asset in asList(entry['assets']).map(asMap))
          if ((asString(asset?['name']), asString(asset?['browser_download_url'])) case (final name?, final url?)
              when _isOurs(url))
            ReleaseFile(
              name,
              Uri.parse(url),
              asInt(asset!['size']) ?? 0,
              RegExp(r'^sha256:([0-9a-f]{64})$').firstMatch(asString(asset['digest']) ?? '')?[1],
            ),
      ];
      final wanted = fileFor([for (final file in files) file.name]);
      best = Release(
        version: version,
        title: asText(entry['name']) ?? 'Melora $version',
        notes: asString(entry['body']) ?? '',
        page: page,
        date: DateTime.tryParse(asString(entry['published_at']) ?? ''),
        file: files.where((f) => f.name == wanted && f.sha256 != null).firstOrNull,
      );
    }
    return best;
  }

  static bool _isOurs(String url) => url.startsWith('https://github.com/$repository/releases/download/');

  /// Fetches the file for this device and makes sure it is what was published.
  Future<void> download() async {
    final wanted = _release?.file;
    if (wanted == null || _status == UpdateStatus.downloading) return;
    _progress = 0;
    _stopped = false;
    _set(UpdateStatus.downloading);
    final target = File('${_folder.path}${Platform.pathSeparator}${wanted.name}');
    try {
      await _folder.create(recursive: true);
      final request = http.Request('GET', wanted.url)..headers['User-Agent'] = userAgent;
      final response = await _http.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw HttpException('${response.statusCode}');
      final digest = _Digest();
      final hash = sha256.startChunkedConversion(digest);
      final out = target.openWrite();
      var got = 0;
      try {
        await for (final part in response.stream.timeout(const Duration(seconds: 60))) {
          if (_stopped || _disposed) throw const _Stopped();
          out.add(part);
          hash.add(part);
          got += part.length;
          final progress = wanted.size == 0 ? 0.0 : (got / wanted.size).clamp(0.0, 1.0);
          if (progress - _progress > 0.005) {
            _progress = progress;
            _tell();
          }
        }
      } finally {
        await out.close();
        hash.close();
      }
      if ('${digest.value}' != wanted.sha256) throw const FormatException();
      _file = target;
      _progress = 1;
      _set(UpdateStatus.ready);
    } on _Stopped {
      await _forget(target);
      if (!_disposed) _set(UpdateStatus.available);
    } on FormatException {
      await _forget(target);
      _set(UpdateStatus.failed, problem: 'The download was damaged on the way, so it was thrown away. Try again.');
    } on Exception {
      await _forget(target);
      _set(UpdateStatus.failed, problem: 'The download didn’t finish. Check your connection and try again.');
    }
  }

  static Future<void> _forget(File file) async {
    try {
      if (file.existsSync()) await file.delete();
    } on FileSystemException {
      // Swept away at the next start.
    }
  }

  void stop() => _stopped = true;

  /// No more reminders about the version that was found.
  void skip() {
    if (_release case final release?) _db.setMeta(_skippedKey, '${release.version}');
    _tell();
  }

  void _set(UpdateStatus status, {String? problem}) {
    _status = status;
    _problem = problem;
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class _Stopped implements Exception {
  const _Stopped();
}

class _Digest implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

/// Which file of a release fits. See .github/workflows/release.yml for how they
/// are named.
class ReleaseFiles {
  const ReleaseFiles._();

  static String? forAndroid(List<String> names, List<String> architectures) {
    for (final architecture in architectures) {
      for (final name in names) {
        if (name.endsWith('-$architecture.apk')) return name;
      }
    }
    // One that runs everywhere.
    return names.where((n) => RegExp(r'^Melora-[^-]+(-[a-z]+\.\d+)?\.apk$').hasMatch(n)).firstOrNull;
  }

  /// A copy that was unpacked from the zip file has no installer to update it.
  static String? forWindows(List<String> names, {required bool installed}) =>
      installed ? names.where((n) => n.endsWith('-windows-setup.exe')).firstOrNull : null;
}

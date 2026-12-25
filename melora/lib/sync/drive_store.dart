import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/fetch.dart';
import '../core/json.dart';
import 'desktop_auth.dart' show GoogleEndpoints;
import 'google_account.dart';

enum DriveProblem { offline, busy, full, notSetUp, denied, missing, other }

class DriveException implements Exception {
  const DriveException(this.problem, this.message);
  final DriveProblem problem;

  /// Can be shown to the user.
  final String message;

  @override
  String toString() => message;
}

/// One uploaded copy of the library.
class CloudFile {
  const CloudFile({required this.id, required this.created, this.device = '', this.items, this.size});
  final String id;
  final DateTime created;

  /// Name of the device that uploaded it.
  final String device;
  final int? items, size;
}

/// The hidden Melora folder in the user's Drive, as a small set of files.
class DriveStore {
  DriveStore(
    this._auth, {
    GoogleEndpoints? endpoints,
    http.Client? client,
    Random? random,
    this._patience = const Duration(seconds: 45),
  }) : _endpoints = endpoints ?? GoogleEndpoints.live,
       _http = client ?? http.Client(),
       _random = random ?? Random();

  final GoogleAuth _auth;
  final GoogleEndpoints _endpoints;
  final http.Client _http;
  final Random _random;

  /// How long to wait for an answer.
  final Duration _patience;

  static const fileName = 'melora-library.json.gz';

  /// Drive takes metadata and content in one request up to this size.
  static const _multipartLimit = 4 * 1024 * 1024;

  /// Who [token] belongs to. Uses the same single permission as everything else.
  Future<GoogleAccount> account() async {
    final json = await _json(
      'GET',
      _drive('/about', {'fields': 'user(permissionId,emailAddress,displayName,photoLink)'}),
    );
    final user = asMap(json['user']);
    final account = GoogleAccount.fromJson({
      'id': user?['permissionId'],
      'email': user?['emailAddress'],
      'name': user?['displayName'],
      'photo': user?['photoLink'],
    });
    if (account == null) throw const DriveException(DriveProblem.other, 'Google didn’t say which account this is.');
    return account;
  }

  Future<List<CloudFile>> list() async {
    final files = <CloudFile>[];
    String? page;
    do {
      final json = await _json(
        'GET',
        _drive('/files', {
          'spaces': 'appDataFolder',
          'q': "name = '$fileName' and trashed = false",
          'fields': 'nextPageToken,files(id,createdTime,size,appProperties)',
          'pageSize': '100',
          'pageToken': ?page,
        }),
      );
      for (final entry in asList(json['files'])) {
        final file = asMap(entry);
        final id = asText(file?['id']);
        if (file == null || id == null) continue;
        final properties = asMap(file['appProperties']);
        files.add(
          CloudFile(
            id: id,
            created: DateTime.tryParse(asString(file['createdTime']) ?? '') ?? DateTime(1970),
            device: asString(properties?['device']) ?? '',
            items: int.tryParse(asString(properties?['items']) ?? ''),
            size: int.tryParse(asString(file['size']) ?? ''),
          ),
        );
      }
      page = asText(json['nextPageToken']);
    } while (page != null);
    return files;
  }

  Future<Uint8List> download(String id) async =>
      (await _send('GET', _drive('/files/${Uri.encodeComponent(id)}', {'alt': 'media'}))).bodyBytes;

  /// Adds a new file. Existing ones are never changed, which is what makes two
  /// devices uploading at the same moment harmless.
  Future<CloudFile> upload(Uint8List bytes, {required String device, required int items}) async {
    final metadata = {
      'name': fileName,
      'parents': ['appDataFolder'],
      'mimeType': 'application/gzip',
      // Drive allows 124 bytes for a property, name included.
      'appProperties': {'device': _clip(device, 90), 'items': '$items'},
    };
    final Map<String, Object?> json;
    if (bytes.length <= _multipartLimit) {
      final boundary =
          'melora${_random.nextInt(1 << 32).toRadixString(16)}${_random.nextInt(1 << 32).toRadixString(16)}';
      final body = BytesBuilder(copy: false)
        ..add(
          utf8.encode(
            '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${jsonEncode(metadata)}\r\n',
          ),
        )
        ..add(utf8.encode('--$boundary\r\nContent-Type: application/gzip\r\n\r\n'))
        ..add(bytes)
        ..add(utf8.encode('\r\n--$boundary--\r\n'));
      json = await _json(
        'POST',
        _upload('multipart'),
        headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
        body: body.takeBytes(),
      );
    } else {
      final session = await _send(
        'POST',
        _upload('resumable'),
        headers: {'Content-Type': 'application/json; charset=UTF-8', 'X-Upload-Content-Type': 'application/gzip'},
        body: utf8.encode(jsonEncode(metadata)),
      );
      final location = Uri.tryParse(session.headers['location'] ?? '');
      if (location == null || !location.hasScheme) {
        throw const DriveException(DriveProblem.other, 'Google Drive didn’t accept the upload.');
      }
      json = await _json('PUT', location, headers: {'Content-Type': 'application/gzip'}, body: bytes);
    }
    final id = asText(json['id']);
    if (id == null) throw const DriveException(DriveProblem.other, 'Google Drive didn’t confirm the upload.');
    return CloudFile(id: id, created: DateTime.now(), device: device, items: items, size: bytes.length);
  }

  /// Deletes a file. One that is already gone counts as deleted.
  Future<void> delete(String id) async {
    try {
      await _send('DELETE', _drive('/files/${Uri.encodeComponent(id)}', const {}));
    } on DriveException catch (error) {
      if (error.problem != DriveProblem.missing) rethrow;
    }
  }

  Uri _drive(String path, Map<String, String> query) =>
      _endpoints.drive.replace(path: '${_endpoints.drive.path}$path', queryParameters: query.isEmpty ? null : query);

  Uri _upload(String type) => _endpoints.upload.replace(
    path: '${_endpoints.upload.path}/files',
    queryParameters: {'uploadType': type, 'fields': 'id'},
  );

  Future<Map<String, Object?>> _json(String method, Uri uri, {Map<String, String>? headers, List<int>? body}) async {
    final response = await _send(method, uri, headers: headers, body: body);
    try {
      return asMap(jsonDecode(utf8.decode(response.bodyBytes))) ?? const {};
    } on FormatException {
      throw const DriveException(DriveProblem.other, 'Google Drive sent an answer Melora can’t read.');
    }
  }

  Future<http.Response> _send(String method, Uri uri, {Map<String, String>? headers, List<int>? body}) async {
    var renewed = false;
    for (var attempt = 0; ; attempt++) {
      final token = await _auth.accessToken();
      http.Response response;
      try {
        response = await fetchWithin(
          _http,
          // Longer for more, down to 50 kilobytes a second.
          _patience + Duration(milliseconds: (body?.length ?? 0) ~/ 50),
          method,
          uri,
          headers: {...?headers, 'Authorization': 'Bearer $token'},
          body: body,
        );
      } on Exception catch (error) {
        if (error is! SocketException &&
            error is! TimeoutException &&
            error is! http.ClientException &&
            error is! IOException) {
          rethrow;
        }
        throw const DriveException(DriveProblem.offline, 'Can’t reach Google Drive.');
      }
      if (response.statusCode < 300) return response;

      if (response.statusCode == 401) {
        // The token was revoked or ran out early. Get a new one, once.
        await _auth.discard(token);
        if (renewed) throw const AuthException(AuthProblem.expired, 'Sign in again to keep syncing.');
        renewed = true;
        continue;
      }
      final problem = _problem(response);
      if (problem.problem != DriveProblem.busy || attempt >= 3) throw problem;
      await Future<void>.delayed(Duration(milliseconds: (400 << attempt) + _random.nextInt(250)));
    }
  }

  static DriveException _problem(http.Response response) {
    String? reason;
    try {
      final error = asMap(asMap(jsonDecode(response.body))?['error']);
      reason = asString(asMap(asList(error?['errors']).firstOrNull)?['reason']);
    } on FormatException {
      // Some errors come as HTML; the status is enough.
    }
    switch (response.statusCode) {
      case 404:
        return const DriveException(DriveProblem.missing, 'That copy is no longer in Google Drive.');
      case 429 || >= 500:
        return const DriveException(DriveProblem.busy, 'Google Drive is busy. Melora will try again shortly.');
      case 403:
        return switch (reason) {
          'rateLimitExceeded' || 'userRateLimitExceeded' => const DriveException(
            DriveProblem.busy,
            'Google Drive is busy. Melora will try again shortly.',
          ),
          'storageQuotaExceeded' => const DriveException(
            DriveProblem.full,
            'Your Google storage is full. Free up some space, then sync again.',
          ),
          'accessNotConfigured' || 'SERVICE_DISABLED' => const DriveException(
            DriveProblem.notSetUp,
            'The Google Drive API is switched off for this copy of Melora. See docs/google-sync.md.',
          ),
          _ => const DriveException(
            DriveProblem.denied,
            'Google Drive didn’t allow that. Sign in again to renew access.',
          ),
        };
      default:
        return DriveException(DriveProblem.other, 'Google Drive couldn’t do that (${response.statusCode}).');
    }
  }

  /// At most [bytes] bytes of UTF-8, cut between characters.
  static String _clip(String text, int bytes) {
    final out = StringBuffer();
    var used = 0;
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      used += utf8.encode(char).length;
      if (used > bytes) break;
      out.write(char);
    }
    return out.toString();
  }
}

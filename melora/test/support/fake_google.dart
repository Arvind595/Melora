import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:melora/sync/desktop_auth.dart';
import 'package:melora/sync/google_account.dart';

class FakeFile {
  FakeFile(this.id, this.owner, this.bytes, this.properties, this.created);
  final String id, owner;
  final Uint8List bytes;
  final Map<String, Object?> properties;
  final DateTime created;
}

/// A local stand-in for Google's sign-in and Drive, strict about the parts that
/// matter: PKCE, redirect addresses, single-use codes, tokens that expire, the
/// `fields` rules, and app-folder files that can't be modified or trashed.
class FakeGoogle {
  FakeGoogle._(this._server) {
    _server.listen(_handle);
  }

  static Future<FakeGoogle> start({int port = 0}) async =>
      FakeGoogle._(await HttpServer.bind(InternetAddress.loopbackIPv4, port));

  final HttpServer _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');
  GoogleEndpoints get endpoints => GoogleEndpoints.local(base);

  static const clientId = 'fake-desktop.apps.googleusercontent.com', clientSecret = 'not-a-secret';
  static const client = DesktopClient(clientId, clientSecret);

  /// Who "signs in" next, or null to refuse access.
  String? user = 'ann@example.com';
  String grantedScope = driveAppDataScope;

  /// Show a page with choices instead of answering at once, for trying by hand.
  bool interactive = false;

  final files = <FakeFile>[];
  final log = <String>[];

  /// Called before each Drive request is served. Return a response to fail it.
  Future<(int, String)?> Function(String method, Uri uri)? onDrive;

  final _codes = <String, ({String user, String challenge, String redirect})>{};
  final _refresh = <String, String>{};
  final _access = <String, String>{};
  final _uploads = <String, ({String user, Map<String, Object?> metadata})>{};
  int _next = 0;

  String _id(String prefix) => '$prefix-${++_next}';

  /// As if the access tokens ran out.
  void expireAccess() => _access.clear();

  /// As if the user removed Melora from their Google account.
  void revoke() {
    _access.clear();
    _refresh.clear();
  }

  List<FakeFile> filesOf(String email) => [
    for (final f in files)
      if (f.owner == email) f,
  ];

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final body = BytesBuilder(copy: false);
    await request.forEach(body.add);
    final bytes = body.takeBytes();
    final path = request.uri.path;
    try {
      if (path == '/auth') return await _authorize(request);
      if (path == '/token') return await _token(request, Uri.splitQueryString(utf8.decode(bytes)));
      await _drive(request, bytes);
    } on SocketException {
      // The caller went away.
    }
  }

  Future<void> _json(HttpRequest request, int status, Object? body, {Map<String, String>? headers}) {
    request.response.statusCode = status;
    headers?.forEach(request.response.headers.set);
    if (body != null) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
    }
    return request.response.close();
  }

  // ---------------------------------------------------------------- sign-in

  Future<void> _authorize(HttpRequest request) async {
    final q = request.uri.queryParameters;
    final redirect = Uri.parse(q['redirect_uri'] ?? '');
    final valid =
        q['client_id'] == clientId &&
        q['response_type'] == 'code' &&
        q['scope'] == driveAppDataScope &&
        q['code_challenge_method'] == 'S256' &&
        (q['code_challenge']?.length ?? 0) == 43 &&
        (q['state']?.length ?? 0) >= 40 &&
        redirect.host == '127.0.0.1' &&
        redirect.port != 0;
    if (!valid) return _json(request, 400, {'error': 'invalid_request'});

    if (interactive && !q.containsKey('as')) {
      String link(String who) =>
          request.uri.replace(queryParameters: {...q, 'as': who}).toString().replaceAll('&', '&amp;');
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<title>Stand-in sign-in</title><h1>Stand-in for Google</h1><p>This is a local test page.</p>'
        '<p><a id="allow" href="${link('ann@example.com')}">Continue as ann@example.com</a></p>'
        '<p><a id="deny" href="${link('')}">Cancel</a></p>',
      );
      return request.response.close();
    }
    final who = q.containsKey('as') ? (q['as']!.isEmpty ? null : q['as']) : user;
    final answer = <String, String>{'state': q['state']!};
    if (who == null) {
      answer['error'] = 'access_denied';
    } else {
      final code = _id('code');
      _codes[code] = (user: who, challenge: q['code_challenge']!, redirect: q['redirect_uri']!);
      answer['code'] = code;
      answer['scope'] = grantedScope;
    }
    request.response.statusCode = 302;
    request.response.headers.set('Location', redirect.replace(path: '/', queryParameters: answer).toString());
    await request.response.close();
  }

  Future<void> _token(HttpRequest request, Map<String, String> form) {
    log.add('token ${form['grant_type']}');
    if (form['client_id'] != clientId || form['client_secret'] != clientSecret) {
      return _json(request, 401, {'error': 'invalid_client'});
    }
    String? who, refresh;
    if (form['grant_type'] == 'authorization_code') {
      // A code works once, for the address and the verifier it was issued to.
      final code = _codes.remove(form['code']);
      final challenge = base64Url
          .encode(sha256.convert(ascii.encode(form['code_verifier'] ?? '')).bytes)
          .replaceAll('=', '');
      if (code != null && code.challenge == challenge && code.redirect == form['redirect_uri']) {
        who = code.user;
        _refresh[refresh = _id('refresh')] = who;
      }
    } else if (form['grant_type'] == 'refresh_token') {
      who = _refresh[form['refresh_token']];
    }
    if (who == null) return _json(request, 400, {'error': 'invalid_grant'});
    final access = _id('access');
    _access[access] = who;
    return _json(request, 200, {
      'access_token': access,
      'expires_in': 3599,
      'token_type': 'Bearer',
      'scope': grantedScope,
      'refresh_token': ?refresh,
    });
  }

  // ------------------------------------------------------------------ Drive

  static Map<String, Object?> _error(int code, String reason) => {
    'error': {
      'code': code,
      'message': reason,
      'errors': [
        {'reason': reason},
      ],
    },
  };

  Future<void> _drive(HttpRequest request, Uint8List body) async {
    final uri = request.uri, method = request.method;
    log.add(
      '$method ${uri.path.replaceFirst('/drive/v3', '')}${uri.queryParameters['alt'] == 'media' ? ' media' : ''}',
    );
    final failure = await onDrive?.call(method, uri);
    if (failure != null) return _json(request, failure.$1, _error(failure.$1, failure.$2));

    final session = _uploads.remove(uri.queryParameters['session']);
    if (method == 'PUT' && session != null) {
      return _json(request, 200, {'id': _create(session.user, session.metadata, body)});
    }
    final token = request.headers.value('authorization')?.replaceFirst('Bearer ', '');
    final who = _access[token];
    if (who == null) return _json(request, 401, _error(401, 'authError'));

    final parts = uri.pathSegments;
    if (uri.path == '/drive/v3/about') {
      if (!uri.queryParameters.containsKey('fields')) return _json(request, 400, _error(400, 'required'));
      return _json(request, 200, {
        'user': {
          'permissionId': 'id-of-$who',
          'emailAddress': who,
          'displayName': '${who[0].toUpperCase()}${who.split('@').first.substring(1)}',
        },
      });
    }
    if (method == 'POST' && uri.path == '/upload/drive/v3/files') {
      if (uri.queryParameters['uploadType'] == 'resumable') {
        final id = _id('session');
        _uploads[id] = (user: who, metadata: _metadata(utf8.decode(body)));
        return _json(
          request,
          200,
          null,
          headers: {
            'Location': base.replace(path: uri.path, queryParameters: {'session': id}).toString(),
          },
        );
      }
      final boundary = request.headers.contentType!.parameters['boundary']!;
      final (metadata, content) = _split(body, boundary);
      return _json(request, 200, {'id': _create(who, _metadata(metadata), content)});
    }
    if (method == 'GET' && uri.path == '/drive/v3/files') {
      if (uri.queryParameters['spaces'] != 'appDataFolder') return _json(request, 400, _error(400, 'invalid'));
      final mine = filesOf(who);
      const page = 3;
      final from = int.parse(uri.queryParameters['pageToken'] ?? '0');
      return _json(request, 200, {
        'files': [
          for (final f in mine.skip(from).take(page))
            {
              'id': f.id,
              'createdTime': f.created.toIso8601String(),
              'size': '${f.bytes.length}',
              'appProperties': f.properties,
            },
        ],
        if (from + page < mine.length) 'nextPageToken': '${from + page}',
      });
    }
    final file = files.where((f) => f.id == parts.last && f.owner == who).firstOrNull;
    if (file == null) return _json(request, 404, _error(404, 'notFound'));
    if (method == 'DELETE') {
      files.remove(file);
      return _json(request, 204, null);
    }
    if (method == 'GET' && uri.queryParameters['alt'] == 'media') {
      request.response.headers.contentType = ContentType('application', 'gzip');
      request.response.add(file.bytes);
      return request.response.close();
    }
    return _json(request, 405, _error(405, 'notSupported'));
  }

  Map<String, Object?> _metadata(String json) {
    final metadata = (jsonDecode(json) as Map).cast<String, Object?>();
    if ('${metadata['parents']}' != '[appDataFolder]') throw StateError('Not in the app folder: $metadata');
    (metadata['appProperties'] as Map?)?.forEach((key, value) {
      if (utf8.encode('$key$value').length > 124) throw StateError('Property too long: $key');
    });
    return metadata;
  }

  String _create(String who, Map<String, Object?> metadata, Uint8List bytes) {
    final id = _id('file');
    final properties = (metadata['appProperties'] as Map?)?.cast<String, Object?>() ?? {};
    files.add(FakeFile(id, who, bytes, properties, DateTime.now().toUtc()));
    return id;
  }

  /// Pulls the JSON and the binary part out of a multipart/related body.
  static (String, Uint8List) _split(Uint8List body, String boundary) {
    final text = latin1.decode(body);
    final parts = text.split('--$boundary');
    String content(String part) => part.substring(part.indexOf('\r\n\r\n') + 4, part.length - 2);
    return (utf8.decode(latin1.encode(content(parts[1]))), latin1.encode(content(parts[2])));
  }
}

/// Acts as the browser: opens the address and follows redirects.
Future<bool> browse(Uri uri) async {
  final client = HttpClient();
  final request = await client.getUrl(uri);
  final response = await request.close();
  await response.drain<void>();
  client.close();
  return true;
}

class MemorySecrets implements SecretStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? value) async => this.value = value;
}

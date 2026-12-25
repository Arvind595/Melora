import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../core/json.dart';
import 'google_account.dart';
import 'sign_in_page.dart';

/// Google's addresses. Replaced by a local stand-in in tests.
class GoogleEndpoints {
  const GoogleEndpoints({required this.authorize, required this.token, required this.drive, required this.upload});

  final Uri authorize, token, drive, upload;

  static final live = GoogleEndpoints(
    authorize: Uri.parse('https://accounts.google.com/o/oauth2/v2/auth'),
    token: Uri.parse('https://oauth2.googleapis.com/token'),
    drive: Uri.parse('https://www.googleapis.com/drive/v3'),
    upload: Uri.parse('https://www.googleapis.com/upload/drive/v3'),
  );

  /// Everything on one local address.
  factory GoogleEndpoints.local(Uri base) => GoogleEndpoints(
    authorize: base.replace(path: '/auth'),
    token: base.replace(path: '/token'),
    drive: base.replace(path: '/drive/v3'),
    upload: base.replace(path: '/upload/drive/v3'),
  );
}

/// The "Desktop app" client from the Google Cloud console.
class DesktopClient {
  const DesktopClient(this.id, this.secret);
  final String id;

  /// Google issues one for desktop apps too, and documents that it isn't a
  /// secret there: PKCE is what protects the exchange.
  final String? secret;

  /// Reads the JSON file the console offers for download, as it is.
  static DesktopClient? fromJson(String text) {
    try {
      final json = asMap(jsonDecode(text));
      final client = asMap(json?['installed']) ?? json;
      final id = asText(client?['client_id']);
      if (id == null || !id.endsWith('.apps.googleusercontent.com')) return null;
      return DesktopClient(id, asText(client?['client_secret']));
    } on FormatException {
      return null;
    }
  }
}

/// Keeps the long-lived sign-in, encrypted for the current Windows user.
abstract class SecretStore {
  Future<String?> read();
  Future<void> write(String? value);
}

/// Signs in through the user's browser, the way Google asks desktop apps to.
///
/// The browser is sent back to a page this app serves on 127.0.0.1 for the few
/// seconds the sign-in takes. A random `state` proves that the answer belongs
/// to this request, and PKCE makes an intercepted code useless.
class DesktopAuth extends GoogleAuth {
  DesktopAuth({
    required this.client,
    required this.secrets,
    required this.openBrowser,
    GoogleEndpoints? endpoints,
    http.Client? httpClient,
    this.timeout = const Duration(minutes: 5),
  }) : endpoints = endpoints ?? GoogleEndpoints.live,
       _http = httpClient ?? http.Client();

  /// Null when this build came without a Google client.
  final DesktopClient? client;
  final SecretStore secrets;
  final Future<bool> Function(Uri uri) openBrowser;
  final GoogleEndpoints endpoints;
  final http.Client _http;
  final Duration timeout;

  String? _access;
  DateTime _accessExpires = DateTime(0);
  Future<String>? _refreshing;
  Completer<Map<String, String>>? _waiting;

  static const _notSetUp = AuthException(
    AuthProblem.notSetUp,
    'This copy of Melora was built without a Google client, so it can’t sign in yet. '
    'The steps are in docs/google-sync.md.',
  );

  @override
  Future<String> signIn() async {
    final client = this.client;
    if (client == null) throw _notSetUp;
    cancelSignIn();

    final state = _random(32), verifier = _random(64);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    final waiting = _waiting = Completer<Map<String, String>>();
    final requests = server.listen((request) => _answer(request, state, waiting));
    try {
      final opened = await openBrowser(
        endpoints.authorize.replace(
          queryParameters: {
            'client_id': client.id,
            'redirect_uri': redirect,
            'response_type': 'code',
            'scope': driveAppDataScope,
            'state': state,
            'code_challenge': _challenge(verifier),
            'code_challenge_method': 'S256',
            'access_type': 'offline',
            // Always let the user pick the account, and always get a refresh token.
            'prompt': 'select_account consent',
          },
        ),
      );
      if (!opened) {
        throw const AuthException(AuthProblem.other, 'Melora couldn’t open your browser to sign in.');
      }
      final answer = await waiting.future.timeout(
        timeout,
        onTimeout: () => throw const AuthException(
          AuthProblem.cancelled,
          'Signing in took too long, so Melora stopped waiting. Try again when you’re ready.',
        ),
      );
      if (answer['error'] case final error?) {
        throw error == 'access_denied'
            ? const AuthException(AuthProblem.cancelled, 'You chose not to allow access, so nothing was synced.')
            : AuthException(AuthProblem.other, 'Google couldn’t complete the sign-in ($error).');
      }
      return await _redeem({
        'grant_type': 'authorization_code',
        'code': answer['code']!,
        'code_verifier': verifier,
        'redirect_uri': redirect,
      });
    } finally {
      if (identical(_waiting, waiting)) _waiting = null;
      // Give the browser a moment to receive the page before closing.
      unawaited(
        Future.delayed(const Duration(milliseconds: 400), () async {
          await requests.cancel();
          await server.close(force: true);
        }),
      );
    }
  }

  void _answer(HttpRequest request, String state, Completer<Map<String, String>> waiting) {
    final query = request.uri.queryParameters;
    final response = request.response;
    final relevant =
        request.method == 'GET' && request.uri.path == '/' && (query.containsKey('code') || query.containsKey('error'));
    // Anything else (a favicon request, another program poking at the port, a
    // reply with the wrong state) must not end the sign-in.
    if (!relevant || query['state'] != state || waiting.isCompleted) {
      response.statusCode = HttpStatus.notFound;
      unawaited(response.close());
      return;
    }
    final allowed = query.containsKey('code') && !query.containsKey('error');
    response.headers
      ..contentType = ContentType.html
      ..set('Cache-Control', 'no-store')
      ..set('Referrer-Policy', 'no-referrer');
    response.write(signInPage(allowed: allowed));
    unawaited(
      response.close().whenComplete(() {
        if (!waiting.isCompleted) waiting.complete(query);
      }),
    );
  }

  @override
  void cancelSignIn() {
    final waiting = _waiting;
    _waiting = null;
    if (waiting != null && !waiting.isCompleted) {
      waiting.completeError(const AuthException(AuthProblem.cancelled, 'Sign-in cancelled.'));
    }
  }

  @override
  Future<String> accessToken() async {
    final token = _access;
    if (token != null && DateTime.now().isBefore(_accessExpires)) return token;
    // Several callers may ask at once; one refresh serves them all.
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<String> _refresh() async {
    if (client == null) throw _notSetUp;
    final refresh = await secrets.read();
    if (refresh == null) throw const AuthException(AuthProblem.expired, 'Sign in again to keep syncing.');
    return _redeem({'grant_type': 'refresh_token', 'refresh_token': refresh});
  }

  Future<String> _redeem(Map<String, String> grant) async {
    final http.Response response;
    try {
      response = await _http
          .post(endpoints.token, body: {...grant, 'client_id': client!.id, 'client_secret': ?client!.secret})
          .timeout(const Duration(seconds: 20));
    } on Exception {
      throw const AuthException(AuthProblem.offline, 'Can’t reach Google. Check your connection.');
    }
    Map<String, Object?> json;
    try {
      json = asMap(jsonDecode(response.body)) ?? const {};
    } on FormatException {
      json = const {};
    }
    if (response.statusCode != 200) throw _tokenError(response.statusCode, asString(json['error']));

    final access = asText(json['access_token']);
    if (access == null) throw const AuthException(AuthProblem.other, 'Google’s answer had no access token.');
    // The user can untick the permission and still press Continue.
    final scopes = asString(json['scope'])?.split(' ');
    if (scopes != null && !scopes.contains(driveAppDataScope)) {
      throw const AuthException(
        AuthProblem.cancelled,
        'Melora needs its private folder in your Google Drive to sync. Sign in again and leave that box ticked.',
      );
    }
    if (asText(json['refresh_token']) case final refresh?) await secrets.write(refresh);
    _access = access;
    // Renew a minute early, so a token never runs out mid-request.
    _accessExpires = DateTime.now().add(Duration(seconds: (asInt(json['expires_in']) ?? 3600) - 60));
    return access;
  }

  AuthException _tokenError(int status, String? error) {
    if (status >= 500 || status == 429) {
      return const AuthException(AuthProblem.offline, 'Google is busy. Melora will try again shortly.');
    }
    return switch (error) {
      'invalid_grant' => const AuthException(
        AuthProblem.expired,
        'Your sign-in ran out. Sign in again to keep syncing.',
      ),
      'invalid_client' || 'unauthorized_client' => const AuthException(
        AuthProblem.notSetUp,
        'Google doesn’t recognise this copy of Melora. Check the client in docs/google-sync.md.',
      ),
      _ => AuthException(AuthProblem.other, 'Google couldn’t complete the sign-in (${error ?? status}).'),
    };
  }

  @override
  Future<void> discard(String token) async {
    if (_access == token) _access = null;
  }

  /// Only this device forgets. Revoking at Google would also sign out the
  /// user's other devices, which isn't what signing out here means.
  @override
  Future<void> signOut() async {
    cancelSignIn();
    _access = null;
    await secrets.write(null);
  }

  static String _challenge(String verifier) =>
      base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

  static String _random(int bytes) {
    final random = Random.secure();
    return base64Url.encode([for (var i = 0; i < bytes; i++) random.nextInt(256)]).replaceAll('=', '');
  }
}

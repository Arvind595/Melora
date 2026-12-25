import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:melora/sync/android_auth.dart';
import 'package:melora/sync/desktop_auth.dart';
import 'package:melora/sync/google_account.dart';

import 'support/fake_google.dart';

Matcher failsWith(AuthProblem problem) => throwsA(isA<AuthException>().having((e) => e.problem, 'problem', problem));

void main() {
  late FakeGoogle google;
  late MemorySecrets secrets;

  setUp(() async {
    google = await FakeGoogle.start();
    secrets = MemorySecrets();
  });
  tearDown(() => google.close());

  DesktopAuth auth({
    DesktopClient? client = FakeGoogle.client,
    Future<bool> Function(Uri)? open,
    Duration timeout = const Duration(seconds: 5),
  }) => DesktopAuth(
    client: client,
    secrets: secrets,
    openBrowser: open ?? browse,
    endpoints: google.endpoints,
    timeout: timeout,
  );

  test('signs in, keeps only the refresh token, and reuses the access token', () async {
    final a = auth();
    final token = await a.signIn();
    expect(secrets.value, startsWith('refresh-'));
    expect(await a.accessToken(), token);
    expect(google.log, ['token authorization_code']);
  });

  test('asks Google for one narrow permission, with PKCE and a state', () async {
    late Uri asked;
    await auth(
      open: (uri) {
        asked = uri;
        return browse(uri);
      },
    ).signIn();
    final q = asked.queryParameters;
    expect(q['scope'], 'https://www.googleapis.com/auth/drive.appdata');
    expect(q['code_challenge_method'], 'S256');
    expect(q['code_challenge'], isNot(contains('=')));
    expect(q['redirect_uri'], matches(r'^http://127\.0\.0\.1:\d+$'));
    expect(q.keys, isNot(contains('client_secret')));
  });

  test('ignores answers that are not for this request', () async {
    final token = await auth(
      open: (uri) async {
        final back = Uri.parse(uri.queryParameters['redirect_uri']!);
        final client = HttpClient();
        Future<int> get(Uri uri) async {
          final response = await (await client.getUrl(uri)).close();
          await response.drain<void>();
          return response.statusCode;
        }

        expect(await get(back.replace(path: '/favicon.ico')), 404);
        expect(await get(back.replace(path: '/', queryParameters: {'code': 'stolen', 'state': 'guess'})), 404);
        expect(await get(back.replace(path: '/', queryParameters: {'error': 'access_denied', 'state': 'guess'})), 404);
        client.close();
        return browse(uri);
      },
    ).signIn();
    expect(token, startsWith('access-'));
  });

  test('saying no, unticking the box, closing and waiting too long all end quietly', () async {
    google.user = null;
    await expectLater(auth().signIn(), failsWith(AuthProblem.cancelled));
    google
      ..user = 'ann@example.com'
      ..grantedScope = 'openid';
    await expectLater(auth().signIn(), failsWith(AuthProblem.cancelled));
    final waiting = auth(open: (_) async => true);
    final attempt = expectLater(waiting.signIn(), failsWith(AuthProblem.cancelled));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    waiting.cancelSignIn();
    await attempt;
    await expectLater(
      auth(open: (_) async => true, timeout: const Duration(milliseconds: 40)).signIn(),
      failsWith(AuthProblem.cancelled),
    );
    expect(secrets.value, isNull);
  });

  test('says plainly when the build has no client or no browser opens', () async {
    await expectLater(auth(client: null).signIn(), failsWith(AuthProblem.notSetUp));
    await expectLater(auth(open: (_) async => false).signIn(), failsWith(AuthProblem.other));
  });

  test('renews once for several callers, and notices a revoked sign-in', () async {
    final a = auth();
    await a.discard(await a.signIn());
    google.log.clear();
    final tokens = await Future.wait([a.accessToken(), a.accessToken(), a.accessToken()]);
    expect(tokens.toSet(), hasLength(1));
    expect(google.log, ['token refresh_token']);
    google.revoke();
    await a.discard(tokens.first);
    await expectLater(a.accessToken(), failsWith(AuthProblem.expired));
  });

  test('signing out forgets the sign-in but does not revoke it for other devices', () async {
    final here = auth(),
        elsewhere = DesktopAuth(
          client: FakeGoogle.client,
          secrets: MemorySecrets(),
          openBrowser: browse,
          endpoints: google.endpoints,
        );
    await here.signIn();
    await elsewhere.discard(await elsewhere.signIn());
    await here.signOut();
    expect(secrets.value, isNull);
    await expectLater(here.accessToken(), failsWith(AuthProblem.expired));
    expect(await elsewhere.accessToken(), startsWith('access-'));
  });

  test('reads the client file exactly as the Google console offers it', () {
    final client = DesktopClient.fromJson(
      '{"installed":{"client_id":"1-a.apps.googleusercontent.com","project_id":"p",'
      '"client_secret":"s","redirect_uris":["http://localhost"]}}',
    );
    expect((client?.id, client?.secret), ('1-a.apps.googleusercontent.com', 's'));
    expect(DesktopClient.fromJson('{"installed":{"client_id":"YOUR_CLIENT_ID"}}'), isNull);
    expect(DesktopClient.fromJson('not json'), isNull);
  });

  test('puts Play services errors into words', () {
    AuthProblem of(String text, [GoogleSignInExceptionCode code = GoogleSignInExceptionCode.unknownError]) =>
        AndroidAuth.translate(GoogleSignInException(code: code, description: text)).problem;
    expect(of('SDK reported an exception: 10: '), AuthProblem.notSetUp);
    expect(of('[28444] Developer console is not set up correctly. UNREGISTERED_ON_API_CONSOLE'), AuthProblem.notSetUp);
    expect(of('SDK reported an exception: 16: Cancelled'), AuthProblem.cancelled);
    expect(of('', GoogleSignInExceptionCode.canceled), AuthProblem.cancelled);
    expect(of('Authorization failed: 7: NETWORK_ERROR'), AuthProblem.offline);
    expect(of('SDK reported an exception: 13: ERROR'), AuthProblem.other);
  });
}

import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import 'google_account.dart';

/// Signs in with the Google accounts already on the phone.
///
/// Google Play services recognises the app by its package name and signing key
/// and hands out short-lived tokens, so nothing secret is stored here. Only the
/// chosen address is kept, to keep asking for the same account.
class AndroidAuth extends GoogleAuth {
  AndroidAuth({required this.pickAccount, required this.loadEmail, required this.saveEmail});

  /// Shows Android's account picker. Returns null when the user backs out.
  final Future<String?> Function(String? current) pickAccount;
  final String? Function() loadEmail;
  final void Function(String? email) saveEmail;

  GoogleSignInPlatform get _google => GoogleSignInPlatform.instance;
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _google.init(const InitParameters());

  @override
  Future<String> signIn() async {
    // Picking first, rather than leaving it to the consent screen, makes sure
    // someone with several accounts can always switch between them.
    final email = await pickAccount(loadEmail());
    if (email == null) throw const AuthException(AuthProblem.cancelled, 'Sign-in cancelled.');
    final token = await _token(email, prompt: true);
    if (token == null) throw const AuthException(AuthProblem.cancelled, 'Sign-in cancelled.');
    saveEmail(email);
    return token;
  }

  @override
  Future<String> accessToken() async {
    final email = loadEmail();
    final token = email == null ? null : await _token(email, prompt: false);
    if (token == null) throw const AuthException(AuthProblem.expired, 'Sign in again to keep syncing.');
    return token;
  }

  Future<String?> _token(String email, {required bool prompt}) async {
    try {
      await _init();
      final data = await _google.clientAuthorizationTokensForScopes(
        ClientAuthorizationTokensForScopesParameters(
          request: AuthorizationRequestDetails(
            scopes: const [driveAppDataScope],
            userId: null,
            email: email,
            promptIfUnauthorized: prompt,
          ),
        ),
      );
      return data?.accessToken;
    } on GoogleSignInException catch (error) {
      throw translate(error);
    }
  }

  /// Play services reports most failures as a status number inside the text.
  static AuthException translate(GoogleSignInException error) {
    final text = '${error.description ?? ''} ${error.details ?? ''}';
    final status = RegExp(r'(?:^|\D)(\d{1,5}):').firstMatch(text)?[1];
    if (error.code == GoogleSignInExceptionCode.canceled || status == '16' || status == '12501') {
      return const AuthException(AuthProblem.cancelled, 'Sign-in cancelled.');
    }
    if (status == '10' ||
        text.contains('DEVELOPER_ERROR') ||
        text.contains('UNREGISTERED_ON_API_CONSOLE') ||
        error.code == GoogleSignInExceptionCode.clientConfigurationError) {
      return const AuthException(
        AuthProblem.notSetUp,
        'Google doesn’t recognise this copy of Melora yet. Its package name and signing key need registering: '
        'see docs/google-sync.md.',
      );
    }
    if (status == '7' || status == '8' || status == '15' || text.contains('NETWORK_ERROR')) {
      return const AuthException(AuthProblem.offline, 'Can’t reach Google. Check your connection.');
    }
    return const AuthException(AuthProblem.other, 'Google Play services couldn’t sign you in. Try again.');
  }

  @override
  Future<void> discard(String token) async {
    await _init();
    await _google.clearAuthorizationToken(ClearAuthorizationTokenParams(accessToken: token));
  }

  @override
  Future<void> remember(GoogleAccount account) async => saveEmail(account.email);

  @override
  Future<void> signOut() async => saveEmail(null);
}

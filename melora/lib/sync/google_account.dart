import '../core/json.dart';

/// The one permission Melora asks for: a hidden folder in the user's own Drive
/// that only Melora can open. It gives no access to any other file.
const driveAppDataScope = 'https://www.googleapis.com/auth/drive.appdata';

class GoogleAccount {
  const GoogleAccount({required this.id, required this.email, this.name = '', this.photoUrl});

  /// Google's permanent id for the user. Addresses can change.
  final String id;
  final String email;
  final String name;
  final String? photoUrl;

  String get displayName => name.isEmpty ? email : name;

  Map<String, Object?> toJson() => {'id': id, 'email': email, 'name': name, 'photo': ?photoUrl};

  static GoogleAccount? fromJson(Object? raw) {
    final json = asMap(raw);
    final id = asText(json?['id']), email = asText(json?['email']);
    if (json == null || id == null || email == null) return null;
    final photo = asString(json['photo']);
    return GoogleAccount(
      id: id,
      email: email,
      name: asString(json['name']) ?? '',
      photoUrl: photo != null && isWebUrl(photo) ? photo : null,
    );
  }
}

enum AuthProblem {
  /// The user closed the window or said no.
  cancelled,

  /// The saved sign-in no longer works; signing in again fixes it.
  expired,

  /// This build has no Google client, or Google doesn't recognise it.
  notSetUp,

  /// Google is out of reach.
  offline,

  other,
}

class AuthException implements Exception {
  const AuthException(this.problem, this.message);
  final AuthProblem problem;

  /// Can be shown to the user.
  final String message;

  @override
  String toString() => message;
}

/// Gets access tokens for the signed-in user. Android and Windows each have
/// their own way of doing this; the rest of sync doesn't know the difference.
abstract class GoogleAuth {
  /// Asks the user to pick an account and allow access. Returns an access token.
  Future<String> signIn();

  /// Stops a [signIn] that is waiting for the user.
  void cancelSignIn() {}

  /// A valid access token, without showing anything. Throws an [AuthException]
  /// with [AuthProblem.expired] when the user has to sign in again.
  Future<String> accessToken();

  /// Call when Google rejected [token], so the next one is fresh.
  Future<void> discard(String token);

  /// Remembers which account [accessToken] is for.
  Future<void> remember(GoogleAccount account) async {}

  /// Forgets the sign-in on this device. Other devices stay signed in.
  Future<void> signOut();
}

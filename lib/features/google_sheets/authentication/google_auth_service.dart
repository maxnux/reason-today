import '../../../core/errors/app_exception.dart';

enum AuthErrorKind { cancelled, notConfigured, reconnect, unavailable }

class GoogleAuthException extends AppException {
  const GoogleAuthException(this.kind, super.message);

  final AuthErrorKind kind;
}

/// Access to the user's Google account. Tokens never leave this interface
/// except to be put in a request header, and are never logged or persisted.
abstract interface class GoogleAuthService {
  /// Asks the user for access. Returns the account email when it is known.
  Future<String?> connect();

  /// A current access token, without showing any screen.
  Future<String> accessToken();

  /// Drops a token that Google rejected.
  Future<void> invalidate(String token);

  /// Withdraws access.
  Future<void> disconnect();
}

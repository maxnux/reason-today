import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'google_auth_service.dart';

/// Google OAuth through Google Play services, which hold the credentials; this
/// app stores no token. Google recognises the app by its package name and
/// signing key, so no client ID or secret is built in.
class GoogleSignInAuthService implements GoogleAuthService {
  GoogleSignInAuthService(this._client);

  /// Spreadsheets is the narrowest scope that can open a sheet the user
  /// pasted a link to. The email only shows which account is connected.
  static const scopes = [
    'https://www.googleapis.com/auth/spreadsheets',
    'https://www.googleapis.com/auth/userinfo.email',
  ];

  final http.Client _client;
  final _google = GoogleSignIn.instance;
  Future<void>? _initialising;

  Future<void> _initialise() async {
    try {
      await (_initialising ??= _google.initialize());
    } catch (_) {
      _initialising = null;
      rethrow;
    }
  }

  GoogleSignInAuthorizationClient get _authorization =>
      _google.authorizationClient;

  @override
  Future<String?> connect() => _translate(() async {
    await _initialise();
    final granted = await _authorization.authorizeScopes(scopes);
    return _email(granted.accessToken);
  });

  @override
  Future<String> accessToken() async {
    try {
      await _initialise();
      final granted = await _authorization.authorizationForScopes(scopes);
      if (granted == null) throw _reconnect;
      return granted.accessToken;
    } on GoogleSignInException {
      // Play services reports being offline as an unknown error, so this is
      // worth repeating later.
      throw const GoogleAuthException(
        AuthErrorKind.unavailable,
        'Google could not be reached. Your changes are saved and will sync '
        'later.',
      );
    }
  }

  @override
  Future<void> invalidate(String token) =>
      _authorization.clearAuthorizationToken(accessToken: token);

  @override
  Future<void> disconnect() => _translate(() async {
    await _initialise();
    await _google.disconnect();
    await _google.signOut();
  });

  /// Best effort: the sync works the same without knowing the address.
  Future<String?> _email(String token) async {
    try {
      final response = await _client
          .get(
            Uri.https('openidconnect.googleapis.com', '/v1/userinfo'),
            headers: {'authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return (jsonDecode(response.body) as Map)['email'] as String?;
    } catch (_) {
      return null;
    }
  }

  static const _reconnect = GoogleAuthException(
    AuthErrorKind.reconnect,
    'Google access has ended. Connect your account again.',
  );

  Future<T> _translate<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on GoogleSignInException catch (error) {
      throw switch (error.code) {
        GoogleSignInExceptionCode.canceled => const GoogleAuthException(
          AuthErrorKind.cancelled,
          'Google did not give access.\n\n'
          'If you closed the Google window yourself, just try again. '
          'Otherwise the one-time Google setup for this app is missing or not '
          'complete. The setup guide (GOOGLE_SETUP) explains it.',
        ),
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError ||
        GoogleSignInExceptionCode.unknownError => const GoogleAuthException(
          AuthErrorKind.notConfigured,
          'Google refused the connection. Usually the one-time Google setup '
          'for this app is missing or not complete. The setup guide '
          '(GOOGLE_SETUP) explains it. Also check your internet connection.',
        ),
        _ => const GoogleAuthException(
          AuthErrorKind.unavailable,
          'Google sign-in is not available right now. Check your internet '
          'connection and try again.',
        ),
      };
    }
  }
}

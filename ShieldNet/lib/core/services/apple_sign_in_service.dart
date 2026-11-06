import 'package:flutter/foundation.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'auth_service.dart';

class AppleSignInResult {
  final bool success;
  final UserModel? user;
  final String? errorMessage;

  AppleSignInResult({
    required this.success,
    this.user,
    this.errorMessage,
  });
}

class AppleSignInService {
  final AuthService _authService;

  AppleSignInService({AuthService? authService})
      : _authService = authService ?? AuthService();

  /// Vérifie si Sign in with Apple est supporté nativement sur la plateforme courante
  static Future<bool> isAvailable() async {
    try {
      return await SignInWithApple.isAvailable();
    } catch (_) {
      return false;
    }
  }

  /// Déclenche le flux officiel Sign in with Apple et envoie le jeton au backend pour validation RS256 JWKS
  Future<AppleSignInResult> signInWithApple() async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );

      final identityToken = credential.identityToken;
      if (identityToken == null || identityToken.isEmpty) {
        return AppleSignInResult(
          success: false,
          errorMessage: 'Jeton d\'authentification Apple manquant ou non délivré.',
        );
      }

      // Reconstitution du nom complet si disponible (premier sign-in)
      String? fullName;
      if (credential.givenName != null || credential.familyName != null) {
        fullName = [credential.givenName, credential.familyName]
            .where((part) => part != null && part.isNotEmpty)
            .join(' ')
            .trim();
      }

      final UserModel user = await _authService.appleLogin(
        identityToken: identityToken,
        email: credential.email,
        name: fullName,
      );

      return AppleSignInResult(
        success: true,
        user: user,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        return AppleSignInResult(
          success: false,
          errorMessage: 'Connexion Apple annulée.',
        );
      }
      return AppleSignInResult(
        success: false,
        errorMessage: 'Échec de l\'authentification Apple: ${e.message}',
      );
    } catch (e) {
      debugPrint('AppleSignIn Error: $e');
      final errorStr = e.toString().replaceFirst('Exception: ', '').trim();
      return AppleSignInResult(
        success: false,
        errorMessage: errorStr.isNotEmpty ? errorStr : 'Connexion Apple indisponible.',
      );
    }
  }
}

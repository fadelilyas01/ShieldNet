import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service d'authentification biométrique durci (Zero-Crash & Haute Tolérance Face ID / Empreinte)
class BiometricService {
  final LocalAuthentication _auth = LocalAuthentication();
  static const String _prefsKey = 'shieldnet_biometric_enabled';

  /// Vérifie si l'appareil supporte la biométrie matérielle et qu'au moins un élément est configuré
  Future<bool> isBiometricsAvailable() async {
    try {
      final bool canCheckBiometrics = await _auth.canCheckBiometrics;
      final bool isDeviceSupported = await _auth.isDeviceSupported();
      return canCheckBiometrics && isDeviceSupported;
    } on PlatformException catch (e) {
      debugPrint('[Security] BiometricAvailability Error: ${e.message}');
      return false;
    } catch (e) {
      debugPrint('[Security] BiometricAvailability Unexpected: $e');
      return false;
    }
  }

  /// Récupère la liste exhaustive des types biométriques configurés (Face, Fingerprint, Iris, etc.)
  Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      return await _auth.getAvailableBiometrics();
    } on PlatformException catch (e) {
      debugPrint('[Security] GetAvailableBiometrics Error: ${e.message}');
      return <BiometricType>[];
    } catch (e) {
      debugPrint('[Security] GetAvailableBiometrics Unexpected: $e');
      return <BiometricType>[];
    }
  }

  /// Détecte spécifiquement la disponibilité de la reconnaissance faciale (Face ID / Face Unlock)
  Future<bool> hasFaceBiometrics() async {
    final biometrics = await getAvailableBiometrics();
    return biometrics.contains(BiometricType.face);
  }

  /// Détecte spécifiquement la disponibilité du capteur d'empreintes digitales
  Future<bool> hasFingerprintBiometrics() async {
    final biometrics = await getAvailableBiometrics();
    return biometrics.contains(BiometricType.fingerprint);
  }

  /// Détermine le type de biométrie principal à privilégier pour l'expérience utilisateur.
  /// Sur terminaux Android (Samsung S24, Pixel, etc.), l'empreinte digitale est le standard matériel
  /// certifié Class 3 (Strong Biometric) et doit primer sur la reconnaissance faciale 2D (Class 2 Weak).
  Future<BiometricType?> getPrimaryBiometricType() async {
    final biometrics = await getAvailableBiometrics();
    if (biometrics.contains(BiometricType.fingerprint)) return BiometricType.fingerprint;
    if (biometrics.contains(BiometricType.face)) return BiometricType.face;
    if (biometrics.contains(BiometricType.iris)) return BiometricType.iris;
    return null;
  }

  /// Vérifie si l'utilisateur a activé la protection biométrique dans les préférences
  Future<bool> isBiometricEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefsKey) ?? false;
    } catch (e) {
      debugPrint('[Security] Erreur lecture préférences biométrie: $e');
      return false;
    }
  }

  /// Active ou désactive la protection biométrique
  Future<bool> setBiometricEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setBool(_prefsKey, enabled);
    } catch (e) {
      debugPrint('[Security] Erreur écriture préférences biométrie: $e');
      return false;
    }
  }

  static bool _isAuthenticating = false;

  /// Indique si une authentification biométrique est activement en cours pour prévenir les doubles appels
  static bool get isAuthenticating => _isAuthenticating;

  /// Déclenche la vérification biométrique avec support complet de Face Unlock (Class 2 & Class 3) et Fingerprint
  Future<bool> authenticate({
    String reason = 'Confirmez votre identité pour déverrouiller ShieldNet',
    bool biometricOnly = false, // false obligatoire pour accepter Face Unlock Android Class 2 (Weak)
    bool isEn = false,
  }) async {
    if (_isAuthenticating) return false;
    _isAuthenticating = true;

    try {
      final bool isAvailable = await isBiometricsAvailable();
      if (!isAvailable) {
        if (kIsWeb) return true;
        debugPrint('[Security] Biométrie indisponible ou aucun gabarit enregistré');
        return false;
      }

      // Configuration des messages natifs de dialogue biométrique Android & iOS
      final authMessages = <AuthMessages>[
        AndroidAuthMessages(
          signInTitle: isEn ? 'ShieldNet Identity Verification' : 'Authentification ShieldNet',
          biometricHint: isEn
              ? 'Look at the screen or place your finger'
              : 'Regardez l\'écran ou posez votre doigt sur le capteur',
          cancelButton: isEn ? 'Cancel' : 'Annuler',
          biometricNotRecognized: isEn
              ? 'Face or fingerprint not recognized. Please retry.'
              : 'Visage ou empreinte non reconnu. Veuillez réessayer.',
          biometricSuccess: isEn ? 'Identity verified' : 'Identité vérifiée avec succès',
          goToSettingsButton: isEn ? 'Settings' : 'Paramètres',
          goToSettingsDescription: isEn
              ? 'Please configure face unlock or fingerprint in your device settings.'
              : 'Veuillez configurer la reconnaissance faciale ou votre empreinte dans les paramètres.',
        ),
        IOSAuthMessages(
          localizedFallbackTitle: isEn ? 'Use Password' : 'Utiliser le mot de passe',
          cancelButton: isEn ? 'Cancel' : 'Annuler',
        ),
      ];

      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: reason,
        authMessages: authMessages,
        options: AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: biometricOnly,
          useErrorDialogs: false, // Évite les alertes natives intrusives pour laisser place à notre UI stylisée
        ),
      );

      return didAuthenticate;
    } on PlatformException catch (e) {
      debugPrint('[Security] Exception plateforme biométrique: code=${e.code}, message=${e.message}');
      // Codes d'annulation utilisateur : retour propre sans lever d'exception
      if (e.code == 'UserCancel' || e.code == 'Canceled' || e.code == 'user_cancelled') {
        return false;
      }
      return false;
    } catch (e) {
      debugPrint('[Security] Erreur inattendue biométrie: $e');
      return false;
    } finally {
      _isAuthenticating = false;
    }
  }
}

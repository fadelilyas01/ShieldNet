import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Statut granulaire d'une tentative d'authentification biométrique (Norme NIST / OWASP MASVS)
enum BiometricAuthStatus {
  /// Identité confirmée avec succès par l'enclave matérielle (Keystore / Secure Enclave)
  authenticated,

  /// L'utilisateur a volontairement fermé ou annulé le dialogue (aucune erreur ne doit être affichée)
  userCanceled,

  /// Verrouillage temporaire de 30s suite à 5 essais infructueux (bascule vers mot de passe)
  lockedOut,

  /// Verrouillage strict du capteur exigeant le code PIN/mot de passe système
  permanentlyLockedOut,

  /// Capteur matériel indisponible ou aucun gabarit biométrique enrôlé
  notAvailable,

  /// Échec de reconnaissance ou erreur technique
  failed,
}

/// Capacités matérielles biométriques consolidées en une seule passe IPC
class BiometricCapabilities {
  final bool isAvailable;
  final bool hasFace;
  final bool hasFingerprint;
  final bool hasIris;
  final BiometricType? primaryType;

  const BiometricCapabilities({
    required this.isAvailable,
    required this.hasFace,
    required this.hasFingerprint,
    required this.hasIris,
    this.primaryType,
  });

  /// Indique si le terminal supporte simultanément l'empreinte et la reconnaissance faciale (ex: Samsung Galaxy S24)
  bool get supportsDualBiometrics => hasFace && hasFingerprint;

  static const BiometricCapabilities none = BiometricCapabilities(
    isAvailable: false,
    hasFace: false,
    hasFingerprint: false,
    hasIris: false,
    primaryType: null,
  );
}

/// Service d'authentification biométrique durci de niveau industriel (OWASP MASVS-AUTH-2 / NIST SP 800-63B)
///
/// Sur Android : Exige strictement un capteur matériel Class 3 (`BIOMETRIC_STRONG` certifié Keystore,
/// ex: capteur d'empreinte ultrasonique Samsung S24) et bannit la reconnaissance faciale 2D Class 2
/// (`BIOMETRIC_WEAK`, `oemStrength: 255`) ainsi que tout contournement par `DEVICE_CREDENTIAL`.
/// Sur iOS : Utilise Face ID (TrueDepth 3D infrarouge Class 3) ou Touch ID via la Secure Enclave (`biometricOnly: true`).
class BiometricService {
  final LocalAuthentication _auth = LocalAuthentication();
  static const MethodChannel _securityChannel = MethodChannel('com.shieldnet.security');
  static const String _prefsKey = 'shieldnet_biometric_enabled';

  static BiometricCapabilities? _cachedCapabilities;
  static DateTime? _cacheTimestamp;
  static const Duration _cacheTtl = Duration(seconds: 15);

  /// Récupère en une seule transaction IPC toutes les capacités biométriques Class 3 du terminal.
  /// Élimine les appels redondants simultanés à `BiometricService/PreAuthInfo` sur Android 14+.
  Future<BiometricCapabilities> getCapabilities({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedCapabilities != null &&
        _cacheTimestamp != null &&
        now.difference(_cacheTimestamp!) < _cacheTtl) {
      return _cachedCapabilities!;
    }

    try {
      // Sur Android, interroger directement BiometricManager.Authenticators.BIOMETRIC_STRONG (Class 3)
      // afin d'exclure les caméras frontales 2D Class 2 (BIOMETRIC_WEAK) non certifiées Keystore.
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          final Map<dynamic, dynamic>? nativeCaps =
              await _securityChannel.invokeMethod<Map<dynamic, dynamic>>('getStrongBiometricCapabilities');
          if (nativeCaps != null) {
            final bool isStrongAvailable = nativeCaps['isStrongAvailable'] as bool? ?? false;
            final bool hasStrongFinger = nativeCaps['hasStrongFingerprint'] as bool? ?? isStrongAvailable;

            final capabilities = BiometricCapabilities(
              isAvailable: isStrongAvailable,
              hasFace: false, // La caméra 2D Android (Class 2 Weak) est bannie pour le déverrouillage de sécurité
              hasFingerprint: hasStrongFinger,
              hasIris: false,
              primaryType: isStrongAvailable ? BiometricType.fingerprint : null,
            );
            _cachedCapabilities = capabilities;
            _cacheTimestamp = now;
            return capabilities;
          }
        } on MissingPluginException {
          // Fallback pour l'environnement de test unitaire Flutter
        } catch (e) {
          debugPrint('[Security] Native StrongBiometricCapabilities fallback: $e');
        }
      }

      final results = await Future.wait<dynamic>([
        _auth.canCheckBiometrics,
        _auth.isDeviceSupported(),
      ]);
      final bool canCheck = results[0] as bool? ?? false;
      final bool isSupported = results[1] as bool? ?? false;

      if (!canCheck || !isSupported) {
        _cachedCapabilities = BiometricCapabilities.none;
        _cacheTimestamp = now;
        return BiometricCapabilities.none;
      }

      final List<BiometricType> types = await _auth.getAvailableBiometrics();
      final bool isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

      // Sur iOS, Face ID (TrueDepth 3D) est un capteur matériel Class 3 certifié Secure Enclave.
      // Sur Android (fallback test), exiger explicitement BiometricType.strong ou BiometricType.fingerprint.
      final bool hasFace = isIOS && types.contains(BiometricType.face);
      final bool hasFinger = types.contains(BiometricType.fingerprint) || types.contains(BiometricType.strong);
      final bool hasIris = types.contains(BiometricType.iris);
      final bool hasAny = hasFace || hasFinger || hasIris;

      BiometricType? primary;
      if (isIOS) {
        if (hasFace) {
          primary = BiometricType.face;
        } else if (hasFinger) {
          primary = BiometricType.fingerprint;
        }
      } else {
        if (hasFinger) {
          primary = BiometricType.fingerprint;
        } else if (hasIris) {
          primary = BiometricType.iris;
        }
      }

      final capabilities = BiometricCapabilities(
        isAvailable: hasAny,
        hasFace: hasFace,
        hasFingerprint: hasFinger,
        hasIris: hasIris,
        primaryType: primary,
      );

      _cachedCapabilities = capabilities;
      _cacheTimestamp = now;
      return capabilities;
    } on PlatformException catch (e) {
      debugPrint('[Security] BiometricCapabilities Error: ${e.message}');
      return BiometricCapabilities.none;
    } catch (e) {
      debugPrint('[Security] BiometricCapabilities Unexpected: $e');
      return BiometricCapabilities.none;
    }
  }

  /// Vérifie si l'appareil supporte la biométrie matérielle et qu'au moins un élément est configuré
  Future<bool> isBiometricsAvailable() async {
    final caps = await getCapabilities();
    return caps.isAvailable;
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
    final caps = await getCapabilities();
    return caps.hasFace;
  }

  /// Détecte spécifiquement la disponibilité du capteur d'empreintes digitales
  Future<bool> hasFingerprintBiometrics() async {
    final caps = await getCapabilities();
    return caps.hasFingerprint;
  }

  /// Détermine le type de biométrie principal à privilégier selon l'OS (Face ID sur iOS, Empreinte sur Android)
  Future<BiometricType?> getPrimaryBiometricType() async {
    final caps = await getCapabilities();
    return caps.primaryType;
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

  /// Attend que le cycle de vie de l'activité Android/iOS soit en état `resumed` stable.
  /// Élimine l'erreur Android `BiometricPromptCompat: Unable to start authentication. Called after onSaveInstanceState()`.
  Future<void> _ensureActivityResumed() async {
    try {
      final binding = WidgetsBinding.instance;
      if (binding.lifecycleState == null || binding.lifecycleState == AppLifecycleState.resumed) {
        // Court délai de stabilisation post-transition pour FragmentActivity sur Samsung One UI
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return;
      }

      // Si l'application est en transition (inactive / hidden), attendre jusqu'à 600ms qu'elle passe à resumed
      for (int i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (binding.lifecycleState == AppLifecycleState.resumed) {
          await Future<void>.delayed(const Duration(milliseconds: 80));
          return;
        }
      }
    } catch (_) {
      // Fallback silencieux en environnement de test unitaire
    }
  }

  /// Authentification biométrique renvoyant un statut granulaire normé (succès, annulation, verrouillage matériel, échec)
  Future<BiometricAuthStatus> authenticateWithStatus({
    String reason = 'Confirmez votre identité pour déverrouiller ShieldNet',
    bool biometricOnly = true,
    bool isEn = false,
  }) async {
    if (_isAuthenticating) return BiometricAuthStatus.userCanceled;
    _isAuthenticating = true;

    try {
      final caps = await getCapabilities();
      if (!caps.isAvailable) {
        if (kIsWeb) return BiometricAuthStatus.authenticated;
        debugPrint('[Security] Biométrie indisponible ou aucun gabarit enregistré');
        return BiometricAuthStatus.notAvailable;
      }

      await _ensureActivityResumed();

      final String hintText;
      if (caps.primaryType == BiometricType.face) {
        hintText = isEn
            ? 'Look directly at the screen to unlock'
            : 'Regardez l\'écran pour déverrouiller';
      } else {
        hintText = isEn
            ? 'Place your finger on the certified sensor'
            : 'Posez votre doigt sur le capteur d\'empreinte certifié';
      }

      // Sur Android, utiliser exclusivement notre canal natif durci BiometricPrompt (BIOMETRIC_STRONG Class 3)
      // qui interdit la caméra 2D Class 2 (BIOMETRIC_WEAK) et interdit tout contournement DEVICE_CREDENTIAL.
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          final String? nativeStatus = await _securityChannel.invokeMethod<String>(
            'authenticateStrongBiometric',
            <String, dynamic>{
              'title': isEn ? 'ShieldNet Biometric Security' : 'Sécurité Biométrique ShieldNet',
              'subtitle': reason,
              'description': hintText,
              'cancelText': isEn ? 'Use Password' : 'Mot de passe',
            },
          );
          if (nativeStatus != null) {
            switch (nativeStatus) {
              case 'authenticated':
                return BiometricAuthStatus.authenticated;
              case 'user_canceled':
                return BiometricAuthStatus.userCanceled;
              case 'locked_out':
                return BiometricAuthStatus.lockedOut;
              case 'permanently_locked_out':
                return BiometricAuthStatus.permanentlyLockedOut;
              case 'not_available':
                return BiometricAuthStatus.notAvailable;
              default:
                return BiometricAuthStatus.failed;
            }
          }
        } on MissingPluginException {
          // Fallback pour l'environnement de test unitaire Flutter
        }
      }

      final authMessages = <AuthMessages>[
        AndroidAuthMessages(
          signInTitle: isEn ? 'ShieldNet Biometric Security' : 'Sécurité Biométrique ShieldNet',
          biometricHint: hintText,
          cancelButton: isEn ? 'Use Password' : 'Mot de passe',
          biometricNotRecognized: isEn
              ? 'Fingerprint not recognized. Please try again.'
              : 'Empreinte non reconnue. Réessayez.',
          biometricSuccess: isEn ? 'Identity verified' : 'Identité confirmée',
          goToSettingsButton: isEn ? 'Settings' : 'Paramètres',
          goToSettingsDescription: isEn
              ? 'Please configure a fingerprint in your device settings.'
              : 'Veuillez configurer votre empreinte dans les paramètres.',
        ),
        IOSAuthMessages(
          localizedFallbackTitle: isEn ? 'Use Password' : 'Utiliser le mot de passe',
          cancelButton: isEn ? 'Cancel' : 'Annuler',
        ),
      ];

      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: reason,
        authMessages: authMessages,
        options: const AuthenticationOptions(
          stickyAuth: true,
          // Toujours exiger le capteur biométrique matériel (interdit le contournement par code/schéma téléphone)
          biometricOnly: true,
          sensitiveTransaction: true,
          useErrorDialogs: false,
        ),
      );

      return didAuthenticate ? BiometricAuthStatus.authenticated : BiometricAuthStatus.userCanceled;
    } on PlatformException catch (e) {
      debugPrint('[Security] Exception plateforme biométrique: code=${e.code}, message=${e.message}');
      final code = e.code.toLowerCase();
      if (code.contains('cancel') || code.contains('user_fallback') || code.contains('negative_button')) {
        return BiometricAuthStatus.userCanceled;
      }
      if (code.contains('permanentlylockedout') || code.contains('biometric_lockout_permanent')) {
        return BiometricAuthStatus.permanentlyLockedOut;
      }
      if (code.contains('lockedout') || code.contains('biometric_lockout')) {
        return BiometricAuthStatus.lockedOut;
      }
      if (code.contains('notavailable') || code.contains('notenrolled') || code.contains('passcodenotset')) {
        return BiometricAuthStatus.notAvailable;
      }
      return BiometricAuthStatus.failed;
    } catch (e) {
      debugPrint('[Security] Erreur inattendue biométrie: $e');
      return BiometricAuthStatus.failed;
    } finally {
      _isAuthenticating = false;
    }
  }

  /// Déclenche la vérification biométrique (booléen compatible avec l'ensemble de l'application)
  Future<bool> authenticate({
    String reason = 'Confirmez votre identité pour déverrouiller ShieldNet',
    bool biometricOnly = true,
    bool isEn = false,
  }) async {
    final status = await authenticateWithStatus(
      reason: reason,
      biometricOnly: biometricOnly,
      isEn: isEn,
    );
    return status == BiometricAuthStatus.authenticated;
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import '../providers/app_providers.dart';
import '../services/auth_service.dart';
import '../services/biometric_service.dart';
import '../services/session_timeout_service.dart';
import '../services/app_haptics.dart';
import '../theme/app_theme.dart';
import 'app_logo.dart';
import 'face_scan_visualizer.dart';
import 'forgot_password_sheet.dart';
import '../utils/safe_state.dart';
import 'shield_button.dart';
import '../services/google_sign_in_service.dart';
import '../services/apple_sign_in_service.dart';
import 'google_sign_in_button.dart';
import 'apple_sign_in_button.dart';
import 'change_password_sheet.dart';

/// Écran de reverrouillage de session après inactivité de plus de 5 minutes
/// Supporte le déverrouillage prioritaire par biométrie stylisée (Face ID / Empreinte),
/// le déverrouillage par mot de passe avec rate-limiting anti-brute force, et la récupération de mot de passe oublié.
class SessionLockScreen extends ConsumerStatefulWidget {
  final UserModel user;
  final VoidCallback onUnlocked;

  const SessionLockScreen({
    super.key,
    required this.user,
    required this.onUnlocked,
  });

  @override
  ConsumerState<SessionLockScreen> createState() => _SessionLockScreenState();
}

class _SessionLockScreenState extends ConsumerState<SessionLockScreen> with SafeState<SessionLockScreen> {
  final BiometricService _biometricService = BiometricService();
  final TextEditingController _passwordController = TextEditingController();

  bool _isBiometricsAvailable = false;
  bool _hasFaceBiometrics = false;
  bool _hasFingerprint = false;
  BiometricType? _primaryBiometricType;
  bool _isAuthenticatingBiometrics = false;
  bool _isLoadingPassword = false;
  bool _isSsoLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;
  bool _hasPromptedBiometrics = false;
  FaceScanStatus _faceScanStatus = FaceScanStatus.idle;

  // Protection anti-brute force sur le mot de passe (max 3 essais avant verrouillage temporisé de 30s)
  static const int _maxPasswordAttempts = 3;
  static const int _lockoutDurationSeconds = 30;
  int _failedPasswordAttempts = 0;
  int _lockoutRemainingSeconds = 0;
  Timer? _lockoutTimer;

  bool get _isPasswordLockedOut => _lockoutRemainingSeconds > 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_hasPromptedBiometrics) {
        _hasPromptedBiometrics = true;
        _checkBiometricsAndPrompt();
      }
    });
  }

  @override
  void dispose() {
    _lockoutTimer?.cancel();
    _passwordController.dispose();
    super.dispose();
  }

  /// Détecte la biométrie matérielle en une seule passe IPC mise en cache et propose l'authentification
  Future<void> _checkBiometricsAndPrompt() async {
    final caps = await _biometricService.getCapabilities();

    if (mounted) {
      setState(() {
        _isBiometricsAvailable = caps.isAvailable;
        _hasFaceBiometrics = caps.hasFace;
        _hasFingerprint = caps.hasFingerprint;
        _primaryBiometricType = caps.primaryType ??
            (caps.hasFingerprint ? BiometricType.fingerprint : (caps.hasFace ? BiometricType.face : null));
      });
    }

    if (caps.isAvailable) {
      _authenticateWithBiometrics();
    }
  }

  /// Authentification biométrique industrielle (Distinction annulation / lockout / succès)
  Future<void> _authenticateWithBiometrics() async {
    if (_isAuthenticatingBiometrics) return;
    final isEn = mounted ? Localizations.localeOf(context).languageCode == 'en' : false;

    setState(() {
      _isAuthenticatingBiometrics = true;
      _faceScanStatus = FaceScanStatus.scanning;
      _errorMessage = null;
    });

    try {
      final isFinger = _primaryBiometricType == BiometricType.fingerprint || (_hasFingerprint && !_hasFaceBiometrics);
      final reason = isFinger
          ? (isEn ? 'Touch the certified fingerprint sensor to unlock ShieldNet' : 'Confirmez votre empreinte pour déverrouiller ShieldNet')
          : (isEn ? 'Confirm your identity with Face ID to unlock ShieldNet' : 'Confirmez votre identité avec Face ID pour déverrouiller ShieldNet');

      final status = await _biometricService.authenticateWithStatus(
        reason: reason,
        biometricOnly: true, // Exige strictement le capteur matériel Class 3 (Empreinte Android / Face ID 3D iOS)
        isEn: isEn,
      );

      if (!mounted) return;

      switch (status) {
        case BiometricAuthStatus.authenticated:
          setState(() => _faceScanStatus = FaceScanStatus.success);
          await Future.delayed(const Duration(milliseconds: 300));
          await SessionTimeoutService.instance.unlockSession();
          if (mounted) {
            widget.onUnlocked();
          }
          break;

        case BiometricAuthStatus.userCanceled:
          // L'utilisateur a choisi "Utiliser le mot de passe" ou fermé la feuille système : aucune erreur rouge
          setState(() {
            _faceScanStatus = FaceScanStatus.idle;
            _errorMessage = null;
          });
          break;

        case BiometricAuthStatus.lockedOut:
        case BiometricAuthStatus.permanentlyLockedOut:
          setState(() {
            _faceScanStatus = FaceScanStatus.failed;
            _errorMessage = isEn
                ? 'Biometric sensor temporarily locked after multiple attempts. Please unlock using your account password below.'
                : 'Capteur biométrique temporairement verrouillé par sécurité. Veuillez saisir votre mot de passe ci-dessous.';
          });
          break;

        case BiometricAuthStatus.notAvailable:
          setState(() {
            _faceScanStatus = FaceScanStatus.idle;
            _errorMessage = isEn
                ? 'Biometric sensor unavailable right now. Please enter your password.'
                : 'Capteur biométrique indisponible pour le moment. Veuillez saisir votre mot de passe.';
          });
          break;

        case BiometricAuthStatus.failed:
          setState(() {
            _faceScanStatus = FaceScanStatus.failed;
            _errorMessage = isEn
                ? (isFinger ? 'Fingerprint not recognized. Please retry or enter your password.' : 'Biometric identity not recognized. Please retry or enter your password.')
                : (isFinger ? 'Empreinte non reconnue. Réessayez ou utilisez votre mot de passe.' : 'Biométrie non reconnue. Réessayez ou utilisez votre mot de passe.');
          });
          break;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _faceScanStatus = FaceScanStatus.failed;
          _errorMessage = isEn
              ? 'Biometric verification interrupted. Please enter your password.'
              : 'Vérification biométrique interrompue. Veuillez saisir votre mot de passe.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isAuthenticatingBiometrics = false);
      }
    }
  }

  Future<void> _unlockWithGoogle() async {
    if (_isSsoLoading) return;
    final isEn = (mounted && context.mounted)
        ? (Localizations.maybeLocaleOf(context)?.languageCode == 'en')
        : false;
    safeSetState(() {
      _isSsoLoading = true;
      _errorMessage = null;
    });
    try {
      final googleService = GoogleSignInService();
      final result = await googleService.signInWithGoogle();
      if (result.success && result.user != null) {
        await SessionTimeoutService.instance.unlockSession();
        AppHaptics.success();
        if (mounted && context.mounted) {
          widget.onUnlocked();
        }
      } else if (result.errorMessage != null && mounted && context.mounted) {
        safeSetState(() => _errorMessage = result.errorMessage);
      }
    } catch (e) {
      if (mounted && context.mounted) {
        safeSetState(() {
          _errorMessage = isEn ? 'Google re-authentication failed.' : 'Échec de la validation Google.';
        });
      }
    } finally {
      if (mounted) safeSetState(() => _isSsoLoading = false);
    }
  }

  Future<void> _unlockWithApple() async {
    if (_isSsoLoading) return;
    final isEn = (mounted && context.mounted)
        ? (Localizations.maybeLocaleOf(context)?.languageCode == 'en')
        : false;
    safeSetState(() {
      _isSsoLoading = true;
      _errorMessage = null;
    });
    try {
      final appleService = AppleSignInService();
      final result = await appleService.signInWithApple();
      if (result.success && result.user != null) {
        await SessionTimeoutService.instance.unlockSession();
        AppHaptics.success();
        if (mounted && context.mounted) {
          widget.onUnlocked();
        }
      } else if (result.errorMessage != null && mounted && context.mounted) {
        safeSetState(() => _errorMessage = result.errorMessage);
      }
    } catch (e) {
      if (mounted && context.mounted) {
        safeSetState(() {
          _errorMessage = isEn ? 'Apple re-authentication failed.' : 'Échec de la validation Apple.';
        });
      }
    } finally {
      if (mounted) safeSetState(() => _isSsoLoading = false);
    }
  }

  void _startPasswordLockout() {
    _lockoutTimer?.cancel();
    safeSetState(() {
      _lockoutRemainingSeconds = _lockoutDurationSeconds;
    });
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_lockoutRemainingSeconds <= 1) {
        timer.cancel();
        safeSetState(() {
          _lockoutRemainingSeconds = 0;
          _failedPasswordAttempts = 0;
          _errorMessage = null;
        });
      } else {
        safeSetState(() {
          _lockoutRemainingSeconds--;
        });
      }
    });
  }

  /// Déverrouillage alternatif par mot de passe avec protection anti-brute force
  Future<void> _unlockWithPassword() async {
    if (_isPasswordLockedOut) return;

    final password = _passwordController.text.trim();
    final isEn = (mounted && context.mounted)
        ? (Localizations.maybeLocaleOf(context)?.languageCode == 'en')
        : false;

    if (password.isEmpty) {
      safeSetState(() {
        _errorMessage = isEn ? 'Please enter your password.' : 'Veuillez saisir votre mot de passe.';
      });
      return;
    }

    final authNotifier = ref.read(authNotifierProvider.notifier);

    safeSetState(() {
      _isLoadingPassword = true;
      _errorMessage = null;
    });

    try {
      await authNotifier.login(widget.user.email, password);
      _lockoutTimer?.cancel();
      _failedPasswordAttempts = 0;
      await SessionTimeoutService.instance.unlockSession();
      AppHaptics.success();

      if (mounted && context.mounted) {
        widget.onUnlocked();
      }
    } catch (e) {
      if (mounted && context.mounted) {
        AppHaptics.error();
        _failedPasswordAttempts++;
        if (_failedPasswordAttempts >= _maxPasswordAttempts) {
          safeSetState(() {
            _isLoadingPassword = false;
            _errorMessage = isEn
                ? 'Too many unsuccessful attempts. Password unlock is paused for $_lockoutDurationSeconds seconds.'
                : 'Trop de tentatives infructueuses. Saisie verrouillée par sécurité pendant $_lockoutDurationSeconds secondes.';
          });
          _startPasswordLockout();
        } else {
          final remaining = _maxPasswordAttempts - _failedPasswordAttempts;
          final rawMsg = e.toString().replaceAll('Exception: ', '');
          safeSetState(() {
            _isLoadingPassword = false;
            _errorMessage = isEn
                ? '$rawMsg ($remaining ${remaining == 1 ? 'attempt' : 'attempts'} left)'
                : '$rawMsg ($remaining ${remaining == 1 ? 'essai restant' : 'essais restants'})';
          });
        }
      }
    }
  }

  /// Ouvre la modale de réinitialisation de mot de passe oublié
  void _openForgotPasswordSheet() {
    ForgotPasswordSheet.show(
      context,
      initialEmail: widget.user.email,
      onPasswordResetSuccess: () {
        widget.onUnlocked();
      },
    );
  }

  /// Déconnexion complète pour changer de compte
  Future<void> _handleLogout() async {
    final authNotifier = ref.read(authNotifierProvider.notifier);
    await SessionTimeoutService.instance.unlockSession();
    await authNotifier.logout();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 24.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Logo avec badge de sécurité
                  Center(
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryColor.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const ShieldNetLogo(size: 64),
                        ),
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppTheme.accentOrange,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).scaffoldBackgroundColor,
                              width: 2.5,
                            ),
                          ),
                          child: const Icon(Icons.lock_rounded, size: 14, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Titre
                  Text(
                    isEn ? 'Session Locked' : 'Session Verrouillée',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.4,
                      color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                    ),
                  ),
                  const SizedBox(height: 6),

                  // Règle de sécurité des 5 minutes
                  Text(
                    isEn
                        ? 'ShieldNet was locked for your security after inactivity.'
                        : "ShieldNet s'est verrouillé par sécurité suite à votre inactivité.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Carte récapitulative du compte
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.borderColor(isDark)),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.15),
                          child: Text(
                            widget.user.name.isNotEmpty
                                ? widget.user.name[0].toUpperCase()
                                : widget.user.email[0].toUpperCase(),
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.primaryColor),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (widget.user.name.isNotEmpty)
                                Text(
                                  widget.user.name,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              Text(
                                widget.user.email,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isDark ? Colors.white70 : Colors.black54,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // 1. SECTION BIOMÉTRIQUE ÉPURÉE (Empreinte Digitale / Face ID Adaptatif)
                  if (_isBiometricsAvailable) ...[
                    FaceScanVisualizer(
                      status: _faceScanStatus,
                      isEn: isEn,
                      size: 136.0,
                      biometricType: _primaryBiometricType ?? (_hasFingerprint ? BiometricType.fingerprint : BiometricType.face),
                      onTriggerScan: _isAuthenticatingBiometrics ? null : _authenticateWithBiometrics,
                    ),
                    const SizedBox(height: 14),

                    // Option secondaire si plusieurs modalités biométriques matérielles sont présentes
                    if (_hasFingerprint && _hasFaceBiometrics) ...[
                      Center(
                        child: ShieldButton.ghost(
                          onPressed: _isAuthenticatingBiometrics ? null : _authenticateWithBiometrics,
                          icon: Icon(
                            _primaryBiometricType == BiometricType.fingerprint
                                ? Icons.face_unlock_rounded
                                : Icons.fingerprint_rounded,
                            size: 18,
                          ),
                          label: _primaryBiometricType == BiometricType.fingerprint
                              ? (isEn ? 'Or use Face Unlock' : 'Ou utiliser la reconnaissance faciale')
                              : (isEn ? 'Or use fingerprint sensor' : 'Ou utiliser le capteur d\'empreinte'),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // Séparateur élégant
                    Row(
                      children: [
                        Expanded(child: Divider(color: AppTheme.borderColor(isDark))),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            widget.user.isSSOUser
                                ? (isEn ? 'OR UNLOCK VIA ACCOUNT' : 'OU DÉVERROUILLER VIA COMPTE')
                                : (isEn ? 'OR WITH PASSWORD' : 'OU AVEC MOT DE PASSE'),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.grey.shade500,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Expanded(child: Divider(color: AppTheme.borderColor(isDark))),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Message d'erreur
                  if (_errorMessage != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: AppTheme.accentRed.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.accentRed.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, color: AppTheme.accentRed, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(color: AppTheme.accentRed, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 2. Option de Déverrouillage SSO (Google / Apple)
                  if (widget.user.isGoogleUser) ...[
                    GoogleSignInButton(
                      onPressed: _isSsoLoading ? null : _unlockWithGoogle,
                      isLoading: _isSsoLoading,
                      text: isEn ? 'Unlock with Google' : 'Déverrouiller avec Google',
                      height: 48,
                    ),
                    const SizedBox(height: 12),
                  ] else if (widget.user.isAppleUser) ...[
                    AppleSignInButton(
                      onPressed: _isSsoLoading ? null : _unlockWithApple,
                      isLoading: _isSsoLoading,
                      text: isEn ? 'Unlock with Apple' : 'Déverrouiller avec Apple',
                      height: 48,
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 3. Déverrouillage alternatif par Mot de passe ou proposition de configuration
                  if (widget.user.isPasswordSet) ...[
                    TextField(
                      controller: _passwordController,
                      obscureText: _obscurePassword,
                      enabled: !_isPasswordLockedOut && !_isLoadingPassword,
                      decoration: InputDecoration(
                        labelText: isEn ? 'Account Password' : 'Mot de passe du compte',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            size: 20,
                          ),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                      onSubmitted: (_) => _unlockWithPassword(),
                    ),
                    const SizedBox(height: 12),

                    ShieldButton(
                      onPressed: (_isLoadingPassword || _isPasswordLockedOut) ? null : _unlockWithPassword,
                      isLoading: _isLoadingPassword,
                      loadingLabel: isEn ? 'Unlocking session...' : 'Déverrouillage...',
                      icon: Icon(_isPasswordLockedOut ? Icons.timer_outlined : Icons.lock_open_rounded, size: 18),
                      label: _isPasswordLockedOut
                          ? (isEn
                              ? 'Locked — Retry in ${_lockoutRemainingSeconds}s'
                              : 'Verrouillé — Réessayez dans ${_lockoutRemainingSeconds}s')
                          : (isEn ? 'Unlock with Password' : 'Déverrouiller avec le mot de passe'),
                      fullWidth: true,
                      size: ShieldButtonSize.medium,
                      variant: _isBiometricsAvailable ? ShieldButtonVariant.secondary : ShieldButtonVariant.primary,
                    ),
                    const SizedBox(height: 10),

                    // Option Mot de passe oublié ?
                    Center(
                      child: ShieldButton.ghost(
                        onPressed: _openForgotPasswordSheet,
                        icon: const Icon(Icons.help_outline_rounded, size: 16),
                        label: isEn ? 'Forgot password?' : 'Mot de passe oublié ?',
                      ),
                    ),
                    const SizedBox(height: 10),
                  ] else ...[
                    // Compte SSO sans mot de passe maître : proposition de secours
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBg(isDark),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderColor(isDark)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.shield_outlined, size: 16, color: AppTheme.primaryLightColor),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  isEn ? 'SSO Account • Password-Free' : 'Compte SSO sans mot de passe',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12.5,
                                    color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            isEn
                                ? 'You connected via Google/Apple. You can define an autonomous backup password anytime.'
                                : 'Vous êtes connecté via un compte tiers. Vous pouvez configurer un mot de passe autonome de secours à tout moment.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ShieldButton.secondary(
                            onPressed: () {
                              ChangePasswordSheet.show(context, isInitialSet: true);
                            },
                            icon: const Icon(Icons.key_rounded, size: 15),
                            label: isEn ? 'Set Backup Password' : 'Définir un mot de passe de secours',
                            size: ShieldButtonSize.compact,
                            fullWidth: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // 4. Déconnexion / Changer de compte
                  Center(
                    child: ShieldButton.ghost(
                      onPressed: _handleLogout,
                      label: isEn ? 'Sign in with another account' : 'Se déconnecter / Changer de compte',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

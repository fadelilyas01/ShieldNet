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

/// Écran de reverrouillage de session après inactivité de plus de 5 minutes
/// Supporte le déverrouillage prioritaire par biométrie stylisée (Face ID / Empreinte),
/// le déverrouillage par mot de passe en cas d'échec, et la récupération de mot de passe oublié.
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
  bool _obscurePassword = true;
  String? _errorMessage;
  bool _hasPromptedBiometrics = false;
  FaceScanStatus _faceScanStatus = FaceScanStatus.idle;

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
    _passwordController.dispose();
    super.dispose();
  }

  /// Détecte la biométrie matérielle et propose automatiquement l'authentification au lancement
  Future<void> _checkBiometricsAndPrompt() async {
    final available = await _biometricService.isBiometricsAvailable();
    final hasFace = await _biometricService.hasFaceBiometrics();
    final hasFinger = await _biometricService.hasFingerprintBiometrics();
    final primaryType = await _biometricService.getPrimaryBiometricType();

    if (mounted) {
      setState(() {
        _isBiometricsAvailable = available;
        _hasFaceBiometrics = hasFace;
        _hasFingerprint = hasFinger;
        _primaryBiometricType = primaryType ?? (hasFinger ? BiometricType.fingerprint : (hasFace ? BiometricType.face : null));
      });
    }

    if (available) {
      _authenticateWithBiometrics();
    }
  }

  /// Authentification biométrique stylisée (Face ID & Empreinte compatibles Class 2/3)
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
          ? (isEn ? 'Touch the fingerprint sensor to unlock ShieldNet' : 'Confirmez votre empreinte pour déverrouiller ShieldNet')
          : (isEn ? 'Confirm your identity with Face ID or biometric unlock' : 'Confirmez votre identité par biométrie pour déverrouiller ShieldNet');

      final success = await _biometricService.authenticate(
        reason: reason,
        biometricOnly: false, // Essentiel : autorise la reconnaissance faciale Android Class 2 (Weak)
        isEn: isEn,
      );

      if (success) {
        if (mounted) {
          setState(() => _faceScanStatus = FaceScanStatus.success);
        }
        await Future.delayed(const Duration(milliseconds: 350));
        await SessionTimeoutService.instance.unlockSession();
        if (mounted) {
          widget.onUnlocked();
        }
      } else {
        if (mounted) {
          setState(() {
            _faceScanStatus = FaceScanStatus.failed;
            _errorMessage = isEn
                ? (isFinger ? 'Fingerprint not recognized. Please retry or enter your password.' : 'Biometric identity not recognized. Please retry or enter your password.')
                : (isFinger ? 'Empreinte non reconnue. Réessayez ou utilisez votre mot de passe.' : 'Biométrie non reconnue. Réessayez ou utilisez votre mot de passe.');
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _faceScanStatus = FaceScanStatus.failed;
          _errorMessage = isEn
              ? 'Biometric verification error. Please enter your password.'
              : 'Erreur biométrique. Veuillez saisir votre mot de passe.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isAuthenticatingBiometrics = false);
      }
    }
  }

  /// Déverrouillage alternatif par mot de passe
  Future<void> _unlockWithPassword() async {
    final password = _passwordController.text.trim();
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    if (password.isEmpty) {
      setState(() {
        _errorMessage = isEn ? 'Please enter your password.' : 'Veuillez saisir votre mot de passe.';
      });
      return;
    }

    setState(() {
      _isLoadingPassword = true;
      _errorMessage = null;
    });

    try {
      await ref.read(authNotifierProvider.notifier).login(widget.user.email, password);
      await SessionTimeoutService.instance.unlockSession();
      AppHaptics.success();

      if (mounted) {
        widget.onUnlocked();
      }
    } catch (e) {
      if (mounted) {
        AppHaptics.error();
        setState(() {
          _isLoadingPassword = false;
          _errorMessage = e.toString().replaceAll('Exception: ', '');
        });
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
    await SessionTimeoutService.instance.unlockSession();
    await ref.read(authNotifierProvider.notifier).logout();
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
                            isEn ? 'OR WITH PASSWORD' : 'OU AVEC MOT DE PASSE',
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

                  // 2. Déverrouillage alternatif par Mot de passe
                  TextField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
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
                    onPressed: _isLoadingPassword ? null : _unlockWithPassword,
                    isLoading: _isLoadingPassword,
                    loadingLabel: isEn ? 'Unlocking session...' : 'Déverrouillage...',
                    icon: const Icon(Icons.lock_open_rounded, size: 18),
                    label: isEn ? 'Unlock with Password' : 'Déverrouiller avec le mot de passe',
                    fullWidth: true,
                    size: ShieldButtonSize.medium,
                    variant: _isBiometricsAvailable ? ShieldButtonVariant.secondary : ShieldButtonVariant.primary,
                  ),
                  const SizedBox(height: 10),

                  // 3. Option Mot de passe oublié ?
                  Center(
                    child: ShieldButton.ghost(
                      onPressed: _openForgotPasswordSheet,
                      icon: const Icon(Icons.help_outline_rounded, size: 16),
                      label: isEn ? 'Forgot password?' : 'Mot de passe oublié ?',
                    ),
                  ),
                  const SizedBox(height: 10),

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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/app_providers.dart';
import '../services/biometric_service.dart';
import '../services/google_sign_in_service.dart';
import '../theme/app_theme.dart';
import '../error/user_friendly_error.dart';
import '../utils/safe_state.dart';
import 'app_logo.dart';
import 'google_sign_in_button.dart';
import 'shield_button.dart';
import 'biometric_enrollment_sheet.dart';
import '../../features/settings/presentation/widgets/auth_bottom_sheet.dart';

import '../services/session_timeout_service.dart';
import 'session_lock_screen.dart';

/// Verrou d'Authentification (Auth Gate Pattern) avec support de la Protection Biométrique (Face ID / Empreinte)
/// et du verrouillage automatique de session après 5 minutes d'absence/inactivité.
class AuthGate extends ConsumerStatefulWidget {
  final Widget child;

  const AuthGate({super.key, required this.child});

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> with WidgetsBindingObserver {
  final BiometricService _biometricService = BiometricService();
  final SessionTimeoutService _sessionTimeout = SessionTimeoutService.instance;
  bool _isSessionInitialized = false;
  bool _isBiometricUnlocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sessionTimeout.isLockedNotifier.addListener(_onSessionLockChanged);
    _initSessionAndBiometrics();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionTimeout.isLockedNotifier.removeListener(_onSessionLockChanged);
    super.dispose();
  }

  void _onSessionLockChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _sessionTimeout.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      _sessionTimeout.onAppResumed().then((locked) {
        if (locked && mounted) {
          setState(() {
            _isBiometricUnlocked = false;
          });
        }
      });
    }
  }

  Future<void> _initSessionAndBiometrics() async {
    await _sessionTimeout.initialize();
    final enabled = await _biometricService.isBiometricEnabled();
    if (mounted) {
      setState(() {
        if (_sessionTimeout.isLocked || enabled) {
          _isBiometricUnlocked = false;
        } else {
          _isBiometricUnlocked = true;
        }
        _isSessionInitialized = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authNotifierProvider);

    // 1. Si pas d'utilisateur connecté, afficher l'écran d'accueil d'authentification épuré
    if (user == null) {
      return const AuthLockPage();
    }

    // 2. Attendre l'initialisation du statut de verrouillage pour éviter tout clignotement
    if (!_isSessionInitialized) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    // 3. Si la session est verrouillée (absence > 5 min) ou que la biométrie est requise
    if (_sessionTimeout.isLocked || !_isBiometricUnlocked) {
      return SessionLockScreen(
        user: user,
        onUnlocked: () {
          if (mounted) {
            setState(() {
              _isBiometricUnlocked = true;
            });
          }
        },
      );
    }

    // 4. Accès autorisé
    return widget.child;
  }
}

/// Écran de connexion épuré et moderne (Sans biométrie prématurée, avec accès direct et sans redondance)
class AuthLockPage extends ConsumerStatefulWidget {
  const AuthLockPage({super.key});

  @override
  ConsumerState<AuthLockPage> createState() => _AuthLockPageState();
}

class _AuthLockPageState extends ConsumerState<AuthLockPage> with SafeState<AuthLockPage> {
  bool _isGoogleLoading = false;

  void _openAuthModal(BuildContext context, {bool initialRegister = false}) {
    AuthBottomSheet.show(context, initialRegister: initialRegister);
  }

  Future<void> _handleDirectGoogleSignIn() async {
    safeSetState(() => _isGoogleLoading = true);
    final isEn = mounted ? Localizations.localeOf(context).languageCode == 'en' : false;
    try {
      final googleService = GoogleSignInService();
      final result = await googleService.signInWithGoogle();

      if (result.success && result.user != null) {
        await ref.read(authNotifierProvider.notifier).checkCurrentUser();
        if (mounted) {
          safeShowSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Text(
                    isEn ? 'Google sign-in successful!' : 'Connexion Google réussie !',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              backgroundColor: AppTheme.accentGreen,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );

          // Proposer discrètement l'activation de la biométrie pour la prochaine fois
          BiometricEnrollmentSheet.showIfEligible(context);
        }
      } else if (result.errorMessage != null && mounted) {
        safeShowSnackBar(
          SnackBar(
            content: Text(result.errorMessage!),
            backgroundColor: AppTheme.accentOrange,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final friendly = UserFriendlyError.from(e, isEn: isEn);
        safeShowSnackBar(
          SnackBar(
            content: Text(friendly.toToastString()),
            backgroundColor: AppTheme.accentRed,
          ),
        );
      }
    } finally {
      safeSetState(() => _isGoogleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentLocale = ref.watch(localeProvider);
    final isEn = currentLocale.languageCode == 'en';

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28.0, vertical: 24.0),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      const Spacer(flex: 3),

                      // Logo & Identité visuelle épurée
                      Hero(
                        tag: 'shieldnet_logo_auth',
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryColor.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: const ShieldNetLogo(size: 72),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'ShieldNet',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          letterSpacing: -0.5,
                          color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isEn
                            ? 'AI Telecom Shield & Anti-Spam Protection'
                            : 'Bouclier Télécom IA & Protection Anti-Spam',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w400,
                          color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                        ),
                      ),

                      const Spacer(flex: 4),

                      // 1. Bouton Connexion Google Direct avec protection anti-double tap
                      GoogleSignInButton(
                        onPressed: _isGoogleLoading ? null : _handleDirectGoogleSignIn,
                        isLoading: _isGoogleLoading,
                        text: isEn ? 'Continue with Google' : 'Continuer avec Google',
                        height: 52,
                      ),
                      const SizedBox(height: 12),

                      // 2. Bouton Connexion par Courriel
                      ShieldButton.primary(
                        onPressed: () => _openAuthModal(context, initialRegister: false),
                        icon: const Icon(Icons.mail_outline_rounded, size: 20),
                        label: isEn ? 'Sign in with Email' : 'Se connecter avec un courriel',
                        fullWidth: true,
                        size: ShieldButtonSize.large,
                      ),
                      const SizedBox(height: 12),

                      // 3. Inscription rapide
                      ShieldButton.ghost(
                        onPressed: () => _openAuthModal(context, initialRegister: true),
                        label: isEn ? "Don't have an account? Sign Up" : "Nouveau sur ShieldNet ? Créer un compte",
                      ),

                      const Spacer(flex: 1),

                      // Mention de sécurité et confidentialité discrète
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.lock_outline_rounded, size: 14, color: Colors.grey),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              isEn ? 'Confidential & Secure' : 'Confidentiel et sécurisé',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? Colors.white38 : Colors.black38,
                                letterSpacing: 0.2,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

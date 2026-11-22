import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/services/regional_compliance_service.dart';
import '../../../../core/services/google_sign_in_service.dart';
import '../../../../core/services/apple_sign_in_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/error/user_friendly_error.dart';
import '../../../../core/utils/safe_state.dart';
import '../../../../core/widgets/google_sign_in_button.dart';
import '../../../../core/widgets/apple_sign_in_button.dart';
import '../../../../core/widgets/shield_button.dart';
import '../../../../core/widgets/biometric_enrollment_sheet.dart';
import '../../../../core/widgets/forgot_password_sheet.dart';
import '../pages/admin_console_page.dart';

/// Boîte de dialogue et modale d'authentification unifiée (Utilisateurs & Administrateurs)
class AuthBottomSheet extends ConsumerStatefulWidget {
  final bool initialAdmin;
  final bool initialRegister;

  const AuthBottomSheet({
    super.key,
    this.initialAdmin = false,
    this.initialRegister = false,
  });

  /// Ouvre la modale de connexion unifiée
  static void show(BuildContext context, {bool initialAdmin = false, bool initialRegister = false}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AuthBottomSheet(
        initialAdmin: initialAdmin,
        initialRegister: initialRegister,
      ),
    );
  }

  @override
  ConsumerState<AuthBottomSheet> createState() => _AuthBottomSheetState();
}

class _AuthBottomSheetState extends ConsumerState<AuthBottomSheet> with SafeState<AuthBottomSheet> {
  late bool _isLogin;
  bool _obscurePassword = true;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();

  bool _loading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _isLogin = !widget.initialRegister;
    _emailController.addListener(_onEmailChanged);
  }

  void _onEmailChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _emailController.removeListener(_onEmailChanged);
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();
    final isEn = (mounted && context.mounted)
        ? (Localizations.maybeLocaleOf(context)?.languageCode == 'en')
        : false;

    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.maybeOf(context);
    final authNotifier = ref.read(authNotifierProvider.notifier);
    final currentRegion = ref.read(regionalComplianceProvider);

    if (email.isEmpty || password.isEmpty) {
      safeSetState(() => _errorMessage = isEn
          ? 'Please enter both email and password.'
          : "Veuillez renseigner votre email et votre mot de passe.");
      return;
    }

    safeSetState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      if (_isLogin) {
        await authNotifier.login(email, password);
      } else {
        await authNotifier.register(
          email,
          password,
          name: _nameController.text.trim().isNotEmpty ? _nameController.text.trim() : null,
          country: currentRegion.country,
          provinceOrState: currentRegion.provinceOrState,
        );
      }

      final user = authNotifier.currentUser;
      final isAdmin = user != null && user.canModerate;

      if (mounted && context.mounted) {
        if (nav != null && nav.canPop()) {
          nav.pop();
        }

        messenger?.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isAdmin
                        ? (isEn ? 'Welcome to the administration console!' : 'Bienvenue dans la console d\'administration !')
                        : (_isLogin
                            ? (isEn ? 'Welcome back! Signed in successfully.' : 'Ravi de vous revoir ! Connexion réussie.')
                            : (isEn ? 'Account created! Welcome to ShieldNet.' : 'Compte créé avec succès ! Bienvenue sur ShieldNet.')),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            backgroundColor: AppTheme.accentGreen,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );

        if (isAdmin) {
          if (nav != null && nav.context.mounted) {
            nav.push(
              MaterialPageRoute(builder: (_) => const AdminConsolePage()),
            );
          }
        } else {
          if (nav != null && nav.context.mounted) {
            BiometricEnrollmentSheet.showIfEligible(nav.context);
          }
        }
      }
    } catch (e) {
      if (mounted && context.mounted) {
        final friendly = UserFriendlyError.from(e, isEn: isEn);
        safeSetState(() {
          _loading = false;
          _errorMessage = friendly.toToastString(includeRecovery: false);
        });
      }
    }
  }

  Future<void> _handleGoogleSignIn() async {
    final isEn = (mounted && context.mounted)
        ? (Localizations.maybeLocaleOf(context)?.languageCode == 'en')
        : false;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.maybeOf(context);
    final authNotifier = ref.read(authNotifierProvider.notifier);

    safeSetState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final googleService = GoogleSignInService();
      final result = await googleService.signInWithGoogle();

      if (result.success && result.user != null) {
        await authNotifier.checkCurrentUser();
        final user = authNotifier.currentUser;
        final isAdmin = user != null && user.canModerate;

        if (mounted && context.mounted) {
          if (nav != null && nav.canPop()) {
            nav.pop();
          }

          messenger?.showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isAdmin
                          ? (isEn ? 'Welcome to the administration console!' : 'Bienvenue dans la console d\'administration !')
                          : (isEn
                              ? 'Signed in with Google! You can also define an independent password in Settings.'
                              : 'Connexion Google réussie ! Vous pouvez aussi définir un mot de passe dans les Réglages.'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              backgroundColor: AppTheme.accentGreen,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );

          if (isAdmin) {
            if (nav != null && nav.context.mounted) {
              nav.push(
                MaterialPageRoute(builder: (_) => const AdminConsolePage()),
              );
            }
          } else {
            if (nav != null && nav.context.mounted) {
              BiometricEnrollmentSheet.showIfEligible(nav.context);
            }
          }
        }
      } else {
        if (mounted && context.mounted) {
          safeSetState(() {
            _loading = false;
            _errorMessage = result.errorMessage;
          });
        }
      }
    } catch (e) {
      if (mounted && context.mounted) {
        final friendly = UserFriendlyError.from(e, isEn: isEn);
        safeSetState(() {
          _loading = false;
          _errorMessage = friendly.toToastString(includeRecovery: false);
        });
      }
    }
  }

  Future<void> _handleAppleSignIn() async {
    final isEn = (mounted && context.mounted)
        ? (Localizations.maybeLocaleOf(context)?.languageCode == 'en')
        : false;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.maybeOf(context);
    final authNotifier = ref.read(authNotifierProvider.notifier);

    safeSetState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final appleService = AppleSignInService();
      final result = await appleService.signInWithApple();

      if (result.success && result.user != null) {
        await authNotifier.checkCurrentUser();
        final user = authNotifier.currentUser;
        final isAdmin = user != null && user.canModerate;

        if (mounted && context.mounted) {
          if (nav != null && nav.canPop()) {
            nav.pop();
          }

          messenger?.showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isAdmin
                          ? (isEn ? 'Welcome to the administration console!' : 'Bienvenue dans la console d\'administration !')
                          : (isEn ? 'Signed in with Apple!' : 'Connexion Apple réussie !'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              backgroundColor: AppTheme.accentGreen,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );

          if (isAdmin) {
            if (nav != null && nav.context.mounted) {
              nav.push(
                MaterialPageRoute(builder: (_) => const AdminConsolePage()),
              );
            }
          } else {
            if (nav != null && nav.context.mounted) {
              BiometricEnrollmentSheet.showIfEligible(nav.context);
            }
          }
        }
      } else {
        if (mounted && context.mounted) {
          safeSetState(() {
            _loading = false;
            _errorMessage = result.errorMessage;
          });
        }
      }
    } catch (e) {
      if (mounted && context.mounted) {
        final friendly = UserFriendlyError.from(e, isEn: isEn);
        safeSetState(() {
          _loading = false;
          _errorMessage = friendly.toToastString(includeRecovery: false);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final textPrimary = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final textSecondary = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
    final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final inputBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final borderColor = AppTheme.borderColor(isDark);
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    final emailInput = _emailController.text.trim().toLowerCase();
    final isGoogleEmail = emailInput.endsWith('@gmail.com') || emailInput.endsWith('@googlemail.com');

    InputDecoration buildInputDeco({
      required String label,
      required String hint,
      required IconData icon,
      Color? iconColor,
      Widget? suffix,
    }) {
      return InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          color: textSecondary,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        floatingLabelStyle: const TextStyle(
          color: AppTheme.primaryLightColor,
          fontWeight: FontWeight.w600,
        ),
        hintText: hint,
        hintStyle: TextStyle(color: textMuted, fontSize: 13),
        filled: true,
        fillColor: inputBg,
        prefixIcon: Icon(icon, color: iconColor ?? AppTheme.primaryLightColor, size: 20),
        suffixIcon: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: inputBorder, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: inputBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppTheme.primaryColor, width: 2.0),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Barre de préhension
            Center(
              child: Container(
                width: 44,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // En-tête unique
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isLogin
                            ? (isEn ? 'Welcome Back' : 'Ravi de vous revoir')
                            : (isEn ? 'Create an Account' : 'Créer un compte'),
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: textPrimary,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _isLogin
                            ? (isEn
                                ? 'Sign in to access your protected numbers and settings.'
                                : 'Connectez-vous pour retrouver vos numéros protégés et réglages.')
                            : (isEn
                                ? 'Set up your account in seconds with complete privacy.'
                                : 'Protégez vos appels en toute simplicité et confidentialité.'),
                        style: TextStyle(fontSize: 13, color: textSecondary, height: 1.3),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Sélecteur d'onglets (Segmented Control Haute Fidélité Apple HIG / Linear)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                  width: 1.0,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        if (!_isLogin) {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _isLogin = true;
                            _errorMessage = null;
                          });
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: _isLogin ? AppTheme.primaryColor : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: _isLogin
                              ? [
                                  BoxShadow(
                                    color: AppTheme.primaryColor.withValues(alpha: 0.35),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Center(
                          child: Text(
                            isEn ? 'Sign In' : 'Se connecter',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: _isLogin ? Colors.white : textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        if (_isLogin) {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _isLogin = false;
                            _errorMessage = null;
                          });
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: !_isLogin ? AppTheme.primaryColor : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: !_isLogin
                              ? [
                                  BoxShadow(
                                    color: AppTheme.primaryColor.withValues(alpha: 0.35),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Center(
                          child: Text(
                            isEn ? 'Create Account' : 'Créer un compte',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: !_isLogin ? Colors.white : textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Encadré d'information clair et rassurant
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                  width: 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.verified_user_rounded, color: AppTheme.primaryColor, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isLogin
                              ? (isEn ? 'Your account, your peace of mind' : 'Votre compte, votre sérénité')
                              : (isEn ? 'Why create a ShieldNet account?' : 'Pourquoi créer un compte ?'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppTheme.primaryColor,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildBenefitRow(
                    icon: Icons.sync_rounded,
                    title: isEn ? 'Secure cloud backup' : 'Sauvegarde sécurisée',
                    desc: isEn
                        ? 'Keep your blocked numbers & settings synced across devices.'
                        : 'Retrouvez vos préférences et numéros bloqués sur tous vos appareils.',
                    isDark: isDark,
                    titleColor: textPrimary,
                    descColor: textSecondary,
                  ),
                  const SizedBox(height: 6),
                  _buildBenefitRow(
                    icon: Icons.lock_outline_rounded,
                    title: isEn ? 'Strict privacy' : 'Confidentialité totale',
                    desc: isEn
                        ? 'Your address book and private calls are never shared with anyone.'
                        : 'Vos contacts et vos appels personnels ne sont jamais partagés.',
                    isDark: isDark,
                    titleColor: textPrimary,
                    descColor: textSecondary,
                  ),
                  const SizedBox(height: 6),
                  _buildBenefitRow(
                    icon: Icons.offline_bolt_outlined,
                    title: isEn ? 'Instant protection' : 'Protection instantanée',
                    desc: isEn
                        ? 'No complex setup required. ShieldNet protects your line quietly.'
                        : 'Votre téléphone veille sur vous sans interrompre vos proches.',
                    isDark: isDark,
                    titleColor: textPrimary,
                    descColor: textSecondary,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Boutons d'authentification SSO officiels
            GoogleSignInButton(
              isLoading: _loading,
              onPressed: _loading ? null : _handleGoogleSignIn,
            ),
            const SizedBox(height: 10),
            AppleSignInButton(
              isLoading: _loading,
              onPressed: _loading ? null : _handleAppleSignIn,
            ),
            const SizedBox(height: 18),

            // Séparateur épuré
            Row(
              children: [
                Expanded(child: Divider(color: borderColor)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    isEn ? 'OR WITH EMAIL' : 'OU AVEC EMAIL',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: textMuted,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                Expanded(child: Divider(color: borderColor)),
              ],
            ),
            const SizedBox(height: 18),

            // Message d'erreur
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.accentRed.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.accentRed.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, color: AppTheme.accentRed, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: AppTheme.accentRed, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Champ Nom (si inscription)
            if (!_isLogin) ...[
              TextField(
                controller: _nameController,
                style: TextStyle(color: textPrimary, fontSize: 14),
                decoration: buildInputDeco(
                  label: isEn ? 'Your Name or Nickname' : 'Votre Nom ou Pseudo',
                  hint: isEn ? 'e.g. Alex' : 'ex. Alexandre',
                  icon: Icons.person_outline_rounded,
                  iconColor: AppTheme.accentCyan,
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Champ Email
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              style: TextStyle(color: textPrimary, fontSize: 14),
              decoration: buildInputDeco(
                label: isEn ? 'Email Address' : 'Adresse Email',
                hint: 'alexandre@exemple.com',
                icon: Icons.mail_outline_rounded,
                iconColor: AppTheme.primaryLightColor,
              ),
            ),

            // Aide contextuelle intelligente Google OAuth
            if (_isLogin && isGoogleEmail) ...[
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.35 : 0.2),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, color: AppTheme.primaryLightColor, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isEn
                            ? 'Tip: If you signed up with Google, use "Continue with Google" above to sign in without password.'
                            : 'Astuce : Si vous avez créé ce compte via Google, connectez-vous avec le bouton Google ci-dessus en 1 clic sans mot de passe.',
                        style: TextStyle(
                          fontSize: 11,
                          color: textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),

            // Champ Mot de passe
            TextField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              style: TextStyle(color: textPrimary, fontSize: 14),
              decoration: buildInputDeco(
                label: isEn ? 'Password' : 'Mot de passe',
                hint: '••••••••',
                icon: Icons.lock_outline_rounded,
                iconColor: AppTheme.accentGreen,
                suffix: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    size: 20,
                    color: textMuted,
                  ),
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),

            if (_isLogin) ...[
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    ForgotPasswordSheet.show(
                      context,
                      initialEmail: _emailController.text.trim(),
                      onPasswordResetSuccess: () {
                        if (mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                    );
                  },
                  child: Text(
                    isEn ? 'Forgot password?' : 'Mot de passe oublié ?',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryLightColor,
                    ),
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: 16),
            ],

            const SizedBox(height: 8),

            // Bouton Principal de Soumission avec protection anti-double tap
            ShieldButton.primary(
              onPressed: _loading ? null : _submit,
              isLoading: _loading,
              loadingLabel: _isLogin
                  ? (isEn ? 'Signing in securely...' : 'Connexion sécurisée...')
                  : (isEn ? 'Creating account...' : 'Création du compte...'),
              icon: Icon(_isLogin ? Icons.lock_open_rounded : Icons.person_add_rounded, size: 18),
              label: _isLogin
                  ? (isEn ? 'Sign In' : 'Se connecter')
                  : (isEn ? 'Create Account' : 'Créer un compte'),
              fullWidth: true,
              size: ShieldButtonSize.large,
            ),

            const SizedBox(height: 16),

            // Mention rassurante de confidentialité
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.shield_outlined, size: 14, color: textMuted),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isEn
                        ? 'Strict privacy protection • Zero data sold'
                        : 'Respect de la vie privée • Zéro partage de vos données',
                    style: TextStyle(fontSize: 11, color: textMuted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBenefitRow({
    required IconData icon,
    required String title,
    required String desc,
    required bool isDark,
    required Color titleColor,
    required Color descColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 15, color: AppTheme.primaryLightColor),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: descColor,
              ),
              children: [
                TextSpan(
                  text: '$title : ',
                  style: TextStyle(fontWeight: FontWeight.bold, color: titleColor),
                ),
                TextSpan(text: desc),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

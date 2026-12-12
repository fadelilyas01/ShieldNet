import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../core/services/biometric_service.dart';
import '../../../../core/services/family_pin_service.dart';
import '../../../../core/services/night_shield_service.dart';
import '../../../../core/widgets/change_password_sheet.dart';
import '../../../../core/widgets/section_header.dart';
import '../../../../core/widgets/shield_card.dart';
import '../../../../core/widgets/weekly_impact_card.dart';
import '../widgets/auth_bottom_sheet.dart';
import 'emergency_whitelist_page.dart';
import '../../../sms_inspector/presentation/pages/sms_inspector_page.dart';

/// Page dédiée regroupant l'ensemble des réglages de sécurité et de filtrage
class SecuritySettingsPage extends ConsumerStatefulWidget {
  const SecuritySettingsPage({super.key});

  @override
  ConsumerState<SecuritySettingsPage> createState() => _SecuritySettingsPageState();
}

class _SecuritySettingsPageState extends ConsumerState<SecuritySettingsPage> {
  final BiometricService _biometricService = BiometricService();
  bool _biometricEnabled = false;
  bool _biometricAvailable = false;
  bool _familyPinEnabled = false;

  @override
  void initState() {
    super.initState();
    _initBiometrics();
    _loadFamilyPinStatus();
  }

  Future<void> _loadFamilyPinStatus() async {
    final configured = await FamilyPinService.instance.isPinConfigured();
    if (mounted) setState(() => _familyPinEnabled = configured);
  }

  Future<void> _configureOrClearFamilyPin(bool isEn) async {
    final controller = TextEditingController();
    final isDisabling = _familyPinEnabled;
    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isDisabling
              ? (isEn ? 'Disable Family PIN' : 'Désactiver le PIN Famille')
              : (isEn ? 'Set Family / Senior PIN' : 'Définir un PIN Famille / Aînés'),
        ),
        content: TextField(
          controller: controller,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 8,
          decoration: InputDecoration(
            labelText: isDisabling
                ? (isEn ? 'Enter current PIN' : 'Saisir le PIN actuel')
                : (isEn ? '4 to 8 digits' : '4 à 8 chiffres'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(isEn ? 'Cancel' : 'Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(isEn ? 'Confirm' : 'Confirmer'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (pin == null || pin.isEmpty) return;

    if (isDisabling) {
      final ok = await FamilyPinService.instance.verifyPin(pin);
      if (!ok) {
        final lockSec = await FamilyPinService.instance.remainingLockoutSeconds();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                lockSec > 0
                    ? (isEn ? 'Too many attempts. Locked for ${(lockSec / 60).ceil()} min.' : 'Trop d\'essais. Verrouillé ${(lockSec / 60).ceil()} min.')
                    : (isEn ? 'Incorrect PIN.' : 'Code PIN incorrect.'),
              ),
              backgroundColor: AppTheme.accentRed,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      await FamilyPinService.instance.clearPin();
      if (mounted) {
        setState(() => _familyPinEnabled = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEn ? 'Family PIN disabled.' : 'Code PIN Famille désactivé.'),
            backgroundColor: AppTheme.accentGreen,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      try {
        await FamilyPinService.instance.setPin(pin);
        if (mounted) {
          setState(() => _familyPinEnabled = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isEn ? 'Family PIN enabled securely.' : 'Code PIN Famille activé en toute sécurité.'),
              backgroundColor: AppTheme.accentGreen,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } on ArgumentError {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isEn ? 'PIN must be 4 to 8 digits.' : 'Le code PIN doit contenir entre 4 et 8 chiffres.'),
              backgroundColor: AppTheme.accentOrange,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _initBiometrics() async {
    final available = await _biometricService.isBiometricsAvailable();
    final enabled = await _biometricService.isBiometricEnabled();
    if (mounted) {
      setState(() {
        _biometricAvailable = available;
        _biometricEnabled = enabled;
      });
    }
  }

  Future<void> _toggleBiometric(bool val) async {
    final isEn = mounted ? Localizations.localeOf(context).languageCode == 'en' : false;
    if (val) {
      final available = await _biometricService.isBiometricsAvailable();
      if (!available) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isEn
                    ? 'No biometric hardware or enrolled fingerprint found. Please configure a fingerprint in your phone Settings first.'
                    : 'Aucune biométrie enregistrée sur l\'appareil. Veuillez d\'abord configurer une empreinte dans les Paramètres de votre téléphone.',
              ),
              backgroundColor: AppTheme.accentOrange,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }
      final status = await _biometricService.authenticateWithStatus(
        reason: isEn
            ? 'Authenticate to enable biometric protection'
            : 'Authentifiez-vous pour activer la protection biométrique',
        biometricOnly: true,
        isEn: isEn,
      );
      if (status == BiometricAuthStatus.authenticated) {
        await _biometricService.setBiometricEnabled(true);
        if (mounted) setState(() => _biometricEnabled = true);
      } else if (status != BiometricAuthStatus.userCanceled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isEn
                    ? 'Biometric verification failed. Please try again.'
                    : 'Échec de la vérification biométrique. Veuillez réessayer.',
              ),
              backgroundColor: AppTheme.accentRed,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } else {
      // Exiger l'authentification biométrique AVANT de permettre la désactivation
      final status = await _biometricService.authenticateWithStatus(
        reason: isEn
            ? 'Confirm your identity to disable biometric protection'
            : 'Confirmez votre identité pour désactiver la protection biométrique',
        biometricOnly: true,
        isEn: isEn,
      );
      if (status == BiometricAuthStatus.authenticated) {
        await _biometricService.setBiometricEnabled(false);
        if (mounted) setState(() => _biometricEnabled = false);
      } else if (status != BiometricAuthStatus.userCanceled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isEn
                    ? 'Deactivation cancelled: identity not verified.'
                    : 'Désactivation annulée : identité non confirmée.',
              ),
              backgroundColor: AppTheme.accentRed,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  Future<void> _toggleAutoBlock(bool val) async {
    if (val) {
      final status = await Permission.phone.request();
      if (status.isGranted) {
        await ref.read(appSettingsProvider.notifier).setAutoBlock(true);
      } else {
        if (mounted) {
          final isEn = ref.read(localeProvider).languageCode == 'en';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isEn
                  ? 'Phone permission required to block calls automatically.'
                  : 'Permission téléphone requise pour le filtrage automatique.'),
              backgroundColor: AppTheme.accentOrange,
            ),
          );
        }
      }
    } else {
      await ref.read(appSettingsProvider.notifier).setAutoBlock(false);
    }
  }

  Future<void> _toggleSms(bool val) async {
    await ref.read(appSettingsProvider.notifier).setSmsAnalysis(val);
  }

  Future<void> _toggleContactsOnly(bool val) async {
    if (val) {
      final status = await Permission.contacts.request();
      if (status.isGranted) {
        await ref.read(contactsOnlyProvider.notifier).toggle(true);
        if (mounted) {
          final isEn = ref.read(localeProvider).languageCode == 'en';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isEn
                  ? 'Strict Shield mode active: only contacts will ring.'
                  : 'Mode Bouclier Strict activé : seuls vos contacts feront sonner le téléphone.'),
              backgroundColor: AppTheme.accentGreen,
            ),
          );
        }
      } else {
        if (mounted) {
          final isEn = ref.read(localeProvider).languageCode == 'en';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(isEn
                  ? 'Contacts permission required for this mode.'
                  : 'Permission d\'accès aux contacts requise pour ce mode.'),
              backgroundColor: AppTheme.accentOrange,
            ),
          );
        }
      }
    } else {
      await ref.read(contactsOnlyProvider.notifier).toggle(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(authNotifierProvider);
    final currentLocale = ref.watch(localeProvider);
    final isEn = currentLocale.languageCode == 'en';
    final nightShield = ref.watch(nightShieldProvider);
    final contactsOnly = ref.watch(contactsOnlyProvider);
    final settings = ref.watch(appSettingsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = isDark ? AppTheme.borderColor(isDark) : const Color(0xFFCBD5E1);
    final textSecondary = AppTheme.textSecondary(isDark);
    final textPrimary = AppTheme.textPrimary(isDark);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEn ? 'Security & Protection' : 'Sécurité & Protection',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(left: 16, right: 16, top: 12, bottom: 40),
        children: [
          // Section 1 : Filtrage des appels et messages
          _buildSectionHeader(isEn ? 'CALL & SMS FILTERING' : 'FILTRAGE DES APPELS & MESSAGES', textSecondary),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              SwitchListTile(
                value: settings.autoBlock,
                onChanged: _toggleAutoBlock,
                title: Text(
                  l10n?.settingCallFiltering ?? (isEn ? 'Call Filtering' : 'Filtrage d\'appels'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  isEn ? 'Blocks known nuisance and scam callers' : 'Bloque les numéros malveillants identifiés',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.shield_rounded, color: AppTheme.accentGreen, size: 20),
                ),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              SwitchListTile(
                value: settings.smsAnalysis,
                onChanged: _toggleSms,
                title: Text(
                  isEn ? 'Smart SMS & Link Filtering' : 'Filtrage Intelligent des SMS & Liens',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  isEn
                      ? 'Inspects phishing text messages, malicious links and scam URLs'
                      : 'Analyse et neutralise les SMS frauduleux, faux colis et liens piégés',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentCyan.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.mark_email_read_rounded, color: AppTheme.accentCyan, size: 20),
                ),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              SwitchListTile(
                value: contactsOnly,
                onChanged: _toggleContactsOnly,
                title: Text(
                  l10n?.settingContactsOnly ?? (isEn ? 'Contacts Only Mode' : 'Mode Contacts Uniquement'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  l10n?.settingContactsOnlyDesc ?? (isEn ? 'Only your saved contacts will ring' : 'Ne laisser sonner que vos contacts enregistrés'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.contact_phone_rounded, color: AppTheme.accentOrange, size: 20),
                ),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              SwitchListTile(
                value: nightShield.isEnabled,
                onChanged: (val) {
                  ref.read(nightShieldProvider.notifier).setEnabled(val);
                },
                title: Text(
                  l10n?.settingNightShield ?? (isEn ? 'Night Shield Mode' : 'Mode Bouclier Nocturne'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  isEn
                      ? 'Silent filtering from ${nightShield.startHour.toString().padLeft(2, '0')}:${nightShield.startMinute.toString().padLeft(2, '0')} to ${nightShield.endHour.toString().padLeft(2, '0')}:${nightShield.endMinute.toString().padLeft(2, '0')}'
                      : 'Filtrage silencieux de ${nightShield.startHour.toString().padLeft(2, '0')}h${nightShield.startMinute.toString().padLeft(2, '0')} à ${nightShield.endHour.toString().padLeft(2, '0')}h${nightShield.endMinute.toString().padLeft(2, '0')}',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.indigoAccent.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.bedtime_rounded, color: Colors.indigoAccent, size: 20),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Section 2 : Accès et verrouillage
          _buildSectionHeader(isEn ? 'ACCESS & LOCK' : 'ACCÈS & VERROUILLAGE', textSecondary),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              SwitchListTile(
                value: _biometricEnabled,
                onChanged: _biometricAvailable ? _toggleBiometric : null,
                title: Text(
                  isEn ? 'Fingerprint / Face Unlock' : 'Déverrouillage par empreinte',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  _biometricAvailable
                      ? (isEn ? 'Protect access to your ShieldNet app' : 'Protéger l\'ouverture de l\'application avec votre doigt')
                      : (isEn ? 'Fingerprint not set up on this phone' : 'Aucune empreinte configurée sur ce téléphone'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.fingerprint_rounded, color: AppTheme.accentOrange, size: 20),
                ),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              if (user != null && user.isSSOUser && !user.isPasswordSet) ...[
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.password_rounded, color: AppTheme.accentGreen, size: 20),
                  ),
                  title: Row(
                    children: [
                      Text(
                        isEn ? 'Set Independent Password' : 'Créer un mot de passe autonome',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isEn ? 'OPTIONAL' : 'OPTIONNEL',
                          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppTheme.primaryLightColor),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Linked to ${user.authProvider.toUpperCase()}. Set a password to also log in directly via email.'
                        : 'Lié à ${user.authProvider.toUpperCase()}. Définissez un mot de passe pour vous connecter aussi sans Google.',
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () => ChangePasswordSheet.show(context, isInitialSet: true),
                ),
              ] else ...[
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.lock_reset_rounded, color: AppTheme.primaryLightColor, size: 20),
                  ),
                  title: Text(
                    isEn ? 'Change Password' : 'Modifier mon mot de passe',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                  ),
                  subtitle: Text(
                    user != null
                        ? (isEn
                            ? 'Update your password securely'
                            : 'Mettez à jour votre mot de passe en toute sécurité')
                        : (isEn
                            ? 'Sign in to update your password'
                            : 'Connectez-vous pour modifier votre mot de passe'),
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () {
                    if (user != null) {
                      ChangePasswordSheet.show(context, isInitialSet: false);
                    } else {
                      AuthBottomSheet.show(context);
                    }
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),

          // Section 4 : Outils et contacts protégés
          _buildSectionHeader(isEn ? 'TOOLS & PROTECTED CONTACTS' : 'OUTILS & CONTACTS PROTÉGÉS', textSecondary),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.health_and_safety_rounded, color: AppTheme.accentGreen, size: 20),
                ),
                title: Text(
                  l10n?.settingEmergencyWhitelist ?? (isEn ? 'Emergency & Priority Contacts' : 'Numéros d\'Urgence & Contacts Protégés'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  l10n?.settingEmergencyWhitelistDesc ??
                      (isEn
                          ? '911, 811 and your priority contacts are never blocked'
                          : '911, 811 et vos proches prioritaires ne sont jamais bloqués'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const EmergencyWhitelistPage()),
                  );
                },
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.pin_rounded, color: AppTheme.primaryLightColor, size: 20),
                ),
                title: Text(
                  isEn ? 'Family / Senior Protection PIN' : 'Code PIN Famille & Aînés',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  _familyPinEnabled
                      ? (isEn ? 'Active • Prevents accidental disabling' : 'Actif • Empêche toute désactivation accidentelle')
                      : (isEn ? 'Lock security settings with a 4–8 digit PIN' : 'Verrouiller la protection par un code PIN 4–8 chiffres'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                trailing: Icon(
                  _familyPinEnabled ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 18,
                  color: _familyPinEnabled ? AppTheme.accentGreen : Colors.grey,
                ),
                onTap: () => _configureOrClearFamilyPin(isEn),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentCyan.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.mark_email_read_rounded, color: AppTheme.accentCyan, size: 20),
                ),
                title: Text(
                  l10n?.settingSmsInspector ?? (isEn ? 'SMS & Link Inspector' : 'Vérificateur de SMS & Liens'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  l10n?.settingSmsInspectorDesc ?? (isEn ? 'Analyze suspicious messages or parcel delivery links' : 'Tester un message suspect ou un avis de colis douteux'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SmsInspectorPage()),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          const WeeklyImpactCard(callsBlocked: 0, smsBlocked: 0),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color textColor) {
    return SectionHeader(
      title: title,
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
    );
  }

  Widget _buildCard({
    required Color cardBg,
    required Color borderColor,
    required List<Widget> children,
  }) {
    return ShieldCard(
      customBg: cardBg,
      customBorderColor: borderColor,
      children: children,
    );
  }
}

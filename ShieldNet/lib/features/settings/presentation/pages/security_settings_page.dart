import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../core/services/biometric_service.dart';
import '../../../../core/services/night_shield_service.dart';
import '../../../../core/services/home_widget_sync_service.dart';
import '../../../../core/widgets/change_password_sheet.dart';
import '../../../call_filtering/presentation/widgets/live_caller_id_overlay.dart';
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

  bool _neighborSpoofingEnabled = true;
  bool _wangiriShieldEnabled = true;
  String _userPhoneNumber = '';
  HomeWidgetData? _widgetData;

  @override
  void initState() {
    super.initState();
    _initBiometrics();
    _loadTelecomSettings();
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

  Future<void> _loadTelecomSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final neighbor = prefs.getBool('settings_neighbor_spoofing') ?? true;
      final wangiri = prefs.getBool('settings_wangiri_shield') ?? true;
      final phone = prefs.getString('user_phone_number') ?? prefs.getString('flutter.user_phone_number') ?? '';
      final wData = await HomeWidgetSyncService.getWidgetData();
      if (mounted) {
        setState(() {
          _neighborSpoofingEnabled = neighbor;
          _wangiriShieldEnabled = wangiri;
          _userPhoneNumber = phone;
          _widgetData = wData;
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleNeighborSpoofing(bool val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('settings_neighbor_spoofing', val);
      await prefs.setBool('flutter.settings_neighbor_spoofing', val);
      if (mounted) setState(() => _neighborSpoofingEnabled = val);
    } catch (_) {}
  }

  Future<void> _toggleWangiriShield(bool val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('settings_wangiri_shield', val);
      await prefs.setBool('flutter.settings_wangiri_shield', val);
      if (mounted) setState(() => _wangiriShieldEnabled = val);
    } catch (_) {}
  }

  Future<void> _editUserPhoneNumber() async {
    final controller = TextEditingController(text: _userPhoneNumber);
    final isEn = ref.read(localeProvider).languageCode == 'en';
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEn ? 'Your Phone Number' : 'Votre Numéro de Téléphone'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEn
                  ? 'Used strictly locally on your device to detect neighbor spoofing (calls sharing your 6-digit prefix):'
                  : 'Utilisé exclusivement en local sur votre appareil pour détecter les numéros qui imitent vos 6 premiers chiffres :',
              style: const TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.phone,
              autofocus: true,
              decoration: InputDecoration(
                hintText: '+1 514 555 0199',
                prefixIcon: const Icon(Icons.phone_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isEn ? 'Cancel' : 'Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(isEn ? 'Save' : 'Enregistrer'),
          ),
        ],
      ),
    );

    if (saved != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_phone_number', saved);
      await prefs.setString('flutter.user_phone_number', saved);
      if (mounted) {
        setState(() => _userPhoneNumber = saved);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEn ? 'Phone number saved for local spoof protection.' : 'Numéro enregistré pour la protection anti-usurpation locale.'),
            backgroundColor: AppTheme.accentGreen,
          ),
        );
      }
    }
  }

  Future<void> _refreshWidgetSync() async {
    final isEn = ref.read(localeProvider).languageCode == 'en';
    await HomeWidgetSyncService.updateWidgetData(
      isProtectionActive: ref.read(protectionStatusProvider).value ?? true,
      blockedCountToday: 0,
      totalBlockedInCache: 0,
    );
    final updated = await HomeWidgetSyncService.getWidgetData();
    if (mounted) {
      setState(() => _widgetData = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isEn ? 'Android Home Widget synchronized.' : 'Widget d\'écran d\'accueil Android synchronisé.'),
          backgroundColor: AppTheme.accentGreen,
        ),
      );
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
      final authenticated = await _biometricService.authenticate(
        reason: isEn
            ? 'Authenticate to enable biometric protection'
            : 'Authentifiez-vous pour activer la protection biométrique',
        biometricOnly: true,
      );
      if (authenticated) {
        await _biometricService.setBiometricEnabled(true);
        if (mounted) setState(() => _biometricEnabled = true);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isEn
                    ? 'Biometric verification failed or cancelled.'
                    : 'Échec ou annulation de la vérification biométrique.',
              ),
              backgroundColor: AppTheme.accentRed,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } else {
      // Exiger l'authentification biométrique AVANT de permettre la désactivation
      final authenticated = await _biometricService.authenticate(
        reason: isEn
            ? 'Confirm your identity to disable biometric protection'
            : 'Confirmez votre identité pour désactiver la protection biométrique',
        biometricOnly: true,
      );
      if (authenticated) {
        await _biometricService.setBiometricEnabled(false);
        if (mounted) setState(() => _biometricEnabled = false);
      } else {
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
                  l10n?.settingSmsFiltering ?? (isEn ? 'SMS Filtering' : 'Filtrage des SMS'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  isEn ? 'Detects fraudulent text messages and suspicious links' : 'Détecte les messages et liens douteux',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.sms_rounded, color: AppTheme.primaryLightColor, size: 20),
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

          // Section 2 : Défenses Télécom Avancées (Neighbor Spoofing, Wangiri, Live Caller ID)
          _buildSectionHeader(isEn ? 'ADVANCED TELECOM DEFENSES' : 'DÉFENSES TÉLÉCOM AVANCÉES', textSecondary),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              SwitchListTile(
                value: _neighborSpoofingEnabled,
                onChanged: _toggleNeighborSpoofing,
                title: Text(
                  isEn ? 'Neighbor Spoofing Defense' : 'Bouclier Anti-Usurpation Locale',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  _userPhoneNumber.isNotEmpty
                      ? (isEn ? 'Active for $_userPhoneNumber (same 6-digit prefix)' : 'Actif pour $_userPhoneNumber (mêmes 6 chiffres)')
                      : (isEn ? 'Detects calls mimicking your local area prefix' : 'Bloque les numéros qui imitent l\'indicatif de votre ligne'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentCyan.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.location_off_rounded, color: AppTheme.accentCyan, size: 20),
                ),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentCyan.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.dialpad_rounded, color: AppTheme.accentCyan, size: 20),
                ),
                title: Text(
                  isEn ? 'Configure Your Phone Number' : 'Configurer mon numéro de téléphone',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  _userPhoneNumber.isNotEmpty
                      ? _userPhoneNumber
                      : (isEn ? 'Tap to enter your number for spoof detection' : 'Toucher pour enregistrer votre numéro'),
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                trailing: const Icon(Icons.edit_rounded, size: 16, color: Colors.grey),
                onTap: _editUserPhoneNumber,
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              SwitchListTile(
                value: _wangiriShieldEnabled,
                onChanged: _toggleWangiriShield,
                title: Text(
                  isEn ? 'Wangiri Scam Defense (1-Ring Scam)' : 'Bouclier Anti-Rappels Surtaxés (Wangiri)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  isEn ? 'Blocks 1-ring international calls with high-risk prefixes' : 'Bloque les sonneries uniques vers des numéros satellites ou surtaxés',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.ring_volume_rounded, color: AppTheme.accentOrange, size: 20),
                ),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.call_end_rounded, color: AppTheme.primaryLightColor, size: 20),
                ),
                title: Text(
                  isEn ? 'Live Caller ID Overlay' : 'Fiche d\'Appel en Direct (Live Caller ID)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  isEn ? 'Preview how incoming calls look on your lock screen' : 'Tester l\'affichage interactif sur appel entrant',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                trailing: const Icon(Icons.visibility_rounded, size: 16, color: Colors.grey),
                onTap: () => LiveCallerIdOverlay.showPreviewSheet(context),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.widgets_rounded, color: AppTheme.accentGreen, size: 20),
                ),
                title: Text(
                  isEn ? 'Android Home Screen Widget' : 'Widget d\'Écran d\'Accueil Android',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  isEn
                      ? 'Status: ${_widgetData?.statusText ?? 'ACTIVE'} • Last sync: ${_widgetData?.lastSyncTimeFormatted ?? 'Auto'}'
                      : 'Statut : ${_widgetData?.statusText ?? 'ACTIF'} • Sync : ${_widgetData?.lastSyncTimeFormatted ?? 'Auto'}',
                  style: TextStyle(fontSize: 12, color: textSecondary),
                ),
                trailing: const Icon(Icons.sync_rounded, size: 18, color: AppTheme.primaryColor),
                onTap: _refreshWidgetSync,
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Section 3 : Accès et verrouillage
          _buildSectionHeader(isEn ? 'ACCESS & LOCK' : 'ACCÈS & VERROUILLAGE', textSecondary),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              SwitchListTile(
                value: _biometricEnabled,
                onChanged: _biometricAvailable ? _toggleBiometric : null,
                title: Text(
                  isEn ? 'Biometric App Lock' : 'Verrouillage par Empreinte / Face ID',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: textPrimary),
                ),
                subtitle: Text(
                  _biometricAvailable
                      ? (isEn ? 'Require biometric confirmation to open ShieldNet' : 'Exiger votre empreinte ou visage pour ouvrir l\'application')
                      : (isEn ? 'Biometric sensor unavailable on this device' : 'Capteur biométrique non configuré'),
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
                    ChangePasswordSheet.show(context);
                  } else {
                    AuthBottomSheet.show(context);
                  }
                },
              ),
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
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color textColor) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: textColor,
          letterSpacing: 1.0,
        ),
      ),
    );
  }

  Widget _buildCard({
    required Color cardBg,
    required Color borderColor,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(children: children),
      ),
    );
  }
}

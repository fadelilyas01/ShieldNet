import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/services/background_sync_service.dart';
import '../../../../core/services/auth_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../widgets/auth_bottom_sheet.dart';
import '../../../../core/widgets/change_password_sheet.dart';
import 'admin_console_page.dart';
import 'emergency_whitelist_page.dart';
import '../../../../core/services/offline_sync_service.dart';
import '../../../../core/services/regional_compliance_service.dart';
import '../widgets/region_selection_sheet.dart';
import 'faq_page.dart';
import '../../../../core/widgets/app_logo.dart';
import '../../../../core/services/biometric_service.dart';
import 'legal_compliance_page.dart';
import 'security_settings_page.dart';
import 'preferences_page.dart';
import 'system_tools_page.dart';
import '../../../call_filtering/presentation/controllers/blacklist_controller.dart';

/// Page d'accueil épurée, aérée et professionnelle des Paramètres
/// Architecture 4 piliers inspirée d'Apple HIG et Linear (zéro encombrement).
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _isSyncing = false;
  final BiometricService _biometricService = BiometricService();

  Future<void> _flushOfflineQueue() async {
    setState(() => _isSyncing = true);
    try {
      final res = await OfflineSyncService.instance.flushQueue();
      ref.invalidate(offlineQueueCountProvider);
      ref.invalidate(citizenImpactProvider);
      await ref.read(blacklistControllerProvider.notifier).loadBlacklist();
      if (mounted) {
        setState(() => _isSyncing = false);
        final isEn = ref.read(localeProvider).languageCode == 'en';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.hasWorkDone
                  ? (isEn
                      ? 'Offline queue synchronized: ${res.totalSynced} item(s) sent.'
                      : 'File hors-ligne synchronisée : ${res.totalSynced} élément(s) transmis.')
                  : (isEn
                      ? 'No items pending synchronization.'
                      : 'Aucun élément en attente de synchronisation.'),
            ),
            backgroundColor: AppTheme.accentGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSyncing = false);
        final isEn = ref.read(localeProvider).languageCode == 'en';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEn ? 'Sync error: $e' : 'Erreur synchronisation : $e'),
            backgroundColor: AppTheme.accentRed,
          ),
        );
      }
    }
  }

  Future<void> _syncNow([AppLocalizations? l10n]) async {
    setState(() => _isSyncing = true);
    try {
      final count = await BackgroundSyncService.instance.syncNow();
      await ref.read(blacklistControllerProvider.notifier).loadBlacklist();
      ref.invalidate(offlineQueueCountProvider);
      ref.invalidate(bloomFilterProvider);
      ref.invalidate(citizenImpactProvider);

      if (mounted) {
        setState(() => _isSyncing = false);
        final isEn = ref.read(localeProvider).languageCode == 'en';
        final String msg;
        if (count > 0) {
          msg = isEn
              ? 'Protection updated: $count threat rule(s) synchronized.'
              : 'Protection à jour : $count nouveau(x) numéro(s) synchronisé(s).';
        } else {
          msg = isEn
              ? 'Protection up to date: your shields have the latest telecom rules.'
              : 'Protection à jour : vos règles de filtrage sont au niveau le plus récent.';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: AppTheme.accentGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSyncing = false);
        final isEn = ref.read(localeProvider).languageCode == 'en';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEn ? 'Network error: $e' : 'Erreur de connexion : $e'),
            backgroundColor: AppTheme.accentRed,
          ),
        );
      }
    }
  }

  void _showAboutDialog(BuildContext context, bool isEn) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardBg(isDark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppTheme.borderColor(isDark)),
        ),
        title: Row(
          children: [
            const ShieldNetLogo(size: 28),
            const SizedBox(width: 12),
            Text(
              'ShieldNet',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: AppTheme.textPrimary(isDark),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEn ? 'Telecom & Call Security Suite' : 'Suite de Cybersécurité Télécom',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: AppTheme.primaryLightColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isEn
                  ? 'Version 1.0.0 (Production Build)\nEngine: On-Device Bloom Filter (< 2ms)\nStrict Zero-Knowledge Contact Privacy\nCompliant with Quebec Law 25 & PIPEDA.'
                  : 'Version 1.0.0 (Version Production)\nMoteur : Filtre de Bloom local (< 2ms)\nConfidentialité stricte Zéro-Contact\nConforme Loi 25 (Québec) et LPRPDE.',
              style: TextStyle(
                fontSize: 12,
                color: AppTheme.textSecondary(isDark),
                height: 1.4,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              isEn ? 'Close' : 'Fermer',
              style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryLightColor),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAdminConsole({required bool isSuperAdmin}) async {
    final isEn = ref.read(localeProvider).languageCode == 'en';
    final biometricEnabled = await _biometricService.isBiometricEnabled();
    if (biometricEnabled) {
      final ok = await _biometricService.authenticate(
        reason: isEn
            ? (isSuperAdmin
                ? 'Biometric authentication required to access Administration Console'
                : 'Biometric authentication required to access Moderation Console')
            : (isSuperAdmin
                ? 'Authentification biométrique requise pour accéder à la Console Admin'
                : 'Authentification biométrique requise pour accéder à la Console de Modération'),
      );
      if (!ok) return;
    }
    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminConsolePage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final user = ref.watch(authNotifierProvider);
    final currentLocale = ref.watch(localeProvider);
    final isEn = currentLocale.languageCode == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n?.settingsTitle ?? (isEn ? 'Settings' : 'Paramètres'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(left: 16, right: 16, top: 8, bottom: 110),
        children: [
          // 1. Profil utilisateur ou invite d'authentification
          _buildUserAccountCard(user, cardBg, borderColor, isDark, isEn, l10n),
          const SizedBox(height: 20),

          // 2. Pilier 1 : SÉCURITÉ & BOUCLIER
          _buildSectionHeader(isEn ? 'SECURITY & PROTECTION' : 'SÉCURITÉ & BOUCLIER'),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              // Niveau de protection & Règles
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.security_rounded, color: AppTheme.primaryLightColor, size: 22),
                ),
                title: Text(
                  isEn ? 'Protection Level & Shield Rules' : 'Niveau de protection & Bouclier',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn
                      ? 'Strict mode, night schedule and biometric authentication'
                      : 'Mode strict, fenêtre de nuit et authentification biométrique',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SecuritySettingsPage()),
                  );
                },
              ),
              Divider(height: 1, indent: 56, color: borderColor),

              // Contacts d'urgence & Famille
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.health_and_safety_rounded, color: AppTheme.accentGreen, size: 22),
                ),
                title: Text(
                  isEn ? 'Emergency & Priority Contacts' : 'Contacts d\'Urgence & Famille',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn
                      ? '911, 811 and trusted contacts are never filtered'
                      : 'Le 911, le 811 et vos proches prioritaires ne sont jamais filtrés',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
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

              // Région & Juridiction
              Consumer(
                builder: (context, ref, _) {
                  final regionalState = ref.watch(regionalComplianceProvider);
                  final countryName = regionalState.getLocalizedCountryName(currentLocale.languageCode);
                  final provinceName = regionalState.getLocalizedProvinceName(currentLocale.languageCode);

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(regionalState.countryFlag, style: const TextStyle(fontSize: 18)),
                    ),
                    title: Text(
                      isEn ? 'Regional Protection & Law' : 'Région & Juridiction',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppTheme.textPrimary(isDark),
                      ),
                    ),
                    subtitle: Text(
                      '$countryName • $provinceName',
                      style: const TextStyle(fontSize: 12, color: AppTheme.accentGreen, fontWeight: FontWeight.w600),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            regionalState.provinceOrState,
                            style: const TextStyle(
                              color: AppTheme.primaryLightColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                      ],
                    ),
                    onTap: () => RegionSelectionSheet.show(context),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 3. Pilier 2 : EXPÉRIENCE & CONFIDENTIALITÉ
          _buildSectionHeader(isEn ? 'EXPERIENCE & PRIVACY' : 'EXPÉRIENCE & CONFIDENTIALITÉ'),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              // Affichage & Préférences
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.palette_rounded, color: AppTheme.primaryLightColor, size: 22),
                ),
                title: Text(
                  isEn ? 'Display & Preferences' : 'Affichage & Préférences',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn
                      ? 'Dark/Light theme, language and senior mode'
                      : 'Thème Sombre/Clair, langue et mode aînés',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const PreferencesPage()),
                  );
                },
              ),
              Divider(height: 1, indent: 56, color: borderColor),

              // Vie privée & Confidentialité
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.verified_user_rounded, color: AppTheme.accentGreen, size: 22),
                ),
                title: Text(
                  isEn ? 'Contact Privacy & Rights' : 'Confidentialité & Vie Privée',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn
                      ? 'Your address book is never uploaded to any server'
                      : 'Vos contacts ne sont jamais téléversés ni partagés',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const LegalCompliancePage()),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 4. Pilier 3 : BOUCLIER & SYNCHRONISATION (Épuré pour l'utilisateur)
          _buildSectionHeader(isEn ? 'PROTECTION & UPDATES' : 'BOUCLIER & SYNCHRONISATION'),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              // Mises à jour des protections
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.cloud_sync_rounded, color: AppTheme.primaryLightColor, size: 22),
                ),
                title: Text(
                  isEn ? 'Protection Rules Update' : 'Mises à jour des protections',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn ? 'Tap to sync the latest emerging threats' : 'Touchez pour synchroniser les dernières menaces',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: _isSyncing
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.18 : 0.1),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.accentGreen,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isEn ? 'Active' : 'À jour',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.accentGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                onTap: _isSyncing ? null : () => _syncNow(l10n),
              ),

              // File d'attente hors-ligne (conditionnelle si > 0)
              Consumer(
                builder: (context, ref, _) {
                  final pendingCountAsync = ref.watch(offlineQueueCountProvider);
                  final count = pendingCountAsync.value ?? 0;
                  if (count <= 0) return const SizedBox.shrink();

                  return Column(
                    children: [
                      Divider(height: 1, indent: 56, color: borderColor),
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        leading: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.cloud_upload_rounded, color: AppTheme.accentOrange, size: 22),
                        ),
                        title: Text(
                          isEn ? 'Pending Offline Reports' : 'Signalements en attente',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: AppTheme.textPrimary(isDark),
                          ),
                        ),
                        subtitle: Text(
                          isEn
                              ? '$count report(s) ready to send'
                              : '$count signalement(s) prêts à être transmis',
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                        ),
                        trailing: ElevatedButton(
                          onPressed: _isSyncing ? null : _flushOfflineQueue,
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            backgroundColor: AppTheme.accentOrange,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: Text(isEn ? 'Send' : 'Envoyer', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 5. Pilier 4 : ASSISTANCE & INFOS
          _buildSectionHeader(isEn ? 'SUPPORT & ABOUT' : 'ASSISTANCE'),
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              // Centre d'aide & FAQ
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.help_outline_rounded, color: AppTheme.primaryLightColor, size: 22),
                ),
                title: Text(
                  l10n?.helpFaqTitle ?? (isEn ? 'Help Center & FAQ' : 'Centre d\'Aide & FAQ'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn ? 'Answers to common questions' : 'Questions fréquentes et guides d\'usage',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const HelpFaqPage()),
                  );
                },
              ),
              Divider(height: 1, indent: 56, color: borderColor),

              // À propos de ShieldNet
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.info_outline_rounded, color: Colors.grey, size: 22),
                ),
                title: Text(
                  isEn ? 'About ShieldNet' : 'À propos de ShieldNet',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn ? 'Version 1.0.0 • Telecom Security' : 'Version 1.0.0 • Sécurité Télécom',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                onTap: () => _showAboutDialog(context, isEn),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 6. Section Privilégiée : GESTIONNAIRE TÉLÉCOM
          if (user != null && user.isManager) ...[
            _buildSectionHeader(isEn ? 'TELECOM MODERATION' : 'ESPACE GESTIONNAIRE TÉLÉCOM'),
            _buildCard(
              cardBg: cardBg,
              borderColor: borderColor,
              children: [
                // Console de Modération
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.verified_user_rounded, color: AppTheme.primaryLightColor, size: 22),
                  ),
                  title: Text(
                    l10n?.consoleModerationTitle ?? (isEn ? 'Moderation Console' : 'Console de Modération Télécom'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.textPrimary(isDark),
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Arbitrate reports and consult community blacklist'
                        : 'Arbitrage des signalements et consultation de la liste noire',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () => _openAdminConsole(isSuperAdmin: false),
                ),
                Divider(height: 1, indent: 56, color: borderColor),
                // Outils d'Investigation Télécom
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.accentCyan.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.screen_search_desktop_rounded, color: AppTheme.accentCyan, size: 22),
                  ),
                  title: Text(
                    isEn ? 'Investigation Tools' : 'Outils d\'Investigation Télécom',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.textPrimary(isDark),
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'SMS link inspector and call screening test'
                        : 'Inspecteur SMS/liens et simulateur de filtrage d\'appels',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SystemToolsPage()),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],

          // 7. Section Privilégiée : ADMINISTRATEUR SOC
          if (user != null && user.isSuperAdmin) ...[
            _buildSectionHeader(isEn ? 'SYSTEM ADMINISTRATION' : 'CONTRÔLE ADMINISTRATEUR SOC'),
            _buildCard(
              cardBg: cardBg,
              borderColor: borderColor,
              children: [
                // Console d'Administration Complète
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.admin_panel_settings_rounded, color: AppTheme.accentOrange, size: 22),
                  ),
                  title: Text(
                    l10n?.adminConsoleTitle ?? (isEn ? 'Full Admin Console' : 'Console d\'Administration Complète'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.textPrimary(isDark),
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Blacklist, user RBAC roles and SHA-256 audit log'
                        : 'Liste noire, rôles RBAC utilisateurs et registres d\'audit SHA-256',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () => _openAdminConsole(isSuperAdmin: true),
                ),
                Divider(height: 1, indent: 56, color: borderColor),
                // Diagnostics & Observabilité Système
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.terminal_rounded, color: Color(0xFFA78BFA), size: 22),
                  ),
                  title: Text(
                    isEn ? 'System Diagnostics & Telemetry' : 'Diagnostics & Observabilité Système',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.textPrimary(isDark),
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'SQLite WAL engine, telemetry charts and simulator'
                        : 'Moteur SQLite WAL, latence serveurs et simulateur',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SystemToolsPage()),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],

          // 7. Footer minimaliste
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ShieldNetLogo(size: 28),
                  const SizedBox(height: 8),
                  Text(
                    l10n?.appVersionFooter ?? 'ShieldNet • Cybersécurité Citoyenne & Sérénité',
                    style: const TextStyle(fontSize: 11.5, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserAccountCard(
    UserModel? user,
    Color cardBg,
    Color borderColor,
    bool isDark,
    bool isEn,
    AppLocalizations? l10n,
  ) {
    if (user != null) {
      return _buildCard(
        cardBg: cardBg,
        borderColor: borderColor,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: CircleAvatar(
              radius: 20,
              backgroundColor: AppTheme.primaryColor,
              child: Text(
                user.email.isNotEmpty ? user.email[0].toUpperCase() : 'U',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    user.name.isNotEmpty ? user.name : user.email.split('@')[0],
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: AppTheme.textPrimary(isDark),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (user.isSuperAdmin) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.accentOrange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text('ADMIN', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppTheme.accentOrange)),
                  ),
                ] else if (user.isManager) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isEn ? 'MANAGER' : 'GESTIONNAIRE',
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppTheme.primaryLightColor),
                    ),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.accentGreen.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isEn ? 'CITIZEN' : 'CITOYEN',
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppTheme.accentGreen),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text(
              user.email,
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
              overflow: TextOverflow.ellipsis,
            ),
            trailing: TextButton(
              onPressed: () async {
                await ref.read(authNotifierProvider.notifier).logout();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n?.logoutSuccess ?? (isEn ? 'Logged out successfully.' : 'Déconnexion réussie.'))),
                  );
                }
              },
              child: Text(
                l10n?.btnLogout ?? (isEn ? 'Sign out' : 'Déconnexion'),
                style: const TextStyle(color: AppTheme.accentRed, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          Divider(height: 1, indent: 56, color: borderColor),
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            leading: const Icon(Icons.lock_reset_rounded, color: AppTheme.primaryLightColor, size: 20),
            title: Text(
              isEn ? 'Change Password' : 'Modifier mon mot de passe',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: AppTheme.textPrimary(isDark)),
            ),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: Colors.grey),
            onTap: () => ChangePasswordSheet.show(context),
          ),
        ],
      );
    }

    // Utilisateur invité / hors-ligne
    return _buildCard(
      cardBg: cardBg,
      borderColor: borderColor,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.shield_outlined, color: AppTheme.accentGreen, size: 24),
          ),
          title: Text(
            isEn ? 'Local Protection Active' : 'Protection Locale Active',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14.5,
              color: AppTheme.textPrimary(isDark),
            ),
          ),
          subtitle: Text(
            isEn
                ? 'Sign in to sync your reports across devices'
                : 'Connectez-vous pour synchroniser vos signalements',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
          ),
          trailing: ElevatedButton(
            onPressed: () => AuthBottomSheet.show(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryColor,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(
              isEn ? 'Sign in' : 'Connexion',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: Colors.grey,
          letterSpacing: 0.9,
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

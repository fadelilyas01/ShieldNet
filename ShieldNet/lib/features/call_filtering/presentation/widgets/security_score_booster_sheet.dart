import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/services/app_haptics.dart';
import '../../../../core/theme/app_theme.dart';
import '../controllers/blacklist_controller.dart';

/// Modal d'optimisation directe du score de sécurité (1-Tap Activation)
/// Permet à l'utilisateur d'activer immédiatement les protections manquantes sans stress.
class SecurityScoreBoosterSheet extends ConsumerWidget {
  const SecurityScoreBoosterSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const SecurityScoreBoosterSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);
    final textPrimary = AppTheme.textPrimary(isDark);
    final textSecondary = AppTheme.textSecondary(isDark);

    final protectionState = ref.watch(protectionStatusProvider);
    final isProtectionActive = protectionState.value ?? false;
    final settings = ref.watch(appSettingsProvider);
    final blacklistAsync = ref.watch(blacklistControllerProvider);
    final isContactsOnly = ref.watch(contactsOnlyProvider);

    final totalBlocked = blacklistAsync.value?.where((e) => e.isUserReported).length ?? 0;
    final hasSignatures = totalBlocked > 0 || (blacklistAsync.value?.isNotEmpty ?? false);

    // Calcul du score de sécurité pur (sans aucune dépendance horaire ni bouclier nocturne)
    int score = 20;
    if (isProtectionActive) {
      score = 50; // Bouclier d'appels principal actif
      if (hasSignatures) score += 15; // Base de signatures locale
      if (settings.smsAnalysis) score += 25; // Filtrage intelligent SMS & Liens
      if (settings.autoSync) score += 10; // Mises à jour auto
      if (isContactsOnly) score += 10; // Mode contacts stricts
      score = score.clamp(0, 100);
    }

    final isOptimal = score >= 100;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(isDark),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: borderColor, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Poignée de glissement supérieure
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // En-tête avec titre et fermeture
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (isOptimal ? AppTheme.accentGreen : AppTheme.primaryLightColor)
                          .withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isOptimal ? Icons.verified_rounded : Icons.trending_up_rounded,
                      color: isOptimal ? AppTheme.accentGreen : AppTheme.primaryLightColor,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn ? 'Maximize Security Score' : 'Optimiser mon Score de Sécurité',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isEn
                              ? 'Activate the defenses below to reach 100% protection'
                              : 'Activez les protections ci-dessous pour atteindre 100%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: textSecondary, size: 20),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // Jauge de score actuelle réactive
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: (isOptimal ? AppTheme.accentGreen : AppTheme.primaryColor)
                      .withValues(alpha: isDark ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: (isOptimal ? AppTheme.accentGreen : AppTheme.primaryColor)
                        .withValues(alpha: isDark ? 0.35 : 0.2),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isEn ? 'Current Defense Posture' : 'Niveau de Sécurité Actuel',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                        Text(
                          '$score%',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: isOptimal ? AppTheme.accentGreen : AppTheme.primaryLightColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: score / 100.0,
                        minHeight: 8,
                        backgroundColor: isDark ? Colors.white10 : Colors.black12,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isOptimal ? AppTheme.accentGreen : AppTheme.primaryLightColor,
                        ),
                      ),
                    ),
                    if (isOptimal) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(Icons.verified_rounded, size: 14, color: AppTheme.accentGreen),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isEn
                                  ? 'All cyber & telecom shields are active. Maximum security achieved!'
                                  : 'Tous les boucliers sont actifs. Votre sécurité est maximale (100%) !',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.accentGreen,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 20),

              Text(
                isEn ? 'SELECT DEFENSES TO ACTIVATE' : 'PROTECTIONS À ACTIVER DIRECTEMENT',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 10),

              // 1. Filtrage Intelligent des SMS & Liens (+25%)
              _buildDefenseCard(
                icon: Icons.mark_email_read_rounded,
                iconColor: AppTheme.accentCyan,
                title: isEn ? 'Smart SMS & Link Filtering' : 'Filtrage Intelligent des SMS & Liens',
                points: '+25%',
                subtitle: isEn
                    ? 'Inspects fraudulent SMS, smishing attempts and phishing URLs in real time'
                    : 'Analyse et bloque les SMS d\'hameçonnage, faux colis et liens piégés',
                isActive: settings.smsAnalysis,
                isDark: isDark,
                cardBg: cardBg,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                trailing: Switch(
                  value: settings.smsAnalysis,
                  activeColor: AppTheme.accentCyan,
                  onChanged: (val) {
                    AppHaptics.selection();
                    ref.read(appSettingsProvider.notifier).setSmsAnalysis(val);
                  },
                ),
              ),
              const SizedBox(height: 10),

              // 2. Mises à Jour Automatiques des Menaces (+10%)
              _buildDefenseCard(
                icon: Icons.sync_rounded,
                iconColor: AppTheme.primaryLightColor,
                title: isEn ? 'Automatic Threat Updates' : 'Mises à Jour Automatiques des Menaces',
                points: '+10%',
                subtitle: isEn
                    ? 'Silently refreshes known scam caller lists in background'
                    : 'Télécharge automatiquement les nouveaux numéros frauduleux signalés',
                isActive: settings.autoSync,
                isDark: isDark,
                cardBg: cardBg,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                trailing: Switch(
                  value: settings.autoSync,
                  activeColor: AppTheme.primaryLightColor,
                  onChanged: (val) {
                    AppHaptics.selection();
                    ref.read(appSettingsProvider.notifier).setAutoSync(val);
                  },
                ),
              ),
              const SizedBox(height: 10),

              // 3. Base Locale de Signatures Télécom (+15%)
              _buildDefenseCard(
                icon: Icons.storage_rounded,
                iconColor: AppTheme.accentGreen,
                title: isEn ? 'Offline Signature Database (SQLite WAL)' : 'Base Locale de Signatures (SQLite WAL)',
                points: '+15%',
                subtitle: isEn
                    ? 'Instant 0.05ms local call matching without any cloud latency'
                    : 'Filtrage instantané en local sur l\'appareil avec zéro fuite privée',
                isActive: hasSignatures,
                isDark: isDark,
                cardBg: cardBg,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                trailing: hasSignatures
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.accentGreen.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_rounded, size: 14, color: AppTheme.accentGreen),
                            const SizedBox(width: 4),
                            Text(
                              isEn ? 'Active' : 'Active',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.accentGreen,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ElevatedButton(
                        onPressed: () async {
                          AppHaptics.selection();
                          final blacklistController = ref.read(blacklistControllerProvider.notifier);
                          await blacklistController.syncWithServer();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 0,
                        ),
                        child: Text(
                          isEn ? 'Sync' : 'Synchroniser',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                        ),
                      ),
              ),
              const SizedBox(height: 10),

              // 4. Protection Principale des Appels (+50%)
              _buildDefenseCard(
                icon: Icons.shield_rounded,
                iconColor: isProtectionActive ? AppTheme.accentGreen : AppTheme.accentRed,
                title: isEn ? 'Call Protection Engine' : 'Moteur de Filtrage d\'Appels',
                points: '+50%',
                subtitle: isEn
                    ? 'Main telecom filter blocking scam and nuisance calls'
                    : 'Filtrage automatique des appels téléphoniques suspects',
                isActive: isProtectionActive,
                isDark: isDark,
                cardBg: cardBg,
                borderColor: borderColor,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                trailing: isProtectionActive
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.accentGreen.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_rounded, size: 14, color: AppTheme.accentGreen),
                            const SizedBox(width: 4),
                            Text(
                              isEn ? 'Active' : 'Actif',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.accentGreen,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ElevatedButton(
                        onPressed: () async {
                          AppHaptics.selection();
                          final protectionNotifier = ref.read(protectionStatusProvider.notifier);
                          await protectionNotifier.requestPermission();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.accentRed,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          elevation: 0,
                        ),
                        child: Text(
                          isEn ? 'Activate' : 'Activer',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                        ),
                      ),
              ),

              const SizedBox(height: 20),

              // Bouton Terminé
              ElevatedButton(
                onPressed: () {
                  AppHaptics.selection();
                  Navigator.of(context).pop();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: isOptimal ? AppTheme.accentGreen : AppTheme.primaryColor,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  isOptimal
                      ? (isEn ? 'Done • 100% Protected' : 'Terminé • Sécurité Maximale (100%)')
                      : (isEn ? 'Close' : 'Fermer'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDefenseCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String points,
    required String subtitle,
    required bool isActive,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required Widget trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive ? iconColor.withValues(alpha: 0.3) : borderColor,
          width: isActive ? 1.2 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: isDark ? 0.2 : 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: iconColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        points,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: iconColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );
  }
}

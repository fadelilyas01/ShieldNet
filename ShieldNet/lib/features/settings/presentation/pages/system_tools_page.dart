import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../sms_inspector/presentation/pages/sms_inspector_page.dart';
import 'developer_diagnostic_page.dart';
import 'observability_page.dart';

/// Sous-page dédiée aux Outils de Diagnostic et Tests Techniques
/// Déporte la complexité technique hors du menu principal des paramètres.
class SystemToolsPage extends ConsumerWidget {
  const SystemToolsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentLocale = ref.watch(localeProvider);
    final isEn = currentLocale.languageCode == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);

    final user = ref.watch(authNotifierProvider);
    if (user == null || !user.canModerate) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            isEn ? 'Access Restricted' : 'Accès Réservé',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.accentRed.withValues(alpha: isDark ? 0.2 : 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock_rounded, color: AppTheme.accentRed, size: 48),
                ),
                const SizedBox(height: 16),
                Text(
                  isEn ? 'Technical Privileges Required' : 'Droits Techniques Requis',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppTheme.textPrimary(isDark)),
                ),
                const SizedBox(height: 8),
                Text(
                  isEn
                      ? 'This diagnostic hub is reserved for authorized staff and technical administrators.'
                      : 'Cet espace de diagnostic technique est réservé aux modérateurs et administrateurs autorisés.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(isDark)),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(isEn ? 'Go Back' : 'Retour'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEn ? 'System Tools & Diagnostics' : 'Outils & Diagnostics',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // Bannière explicative sobre
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.12 : 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.25 : 0.15),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.build_circle_rounded, color: AppTheme.primaryLightColor, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEn ? 'Advanced Inspection Hub' : 'Espace Technique & Contrôle',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppTheme.textPrimary(isDark),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isEn
                            ? 'Run manual tests, inspect suspicious links and verify telecommunication filters'
                            : 'Exécutez des tests manuels, inspectez des liens et vérifiez l\'intégrité des filtres',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary(isDark),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Groupe Outils
          _buildGroupHeader(isEn ? 'ANALYSIS TOOLS' : 'OUTILS D\'ANALYSE'),
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                // 1. Inspecteur SMS
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.accentCyan.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.accentCyan.withValues(alpha: isDark ? 0.35 : 0.2),
                      ),
                    ),
                    child: const Icon(Icons.mark_email_read_rounded, color: AppTheme.accentCyan, size: 22),
                  ),
                  title: Text(
                    isEn ? 'Suspicious SMS & Link Checker' : 'Vérificateur de SMS & Liens',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.textPrimary(isDark),
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Analyze a text message or URL without sharing private data'
                        : 'Analysez un SMS ou un lien suspect de manière 100% confidentielle',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SmsInspectorPage()),
                    );
                  },
                ),
                Divider(height: 1, indent: 56, color: borderColor),

                // 2. Autotest du Bloqueur
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.35 : 0.2),
                      ),
                    ),
                    child: const Icon(Icons.shield_rounded, color: AppTheme.primaryLightColor, size: 22),
                  ),
                  title: Text(
                    isEn ? 'Call Blocker Self-Test' : 'Diagnostic du Bloqueur d\'Appels',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.textPrimary(isDark),
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Simulate call screening and verify local telephony engine'
                        : 'Simulez le filtrage d\'un appel et vérifiez le moteur local',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const DeveloperDiagnosticPage()),
                    );
                  },
                ),
                if (user.isSuperAdmin) ...[
                  Divider(height: 1, indent: 56, color: borderColor),

                  // 3. Télémétrie & Observabilité (Super-Administrateur)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.2 : 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.35 : 0.2),
                        ),
                      ),
                      child: const Icon(Icons.insights_rounded, color: Color(0xFFA78BFA), size: 22),
                    ),
                    title: Text(
                      isEn ? 'Telemetry & Server Metrics' : 'Télémétrie & Observabilité Serveur',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppTheme.textPrimary(isDark),
                      ),
                    ),
                    subtitle: Text(
                      isEn
                          ? 'Technical charts, latency metrics and community impact'
                          : 'Graphiques techniques, latence serveurs et santé de l\'infrastructure',
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Colors.grey),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ObservabilityPage()),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Note de conformité
          Center(
            child: Text(
              isEn
                  ? 'All diagnostics run locally on device • Zero telemetry leaks'
                  : 'Tous les diagnostics s\'exécutent localement sur l\'appareil • Zéro fuite',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
          color: Colors.grey,
        ),
      ),
    );
  }
}

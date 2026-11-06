import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../sms_inspector/presentation/pages/sms_inspector_page.dart';

/// Hub d'actions rapides : Vérifier un numéro + Inspecteur SMS
class ActionHubRow extends StatelessWidget {
  final VoidCallback onVerifyNumber;

  const ActionHubRow({
    super.key,
    required this.onVerifyNumber,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);
    final l10n = AppLocalizations.of(context);

    return Row(
      children: [
        // Recherche directe dans la base de réputation
        Expanded(
          child: _buildActionButton(
            context: context,
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
            icon: Icons.search_rounded,
            iconColor: AppTheme.primaryColor,
            title: l10n?.actionCheckNumber ?? 'Vérifier Numéro',
            subtitle: l10n?.actionCheckNumberSub ?? 'Annuaire anti-spam',
            onTap: () {
              HapticFeedback.selectionClick();
              onVerifyNumber();
            },
          ),
        ),
        const SizedBox(width: 12),

        // Analyseur de SMS et de liens d'hameçonnage
        Expanded(
          child: _buildActionButton(
            context: context,
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
            icon: Icons.mark_email_read_rounded,
            iconColor: AppTheme.accentCyan,
            title: l10n?.actionSmsInspector ?? 'Inspecteur SMS',
            subtitle: l10n?.actionSmsInspectorSub ?? 'Détection phishing',
            onTap: () {
              HapticFeedback.selectionClick();
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SmsInspectorPage()),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildActionButton({
    required BuildContext context,
    required Color cardBg,
    required Color borderColor,
    required bool isDark,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.02),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: isDark ? 0.15 : 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: iconColor.withValues(alpha: isDark ? 0.25 : 0.15),
                    width: 1,
                  ),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        letterSpacing: -0.2,
                        color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

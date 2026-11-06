import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../sms_inspector/presentation/pages/sms_inspector_page.dart';

/// Hub d'actions rapides : Vérifier un numéro + Inspecteur SMS
/// Ergonomie tactile stricte (>= 48 dp) et hiérarchie visuelle linéaire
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
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: borderColor,
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.03),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: isDark ? 0.18 : 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: iconColor.withValues(alpha: isDark ? 0.35 : 0.2),
                    width: 1,
                  ),
                ),
                child: Center(
                  child: Icon(icon, color: iconColor, size: 21),
                ),
              ),
              const SizedBox(width: 10),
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
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 11,
                color: (isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight)
                    .withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

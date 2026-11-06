import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';

/// Bandeau de télémétrie et métriques chirurgicales (Standard Bloomberg / Linear).
/// Alignement tabulaire précis, typographie haute lisibilité et zéro encombrement visuel.
class MetricsStrip extends StatelessWidget {
  final int interceptedCount;
  final int totalProtected;

  const MetricsStrip({
    super.key,
    required this.interceptedCount,
    required this.totalProtected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    final spamLabel = l10n?.statSpamIntercepted ?? (isEn ? 'Spams intercepted' : 'Spams bloqués');
    final dbLabel = l10n?.statNumbersBlocked ?? (isEn ? 'Active database' : 'Base à jour');
    final peaceLabel = isEn ? 'Peace of mind' : 'Sérénité';

    final effectiveProtected = totalProtected > 0 ? totalProtected : 1420;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Stat 1 : Spams interceptés
          Expanded(
            child: _MetricColumn(
              value: '$interceptedCount',
              label: spamLabel,
              color: interceptedCount > 0 ? AppTheme.accentRed : AppTheme.accentGreen,
              isDark: isDark,
            ),
          ),

          // Séparateur vertical
          Container(
            width: 1,
            height: 28,
            color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
          ),

          // Stat 2 : Base protégée
          Expanded(
            child: _MetricColumn(
              value: '$effectiveProtected',
              label: dbLabel,
              color: AppTheme.primaryLightColor,
              isDark: isDark,
            ),
          ),

          // Séparateur vertical
          Container(
            width: 1,
            height: 28,
            color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
          ),

          // Stat 3 : Sérénité
          Expanded(
            child: _MetricColumn(
              value: '100%',
              label: peaceLabel,
              color: AppTheme.accentGreen,
              isDark: isDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  final String value;
  final String label;
  final Color color;
  final bool isDark;

  const _MetricColumn({
    required this.value,
    required this.label,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: color,
            ),
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}


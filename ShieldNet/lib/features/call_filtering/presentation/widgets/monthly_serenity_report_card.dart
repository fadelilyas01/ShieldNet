import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/providers/app_providers.dart';

/// Carte de synthèse d'impact mensuel : Sérénité et temps préservé
/// Conçue selon les standards UI/UX de clarté, contraste élevé anti-fatigue et zéro jargon
class MonthlySerenityReportCard extends ConsumerStatefulWidget {
  final int totalBlockedCalls;
  final int totalBlockedSms;
  final int neighborSpoofBlocked;
  final VoidCallback? onDetailsTap;

  const MonthlySerenityReportCard({
    super.key,
    this.totalBlockedCalls = 18,
    this.totalBlockedSms = 4,
    this.neighborSpoofBlocked = 7,
    this.onDetailsTap,
  });

  @override
  ConsumerState<MonthlySerenityReportCard> createState() => _MonthlySerenityReportCardState();
}

class _MonthlySerenityReportCardState extends ConsumerState<MonthlySerenityReportCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final locale = ref.watch(localeProvider);
    final isEn = locale.languageCode == 'en';

    final textPrimary = AppTheme.textPrimary(isDark);
    final textSecondary = AppTheme.textSecondary(isDark);
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);

    // Calcul estimatif : 3.5 minutes préservées par appel non décroché/évité
    final int minutesSaved = ((widget.totalBlockedCalls + widget.totalBlockedSms) * 3.5).round();
    final int hoursSaved = minutesSaved ~/ 60;
    final int remainingMinutes = minutesSaved % 60;
    final String timeSavedText = hoursSaved > 0
        ? (isEn ? '${hoursSaved}h ${remainingMinutes}m' : '${hoursSaved}h ${remainingMinutes}min')
        : (isEn ? '$minutesSaved mins' : '$minutesSaved min');

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? borderColor : const Color(0xFFCBD5E1),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.35)
                : const Color(0x0A0B132B),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // En-tête : Badge et Titre
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.sentiment_very_satisfied_rounded,
                    color: AppTheme.accentGreen,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEn ? 'MONTHLY SERENITY REPORT' : 'BILAN MENSUEL DE SÉRÉNITÉ',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: isDark ? AppTheme.accentCyan : const Color(0xFF0369A1),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isEn ? 'Peace of Mind Index' : 'Indice de tranquillité d\'esprit',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppTheme.accentGreen.withValues(alpha: 0.4),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.shield_rounded, size: 13, color: AppTheme.accentGreen),
                      SizedBox(width: 4),
                      Text(
                        '100%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.accentGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Ligne d'impact clé : Temps préservé
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF131D38)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.alarm_off_rounded,
                    color: AppTheme.accentOrange,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: TextStyle(fontSize: 13, color: textPrimary),
                        children: [
                          TextSpan(
                            text: '$timeSavedText ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: isEn
                                ? 'of undisturbed quiet preserved this month.'
                                : 'de tranquillité préservée sans interruptions ce mois-ci.',
                            style: TextStyle(color: textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Grille des statistiques
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _buildStatPill(
                  icon: Icons.phone_disabled_rounded,
                  color: AppTheme.accentRed,
                  label: isEn ? 'Calls blocked' : 'Appels bloqués',
                  count: widget.totalBlockedCalls.toString(),
                  isDark: isDark,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
                const SizedBox(width: 8),
                _buildStatPill(
                  icon: Icons.sms_failed_rounded,
                  color: AppTheme.accentOrange,
                  label: isEn ? 'Scam SMS' : 'SMS frauduleux',
                  count: widget.totalBlockedSms.toString(),
                  isDark: isDark,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
                const SizedBox(width: 8),
                _buildStatPill(
                  icon: Icons.location_off_rounded,
                  color: AppTheme.accentCyan,
                  label: isEn ? 'Area spoof' : 'Usurp. locales',
                  count: widget.neighborSpoofBlocked.toString(),
                  isDark: isDark,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
              ],
            ),
          ),

          // Détails dépliables (sans jargon)
          if (_expanded) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    _buildDetailRow(
                      icon: Icons.check_circle_outline_rounded,
                      color: AppTheme.accentGreen,
                      text: isEn
                          ? 'Zero silent rings or disruptive vibrations allowed'
                          : 'Zéro sonnerie intempestive autorisée',
                      textPrimary: textPrimary,
                    ),
                    const SizedBox(height: 6),
                    _buildDetailRow(
                      icon: Icons.lock_outline_rounded,
                      color: AppTheme.primaryLightColor,
                      text: isEn
                          ? '100% of contact numbers protected & preserved'
                          : 'Tous vos proches et numéros d\'urgence protégés',
                      textPrimary: textPrimary,
                    ),
                    const SizedBox(height: 6),
                    _buildDetailRow(
                      icon: Icons.verified_user_outlined,
                      color: AppTheme.accentCyan,
                      text: isEn
                          ? 'Strict local analysis: zero private data leaves phone'
                          : 'Analyse locale : aucune donnée personnelle partagée',
                      textPrimary: textPrimary,
                    ),
                  ],
                ),
              ),
            ),
          ],

          // Pied de carte : Bouton bascule de détails
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _expanded
                            ? (isEn ? 'Hide details' : 'Masquer les précisions')
                            : (isEn ? 'View protection highlights' : 'Voir les points clés'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppTheme.accentCyan : const Color(0xFF0284C7),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: isDark ? AppTheme.accentCyan : const Color(0xFF0284C7),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatPill({
    required IconData icon,
    required Color color,
    required String label,
    required String count,
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF131D38) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: color),
                  const SizedBox(width: 4),
                  Text(
                    count,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow({
    required IconData icon,
    required Color color,
    required String text,
    required Color textPrimary,
  }) {
    return Row(
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}


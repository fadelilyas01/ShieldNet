import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:shieldnet/core/services/app_haptics.dart';
import 'package:shieldnet/core/theme/app_theme.dart';

/// Carte hebdomadaire d'impact citoyen (appels bloqués & SMS piégés neutralisés)
/// avec bouton de partage gratuit en 1 tap.
class WeeklyImpactCard extends StatelessWidget {
  const WeeklyImpactCard({
    super.key,
    required this.callsBlocked,
    required this.smsBlocked,
    this.shareUrl = 'https://shieldnet.app/',
  });

  final int callsBlocked;
  final int smsBlocked;
  final String shareUrl;

  Future<void> _copyShareSummary(BuildContext context, bool isEn) async {
    AppHaptics.success();
    final msg = isEn
        ? 'ShieldNet protected me from $callsBlocked scam calls and $smsBlocked phishing SMS for free! Try it: $shareUrl'
        : 'ShieldNet m\'a protégé gratuitement contre $callsBlocked appels frauduleux et $smsBlocked SMS piégés ! Découvre-le : $shareUrl';
    await Clipboard.setData(ClipboardData(text: msg));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn ? 'Weekly impact copied to share!' : 'Bilan copié — prêt à être partagé !',
          ),
          backgroundColor: AppTheme.accentGreen,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    return Container(
      decoration: AppTheme.cardDecoration(isDark),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.shield_rounded, color: AppTheme.accentGreen, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isEn ? 'Your Weekly Protection Summary' : 'Votre bilan de protection',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _copyShareSummary(context, isEn),
                icon: const Icon(Icons.share_rounded, size: 19),
                tooltip: isEn ? 'Share impact' : 'Partager mon bilan',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _metricTile(
                  isDark: isDark,
                  value: '$callsBlocked',
                  label: isEn ? 'Scam calls blocked' : 'Appels frauduleux évités',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _metricTile(
                  isDark: isDark,
                  value: '$smsBlocked',
                  label: isEn ? 'Phishing SMS caught' : 'SMS piégés neutralisés',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricTile({required bool isDark, required String value, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.cardSubtleBg(isDark),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: AppTheme.textPrimary(isDark),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(isDark)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

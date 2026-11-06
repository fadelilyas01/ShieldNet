import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/models/regional_threat.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/services/regional_compliance_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/shield_button.dart';
import '../../../../l10n/app_localizations.dart';

/// Carte de veille et d'alerte sur les arnaques téléphoniques ciblées par région
/// Conforme aux exigences de protection citoyenne (Loi 25 QC / CRTC / FTC)
class RegionalThreatCard extends ConsumerWidget {
  final RegionalThreatSummary summary;

  const RegionalThreatCard({
    super.key,
    required this.summary,
  });

  String _formatAlertLevel(String level, bool isEn) {
    final upper = level.toUpperCase();
    if (upper.contains('CRITIQUE') || upper.contains('CRITICAL')) {
      return isEn ? 'CRITICAL' : 'CRITIQUE';
    } else if (upper.contains('ÉLEVÉ') || upper.contains('ELEVE') || upper.contains('HIGH')) {
      return isEn ? 'HIGH' : 'ÉLEVÉ';
    } else {
      return isEn ? 'MODERATE' : 'MODÉRÉ';
    }
  }

  String _formatCategory(String cat, bool isEn) {
    final lower = cat.toLowerCase();
    if (lower.contains('fraud') || lower.contains('arnaque')) {
      return isEn ? 'Fraud' : 'Arnaque';
    } else if (lower.contains('telemarketing') || lower.contains('démarchage') || lower.contains('demarchage')) {
      return isEn ? 'Telemarketing' : 'Démarchage';
    } else if (lower.contains('phishing') || lower.contains('hameçonnage')) {
      return isEn ? 'Phishing' : 'Hameçonnage';
    } else if (lower.contains('robocall') || lower.contains('automate')) {
      return isEn ? 'Robocall' : 'Automate';
    }
    return cat;
  }

  void _showDetailsBottomSheet(
    BuildContext context,
    RegionalThreatSummary effectiveSummary,
    bool isQuebec,
  ) {
    final l10n = AppLocalizations.of(context);
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return SafeArea(
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.85,
            ),
            child: Material(
              color: AppTheme.cardBg(isDark),
              shape: RoundedRectangleBorder(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                side: BorderSide(
                  color: AppTheme.borderColor(isDark),
                  width: 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.radar_rounded, color: AppTheme.accentOrange, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isQuebec
                                ? (isEn ? 'Quebec Scam Radar' : 'Radar des arnaques au Québec')
                                : (l10n?.regionalRadarTitle ?? (isEn ? 'Regional Scam Radar' : 'Radar Régional des Arnaques')),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isQuebec
                                ? (isEn ? 'CRTC & Loi 25 Vigilance' : 'Surveillance Loi 25 & CRTC')
                                : (isEn ? 'Telecom Vigilance Engine' : 'Moteur de vigilance télécom'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  isQuebec
                      ? (isEn
                          ? 'Live alerts for area codes and cities across Quebec (Montreal, Quebec City, Laval, Gatineau...).'
                          : 'Surveillance en direct des faux numéros ciblant les villes et indicatifs du Québec (Montréal, Québec, Laval, Gatineau...).')
                      : (l10n?.regionalRadarDesc ??
                          (isEn
                              ? 'Real-time alert monitoring by area codes.'
                              : 'Surveillance en direct des vagues de faux numéros par indicatif.')),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                  ),
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: effectiveSummary.regions.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 40,
                                  color: AppTheme.accentGreen.withValues(alpha: 0.7),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  isQuebec
                                      ? (isEn
                                          ? 'No active scam waves detected in Quebec cities.'
                                          : 'Aucune vague d\'arnaque active détectée dans les villes du Québec.')
                                      : (isEn ? 'No active alerts.' : 'Aucune alerte active.'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: effectiveSummary.regions.length,
                          separatorBuilder: (context, index) => Divider(
                            height: 1,
                            color: AppTheme.borderColor(isDark),
                          ),
                          itemBuilder: (ctx, index) {
                            final item = effectiveSummary.regions[index];
                            final isCritical = item.isCritical;
                            final isHigh = item.isHigh;
                            final badgeColor = isCritical
                                ? AppTheme.accentRed
                                : (isHigh ? AppTheme.accentOrange : AppTheme.accentGreen);

                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                              leading: Container(
                                width: 50,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: isDark ? 0.18 : 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: badgeColor.withValues(alpha: isDark ? 0.35 : 0.2),
                                    width: 1,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    item.areaCode,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      color: badgeColor,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ),
                              title: Text(
                                item.regionName,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${item.totalSpams} ${l10n?.regionalReportsCount ?? (isEn ? "reports • Type:" : "signalements • Type :")} ${_formatCategory(item.topCategory, isEn)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: isDark ? 0.18 : 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: badgeColor.withValues(alpha: 0.4), width: 1),
                                ),
                                child: Text(
                                  _formatAlertLevel(item.alertLevel, isEn),
                                  style: TextStyle(
                                    color: badgeColor,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 10,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 16),
                ShieldButton.primary(
                  onPressed: () => Navigator.pop(ctx),
                  fullWidth: true,
                  size: ShieldButtonSize.large,
                  label: l10n?.btnUnderstood ?? 'Compris',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  },
);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = ref.watch(authNotifierProvider);
    final regionalState = ref.watch(regionalComplianceProvider);
    final province = (user?.provinceOrState ?? regionalState.provinceOrState).trim().toUpperCase();
    final isQuebec = province == 'QC';

    final effectiveSummary = isQuebec ? summary.filterByQuebec() : summary.filterByProvince(province);
    final highest = effectiveSummary.highestAlert;
    if (highest == null) return const SizedBox.shrink();

    final isCritical = highest.isCritical;
    final isHigh = highest.isHigh;
    final alertColor = isCritical
        ? AppTheme.accentRed
        : (isHigh ? AppTheme.accentOrange : AppTheme.primaryColor);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _showDetailsBottomSheet(context, effectiveSummary, isQuebec),
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: alertColor.withValues(alpha: isDark ? 0.12 : 0.07),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: alertColor.withValues(alpha: isDark ? 0.35 : 0.25),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: alertColor.withValues(alpha: isDark ? 0.1 : 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: alertColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: alertColor.withValues(alpha: isDark ? 0.35 : 0.2),
                      width: 1,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      isCritical ? Icons.warning_amber_rounded : Icons.cell_tower_rounded,
                      color: alertColor,
                      size: 22,
                    ),
                  ),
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
                              isQuebec
                                  ? (isEn ? 'Quebec Alert • (${highest.areaCode})' : 'Alerte Québec • (${highest.areaCode})')
                                  : '${l10n?.regionalAlertPrefix ?? "Alerte Indicatif"} (${highest.areaCode})',
                              style: TextStyle(
                                color: alertColor,
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                letterSpacing: -0.2,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: alertColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _formatAlertLevel(highest.alertLevel, isEn),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        isQuebec
                            ? (isEn
                                ? 'Active scam wave targeting: ${highest.regionName}. Tap for details.'
                                : 'Vague d\'appels frauduleux ciblant : ${highest.regionName}. Touchez pour voir.')
                            : (l10n?.regionalWaveDesc(highest.regionName) ?? 'Vague active d\'appels frauduleux ciblant : ${highest.regionName}.'),
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                          fontWeight: FontWeight.w400,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 12,
                  color: alertColor.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

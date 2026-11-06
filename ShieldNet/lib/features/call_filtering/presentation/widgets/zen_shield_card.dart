import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';

/// Carte maîtresse de statut et de contrôle de la protection télécom
/// Conçue selon les standards d'ingénierie UI/UX (Linear / Apple HIG)
class ZenShieldCard extends StatefulWidget {
  final bool isActive;
  final bool isContactsOnly;
  final bool isNightWindow;
  final VoidCallback onToggleProtection;
  final VoidCallback onActivateProtection;

  const ZenShieldCard({
    super.key,
    required this.isActive,
    required this.isContactsOnly,
    required this.isNightWindow,
    required this.onToggleProtection,
    required this.onActivateProtection,
  });

  @override
  State<ZenShieldCard> createState() => _ZenShieldCardState();
}

class _ZenShieldCardState extends State<ZenShieldCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );

    // Halo d'impulsion GPU doux (0.95 -> 1.05 scale, 0.4 -> 0.0 opacity)
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _pulseController,
        curve: const Cubic(0.16, 1, 0.3, 1),
      ),
    );

    if (widget.isActive) {
      _pulseController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant ZenShieldCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) {
      if (widget.isActive) {
        _pulseController.repeat();
      } else {
        _pulseController.stop();
        _pulseController.reset();
      }
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final statusColor = widget.isActive
        ? (widget.isContactsOnly ? AppTheme.accentOrange : AppTheme.accentGreen)
        : AppTheme.accentRed;

    final titleText = widget.isActive
        ? (widget.isContactsOnly
            ? (l10n?.shieldStrictTitle ?? (isEn ? 'Strict Protection' : 'Protection Contacts Seuls'))
            : (l10n?.shieldProtected ?? (isEn ? 'You are protected' : 'Protection active')))
        : (l10n?.shieldInactive ?? (isEn ? 'Protection inactive' : 'Protection suspendue'));

    final descText = widget.isActive
        ? (widget.isContactsOnly
            ? (l10n?.shieldStrictDesc ?? (isEn ? 'Only your saved contacts are allowed to ring.' : 'Seuls vos contacts enregistrés sont autorisés à sonner.'))
            : (l10n?.shieldActiveDesc ?? (isEn ? 'ShieldNet automatically filters malicious calls.' : 'Les spams et numéros malveillants sont bloqués sans sonnerie.')))
        : (l10n?.shieldInactiveDesc ?? (isEn ? 'Enable filtering to block unwanted calls.' : 'Activez le filtrage pour rejeter automatiquement les appels frauduleux.'));

    final statusPillLabel = widget.isActive
        ? (widget.isContactsOnly
            ? (isEn ? 'CONTACTS ONLY' : 'CONTACTS SEULS')
            : (isEn ? 'LIVE SHIELD' : 'BOUCLIER ACTIF'))
        : (isEn ? 'PAUSED' : 'EN PAUSE');

    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = widget.isActive
        ? statusColor.withValues(alpha: isDark ? 0.35 : 0.25)
        : AppTheme.borderColor(isDark);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: (widget.isActive ? statusColor : Colors.black).withValues(alpha: isDark ? 0.12 : 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Ligne d'accent supérieure de statut (2px de repère sémantique)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              height: 3,
              color: statusColor,
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Rangée de statut supérieure : Badge d'état + Commutateur ergonomique
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Icône avec halo GPU pulsé
                    SizedBox(
                      width: 52,
                      height: 52,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (widget.isActive && !reduceMotion)
                            AnimatedBuilder(
                              animation: _pulseAnimation,
                              builder: (context, child) {
                                return Transform.scale(
                                  scale: 1.0 + (_pulseAnimation.value * 0.25),
                                  child: Opacity(
                                    opacity: (1.0 - _pulseAnimation.value) * 0.5,
                                    child: Container(
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: statusColor,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: isDark ? 0.18 : 0.12),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: statusColor.withValues(alpha: isDark ? 0.4 : 0.25),
                                width: 1.2,
                              ),
                            ),
                            child: Center(
                              child: Icon(
                                widget.isActive
                                    ? (widget.isContactsOnly ? Icons.verified_user_rounded : Icons.shield_rounded)
                                    : Icons.shield_outlined,
                                color: statusColor,
                                size: 26,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Titre, sous-titre et pill sémantique
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  titleText,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    letterSpacing: -0.3,
                                    color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Pill de statut officiel
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: isDark ? 0.2 : 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: statusColor.withValues(alpha: isDark ? 0.4 : 0.25),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: statusColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      statusPillLabel,
                                      style: TextStyle(
                                        color: statusColor,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.isActive
                                ? (isEn ? 'Real-time filtering active' : 'Filtrage temps réel en cours')
                                : (isEn ? 'Calls are not filtered' : 'Les appels ne sont pas filtrés'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),

                    // Commutateur interactif avec zone tactile accessible
                    Semantics(
                      label: titleText,
                      toggled: widget.isActive,
                      child: SizedBox(
                        width: 52,
                        height: 48,
                        child: Center(
                          child: Switch.adaptive(
                            value: widget.isActive,
                            activeThumbColor: Colors.white,
                            activeTrackColor: AppTheme.accentGreen,
                            inactiveThumbColor: isDark ? Colors.grey[400] : Colors.grey[600],
                            inactiveTrackColor: isDark ? AppTheme.surfaceSubtleDark : AppTheme.surfaceSubtleLight,
                            onChanged: (val) {
                              HapticFeedback.mediumImpact();
                              if (!widget.isActive) {
                                widget.onActivateProtection();
                              } else {
                                widget.onToggleProtection();
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),
                Divider(
                  height: 1,
                  color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
                ),
                const SizedBox(height: 12),

                // Description fonctionnelle
                Text(
                  descText,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w400,
                    color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                  ),
                ),

                // Badges d'options actives (Mode Nuit, Contacts Uniquement)
                if (widget.isNightWindow || widget.isContactsOnly) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (widget.isNightWindow)
                        _buildStatusChip(
                          icon: Icons.bedtime_rounded,
                          label: l10n?.nightShieldActiveBadge ?? 'Bouclier Nocturne actif',
                          color: AppTheme.primaryColor,
                          isDark: isDark,
                        ),
                      if (widget.isContactsOnly)
                        _buildStatusChip(
                          icon: Icons.contacts_rounded,
                          label: l10n?.settingContactsOnly ?? 'Mode Contacts Uniquement',
                          color: AppTheme.accentOrange,
                          isDark: isDark,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.15 : 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.35 : 0.22),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

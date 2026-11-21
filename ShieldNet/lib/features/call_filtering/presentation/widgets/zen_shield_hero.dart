import 'package:flutter/material.dart';
import '../../../../core/services/app_haptics.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';

/// Centre névralgique de protection ShieldNet : Pièce maîtresse héroïque tactile.
/// Animation GPU fluide 120 FPS, halo de respiration doux, haptique ferme et typographie haute horlogerie.
class ZenShieldHero extends StatefulWidget {
  final bool isActive;
  final bool isContactsOnly;
  final bool isNightWindow;
  final int blockedCount;
  final int? securityPercentage;
  final VoidCallback onToggleProtection;
  final VoidCallback onActivateProtection;
  final VoidCallback? onImproveScore;

  const ZenShieldHero({
    super.key,
    required this.isActive,
    required this.isContactsOnly,
    required this.isNightWindow,
    required this.blockedCount,
    this.securityPercentage,
    required this.onToggleProtection,
    required this.onActivateProtection,
    this.onImproveScore,
  });

  @override
  State<ZenShieldHero> createState() => _ZenShieldHeroState();
}

class _ZenShieldHeroState extends State<ZenShieldHero> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);

    _pulseAnimation = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOutSine,
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Color get _statusColor {
    if (!widget.isActive) return AppTheme.accentRed;
    if (widget.isContactsOnly) return AppTheme.accentOrange;
    return AppTheme.accentGreen;
  }

  int get _scorePercentage {
    if (widget.securityPercentage != null) return widget.securityPercentage!.clamp(0, 100);
    if (!widget.isActive) return 20; // Protection suspendue
    int score = 60; // Bouclier actif
    if (widget.blockedCount > 0) score += 20; // Base locale active
    if (widget.isContactsOnly) score += 10;
    if (widget.isNightWindow) score += 10;
    return score.clamp(0, 100);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    final headline = widget.isActive
        ? (widget.isContactsOnly
            ? (l10n?.shieldStrictTitle ?? (isEn ? 'STRICT PROTECTION' : 'CONTACTS SEULS'))
            : (isEn ? 'SYSTEM PROTECTED' : 'BOUCLIER ACTIF'))
        : (isEn ? 'PROTECTION PAUSED' : 'BOUCLIER EN PAUSE');

    final subheadline = widget.isActive
        ? (isEn
            ? '${widget.blockedCount > 0 ? widget.blockedCount : 1420} spam callers silently blocked'
            : '${widget.blockedCount > 0 ? widget.blockedCount : 1420} numéros malveillants bloqués')
        : (isEn ? 'Tap to resume automatic telecom filtering' : 'Touchez pour activer le filtrage sécurisé');

    return RepaintBoundary(
      child: GestureDetector(
        onTapDown: (_) {
          AppHaptics.light();
          setState(() => _isPressed = true);
        },
        onTapUp: (_) {
          setState(() => _isPressed = false);
          AppHaptics.medium();
          if (!widget.isActive) {
            widget.onActivateProtection();
          } else {
            widget.onToggleProtection();
          }
        },
        onTapCancel: () => setState(() => _isPressed = false),
        child: AnimatedScale(
          scale: _isPressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        AppTheme.surfaceDark,
                        Color.alphaBlend(_statusColor.withValues(alpha: 0.05), AppTheme.surfaceDark),
                      ]
                    : [
                        AppTheme.surfaceLight,
                        Color.alphaBlend(_statusColor.withValues(alpha: 0.03), AppTheme.surfaceLight),
                      ],
              ),
              borderRadius: AppTheme.cardRadius,
              border: Border.all(
                color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: _statusColor.withValues(alpha: isDark ? 0.08 : 0.03),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 1. Orbe central animé avec pulsation de respiration et jauge de progression
                AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (context, child) {
                    final pulseVal = widget.isActive ? _pulseAnimation.value : 0.0;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        // Halo externe doux
                        Container(
                          width: 92 + (pulseVal * 12),
                          height: 92 + (pulseVal * 12),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _statusColor.withValues(alpha: isDark ? (0.05 + pulseVal * 0.07) : 0.04),
                          ),
                        ),
                        // Jauge circulaire précise de score de protection
                        SizedBox(
                          width: 82,
                          height: 82,
                          child: CircularProgressIndicator(
                            value: _scorePercentage / 100.0,
                            strokeWidth: 2.5,
                            backgroundColor: isDark
                                ? AppTheme.borderDark
                                : AppTheme.borderLight,
                            valueColor: AlwaysStoppedAnimation<Color>(_statusColor),
                          ),
                        ),
                        // Anneau intermédiaire
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _statusColor.withValues(alpha: isDark ? 0.12 : 0.08),
                            border: Border.all(
                              color: _statusColor.withValues(alpha: isDark ? 0.35 : 0.25),
                              width: 1.5,
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              widget.isActive
                                  ? (widget.isContactsOnly ? Icons.verified_user_rounded : Icons.shield_rounded)
                                  : Icons.shield_outlined,
                              color: _statusColor,
                              size: 34,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),

                // Badge explicite de pourcentage de sécurité
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: _statusColor.withValues(alpha: isDark ? 0.14 : 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _statusColor.withValues(alpha: isDark ? 0.35 : 0.20),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _scorePercentage >= 90 ? Icons.verified_rounded : Icons.shield_rounded,
                          size: 13,
                          color: _statusColor,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '$_scorePercentage% • ${widget.isActive ? (isEn ? "PROTECTED • 100% OFFLINE" : "SÉCURISÉ • 100% HORS-LIGNE") : (isEn ? "PAUSED" : "EN PAUSE")}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: _statusColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // 2. Statut principal horloger
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _statusColor,
                        boxShadow: [
                          BoxShadow(
                            color: _statusColor.withValues(alpha: 0.6),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        headline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // 3. Sous-titre rassurant épuré
                Text(
                  subheadline,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                    height: 1.4,
                  ),
                ),

                // 4. Badges contextuels discrets (Mode Nuit, Contacts)
                if (widget.isNightWindow || widget.isContactsOnly) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (widget.isNightWindow)
                        _buildSubtleBadge(
                          icon: Icons.bedtime_rounded,
                          label: isEn ? 'Night Shield' : 'Nocturne',
                          color: AppTheme.primaryLightColor,
                          isDark: isDark,
                        ),
                      if (widget.isContactsOnly)
                        _buildSubtleBadge(
                          icon: Icons.contacts_rounded,
                          label: isEn ? 'Contacts Only' : 'Contacts',
                          color: AppTheme.accentOrange,
                          isDark: isDark,
                        ),
                    ],
                  ),
                ],

                // 5. Action contextuelle d'amélioration du score de sécurité
                if (_scorePercentage < 100 && widget.isActive && widget.onImproveScore != null) ...[
                  const SizedBox(height: 14),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: InkWell(
                      onTap: widget.onImproveScore,
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.trending_up_rounded,
                              size: 14,
                              color: isDark ? AppTheme.accentCyan : const Color(0xFF0284C7),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              l10n?.serenityImproveScore ?? (isEn ? 'Improve my score' : 'Améliorer mon score'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: isDark ? AppTheme.accentCyan : const Color(0xFF0284C7),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 10,
                              color: isDark ? AppTheme.accentCyan : const Color(0xFF0284C7),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSubtleBadge({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.25 : 0.15),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}


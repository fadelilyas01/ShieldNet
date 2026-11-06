import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum ShieldBadgeVariant {
  neutral,
  success,
  warning,
  danger,
  primary,
  cyan,
}

/// Badge sémantique unifié pour l'application ShieldNet.
/// Éradique la dispersion des styles de badges (rayons arbitraires, paddings hétérogènes).
/// Conforme à la charte graphique Linear / Apple HIG et respecte la grille de tokens.
class ShieldBadge extends StatelessWidget {
  final String label;
  final Widget? icon;
  final ShieldBadgeVariant variant;
  final Color? customColor;
  final EdgeInsetsGeometry padding;

  const ShieldBadge({
    super.key,
    required this.label,
    this.icon,
    this.variant = ShieldBadgeVariant.neutral,
    this.customColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = customColor ?? _resolveColor();

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.09),
        borderRadius: AppTheme.badgeRadius,
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.32 : 0.22),
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (icon != null) ...[
            icon!,
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: color,
                letterSpacing: 0.3,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Color _resolveColor() {
    switch (variant) {
      case ShieldBadgeVariant.success:
        return AppTheme.accentGreen;
      case ShieldBadgeVariant.warning:
        return AppTheme.accentOrange;
      case ShieldBadgeVariant.danger:
        return AppTheme.accentRed;
      case ShieldBadgeVariant.primary:
        return AppTheme.primaryLightColor;
      case ShieldBadgeVariant.cyan:
        return AppTheme.accentCyan;
      case ShieldBadgeVariant.neutral:
        return const Color(0xFF94A3B8);
    }
  }
}

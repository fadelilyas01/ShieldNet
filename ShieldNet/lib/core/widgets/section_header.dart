import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// En-tête de section standardisé pour l'ensemble des pages de ShieldNet.
/// Garantit l'harmonie typographique (11px, Bold uppercase, letterSpacing 1.0)
/// et respecte la grille 8pt ainsi que l'accessibilité WCAG AA (Semantics header).
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.only(left: 4, bottom: 8, top: 12),
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = AppTheme.textSecondary(isDark);

    return Semantics(
      header: true,
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                title.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: textColor,
                  letterSpacing: 1.0,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Carte standardisée conforme aux spécifications Material Design & Apple HIG.
/// Assure que les composants interactifs (ListTile, InkWell) peignent directement
/// sur une surface Material native sans être masqués par un DecoratedBox intermédiaire.
class ShieldCard extends StatelessWidget {
  final Widget? child;
  final List<Widget>? children;
  final Color? customBg;
  final Color? customBorderColor;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;
  final Clip clipBehavior;

  const ShieldCard({
    super.key,
    this.child,
    this.children,
    this.customBg,
    this.customBorderColor,
    this.margin,
    this.padding,
    this.clipBehavior = Clip.antiAlias,
  }) : assert(child != null || children != null, 'Either child or children must be provided');

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = customBg ?? AppTheme.cardBg(isDark);
    final border = customBorderColor ?? AppTheme.borderColor(isDark);

    Widget content = child ?? Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children!,
    );

    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: AppTheme.cardRadius,
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFF64748B).withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: AppTheme.cardRadius,
          side: BorderSide(color: border, width: 1.0),
        ),
        clipBehavior: clipBehavior,
        child: content,
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../sms_inspector/presentation/pages/sms_inspector_page.dart';

/// Capsule d'actions rapides ultra-épurée (Standard Linear / Raycast).
/// Remplacement des cartes épaisses par une capsule tactile unifiée à deux volets avec retour haptique.
class ActionCapsuleBar extends StatelessWidget {
  final VoidCallback onVerifyNumber;

  const ActionCapsuleBar({
    super.key,
    required this.onVerifyNumber,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    final checkTitle = l10n?.actionCheckNumber ?? (isEn ? 'Verify Number' : 'Vérifier Numéro');
    final smsTitle = l10n?.actionSmsInspector ?? (isEn ? 'SMS Inspector' : 'Inspecteur SMS');

    return Container(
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
      child: IntrinsicHeight(
        child: Row(
          children: [
            // Volet 1 : Vérification d'un numéro
            Expanded(
              child: _CapsuleButton(
                icon: Icons.search_rounded,
                iconColor: AppTheme.primaryLightColor,
                label: checkTitle,
                isDark: isDark,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onVerifyNumber();
                },
              ),
            ),

            // Séparateur vertical hairline
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
            ),

            // Volet 2 : Inspecteur SMS
            Expanded(
              child: _CapsuleButton(
                icon: Icons.mark_email_read_rounded,
                iconColor: AppTheme.accentCyan,
                label: smsTitle,
                isDark: isDark,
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
        ),
      ),
    );
  }
}

class _CapsuleButton extends StatefulWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final bool isDark;
  final VoidCallback onTap;

  const _CapsuleButton({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.isDark,
    required this.onTap,
  });

  @override
  State<_CapsuleButton> createState() => _CapsuleButtonState();
}

class _CapsuleButtonState extends State<_CapsuleButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) {
        setState(() => _isPressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _isPressed = false),
      child: AnimatedScale(
        scale: _isPressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: Container(
          color: Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, color: widget.iconColor, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: widget.isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                    ),
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

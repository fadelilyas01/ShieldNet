import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import 'google_logo.dart';

/// Bouton d'authentification Google conçu selon les directives officielles Google Material 3
/// et durci contre le spam de clics (Debounce & Anti-Double Tap).
class GoogleSignInButton extends StatefulWidget {
  final FutureOr<void> Function()? onPressed;
  final bool isLoading;
  final String? text;
  final double height;

  const GoogleSignInButton({
    super.key,
    required this.onPressed,
    this.isLoading = false,
    this.text,
    this.height = 50,
  });

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  bool _isDebounceLocked = false;
  Timer? _lockTimer;

  @override
  void dispose() {
    _lockTimer?.cancel();
    super.dispose();
  }

  void _handleTap() {
    if (widget.isLoading || _isDebounceLocked || widget.onPressed == null) return;

    setState(() {
      _isDebounceLocked = true;
    });

    HapticFeedback.lightImpact();
    widget.onPressed!();

    _lockTimer?.cancel();
    _lockTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() {
          _isDebounceLocked = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final buttonText = widget.text ?? (isEn ? 'Continue with Google' : 'Continuer avec Google');

    final bgColor = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);
    final textColor = isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight;
    final isInteractive = widget.onPressed != null && !widget.isLoading && !_isDebounceLocked;

    return Semantics(
      button: true,
      enabled: isInteractive,
      label: buttonText,
      child: SizedBox(
        height: widget.height < 48 ? 48 : widget.height,
        width: double.infinity,
        child: Material(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: isInteractive ? _handleTap : null,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: widget.isLoading
                  ? Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Theme.of(context).primaryColor,
                        ),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const GoogleLogo(size: 22),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            buttonText,
                            style: TextStyle(
                              color: textColor,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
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

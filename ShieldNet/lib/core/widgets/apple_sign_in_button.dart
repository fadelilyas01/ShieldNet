import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Bouton officiel Sign in with Apple conforme aux directives Apple Human Interface Guidelines (HIG)
/// et durci contre le spam de clics (Debounce & Anti-Double Tap).
class AppleSignInButton extends StatefulWidget {
  final FutureOr<void> Function()? onPressed;
  final bool isLoading;
  final String? text;
  final double height;

  const AppleSignInButton({
    super.key,
    required this.onPressed,
    this.isLoading = false,
    this.text,
    this.height = 50,
  });

  @override
  State<AppleSignInButton> createState() => _AppleSignInButtonState();
}

class _AppleSignInButtonState extends State<AppleSignInButton> {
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
    final buttonText = widget.text ?? (isEn ? 'Continue with Apple' : 'Continuer avec Apple');

    // Apple HIG Standard : Bouton noir sur fond clair, bouton blanc sur fond sombre
    final bgColor = isDark ? Colors.white : Colors.black;
    final fgColor = isDark ? Colors.black : Colors.white;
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
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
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
                          color: fgColor,
                        ),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.apple,
                          size: 24,
                          color: fgColor,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            buttonText,
                            style: TextStyle(
                              color: fgColor,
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

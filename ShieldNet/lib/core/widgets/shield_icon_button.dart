import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shieldnet/core/utils/logger.dart';
import '../theme/app_theme.dart';
import '../error/user_friendly_error.dart';

/// Bouton d'icône sécurisé et ergonomique (Zero-Crash & Fitts' Law).
/// Garantit une cible tactile minimale de 48x48 dp, intègre l'anti-spam de clics,
/// le retour haptique, la description d'accessibilité (Semantics/Tooltip) et la gestion asynchrone sans plantage.
class ShieldIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final FutureOr<void> Function()? onPressed;
  final Color? color;
  final Color? backgroundColor;
  final double iconSize;
  final double targetSize;
  final Duration debounceDuration;
  final void Function(dynamic error)? onError;

  const ShieldIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.backgroundColor,
    this.iconSize = 22.0,
    this.targetSize = 48.0,
    this.debounceDuration = const Duration(milliseconds: 550),
    this.onError,
  });

  @override
  State<ShieldIconButton> createState() => _ShieldIconButtonState();
}

class _ShieldIconButtonState extends State<ShieldIconButton> {
  bool _isExecuting = false;
  bool _isLocked = false;
  Timer? _lockTimer;

  @override
  void dispose() {
    _lockTimer?.cancel();
    super.dispose();
  }

  bool get _isInteractive => widget.onPressed != null && !_isExecuting && !_isLocked;

  Future<void> _handleTap() async {
    if (!_isInteractive) return;

    setState(() {
      _isLocked = true;
    });

    HapticFeedback.selectionClick();

    try {
      final res = widget.onPressed!();
      if (res is Future) {
        if (mounted) setState(() => _isExecuting = true);
        await res;
      }
    } catch (e, stack) {
      AppLogger.log('[ShieldIconButton] Exception lors du clic sur "${widget.tooltip}": $e\n$stack');
      if (mounted) {
        if (widget.onError != null) {
          widget.onError!(e);
        } else {
          final isEn = Localizations.localeOf(context).languageCode == 'en';
          final friendly = UserFriendlyError.from(e, isEn: isEn);
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(friendly.toToastString()),
              behavior: SnackBarBehavior.floating,
              backgroundColor: AppTheme.accentRed,
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isExecuting = false);
      }
      _lockTimer?.cancel();
      _lockTimer = Timer(widget.debounceDuration, () {
        if (mounted) {
          setState(() => _isLocked = false);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final effectiveColor = widget.color ?? (isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight);

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        enabled: _isInteractive,
        child: SizedBox(
          width: widget.targetSize < 48.0 ? 48.0 : widget.targetSize,
          height: widget.targetSize < 48.0 ? 48.0 : widget.targetSize,
          child: Material(
            color: widget.backgroundColor ?? Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _isInteractive ? _handleTap : null,
              child: Center(
                child: _isExecuting
                    ? SizedBox(
                        width: widget.iconSize * 0.8,
                        height: widget.iconSize * 0.8,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.0,
                          valueColor: AlwaysStoppedAnimation<Color>(effectiveColor),
                        ),
                      )
                    : Icon(
                        widget.icon,
                        size: widget.iconSize,
                        color: _isInteractive ? effectiveColor : effectiveColor.withValues(alpha: 0.4),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

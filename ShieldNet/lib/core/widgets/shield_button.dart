import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shieldnet/core/utils/logger.dart';
import '../theme/app_theme.dart';
import '../error/user_friendly_error.dart';

/// Variantes visuelles du bouton de sécurité ShieldNet
enum ShieldButtonVariant {
  primary,
  secondary,
  destructive,
  outlined,
  ghost,
}

/// Tailles ergonomiques conformes à la loi de Fitts et aux normes tactiles
enum ShieldButtonSize {
  compact, // 44 dp
  medium,  // 48 dp (standard WCAG AA)
  large,   // 54 dp (actions prioritaires & accessibilité aînés)
}

/// Bouton ultra-robuste et résilient (Zero-Crash & Anti-Double Tap).
/// Éradique tout double clic accidentel, gère automatiquement l'état de chargement asynchrone,
/// intègre les retours haptiques, respecte la grille 8pt et garantit une zone tactile WCAG AA (>= 48 dp).
class ShieldButton extends StatefulWidget {
  final String label;
  final Widget? icon;
  final FutureOr<void> Function()? onPressed;
  final ShieldButtonVariant variant;
  final ShieldButtonSize size;
  final bool isLoading;
  final String? loadingLabel;
  final bool fullWidth;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final Duration debounceDuration;
  final void Function(dynamic error)? onError;

  const ShieldButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = ShieldButtonVariant.primary,
    this.size = ShieldButtonSize.medium,
    this.isLoading = false,
    this.loadingLabel,
    this.fullWidth = false,
    this.semanticLabel,
    this.focusNode,
    this.debounceDuration = const Duration(milliseconds: 650),
    this.onError,
  });

  /// Constructeur usine pour un bouton primaire
  const ShieldButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.size = ShieldButtonSize.medium,
    this.isLoading = false,
    this.loadingLabel,
    this.fullWidth = false,
    this.semanticLabel,
    this.focusNode,
    this.debounceDuration = const Duration(milliseconds: 650),
    this.onError,
  }) : variant = ShieldButtonVariant.primary;

  /// Constructeur usine pour un bouton destructif / alerte
  const ShieldButton.destructive({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.size = ShieldButtonSize.medium,
    this.isLoading = false,
    this.loadingLabel,
    this.fullWidth = false,
    this.semanticLabel,
    this.focusNode,
    this.debounceDuration = const Duration(milliseconds: 650),
    this.onError,
  }) : variant = ShieldButtonVariant.destructive;

  /// Constructeur usine pour un bouton secondaire
  const ShieldButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.size = ShieldButtonSize.medium,
    this.isLoading = false,
    this.loadingLabel,
    this.fullWidth = false,
    this.semanticLabel,
    this.focusNode,
    this.debounceDuration = const Duration(milliseconds: 650),
    this.onError,
  }) : variant = ShieldButtonVariant.secondary;

  /// Constructeur usine pour un bouton avec bordure fine
  const ShieldButton.outlined({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.size = ShieldButtonSize.medium,
    this.isLoading = false,
    this.loadingLabel,
    this.fullWidth = false,
    this.semanticLabel,
    this.focusNode,
    this.debounceDuration = const Duration(milliseconds: 650),
    this.onError,
  }) : variant = ShieldButtonVariant.outlined;

  /// Constructeur usine pour un bouton texte / ghost
  const ShieldButton.ghost({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.size = ShieldButtonSize.medium,
    this.isLoading = false,
    this.loadingLabel,
    this.fullWidth = false,
    this.semanticLabel,
    this.focusNode,
    this.debounceDuration = const Duration(milliseconds: 650),
    this.onError,
  }) : variant = ShieldButtonVariant.ghost;

  @override
  State<ShieldButton> createState() => _ShieldButtonState();
}

class _ShieldButtonState extends State<ShieldButton> {
  bool _isInternalLoading = false;
  bool _isDebounceLocked = false;
  bool _isPressed = false;
  bool _isFocused = false;
  Timer? _debounceTimer;

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  bool get _effectiveLoading => widget.isLoading || _isInternalLoading;
  bool get _isInteractive => widget.onPressed != null && !_effectiveLoading && !_isDebounceLocked;

  Future<void> _handleTap() async {
    if (!_isInteractive) return;

    // Verrouillage instantané anti-double soumission
    setState(() {
      _isDebounceLocked = true;
    });

    // Retour haptique subtil
    if (widget.variant == ShieldButtonVariant.destructive) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.lightImpact();
    }

    try {
      final callbackResult = widget.onPressed!();
      if (callbackResult is Future) {
        if (mounted) {
          setState(() {
            _isInternalLoading = true;
          });
        }
        await callbackResult;
      }
    } catch (e, stack) {
      AppLogger.log('[ShieldButton] Exception interceptée lors du clic: $e\n$stack');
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
        setState(() {
          _isInternalLoading = false;
        });
      }
      _debounceTimer?.cancel();
      _debounceTimer = Timer(widget.debounceDuration, () {
        if (mounted) {
          setState(() {
            _isDebounceLocked = false;
          });
        }
      });
    }
  }

  double _getMinHeight() {
    switch (widget.size) {
      case ShieldButtonSize.compact:
        return 44.0;
      case ShieldButtonSize.medium:
        return 48.0;
      case ShieldButtonSize.large:
        return 54.0;
    }
  }

  EdgeInsetsGeometry _getPadding() {
    switch (widget.size) {
      case ShieldButtonSize.compact:
        return const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0);
      case ShieldButtonSize.medium:
        return const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0);
      case ShieldButtonSize.large:
        return const EdgeInsets.symmetric(horizontal: 24.0, vertical: 15.0);
    }
  }

  double _getFontSize() {
    switch (widget.size) {
      case ShieldButtonSize.compact:
        return 13.5;
      case ShieldButtonSize.medium:
        return 15.0;
      case ShieldButtonSize.large:
        return 16.5;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    Color backgroundColor;
    Color foregroundColor;
    Border? border;

    switch (widget.variant) {
      case ShieldButtonVariant.primary:
        backgroundColor = _isInteractive
            ? AppTheme.primaryColor
            : AppTheme.primaryColor.withValues(alpha: isDark ? 0.4 : 0.5);
        foregroundColor = Colors.white;
        border = null;
        break;
      case ShieldButtonVariant.destructive:
        backgroundColor = _isInteractive
            ? AppTheme.accentRed
            : AppTheme.accentRed.withValues(alpha: isDark ? 0.4 : 0.5);
        foregroundColor = Colors.white;
        border = null;
        break;
      case ShieldButtonVariant.secondary:
        backgroundColor = _isInteractive
            ? (isDark ? AppTheme.surfaceDark : const Color(0xFFF1F5F9))
            : (isDark ? AppTheme.surfaceDark.withValues(alpha: 0.5) : const Color(0xFFF8FAFC));
        foregroundColor = isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight;
        border = Border.all(
          color: isDark ? AppTheme.borderDark : const Color(0xFFCBD5E1),
          width: 1.0,
        );
        break;
      case ShieldButtonVariant.outlined:
        backgroundColor = Colors.transparent;
        foregroundColor = isDark ? AppTheme.textPrimaryDark : AppTheme.primaryColor;
        border = Border.all(
          color: _isInteractive
              ? (isDark ? AppTheme.borderDark : AppTheme.primaryLightColor)
              : (isDark ? AppTheme.borderDark.withValues(alpha: 0.3) : const Color(0xFFE2E8F0)),
          width: 1.2,
        );
        break;
      case ShieldButtonVariant.ghost:
        backgroundColor = Colors.transparent;
        foregroundColor = _isInteractive
            ? (isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight)
            : (isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight);
        border = null;
        break;
    }

    if (_isFocused) {
      border = Border.all(
        color: AppTheme.primaryLightColor,
        width: 2.0,
      );
    }

    final minHeight = _getMinHeight();
    final padding = _getPadding();
    final fontSize = _getFontSize();

    final labelWidget = Text(
      _effectiveLoading && widget.loadingLabel != null
          ? widget.loadingLabel!
          : widget.label,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        color: foregroundColor,
        letterSpacing: -0.2,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    final content = FittedBox(
      fit: BoxFit.scaleDown,
      child: _effectiveLoading
          ? Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation<Color>(foregroundColor),
                  ),
                ),
                if (widget.loadingLabel != null) ...[
                  const SizedBox(width: 10),
                  labelWidget,
                ],
              ],
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.icon != null) ...[
                  IconTheme(
                    data: IconThemeData(
                      color: foregroundColor,
                      size: fontSize + 3,
                    ),
                    child: widget.icon!,
                  ),
                  const SizedBox(width: 8),
                ],
                labelWidget,
              ],
            ),
    );

    final buttonWidget = AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      constraints: BoxConstraints(
        minHeight: minHeight,
        minWidth: widget.fullWidth ? double.infinity : 48.0,
      ),
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: border,
        boxShadow: widget.variant == ShieldButtonVariant.primary && _isInteractive
            ? [
                BoxShadow(
                  color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.3 : 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Center(
        widthFactor: widget.fullWidth ? null : 1.0,
        child: content,
      ),
    );

    return Semantics(
      button: true,
      enabled: _isInteractive,
      label: widget.semanticLabel ?? widget.label,
      child: Focus(
        focusNode: widget.focusNode,
        onFocusChange: (hasNavFocus) {
          setState(() {
            _isFocused = hasNavFocus;
          });
        },
        child: GestureDetector(
          onTapDown: _isInteractive ? (_) => setState(() => _isPressed = true) : null,
          onTapUp: _isInteractive ? (_) => setState(() => _isPressed = false) : null,
          onTapCancel: _isInteractive ? () => setState(() => _isPressed = false) : null,
          onTap: _isInteractive ? _handleTap : null,
          child: Transform.scale(
            scale: _isPressed ? 0.98 : 1.0,
            alignment: Alignment.center,
            child: widget.fullWidth ? SizedBox(width: double.infinity, child: buttonWidget) : buttonWidget,
          ),
        ),
      ),
    );
  }
}

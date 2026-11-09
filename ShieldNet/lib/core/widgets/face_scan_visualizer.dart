import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import '../services/app_haptics.dart';
import '../theme/app_theme.dart';
import 'shield_button.dart';

/// Statuts d'authentification biométrique pour l'indicateur d'interface
enum FaceScanStatus {
  idle,
  scanning,
  success,
  failed,
}

/// Alias moderne pour la clarté du code
typedef BiometricScanStatus = FaceScanStatus;

/// Indicateur Biométrique Épuré et Adaptatif (Standard Senior Engineering / Apple HIG & Material 3)
///
/// Remplace définitivement les clichés d'illustrations artificielles (réticules HUD de jeu vidéo,
/// faisceaux laser et coins dessinés) au profit d'un design biométrique authentique, sobre et tactile.
/// S'adapte dynamiquement au matériel : Empreinte Digitale (Samsung S24, Pixel) ou Reconnaissance Faciale (Face ID).
class FaceScanVisualizer extends StatefulWidget {
  final FaceScanStatus status;
  final VoidCallback? onTriggerScan;
  final VoidCallback? onFallbackToPassword;
  final bool isEn;
  final double size;
  final BiometricType? biometricType;

  const FaceScanVisualizer({
    super.key,
    required this.status,
    this.onTriggerScan,
    this.onFallbackToPassword,
    this.isEn = false,
    this.size = 140.0,
    this.biometricType,
  });

  @override
  State<FaceScanVisualizer> createState() => _FaceScanVisualizerState();
}

class _FaceScanVisualizerState extends State<FaceScanVisualizer> with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _pulseAnimation;

  bool get _isFingerprint => widget.biometricType == BiometricType.fingerprint;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    // Micro-interaction de respiration subtile pendant la vérification active (GPU-friendly)
    _pulseAnimation = Tween<double>(begin: 0.97, end: 1.03).animate(
      CurvedAnimation(
        parent: _animController,
        curve: Curves.easeInOutCubic,
      ),
    );

    if (widget.status == FaceScanStatus.scanning) {
      _animController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant FaceScanVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.status != oldWidget.status) {
      if (widget.status == FaceScanStatus.success) {
        AppHaptics.success();
      } else if (widget.status == FaceScanStatus.failed) {
        AppHaptics.error();
      } else if (widget.status == FaceScanStatus.scanning) {
        AppHaptics.light();
      }
    }
    if (widget.status == FaceScanStatus.scanning) {
      if (!_animController.isAnimating) {
        _animController.repeat(reverse: true);
      }
    } else {
      if (_animController.isAnimating) {
        _animController.stop();
        _animController.reset();
      }
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Color _getStatusColor() {
    switch (widget.status) {
      case FaceScanStatus.scanning:
        return AppTheme.primaryColor;
      case FaceScanStatus.success:
        return const Color(0xFF10B981); // Émeraude Confiance (Succès)
      case FaceScanStatus.failed:
        return const Color(0xFFEF4444); // Rouge Vigilance (Échec)
      case FaceScanStatus.idle:
        return AppTheme.primaryColor;
    }
  }

  String _getStatusTitle() {
    final isEn = widget.isEn;
    if (_isFingerprint) {
      switch (widget.status) {
        case FaceScanStatus.scanning:
          return isEn ? 'Verifying Fingerprint...' : 'Vérification de l\'Empreinte...';
        case FaceScanStatus.success:
          return isEn ? 'Fingerprint Recognized' : 'Empreinte Reconnue';
        case FaceScanStatus.failed:
          return isEn ? 'Fingerprint Not Recognized' : 'Empreinte Non Reconnue';
        case FaceScanStatus.idle:
          return isEn ? 'Unlock with Fingerprint' : 'Déverrouillage par Empreinte';
      }
    }

    switch (widget.status) {
      case FaceScanStatus.scanning:
        return isEn ? 'Scanning Face...' : 'Reconnaissance Faciale...';
      case FaceScanStatus.success:
        return isEn ? 'Face Verified' : 'Visage Authentifié';
      case FaceScanStatus.failed:
        return isEn ? 'Face Not Recognized' : 'Visage Non Reconnu';
      case FaceScanStatus.idle:
        return isEn ? 'Face ID Ready' : 'Reconnaissance Faciale Prête';
    }
  }

  String _getStatusSubtitle() {
    final isEn = widget.isEn;
    if (_isFingerprint) {
      switch (widget.status) {
        case FaceScanStatus.scanning:
          return isEn
              ? 'Hold your finger on the sensor'
              : 'Maintenez votre doigt sur le capteur...';
        case FaceScanStatus.success:
          return isEn
              ? 'Identity confirmed. Unlocking securely...'
              : 'Identité certifiée. Déverrouillage sécurisé...';
        case FaceScanStatus.failed:
          return isEn
              ? 'Sensor could not read your finger. Please retry or enter password.'
              : 'Empreinte non reconnue. Réessayez ou utilisez le mot de passe.';
        case FaceScanStatus.idle:
          return isEn
              ? 'Touch the fingerprint sensor or tap here to unlock'
              : 'Posez votre doigt sur le capteur ou appuyez ici';
      }
    }

    switch (widget.status) {
      case FaceScanStatus.scanning:
        return isEn
            ? 'Position your face in front of the screen'
            : 'Regardez l\'écran pour déverrouiller votre session';
      case FaceScanStatus.success:
        return isEn
            ? 'Identity confirmed. Unlocking...'
            : 'Identité certifiée. Déverrouillage sécurisé...';
      case FaceScanStatus.failed:
        return isEn
            ? 'Check lighting and try again, or enter your password.'
            : 'Vérifiez la luminosité et réessayez, ou utilisez le mot de passe.';
      case FaceScanStatus.idle:
        return isEn
            ? 'Tap the button below to scan your face'
            : 'Appuyez pour vérifier votre identité faciale';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final statusColor = _getStatusColor();
    final isInteractive = widget.onTriggerScan != null && widget.status != FaceScanStatus.scanning;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Badge Biométrique Circulaire Épuré (Anti-Dessin / Anti-Slop)
        Center(
          child: AnimatedBuilder(
            animation: _animController,
            builder: (context, child) {
              final scale = widget.status == FaceScanStatus.scanning
                  ? _pulseAnimation.value
                  : (widget.status == FaceScanStatus.success ? 1.02 : 1.0);

              return Transform.scale(
                scale: scale,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: isInteractive ? widget.onTriggerScan : null,
                    borderRadius: BorderRadius.circular(widget.size / 2),
                    child: Container(
                      width: widget.size,
                      height: widget.size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor.withValues(alpha: isDark ? 0.08 : 0.05),
                        border: Border.all(
                          color: statusColor.withValues(
                            alpha: widget.status == FaceScanStatus.scanning
                                ? 0.45
                                : (isDark ? 0.25 : 0.20),
                          ),
                          width: widget.status == FaceScanStatus.scanning ? 2.0 : 1.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: statusColor.withValues(
                              alpha: widget.status == FaceScanStatus.scanning ? 0.16 : 0.06,
                            ),
                            blurRadius: 18,
                            spreadRadius: 0,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Anneau de progression discret en cours d'analyse
                          if (widget.status == FaceScanStatus.scanning)
                            SizedBox(
                              width: widget.size * 0.86,
                              height: widget.size * 0.86,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  statusColor.withValues(alpha: 0.7),
                                ),
                              ),
                            ),

                          // Glyphe central biométrique épuré
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 250),
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: ScaleTransition(scale: anim, child: child),
                            ),
                            child: _buildBiometricGlyph(statusColor),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 18),

        // Titre et sous-titre sobres avec hiérarchie typographique claire
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Column(
            key: ValueKey<String>('${widget.status}_${widget.biometricType}'),
            children: [
              Text(
                _getStatusTitle(),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  _getStatusSubtitle(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Bouton d'action contextuel minimaliste
        if (widget.status == FaceScanStatus.failed && widget.onTriggerScan != null) ...[
          ShieldButton.primary(
            onPressed: widget.onTriggerScan,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: _isFingerprint
                ? (widget.isEn ? 'Retry Fingerprint' : 'Réessayer l\'empreinte')
                : (widget.isEn ? 'Retry Face Scan' : 'Réessayer la reconnaissance'),
            size: ShieldButtonSize.medium,
          ),
        ] else if (widget.status == FaceScanStatus.idle && widget.onTriggerScan != null) ...[
          ShieldButton.primary(
            onPressed: widget.onTriggerScan,
            icon: Icon(
              _isFingerprint ? Icons.fingerprint_rounded : Icons.face_unlock_rounded,
              size: 18,
            ),
            label: _isFingerprint
                ? (widget.isEn ? 'Authenticate with Fingerprint' : 'Déverrouiller avec l\'empreinte')
                : (widget.isEn ? 'Scan My Face' : 'Scanner mon visage'),
            size: ShieldButtonSize.medium,
          ),
        ],
      ],
    );
  }

  Widget _buildBiometricGlyph(Color statusColor) {
    if (widget.status == FaceScanStatus.success) {
      return Container(
        key: const ValueKey('success_glyph'),
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.check_circle_rounded,
          size: 42,
          color: Color(0xFF10B981),
        ),
      );
    }

    if (widget.status == FaceScanStatus.failed) {
      return Container(
        key: const ValueKey('failed_glyph'),
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.error_outline_rounded,
          size: 38,
          color: Color(0xFFEF4444),
        ),
      );
    }

    final IconData iconData = _isFingerprint
        ? Icons.fingerprint_rounded
        : Icons.face_unlock_rounded;

    return Icon(
      iconData,
      key: ValueKey('active_glyph_${widget.biometricType}'),
      size: 56,
      color: statusColor.withValues(
        alpha: widget.status == FaceScanStatus.scanning ? 0.95 : 0.80,
      ),
    );
  }
}

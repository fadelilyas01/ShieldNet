import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'shield_button.dart';

/// Statuts d'authentification faciale pour l'animateur holographique
enum FaceScanStatus {
  idle,
  scanning,
  success,
  failed,
}

/// Visualiseur de Reconnaissance Faciale Stylisé (Zero AI-Slop / Senior Engineering)
/// Intègre un réticule biométrique HUD, un faisceau laser animé à 60 FPS,
/// des micro-interactions de pulsation et les 3 états de validation.
class FaceScanVisualizer extends StatefulWidget {
  final FaceScanStatus status;
  final VoidCallback? onTriggerScan;
  final VoidCallback? onFallbackToPassword;
  final bool isEn;
  final double size;

  const FaceScanVisualizer({
    super.key,
    required this.status,
    this.onTriggerScan,
    this.onFallbackToPassword,
    this.isEn = false,
    this.size = 190.0,
  });

  @override
  State<FaceScanVisualizer> createState() => _FaceScanVisualizerState();
}

class _FaceScanVisualizerState extends State<FaceScanVisualizer> with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _laserAnimation;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );

    // Mouvement vertical du faisceau laser (haut en bas puis bas en haut)
    _laserAnimation = Tween<double>(begin: 0.1, end: 0.9).animate(
      CurvedAnimation(
        parent: _animController,
        curve: Curves.easeInOutSine,
      ),
    );

    // Pulsation respirante de l'icône de visage et des coins du réticule
    _pulseAnimation = Tween<double>(begin: 0.96, end: 1.04).animate(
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
        return const Color(0xFF0284C7); // Cyan Télécom
      case FaceScanStatus.success:
        return const Color(0xFF10B981); // Émeraude Confiance
      case FaceScanStatus.failed:
        return const Color(0xFFEF4444); // Rouge Vigilance
      case FaceScanStatus.idle:
        return AppTheme.primaryColor;
    }
  }

  String _getStatusTitle() {
    final isEn = widget.isEn;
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Réticule Holographique Haute Définition
        Center(
          child: AnimatedBuilder(
            animation: _animController,
            builder: (context, child) {
              return Transform.scale(
                scale: widget.status == FaceScanStatus.scanning ? _pulseAnimation.value : 1.0,
                child: SizedBox(
                  width: widget.size,
                  height: widget.size,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // 1. Fond avec halo diffus
                      Container(
                        width: widget.size * 0.9,
                        height: widget.size * 0.9,
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: isDark ? 0.08 : 0.05),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: statusColor.withValues(alpha: widget.status == FaceScanStatus.scanning ? 0.25 : 0.12),
                              blurRadius: 24,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),

                      // 2. Réticule HUD vectoriel (coins et cadre)
                      CustomPaint(
                        size: Size(widget.size, widget.size),
                        painter: _FaceReticlePainter(
                          color: statusColor,
                          status: widget.status,
                          laserY: widget.status == FaceScanStatus.scanning ? _laserAnimation.value : null,
                        ),
                      ),

                      // 3. Silhouette faciale vectorielle
                      _buildFaceIcon(statusColor),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 18),

        // Titre du statut avec typographie Inter sans-serif
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: Column(
            key: ValueKey<FaceScanStatus>(widget.status),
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
                padding: const EdgeInsets.symmetric(horizontal: 20),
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

        // Bouton d'action contextuel stylisé
        if (widget.status == FaceScanStatus.failed && widget.onTriggerScan != null) ...[
          ShieldButton.primary(
            onPressed: widget.onTriggerScan,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: widget.isEn ? 'Retry Face Scan' : 'Réessayer la reconnaissance',
            size: ShieldButtonSize.medium,
          ),
        ] else if (widget.status == FaceScanStatus.idle && widget.onTriggerScan != null) ...[
          ShieldButton.primary(
            onPressed: widget.onTriggerScan,
            icon: const Icon(Icons.face_unlock_rounded, size: 18),
            label: widget.isEn ? 'Scan My Face' : 'Scanner mon visage',
            size: ShieldButtonSize.medium,
          ),
        ],
      ],
    );
  }

  Widget _buildFaceIcon(Color statusColor) {
    if (widget.status == FaceScanStatus.success) {
      return Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: const Color(0xFF10B981).withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.check_circle_rounded,
          size: 48,
          color: Color(0xFF10B981),
        ),
      );
    }

    if (widget.status == FaceScanStatus.failed) {
      return Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: const Color(0xFFEF4444).withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.error_outline_rounded,
          size: 44,
          color: Color(0xFFEF4444),
        ),
      );
    }

    // Icône stylisée de silhouette faciale (Mode Idle / Scanning)
    return Icon(
      Icons.face_unlock_rounded,
      size: 58,
      color: statusColor.withValues(alpha: widget.status == FaceScanStatus.scanning ? 0.9 : 0.75),
    );
  }
}

/// Painter du réticule HUD (4 coins biométriques + faisceau laser balayant)
class _FaceReticlePainter extends CustomPainter {
  final Color color;
  final FaceScanStatus status;
  final double? laserY;

  _FaceReticlePainter({
    required this.color,
    required this.status,
    this.laserY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double padding = 16.0;
    const double cornerLength = 26.0;
    const double strokeWidth = 3.2;
    const double radius = 10.0;

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const left = padding;
    const top = padding;
    final right = size.width - padding;
    final bottom = size.height - padding;
    const cornerRadius = Radius.circular(radius);

    // 1. Coin supérieur gauche
    final pathTL = Path()
      ..moveTo(left, top + cornerLength)
      ..lineTo(left, top + radius)
      ..arcToPoint(const Offset(left + radius, top), radius: cornerRadius)
      ..lineTo(left + cornerLength, top);
    canvas.drawPath(pathTL, paint);

    // 2. Coin supérieur droit
    final pathTR = Path()
      ..moveTo(right - cornerLength, top)
      ..lineTo(right - radius, top)
      ..arcToPoint(Offset(right, top + radius), radius: cornerRadius)
      ..lineTo(right, top + cornerLength);
    canvas.drawPath(pathTR, paint);

    // 3. Coin inférieur droit
    final pathBR = Path()
      ..moveTo(right, bottom - cornerLength)
      ..lineTo(right, bottom - radius)
      ..arcToPoint(Offset(right - radius, bottom), radius: cornerRadius)
      ..lineTo(right - cornerLength, bottom);
    canvas.drawPath(pathBR, paint);

    // 4. Coin inférieur gauche
    final pathBL = Path()
      ..moveTo(left + cornerLength, bottom)
      ..lineTo(left + radius, bottom)
      ..arcToPoint(Offset(left, bottom - radius), radius: cornerRadius)
      ..lineTo(left, bottom - cornerLength);
    canvas.drawPath(pathBL, paint);

    // 5. Cadre en pointillés très légers reliant les coins
    final subtlePaint = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(left, top, right, bottom),
        cornerRadius,
      ),
      subtlePaint,
    );

    // 6. Faisceau laser balayant verticalement (si en cours de scan)
    if (laserY != null && status == FaceScanStatus.scanning) {
      final y = top + (bottom - top) * laserY!;

      // Ligne laser principale
      final laserPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            color.withValues(alpha: 0.0),
            color.withValues(alpha: 0.95),
            Colors.white,
            color.withValues(alpha: 0.95),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
        ).createShader(Rect.fromLTRB(left, y - 2, right, y + 2))
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke;

      canvas.drawLine(Offset(left + 4, y), Offset(right - 4, y), laserPaint);

      // Traînée lumineuse douce au-dessus et en-dessous
      final glowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.0),
            color.withValues(alpha: 0.18),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTRB(left, y - 12, right, y + 12));

      canvas.drawRect(Rect.fromLTRB(left + 4, y - 12, right - 4, y + 12), glowPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _FaceReticlePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.status != status ||
        oldDelegate.laserY != laserY;
  }
}

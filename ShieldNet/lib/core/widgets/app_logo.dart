import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Painter vectoriel haute précision du logo officiel ShieldNet.
/// Architecture multicouche (Anneau Cobalt/Titane, Coeur Ardoise Facetté,
/// Dôme Acoustique Télécom & Sceau Émeraude) avec rendu GPU natif.
class ShieldLogoPainter extends CustomPainter {
  final bool isDark;

  const ShieldLogoPainter({this.isDark = true});

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / 128.0;
    final scaleY = size.height / 128.0;
    canvas.save();
    canvas.scale(scaleX, scaleY);

    // 1. Corps du bouclier externe (Armure Cobalt & Biseau Spéculaire)
    final outerPath = Path()
      ..moveTo(64, 6)
      ..lineTo(110, 22)
      ..cubicTo(110, 70, 89, 104, 64, 122)
      ..cubicTo(39, 104, 18, 70, 18, 22)
      ..close();

    final outerPaint = Paint()
      ..isAntiAlias = true
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF3B82F6),
          Color(0xFF2563EB),
          Color(0xFF1D4ED8),
          Color(0xFF1E3A8A),
        ],
        stops: [0.0, 0.35, 0.75, 1.0],
      ).createShader(const Rect.fromLTWH(18, 6, 92, 116));
    canvas.drawPath(outerPath, outerPaint);

    // Bordure spéculaire externe haute définition
    final outerRimPaint = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.42),
          Colors.white.withValues(alpha: 0.08),
        ],
      ).createShader(const Rect.fromLTWH(18, 6, 92, 116));
    canvas.drawPath(outerPath, outerRimPaint);

    // 2. Coeur intérieur du bouclier (Voûte Ardoise Profonde & Facette Centrale)
    final innerPath = Path()
      ..moveTo(64, 14)
      ..lineTo(101, 27)
      ..cubicTo(101, 67, 84, 96, 64, 112)
      ..cubicTo(44, 96, 27, 67, 27, 27)
      ..close();

    final innerPaint = Paint()
      ..isAntiAlias = true
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF131F36),
          Color(0xFF0B1120),
          Color(0xFF070B14),
        ],
      ).createShader(const Rect.fromLTWH(27, 14, 74, 98));
    canvas.drawPath(innerPath, innerPaint);

    // Demi-facette gauche subtile pour donner un relief horloger 3D au bouclier
    final leftFacetPath = Path()
      ..moveTo(64, 14)
      ..lineTo(64, 112)
      ..cubicTo(44, 96, 27, 67, 27, 27)
      ..close();
    final facetPaint = Paint()
      ..isAntiAlias = true
      ..color = Colors.white.withValues(alpha: 0.035)
      ..style = PaintingStyle.fill;
    canvas.drawPath(leftFacetPath, facetPaint);

    // Liseré lumineux interne Cyan/Titane
    final innerBorder = Paint()
      ..isAntiAlias = true
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF38BDF8).withValues(alpha: 0.35),
          Colors.white.withValues(alpha: 0.08),
        ],
      ).createShader(const Rect.fromLTWH(27, 14, 74, 98))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawPath(innerPath, innerBorder);

    // 3. Dôme d'ondes télécom (Filtrage Acoustique & Réseau)
    final wavePaintOuter = Paint()
      ..isAntiAlias = true
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [Color(0xFF38BDF8), Color(0xFF60A5FA), Color(0xFF38BDF8)],
      ).createShader(const Rect.fromLTWH(44, 30, 40, 40))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.4
      ..strokeCap = StrokeCap.round;

    final waveRectOuter = Rect.fromCircle(center: const Offset(64, 52), radius: 17.5);
    canvas.drawArc(waveRectOuter, 3.40, 2.62, false, wavePaintOuter);

    final wavePaintInner = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.80)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.8
      ..strokeCap = StrokeCap.round;

    final waveRectInner = Rect.fromCircle(center: const Offset(64, 54), radius: 10.5);
    canvas.drawArc(waveRectInner, 3.45, 2.52, false, wavePaintInner);

    // Point focal de télémétrie au centre du dôme
    final nodePaint = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xFF7DD3FC)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(64, 55.5), 2.4, nodePaint);

    // 4. Sceau de validation cryptographique Émeraude (Avec halo doux)
    final checkPath = Path()
      ..moveTo(46.5, 74.5)
      ..lineTo(58.0, 86.0)
      ..lineTo(83.5, 58.5);

    final checkGlowPaint = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xFF10B981).withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5);
    canvas.drawPath(checkPath, checkGlowPaint);

    final checkPaint = Paint()
      ..isAntiAlias = true
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF34D399),
          Color(0xFF10B981),
          Color(0xFF059669),
        ],
      ).createShader(const Rect.fromLTWH(46, 58, 38, 30))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(checkPath, checkPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant ShieldLogoPainter oldDelegate) => oldDelegate.isDark != isDark;
}

/// Widget officiel ShieldNetLogo réutilisable dans toute l'application.
/// Supporte les constructeurs constants, le mode badge et le mode titre textuel.
class ShieldNetLogo extends StatelessWidget {
  final double size;
  final bool showText;
  final double fontSize;
  final Color? textColor;
  final bool isBadge;
  final double badgePadding;
  final double badgeRadius;
  final bool useAssetImage;

  const ShieldNetLogo({
    super.key,
    this.size = 32,
    this.showText = false,
    this.fontSize = 17,
    this.textColor,
    this.isBadge = false,
    this.badgePadding = 8,
    this.badgeRadius = 10,
    this.useAssetImage = false,
  });

  /// Constructeur avec le titre officiel "ShieldNet"
  const ShieldNetLogo.withText({
    super.key,
    this.size = 28,
    this.fontSize = 17,
    this.textColor,
    this.useAssetImage = false,
  })  : showText = true,
        isBadge = false,
        badgePadding = 8,
        badgeRadius = 10;

  /// Constructeur encapsulé dans un badge arrondi avec fond d'accentuation
  const ShieldNetLogo.badge({
    super.key,
    this.size = 24,
    this.badgePadding = 8,
    this.badgeRadius = 10,
    this.useAssetImage = false,
  })  : showText = false,
        fontSize = 17,
        textColor = null,
        isBadge = true;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget logoWidget = useAssetImage
        ? Image.asset(
            'assets/images/shieldnet_logo.png',
            width: size,
            height: size,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => CustomPaint(
              size: Size(size, size),
              painter: ShieldLogoPainter(isDark: isDark),
            ),
          )
        : CustomPaint(
            size: Size(size, size),
            painter: ShieldLogoPainter(isDark: isDark),
          );

    if (isBadge) {
      logoWidget = Container(
        padding: EdgeInsets.all(badgePadding),
        decoration: BoxDecoration(
          color: AppTheme.primaryColor.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(badgeRadius),
        ),
        child: logoWidget,
      );
    }

    if (showText) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: size + 6,
            height: size + 6,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: logoWidget,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'ShieldNet',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: fontSize,
                letterSpacing: -0.5,
                color: textColor ?? (isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight),
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }

    return logoWidget;
  }
}

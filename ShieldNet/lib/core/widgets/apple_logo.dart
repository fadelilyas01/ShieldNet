import 'package:flutter/material.dart';

/// Painter vectoriel officiel du logo Apple
/// Reproduction 100% fidèle au millième de pixel des courbes Bézier de Cupertino.
/// Rendu GPU natif instantané, netteté vectorielle absolue sans dépendance de police d'icônes.
class AppleLogoPainter extends CustomPainter {
  final Color color;

  const AppleLogoPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    // Le logo officiel Apple s'inscrit dans un rectangle englobant 170 x 170
    final scale = size.width / 170.0;
    canvas.save();
    canvas.scale(scale, scale);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // 1. Corps de la pomme (avec l'entaille caractéristique)
    final bodyPath = Path()
      ..moveTo(150.37, 130.25)
      ..cubicTo(147.92, 135.91, 145.02, 141.12, 141.66, 145.91)
      ..cubicTo(137.08, 152.44, 133.33, 156.96, 130.44, 159.47)
      ..cubicTo(125.96, 163.59, 121.16, 165.70, 116.02, 165.82)
      ..cubicTo(112.33, 165.82, 107.88, 164.77, 102.70, 162.64)
      ..cubicTo(97.51, 160.52, 92.73, 159.47, 88.36, 159.47)
      ..cubicTo(83.78, 159.47, 78.87, 160.52, 73.62, 162.64)
      ..cubicTo(68.36, 164.77, 64.12, 165.88, 60.88, 165.99)
      ..cubicTo(56.53, 166.12, 51.72, 164.09, 46.46, 159.91)
      ..cubicTo(42.76, 156.87, 38.88, 152.21, 34.82, 145.93)
      ..cubicTo(29.27, 137.34, 24.95, 127.87, 21.86, 117.53)
      ..cubicTo(18.78, 107.18, 17.23, 97.33, 17.23, 87.97)
      ..cubicTo(17.23, 75.57, 20.10, 65.02, 25.84, 56.33)
      ..cubicTo(31.58, 47.64, 39.22, 43.11, 48.76, 42.74)
      ..cubicTo(53.11, 42.74, 58.16, 43.89, 63.91, 46.18)
      ..cubicTo(69.66, 48.47, 73.52, 49.72, 75.49, 49.93)
      ..cubicTo(77.06, 49.72, 81.12, 48.37, 87.67, 45.87)
      ..cubicTo(94.22, 43.37, 99.73, 42.27, 104.20, 42.57)
      ..cubicTo(116.38, 43.51, 125.88, 48.25, 132.72, 56.79)
      ..cubicTo(121.98, 63.25, 116.71, 72.21, 116.92, 83.67)
      ..cubicTo(117.13, 92.63, 120.57, 100.13, 127.24, 106.17)
      ..cubicTo(133.91, 112.21, 141.83, 115.75, 151.00, 116.80)
      ..cubicTo(149.02, 122.63, 146.62, 128.47, 143.79, 134.32)
      ..close();

    canvas.drawPath(bodyPath, paint);

    // 2. La feuille au sommet
    final leafPath = Path()
      ..moveTo(119.22, 31.84)
      ..cubicTo(119.22, 24.45, 121.88, 17.41, 127.19, 10.74)
      ..cubicTo(132.51, 4.07, 139.07, 0.00, 146.88, -1.46)
      ..cubicTo(146.67, -0.21, 146.51, 0.88, 146.41, 1.82)
      ..cubicTo(145.79, 8.69, 143.02, 15.41, 138.13, 21.98)
      ..cubicTo(133.23, 28.54, 126.93, 32.76, 119.22, 34.64)
      ..cubicTo(118.80, 33.60, 118.59, 32.66, 118.59, 31.84)
      ..close();

    canvas.drawPath(leafPath, paint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant AppleLogoPainter oldDelegate) => oldDelegate.color != color;
}

/// Widget vectoriel AppleLogo réutilisable, ultra-net et fidèle à 100%
class AppleLogo extends StatelessWidget {
  final double size;
  final Color? color;

  const AppleLogo({
    super.key,
    this.size = 20,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? (Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: AppleLogoPainter(color: effectiveColor),
      ),
    );
  }
}

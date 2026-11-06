import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Composant de squelette de chargement haute performance (60 FPS GPU)
/// Conforme aux règles d'ingénierie UI/UX et d'accessibilité (prefers-reduced-motion)
class ShieldSkeleton extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final EdgeInsetsGeometry? margin;

  const ShieldSkeleton({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 8.0,
    this.margin,
  });

  /// Bloc rond (avatars, icônes)
  const ShieldSkeleton.circle({
    super.key,
    required double size,
    this.margin,
  })  : width = size,
        height = size,
        borderRadius = size / 2;

  @override
  State<ShieldSkeleton> createState() => _ShieldSkeletonState();
}

class _ShieldSkeletonState extends State<ShieldSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    // Animation d'opacité GPU pure (pas de reflow, pas de changement de dimensions)
    _animation = Tween<double>(begin: 0.35, end: 0.75).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Cubic(0.16, 1, 0.3, 1),
      ),
    );

    _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final baseColor = isDark
        ? AppTheme.surfaceSubtleDark
        : AppTheme.surfaceSubtleLight;

    if (reduceMotion) {
      return Container(
        width: widget.width,
        height: widget.height,
        margin: widget.margin,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      );
    }

    return FadeTransition(
      opacity: _animation,
      child: Container(
        width: widget.width,
        height: widget.height,
        margin: widget.margin,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      ),
    );
  }
}

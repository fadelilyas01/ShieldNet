import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Barre de navigation flottante « Glass Dock » élite (Standard iOS 18 / VisionOS).
/// Dispose d'un indicateur de capsule coulissant hardware-accelerated (120 FPS),
/// d'un flou d'arrière-plan optique profond et de retours haptiques subtils.
class FloatingGlassDock extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onIndexChanged;
  final List<DockItem> items;

  const FloatingGlassDock({
    super.key,
    required this.selectedIndex,
    required this.onIndexChanged,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = isDark ? AppTheme.primaryLightColor : AppTheme.primaryColor;
    final inactiveColor = isDark ? const Color(0x9994A3B8) : const Color(0xFF64748B);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(left: 20, right: 20, bottom: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalWidth = constraints.maxWidth;
            final itemWidth = totalWidth / items.length;
            const dockHeight = 64.0;

            return ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  height: dockHeight,
                  decoration: BoxDecoration(
                    color: (isDark ? const Color(0xFF090D16) : Colors.white)
                        .withValues(alpha: isDark ? 0.85 : 0.92),
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(
                      color: isDark
                          ? const Color(0x2EFFFFFF)
                          : const Color(0x22000000),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.08),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                        spreadRadius: -2,
                      ),
                      if (isDark)
                        BoxShadow(
                          color: AppTheme.primaryColor.withValues(alpha: 0.12),
                          blurRadius: 16,
                          offset: const Offset(0, 2),
                        ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      // Capsule active coulissante (Fluid Glide 120 FPS)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        left: selectedIndex * itemWidth + 6,
                        top: 6,
                        bottom: 6,
                        width: itemWidth - 12,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: isDark
                                  ? [
                                      AppTheme.primaryColor.withValues(alpha: 0.28),
                                      AppTheme.primaryColor.withValues(alpha: 0.14),
                                    ]
                                  : [
                                      AppTheme.primaryColor.withValues(alpha: 0.15),
                                      AppTheme.primaryColor.withValues(alpha: 0.08),
                                    ],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: isDark
                                  ? AppTheme.primaryLightColor.withValues(alpha: 0.40)
                                  : AppTheme.primaryColor.withValues(alpha: 0.25),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.30 : 0.15),
                                blurRadius: 10,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Rangée d'onglets tactiles
                      Row(
                        children: List.generate(items.length, (index) {
                          final item = items[index];
                          final isSelected = selectedIndex == index;

                          return Expanded(
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  if (!isSelected) {
                                    HapticFeedback.selectionClick();
                                    onIndexChanged(index);
                                  }
                                },
                                splashColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                child: SizedBox(
                                  height: dockHeight,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      AnimatedScale(
                                        scale: isSelected ? 1.08 : 0.95,
                                        duration: const Duration(milliseconds: 200),
                                        curve: Curves.easeOutBack,
                                        child: Icon(
                                          isSelected ? item.selectedIcon : item.icon,
                                          color: isSelected ? activeColor : inactiveColor,
                                          size: 22,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      AnimatedDefaultTextStyle(
                                        duration: const Duration(milliseconds: 200),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                          letterSpacing: -0.2,
                                          color: isSelected ? activeColor : inactiveColor,
                                          fontFamily: 'Roboto',
                                        ),
                                        child: Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class DockItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const DockItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });
}

import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Barre de navigation flottante « Glass Dock » Haute Couture (Standard iOS 18 / VisionOS).
/// Intègre une capsule active coulissante 120 FPS, un flou d'arrière-plan optique anti-éblouissement,
/// un micro-joyau lumineux sous l'onglet actif et une lisibilité absolue en Light & Dark mode.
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

    // Couleurs haute visibilité garantissant un contraste WCAG AAA sans fatigue oculaire
    final activeColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);
    final inactiveColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    final activeLabelColor = isDark ? Colors.white : const Color(0xFF0F172A);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(left: 22, right: 22, bottom: 12),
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
                    color: isDark
                        ? const Color(0xEE080D1A) // Noir obsidienne profond feutré
                        : const Color(0xF2F1F5F9), // Titane satiné anti-éblouissement (non aveuglant)
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(
                      color: isDark
                          ? const Color(0x33FFFFFF) // Liseré spéculaire subtil
                          : const Color(0xFFCBD5E1), // Contour net 1px Slate 300
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.08),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                        spreadRadius: -2,
                      ),
                      if (isDark)
                        BoxShadow(
                          color: AppTheme.primaryColor.withValues(alpha: 0.15),
                          blurRadius: 18,
                          offset: const Offset(0, 2),
                        ),
                    ],
                  ),
                  child: Stack(
                    children: [
                      // Capsule active coulissante (Fluid Glide 120 FPS physique)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        left: selectedIndex * itemWidth + 5,
                        top: 5,
                        bottom: 5,
                        width: itemWidth - 10,
                        child: Container(
                          decoration: BoxDecoration(
                            color: isDark ? null : Colors.white,
                            gradient: isDark
                                ? const LinearGradient(
                                    colors: [
                                      Color(0x382563EB),
                                      Color(0x1F2563EB),
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(27),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0x5560A5FA)
                                  : const Color(0x332563EB),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: isDark
                                    ? AppTheme.primaryColor.withValues(alpha: 0.35)
                                    : const Color(0x140F172A),
                                blurRadius: isDark ? 12 : 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Onglets tactiles avec micro-interactions et retour haptique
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
                                    HapticFeedback.lightImpact();
                                    onIndexChanged(index);
                                  }
                                },
                                splashColor: Colors.transparent,
                                highlightColor: Colors.transparent,
                                child: SizedBox(
                                  height: dockHeight,
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 4),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            AnimatedScale(
                                              scale: isSelected ? 1.06 : 0.94,
                                              duration: const Duration(milliseconds: 200),
                                              curve: Curves.easeOutBack,
                                              child: Icon(
                                                isSelected ? item.selectedIcon : item.icon,
                                                color: isSelected ? activeColor : inactiveColor,
                                                size: 20,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            AnimatedDefaultTextStyle(
                                              duration: const Duration(milliseconds: 200),
                                              style: TextStyle(
                                                fontSize: 10.0,
                                                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                                letterSpacing: -0.2,
                                                color: isSelected ? activeLabelColor : inactiveColor,
                                              ),
                                              child: Text(
                                                item.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            // Micro-joyau lumineux sous l'onglet actif
                                            AnimatedContainer(
                                              duration: const Duration(milliseconds: 200),
                                              margin: const EdgeInsets.only(top: 2),
                                              width: isSelected ? 3.5 : 0,
                                              height: isSelected ? 3.5 : 0,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: activeColor,
                                                boxShadow: isSelected
                                                    ? [
                                                        BoxShadow(
                                                          color: activeColor.withValues(alpha: 0.8),
                                                          blurRadius: 3,
                                                        ),
                                                      ]
                                                    : null,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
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

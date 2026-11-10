import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Système de design officiel ShieldNet : Identité Télécom & Cybersécurité Haute Fidélité (Standard Apple HIG / Linear)
class AppTheme {
  // Brand Identity : Bleu Télécom Haute Précision
  static const Color primaryColor = Color(0xFF2563EB); // Royal Blue Sécurité
  static const Color primaryDarkColor = Color(0xFF1D4ED8); // Cobalt Profond
  static const Color primaryLightColor = Color(0xFF3B82F6); // Électrique Lumineux

  // Sécurité & Protection Active (Émeraude Posée & Cyan Acier)
  static const Color accentGreen = Color(0xFF10B981); // Vert de Confiance (WCAG AAA)
  static const Color accentCyan = Color(0xFF06B6D4); // Cyan Télécom
  
  // Alertes & Menaces (Rouge Alerte & Ambre Sobre)
  static const Color accentRed = Color(0xFFEF4444); // Rouge Sécurité
  static const Color accentOrange = Color(0xFFF59E0B); // Ambre Avertissement

  // Mode Sombre Furtif Haute Définition : Gris Ardoise Cosmique & Surfaces Graphite (Standard Linear / Apple)
  static const Color backgroundDark = Color(0xFF090D16); // Ardoise Cosmique Profonde
  static const Color surfaceDark = Color(0xFF111827); // Graphite Ardoise Net
  static const Color surfaceSubtleDark = Color(0xFF1E293B); // Surface Secondaire
  static const Color borderDark = Color(0x1FFFFFFF); // Bordure Hairline 12% Blanc
  static const Color textPrimaryDark = Color(0xFFF8FAFC); // Blanc Titane Pur
  static const Color textSecondaryDark = Color(0xFF94A3B8); // Gris Moyen Neutre

  // Mode Clair Sérénité Anti-Fatigue : Fond Titane Satiné & Cartes Craie Texturée (Zéro Éblouissement)
  static const Color backgroundLight = Color(0xFFE2E8F0); // Titane doux satiné anti-éblouissement
  static const Color surfaceLight = Color(0xFFF8FAFC); // Cartes craie texturée reposante
  static const Color surfaceSubtleLight = Color(0xFFEDF2F7); // Surface secondaire / champs de saisie
  static const Color borderLight = Color(0xFFCBD5E1); // Bordure 1px nette Slate 300
  static const Color textPrimaryLight = Color(0xFF0F172A); // Noir ardoise profond, lisibilité maximale (WCAG AAA)
  static const Color textSecondaryLight = Color(0xFF475569); // Slate foncé très contrasté (contraste > 7:1)

  // Dégradés Professionnels Sobres (Ton sur Ton)
  static const LinearGradient shieldActiveGradient = LinearGradient(
    colors: [Color(0xFF059669), Color(0xFF10B981)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient shieldInactiveGradient = LinearGradient(
    colors: [Color(0xFFDC2626), Color(0xFFEF4444)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient brandGradient = LinearGradient(
    colors: [Color(0xFF1E40AF), Color(0xFF2563EB), Color(0xFF3B82F6)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Aides Sémantiques
  static Color cardBg(bool isDark) => isDark ? surfaceDark : surfaceLight;
  static Color cardSubtleBg(bool isDark) => isDark ? surfaceSubtleDark : surfaceSubtleLight;
  static Color borderColor(bool isDark) => isDark ? borderDark : borderLight;
  static Color textPrimary(bool isDark) => isDark ? textPrimaryDark : textPrimaryLight;
  static Color textSecondary(bool isDark) => isDark ? textSecondaryDark : textSecondaryLight;

  // Géométrie & Rayons Harmoniques (Harmonized Geometry Scale — Linear / Apple HIG)
  static const double cardBorderRadius = 20.0;
  static const double inputBorderRadius = 14.0;
  static const double badgeBorderRadius = 8.0;

  static final BorderRadius cardRadius = BorderRadius.circular(cardBorderRadius);
  static final BorderRadius inputRadius = BorderRadius.circular(inputBorderRadius);
  static final BorderRadius badgeRadius = BorderRadius.circular(badgeBorderRadius);

  /// Décoration unifiée pour toutes les cartes de l'application (Éradication du patchwork visuel)
  static BoxDecoration cardDecoration(
    bool isDark, {
    Color? customBorderColor,
    Color? customBg,
    List<BoxShadow>? customShadow,
  }) {
    return BoxDecoration(
      color: customBg ?? cardBg(isDark),
      borderRadius: cardRadius,
      border: Border.all(
        color: customBorderColor ?? borderColor(isDark),
        width: 1.0,
      ),
      boxShadow: customShadow ??
          (isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : [
                  BoxShadow(
                    color: const Color(0xFF64748B).withValues(alpha: 0.08),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]),
    );
  }

  // Accessibilité & Mode Interface Simplifiée (Seniors / Aînés)
  static const double seniorFontMultiplier = 1.25;
  static const double seniorMinButtonHeight = 58.0;
  static const Color seniorHighContrastBorder = Color(0xFF000000);
  static const Color seniorHighContrastBorderDark = Color(0xFFE2E8F0);

  static final ThemeData lightTheme = _buildLightTheme();
  static final ThemeData darkTheme = _buildDarkTheme();

  static ThemeData _buildLightTheme() {
    final baseTextTheme = GoogleFonts.plusJakartaSansTextTheme(
      ThemeData.light().textTheme,
    ).apply(
      bodyColor: textPrimaryLight,
      displayColor: textPrimaryLight,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      primaryColor: primaryColor,
      scaffoldBackgroundColor: backgroundLight,
      textTheme: baseTextTheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      colorScheme: const ColorScheme.light(
        primary: primaryColor,
        secondary: accentGreen,
        surface: surfaceLight,
        error: accentRed,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: backgroundLight,
        elevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: textPrimaryLight),
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: textPrimaryLight,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
      cardTheme: CardThemeData(
        color: surfaceLight,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: borderLight),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceLight,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderLight),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderLight),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: primaryColor, width: 2),
        ),
        hintStyle: const TextStyle(color: textSecondaryLight),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surfaceLight,
        elevation: 0,
        height: 64,
        indicatorColor: primaryColor.withValues(alpha: 0.12),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return GoogleFonts.plusJakartaSans(color: primaryColor, fontWeight: FontWeight.bold, fontSize: 12);
          }
          return GoogleFonts.plusJakartaSans(color: textSecondaryLight, fontSize: 12);
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: primaryColor);
          }
          return const IconThemeData(color: textSecondaryLight);
        }),
      ),
    );
  }

  static ThemeData _buildDarkTheme() {
    final baseDarkTextTheme = GoogleFonts.plusJakartaSansTextTheme(
      ThemeData.dark().textTheme,
    ).apply(
      bodyColor: textPrimaryDark,
      displayColor: textPrimaryDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      primaryColor: primaryColor,
      scaffoldBackgroundColor: backgroundDark,
      textTheme: baseDarkTextTheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      colorScheme: const ColorScheme.dark(
        primary: primaryColor,
        secondary: accentGreen,
        surface: surfaceDark,
        error: accentRed,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: backgroundDark,
        elevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: textPrimaryDark),
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: textPrimaryDark,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
      cardTheme: CardThemeData(
        color: surfaceDark,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: borderDark),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceDark,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderDark),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderDark),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: primaryLightColor, width: 2),
        ),
        hintStyle: const TextStyle(color: textSecondaryDark),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surfaceDark,
        elevation: 0,
        height: 64,
        indicatorColor: primaryColor.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return GoogleFonts.plusJakartaSans(color: primaryLightColor, fontWeight: FontWeight.bold, fontSize: 12);
          }
          return GoogleFonts.plusJakartaSans(color: textSecondaryDark, fontSize: 12);
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: primaryLightColor);
          }
          return const IconThemeData(color: textSecondaryDark);
        }),
      ),
    );
  }
}

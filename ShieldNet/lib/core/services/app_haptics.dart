import 'package:flutter/services.dart';

/// Service centralisé de retours haptiques subtils (Apple HIG & Samsung One UI).
/// Offre une ergonomie tactile haut de gamme sans saturation vibratoire.
class AppHaptics {
  AppHaptics._();

  static bool isHapticsEnabled = true;

  /// Clic tactile très léger : sélection d'un onglet, frappe sur le pavé numérique PIN
  static Future<void> selection() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.selectionClick();
    } catch (_) {}
  }

  /// Impact léger : appui sur un bouton d'action secondaire, ouverture de modale
  static Future<void> light() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  /// Impact moyen : basculement de l'état du bouclier (Actif / En pause)
  static Future<void> medium() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  /// Impact franc : confirmation d'action critique (bloquer un numéro, purge)
  static Future<void> heavy() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }

  /// Retour haptique de succès : empreinte reconnue, plainte exportée, signalement envoyé
  static Future<void> success() async {
    if (!isHapticsEnabled) return;
    try {
      // Séquence double-tap douce propre aux réussites biométriques
      await HapticFeedback.lightImpact();
      await Future.delayed(const Duration(milliseconds: 60));
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  /// Retour haptique d'erreur : empreinte rejetée, mauvais code PIN, anomalie réseau
  static Future<void> error() async {
    if (!isHapticsEnabled) return;
    try {
      // Secousse d'avertissement
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 80));
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  /// Retour d'alerte pour menace critique (appel frauduleux intercepté)
  static Future<void> warning() async {
    if (!isHapticsEnabled) return;
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }
}

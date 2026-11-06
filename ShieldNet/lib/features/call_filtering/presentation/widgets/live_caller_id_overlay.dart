import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';

/// Type de verdict pour la fiche d'appel en direct
enum CallerIdVerdict {
  safe,
  spam,
  neighborSpoof,
}

/// Modèle pour l'overlay Caller ID
class CallerIdData {
  final String callerName;
  final String phoneNumber;
  final String category;
  final CallerIdVerdict verdict;
  final String description;
  final bool isStirShakenVerified;

  const CallerIdData({
    required this.callerName,
    required this.phoneNumber,
    required this.category,
    required this.verdict,
    required this.description,
    this.isStirShakenVerified = false,
  });
}

/// Fiche d'Appel en Direct (Live Caller ID Overlay).
/// Affiche une pastille flottante ergonomique et non intrusive lors d'un appel entrant.
class LiveCallerIdOverlay extends StatelessWidget {
  final CallerIdData data;
  final VoidCallback? onBlock;
  final VoidCallback? onDismiss;

  const LiveCallerIdOverlay({
    super.key,
    required this.data,
    this.onBlock,
    this.onDismiss,
  });

  Color get _statusColor {
    switch (data.verdict) {
      case CallerIdVerdict.safe:
        return AppTheme.accentGreen;
      case CallerIdVerdict.spam:
        return AppTheme.accentRed;
      case CallerIdVerdict.neighborSpoof:
        return AppTheme.accentOrange;
    }
  }

  IconData get _statusIcon {
    switch (data.verdict) {
      case CallerIdVerdict.safe:
        return Icons.verified_user_rounded;
      case CallerIdVerdict.spam:
        return Icons.shield_rounded;
      case CallerIdVerdict.neighborSpoof:
        return Icons.warning_amber_rounded;
    }
  }

  String get _badgeText {
    switch (data.verdict) {
      case CallerIdVerdict.safe:
        return 'VÉRIFIÉ & SÛR';
      case CallerIdVerdict.spam:
        return 'BLOQUÉ EN SILENCE';
      case CallerIdVerdict.neighborSpoof:
        return 'FAUX NUMÉRO LOCAL';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFA090E1A) : Colors.white).withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: _statusColor.withValues(alpha: isDark ? 0.40 : 0.28),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: _statusColor.withValues(alpha: isDark ? 0.22 : 0.12),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // En-tête : Badge statut & bouton fermer
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: _statusColor.withValues(alpha: isDark ? 0.20 : 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _statusColor.withValues(alpha: isDark ? 0.35 : 0.22),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_statusIcon, size: 14, color: _statusColor),
                          const SizedBox(width: 5),
                          Text(
                            _badgeText,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: _statusColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (data.isStirShakenVerified)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'STIR/SHAKEN A',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primaryLightColor,
                          ),
                        ),
                      ),
                    if (onDismiss != null)
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        color: AppTheme.textSecondary(isDark),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: onDismiss,
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Ligne appelant : Avatar & Informations
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: _statusColor.withValues(alpha: isDark ? 0.18 : 0.10),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _statusColor.withValues(alpha: isDark ? 0.35 : 0.20),
                          width: 1.2,
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          data.verdict == CallerIdVerdict.safe
                              ? Icons.person_rounded
                              : Icons.call_end_rounded,
                          color: _statusColor,
                          size: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data.callerName,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: AppTheme.textPrimary(isDark),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            data.phoneNumber,
                            style: TextStyle(
                              fontSize: 13,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Description du motif
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    data.description,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                      color: AppTheme.textSecondary(isDark),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Ouvre la modale interactive de démonstration du Live Caller ID
  static void showPreviewSheet(BuildContext context) {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _LiveCallerIdPreviewModal(),
    );
  }
}

class _LiveCallerIdPreviewModal extends StatefulWidget {
  const _LiveCallerIdPreviewModal();

  @override
  State<_LiveCallerIdPreviewModal> createState() => _LiveCallerIdPreviewModalState();
}

class _LiveCallerIdPreviewModalState extends State<_LiveCallerIdPreviewModal> {
  int _selectedScenario = 0;

  static const List<CallerIdData> _scenarios = [
    CallerIdData(
      callerName: 'Clinique Santé Notre-Dame',
      phoneNumber: '+1 819 555-0142',
      category: 'Santé / Médical',
      verdict: CallerIdVerdict.safe,
      description: 'Ligne médicale certifiée. Votre médecin de famille peut vous joindre sans blocage.',
      isStirShakenVerified: true,
    ),
    CallerIdData(
      callerName: 'Faux Centre d\'Alerte Bancaire',
      phoneNumber: '+1 438 555-0188',
      category: 'Fraude Financière',
      verdict: CallerIdVerdict.spam,
      description: 'Appel robotisé usurpant votre banque. Neutralisé immédiatement sans sonnerie.',
      isStirShakenVerified: false,
    ),
    CallerIdData(
      callerName: 'Numéro Inconnu (Imitation locale)',
      phoneNumber: '+1 819 555-0199',
      category: 'Usurpation de Voisinage',
      verdict: CallerIdVerdict.neighborSpoof,
      description: 'Ce numéro imite les 6 premiers chiffres de votre quartier pour forcer votre curiosité.',
      isStirShakenVerified: false,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentData = _scenarios[_selectedScenario];

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF090E1A) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: AppTheme.borderColor(isDark)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Aperçu de la Fiche d\'Appel en Direct',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary(isDark),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Voici comment ShieldNet protège votre écran d\'appel dès qu\'un numéro sonne.',
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSecondary(isDark),
              ),
            ),
            const SizedBox(height: 18),

            // Sélecteur de scénario interactif
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Sûr', style: TextStyle(fontWeight: FontWeight.bold))),
                ButtonSegment(value: 1, label: Text('Spam', style: TextStyle(fontWeight: FontWeight.bold))),
                ButtonSegment(value: 2, label: Text('Voisinage', style: TextStyle(fontWeight: FontWeight.bold))),
              ],
              selected: {_selectedScenario},
              onSelectionChanged: (set) {
                HapticFeedback.selectionClick();
                setState(() => _selectedScenario = set.first);
              },
            ),
            const SizedBox(height: 18),

            // Rendu réel de la fiche
            LiveCallerIdOverlay(data: currentData),
            const SizedBox(height: 20),

            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Fermer l\'Aperçu', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}


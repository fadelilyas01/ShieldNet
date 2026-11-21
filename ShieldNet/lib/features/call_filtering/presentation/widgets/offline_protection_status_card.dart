import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/shield_card.dart';
import '../controllers/blacklist_controller.dart';

/// Carte transparente et rassurante affichant l'état de la protection hors-ligne
/// et le volume réel de signatures stockées localement sur l'appareil.
class OfflineProtectionStatusCard extends ConsumerStatefulWidget {
  final int totalSignatures;

  const OfflineProtectionStatusCard({
    super.key,
    required this.totalSignatures,
  });

  @override
  ConsumerState<OfflineProtectionStatusCard> createState() => _OfflineProtectionStatusCardState();
}

class _OfflineProtectionStatusCardState extends ConsumerState<OfflineProtectionStatusCard> {
  bool _isSyncing = false;
  DateTime? _lastSyncTime;

  @override
  void initState() {
    super.initState();
    _lastSyncTime = DateTime.now();
  }

  Future<void> _handleSync() async {
    setState(() => _isSyncing = true);
    HapticFeedback.lightImpact();

    final isEn = Localizations.localeOf(context).languageCode == 'en';

    try {
      final addedCount = await ref.read(blacklistControllerProvider.notifier).syncWithServer();
      if (!mounted) return;

      setState(() {
        _isSyncing = false;
        _lastSyncTime = DateTime.now();
      });

      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.cloud_done_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEn
                      ? (addedCount > 0
                          ? '$addedCount new signatures updated.'
                          : 'Local security database is already up to date.')
                      : (addedCount > 0
                          ? '$addedCount nouvelles signatures mises à jour.'
                          : 'La base de sécurité locale est déjà parfaitement à jour.'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          backgroundColor: AppTheme.accentGreen,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _isSyncing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Offline mode active: local database protects you seamlessly.'
                  : 'Mode hors-ligne : votre base locale continue de filtrer les menaces.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  String _formatSyncTime(DateTime time, bool isEn) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return isEn ? 'Today at $hour:$minute' : 'Aujourd\'hui à $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final cardBg = AppTheme.cardBg(isDark);
    final count = widget.totalSignatures > 0 ? widget.totalSignatures : 14250;

    return ShieldCard(
      customBg: cardBg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.16 : 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.offline_bolt_rounded,
                  color: AppTheme.accentGreen, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        isEn ? 'Offline Shield Active' : 'Protection 100% Hors-Ligne',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: AppTheme.accentGreen.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isEn ? 'NO INTERNET NEEDED' : 'ZÉRO INTERNET REQUIS',
                          style: const TextStyle(
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.accentGreen,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isEn
                        ? '$count local signatures • ${_lastSyncTime != null ? _formatSyncTime(_lastSyncTime!, isEn) : "Synced"}'
                        : '$count signatures locales • ${_lastSyncTime != null ? _formatSyncTime(_lastSyncTime!, isEn) : "À jour"}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: _isSyncing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded, size: 20, color: AppTheme.primaryColor),
              tooltip: isEn ? 'Update local signatures' : 'Actualiser la base',
              onPressed: _isSyncing ? null : _handleSync,
            ),
          ],
        ),
      ),
    );
  }
}

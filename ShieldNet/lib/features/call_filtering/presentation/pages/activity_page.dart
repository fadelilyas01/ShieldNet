import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:call_log/call_log.dart' as call_log;
import 'package:permission_handler/permission_handler.dart';
import 'package:intl/intl.dart';

import '../../../../core/security/crypto_utils.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../core/services/citizen_impact_service.dart';
import '../../../../core/network/api_service.dart';
import '../controllers/blacklist_controller.dart';
import '../../../../core/services/emergency_whitelist_service.dart';
import '../../domain/entities/blacklisted_entry.dart';
import '../../../../core/services/call_log_helper.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/widgets/shield_button.dart';
import '../../../../core/widgets/shield_badge.dart';
import '../../../../core/widgets/shield_card.dart';
import '../../../../core/utils/safe_state.dart';
import '../../../../core/error/user_friendly_error.dart';
import '../widgets/official_complaint_modal.dart';

class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key});

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> with SingleTickerProviderStateMixin, SafeState<ActivityPage> {
  late TabController _tabController;
  List<call_log.CallLogEntry> _recentCalls = [];
  bool _isLoadingCalls = true;
  bool _isAuditingCalls = false;
  String _searchFilter = '';

  String _formatRelativeTime(int? timestampMs, AppLocalizations? l10n) {
    if (timestampMs == null || timestampMs <= 0) return '';
    final date = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inMinutes < 1) {
      return l10n?.timeJustNow ?? 'À l\'instant';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m';
    } else if (diff.inHours < 24 && date.day == now.day) {
      final prefix = l10n?.timeTodayAt ?? 'Aujourd\'hui à';
      return '$prefix ${DateFormat('HH:mm').format(date)}';
    } else if (diff.inDays < 2 && date.day == now.subtract(const Duration(days: 1)).day) {
      final prefix = l10n?.timeYesterdayAt ?? 'Hier à';
      return '$prefix ${DateFormat('HH:mm').format(date)}';
    } else {
      return DateFormat('dd/MM HH:mm').format(date);
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadCallHistory();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadCallHistory({bool requestPermission = false}) async {
    setState(() => _isLoadingCalls = true);
    try {
      final status = await Permission.phone.status;
      if (!status.isGranted) {
        if (requestPermission) {
          final req = await Permission.phone.request();
          if (!req.isGranted) {
            if (mounted) setState(() => _isLoadingCalls = false);
            return;
          }
        } else {
          if (mounted) setState(() => _isLoadingCalls = false);
          return;
        }
      }
      final entries = await CallLogHelper.getSafeEntries(limit: 50);
      if (mounted) {
        setState(() {
          _recentCalls = entries;
          _isLoadingCalls = false;
        });
      }
    } catch (e) {
      AppLogger.log('[ActivityPage] Erreur chargement journal d\'appels: $e');
      if (mounted) setState(() => _isLoadingCalls = false);
    }
  }

  void _showCallActionSheet(
    BuildContext context,
    call_log.CallLogEntry call,
    bool isBlocked,
    String hash,
  ) {
    final rawNum = call.number ?? '';
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');
    final masked = CryptoUtils.maskPhoneNumber(rawNum);

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                call.name?.isNotEmpty == true ? '${call.name} ($masked)' : masked,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              if (!isBlocked)
                ListTile(
                  leading: const Icon(Icons.shield_outlined, color: AppTheme.accentRed),
                  title: Text(
                    isEn ? 'Block & Report this caller' : 'Bloquer et signaler ce numéro',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showOneTapReportModal(context, rawNum);
                  },
                ),
              ListTile(
                leading: Icon(Icons.gavel_rounded, color: Colors.red.shade400),
                title: Text(
                  isEn ? 'File Official Complaint (CRTC / FCC)' : 'Générer plainte officielle (CRTC / FCC)',
                  style: TextStyle(fontWeight: FontWeight.w600, color: Colors.red.shade400),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  OfficialComplaintModal.show(
                    context,
                    phoneNumberOrMasked: masked,
                    phoneHash: hash,
                    category: isBlocked ? 'fraud' : 'unsolicited_telecom',
                    riskScore: isBlocked ? 85 : 50,
                    incidentTime: call.timestamp != null && call.timestamp! > 0
                        ? DateTime.fromMillisecondsSinceEpoch(call.timestamp!)
                        : DateTime.now(),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: AppTheme.primaryColor),
                title: Text(
                  isEn ? 'Copy number' : 'Copier le numéro',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () async {
                  final messenger = ScaffoldMessenger.maybeOf(context);
                  Navigator.pop(ctx);
                  await Clipboard.setData(ClipboardData(text: rawNum));
                  HapticFeedback.lightImpact();
                  if (context.mounted) {
                    messenger?.showSnackBar(
                      SnackBar(
                        content: Text(isEn ? 'Number copied.' : 'Numéro copié.'),
                        behavior: SnackBarBehavior.floating,
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showOneTapReportModal(BuildContext context, String rawNumber) {
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.maybeLocaleOf(context)?.languageCode == 'en');
    final messenger = ScaffoldMessenger.maybeOf(context);
    final blacklistNotifier = ref.read(blacklistProvider.notifier);
    final blacklistController = ref.read(blacklistControllerProvider.notifier);
    String selectedCategory = 'fraud';
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 24,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          l10n?.blockAndReport ?? 'Bloquer & Signaler',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    CryptoUtils.maskPhoneNumber(rawNumber),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.accentRed),
                  ),
                  const SizedBox(height: 16),
                  Text(l10n?.reportReason ?? 'Motif du signalement :', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildChoiceChip(l10n?.categoryScam ?? 'Arnaque', 'fraud', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                      _buildChoiceChip(l10n?.categoryTelemarketing ?? 'Démarchage', 'telemarketing', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                      _buildChoiceChip(l10n?.categoryPhishing ?? 'Phishing', 'phishing', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                      _buildChoiceChip(l10n?.categoryRobocall ?? 'Automate / Silence', 'robocall', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  ShieldButton.destructive(
                    onPressed: isSubmitting
                        ? null
                        : () async {
                            setModalState(() => isSubmitting = true);
                            try {
                              final navigator = Navigator.maybeOf(ctx);
                              final result = await blacklistNotifier.reportSpam(
                                rawPhoneNumber: rawNumber,
                                category: selectedCategory,
                              );

                              if (navigator != null && navigator.canPop()) {
                                navigator.pop();
                              }
                              result.fold(
                                (failure) {
                                  messenger?.showSnackBar(
                                    SnackBar(content: Text(failure.message), backgroundColor: AppTheme.accentRed),
                                  );
                                },
                                (_) async {
                                  await CitizenImpactService.incrementReportsCount();
                                  blacklistController.loadBlacklist();
                                  final isRoleActive = await ref.read(callScreeningServiceProvider).isCallScreeningActive();
                                  if (!isRoleActive) {
                                    await ref.read(protectionStatusProvider.notifier).requestPermission();
                                  }
                                  messenger?.showSnackBar(
                                    SnackBar(
                                      content: Text(l10n?.reportSuccessMessage ?? 'Numéro bloqué et signalé avec succès.'),
                                      backgroundColor: AppTheme.accentGreen,
                                    ),
                                  );
                                },
                              );
                            } catch (e) {
                              final friendly = UserFriendlyError.from(e, isEn: isEn);
                              messenger?.showSnackBar(
                                SnackBar(content: Text(friendly.toToastString()), backgroundColor: AppTheme.accentRed),
                              );
                            } finally {
                              setModalState(() => isSubmitting = false);
                            }
                          },
                    isLoading: isSubmitting,
                    loadingLabel: isEn ? 'Blocking...' : 'Blocage en cours...',
                    icon: const Icon(Icons.block_rounded, size: 18),
                    label: l10n?.btnBlockThisNumber ?? 'Bloquer ce numéro',
                    fullWidth: true,
                    size: ShieldButtonSize.large,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showManualBlockModal(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.maybeLocaleOf(context)?.languageCode == 'en');
    final messenger = ScaffoldMessenger.maybeOf(context);
    final blacklistNotifier = ref.read(blacklistProvider.notifier);
    final blacklistController = ref.read(blacklistControllerProvider.notifier);
    String selectedCategory = 'fraud';
    final numberController = TextEditingController();
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 24,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          l10n?.blockManualDialogTitle ?? 'Bloquer un numéro indésirable',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: numberController,
                    keyboardType: TextInputType.phone,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: l10n?.blockManualNumberHint ?? 'Saisir un numéro (ex: 514-555-0199)',
                      prefixIcon: const Icon(Icons.phone_outlined, size: 20),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(l10n?.reportReason ?? 'Motif du signalement :', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildChoiceChip(l10n?.categoryScam ?? 'Arnaque', 'fraud', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                      _buildChoiceChip(l10n?.categoryTelemarketing ?? 'Démarchage', 'telemarketing', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                      _buildChoiceChip(l10n?.categoryPhishing ?? 'Phishing', 'phishing', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                      _buildChoiceChip(l10n?.categoryRobocall ?? 'Automate / Silence', 'robocall', selectedCategory, (cat) => setModalState(() => selectedCategory = cat)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  ShieldButton.destructive(
                    onPressed: isSubmitting
                        ? null
                        : () async {
                            final rawNumber = numberController.text.trim();
                            final digitCount = rawNumber.replaceAll(RegExp(r'\D'), '').length;
                            if (digitCount < 7) {
                              messenger?.showSnackBar(
                                SnackBar(
                                  content: Text(l10n?.reportInvalidPhone ?? 'Veuillez saisir un numéro de téléphone valide.'),
                                  backgroundColor: AppTheme.accentRed,
                                ),
                              );
                              return;
                            }

                            setModalState(() => isSubmitting = true);
                            try {
                              final navigator = Navigator.maybeOf(ctx);
                              final result = await blacklistNotifier.reportSpam(
                                rawPhoneNumber: rawNumber,
                                category: selectedCategory,
                              );

                              if (navigator != null && navigator.canPop()) {
                                navigator.pop();
                              }
                              result.fold(
                                (failure) {
                                  messenger?.showSnackBar(
                                    SnackBar(content: Text(failure.message), backgroundColor: AppTheme.accentRed),
                                  );
                                },
                                (_) async {
                                  await CitizenImpactService.incrementReportsCount();
                                  blacklistController.loadBlacklist();
                                  final isRoleActive = await ref.read(callScreeningServiceProvider).isCallScreeningActive();
                                  if (!isRoleActive) {
                                    await ref.read(protectionStatusProvider.notifier).requestPermission();
                                  }
                                  messenger?.showSnackBar(
                                    SnackBar(
                                      content: Text(l10n?.reportSuccessMessage ?? 'Numéro bloqué et signalé avec succès.'),
                                      backgroundColor: AppTheme.accentGreen,
                                    ),
                                  );
                                },
                              );
                            } catch (e) {
                              final friendly = UserFriendlyError.from(e, isEn: isEn);
                              messenger?.showSnackBar(
                                SnackBar(content: Text(friendly.toToastString()), backgroundColor: AppTheme.accentRed),
                              );
                            } finally {
                              setModalState(() => isSubmitting = false);
                            }
                          },
                    isLoading: isSubmitting,
                    loadingLabel: isEn ? 'Blocking...' : 'Blocage en cours...',
                    icon: const Icon(Icons.block_rounded, size: 18),
                    label: l10n?.btnBlockThisNumber ?? 'Bloquer ce numéro',
                    fullWidth: true,
                    size: ShieldButtonSize.large,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildChoiceChip(String label, String value, String current, ValueChanged<String> onSelected, {Color? activeColor}) {
    final selected = current == value;
    return ChoiceChip(
      label: Text(label, style: TextStyle(color: selected ? Colors.white : null, fontSize: 12)),
      selected: selected,
      selectedColor: activeColor ?? AppTheme.accentRed,
      onSelected: (_) => onSelected(value),
    );
  }

  Future<void> _auditRecentCalls() async {
    if (_isAuditingCalls) return;
    setState(() => _isAuditingCalls = true);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);

    try {
      final numbersToAudit = _recentCalls
          .map((c) => c.number?.trim() ?? '')
          .where((phoneNum) => phoneNum.isNotEmpty && phoneNum.length >= 7)
          .toSet()
          .toList();

      if (numbersToAudit.isEmpty) {
        if (mounted) setState(() => _isAuditingCalls = false);
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n?.auditNoVerifiableNumbers ?? 'Aucun numéro vérifiable dans le journal récent.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final results = await ApiService().checkNumbersBatch(numbersToAudit);
      if (mounted) setState(() => _isAuditingCalls = false);

      if (results != null) {
        int spamCount = 0;
        results.forEach((phoneStr, data) {
          if (data['is_spam'] == true || (data['risk_score'] as int? ?? 0) >= 50) {
            spamCount++;
          }
        });

        if (spamCount > 0) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(l10n?.auditCompletedSpam(spamCount) ?? 'Vérification terminée : $spamCount numéro(s) suspect(s) identifié(s) dans vos appels.'),
              backgroundColor: AppTheme.accentRed,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
            ),
          );
        } else {
          messenger.showSnackBar(
            SnackBar(
              content: Text(l10n?.auditCompletedClean(numbersToAudit.length) ?? 'Vérification terminée : Vos ${numbersToAudit.length} appels récents sont sains.'),
              backgroundColor: AppTheme.accentGreen,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n?.auditNetworkError ?? 'Impossible de vérifier les numéros pour l\'instant.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _isAuditingCalls = false);
      AppLogger.log('[ActivityPage] Erreur audit appels: $e');
    }
  }

  void _showBlockedDetailsModal(BuildContext context, BlacklistedEntry item) {
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.maybeLocaleOf(context)?.languageCode == 'en');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final catColor = _getCategoryColor(item.category);
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 20, 24, MediaQuery.of(ctx).viewInsets.bottom + 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _formatCategory(item.category, isEn),
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: catColor),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    item.maskedNumber.isNotEmpty ? item.maskedNumber : (l10n?.disputeProtectedNumber ?? 'Numéro protégé'),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 16, color: AppTheme.accentRed),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n?.disputeRiskScore(item.riskScore, item.reportsCount) ?? 'Score de risque : ${item.riskScore}% (${item.reportsCount} signalement(s))',
                          style: const TextStyle(fontSize: 13, color: AppTheme.accentRed, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    l10n?.disputeFilteredNotice ?? (isEn
                        ? 'This number is currently blocked. If this is a doctor, delivery person, or family member, you can unblock it anytime.'
                        : 'Ce numéro est actuellement bloqué. S\'il s\'agit d\'un médecin, d\'un livreur ou d\'un proche, vous pouvez le débloquer en un clic.'),
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ),
                const SizedBox(height: 20),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.accentGreen,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text(
                        isEn ? 'Unblock for me' : 'Débloquer pour moi',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.maybeOf(context);
                        final blacklistController = ref.read(blacklistControllerProvider.notifier);
                        Navigator.pop(ctx);
                        await blacklistController.unblockNumber(item.phoneHash);
                        messenger?.showSnackBar(
                          SnackBar(
                            content: Text(isEn ? 'Number unblocked for you.' : 'Numéro débloqué pour vous.'),
                            backgroundColor: AppTheme.accentGreen,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.verified_outlined, size: 18, color: AppTheme.primaryColor),
                      label: Text(
                        isEn ? 'Mark safe for community' : 'Signaler comme sûr pour tous',
                        style: const TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.bold),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showContestModal(context, item);
                      },
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        side: BorderSide(color: Colors.red.shade400.withValues(alpha: 0.5)),
                      ),
                      icon: Icon(Icons.gavel_rounded, size: 18, color: Colors.red.shade400),
                      label: Text(
                        isEn ? 'File Official Complaint (CRTC / FCC)' : 'Plainte Officielle (CRTC / FCC)',
                        style: TextStyle(color: Colors.red.shade400, fontWeight: FontWeight.bold),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        OfficialComplaintModal.show(
                          context,
                          phoneNumberOrMasked: item.maskedNumber.isNotEmpty ? item.maskedNumber : 'Numéro Masqué',
                          phoneHash: item.phoneHash,
                          category: item.category,
                          riskScore: item.riskScore,
                          incidentTime: item.updatedAt,
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

  void _showContestModal(BuildContext context, BlacklistedEntry item) {
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.maybeLocaleOf(context)?.languageCode == 'en');
    final messenger = ScaffoldMessenger.maybeOf(context);
    final blacklistNotifier = ref.read(blacklistProvider.notifier);
    String selectedReason = 'service';
    final commentController = TextEditingController();
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          return Padding(
            padding: EdgeInsets.only(
              left: 24,
              right: 24,
              top: 24,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          l10n?.disputeModalTitle ?? (isEn ? 'Unblock Legitimate Caller' : 'Débloquer un numéro légitime'),
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item.maskedNumber,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryColor),
                ),
                const SizedBox(height: 14),
                Text(
                  l10n?.disputeCallNature ?? (isEn ? 'Who is calling?' : 'Qui est ce correspondant ?'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildChoiceChip(l10n?.disputeReasonService ?? 'Service / Entreprise', 'service', selectedReason, (r) => setModalState(() => selectedReason = r), activeColor: AppTheme.accentGreen),
                    _buildChoiceChip(l10n?.disputeReasonPersonal ?? 'Personnel / Proche', 'personal', selectedReason, (r) => setModalState(() => selectedReason = r), activeColor: AppTheme.accentGreen),
                    _buildChoiceChip(l10n?.disputeReasonDelivery ?? 'Livraison / Colis', 'delivery', selectedReason, (r) => setModalState(() => selectedReason = r), activeColor: AppTheme.accentGreen),
                    _buildChoiceChip(l10n?.disputeReasonMedical ?? 'Santé / Médical', 'medical', selectedReason, (r) => setModalState(() => selectedReason = r), activeColor: AppTheme.accentGreen),
                    _buildChoiceChip(l10n?.disputeReasonMistake ?? 'Erreur de signalement', 'mistake', selectedReason, (r) => setModalState(() => selectedReason = r), activeColor: AppTheme.accentGreen),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: commentController,
                  maxLength: 500,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: l10n?.disputeCommentHint ?? 'Précisions utiles (ex: cabinet de mon médecin traitant)',
                    hintStyle: const TextStyle(fontSize: 13),
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          setModalState(() => isSubmitting = true);
                          final nav = Navigator.maybeOf(ctx);

                          try {
                            // Retrait réactif immédiat de la liste affichée
                            blacklistNotifier.removeEntryLocally(item.phoneHash);

                            final res = await ApiService().submitSafeReport(
                              phoneHash: item.phoneHash,
                              maskedNumber: item.maskedNumber,
                              reason: selectedReason,
                              comment: commentController.text.trim(),
                            );

                            if (nav != null && nav.canPop()) {
                              nav.pop();
                            }
                            if (res != null) {
                              await CitizenImpactService.incrementReportsCount();
                              final isAutoWhitelisted = res['auto_whitelisted'] == true;
                              final isOfflineQueued = res['offline_queued'] == true;

                              String toastMessage;
                              if (isAutoWhitelisted) {
                                toastMessage = isEn
                                    ? 'Number unblocked and permanently allowed.'
                                    : 'Numéro débloqué et autorisé pour vos prochains appels.';
                              } else if (isOfflineQueued) {
                                toastMessage = isEn
                                    ? 'Number unblocked on your phone!'
                                    : 'Numéro débloqué sur votre téléphone !';
                              } else {
                                toastMessage = l10n?.disputeSuccessToast ??
                                    (isEn
                                        ? 'Number unblocked and authorized!'
                                        : 'Numéro débloqué et autorisé !');
                              }

                              messenger?.showSnackBar(
                                SnackBar(
                                  content: Text(toastMessage),
                                  backgroundColor: AppTheme.accentGreen,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            } else {
                              messenger?.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    l10n?.disputeErrorToast ??
                                        (isEn
                                            ? 'Unable to record your dispute at this time.'
                                            : 'Impossible d\'enregistrer votre contestation.'),
                                  ),
                                  backgroundColor: AppTheme.accentRed,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            if (nav != null && nav.canPop()) {
                              nav.pop();
                            }
                            messenger?.showSnackBar(
                              SnackBar(
                                content: Text(isEn ? 'Error: $e' : 'Erreur: $e'),
                                backgroundColor: AppTheme.accentRed,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          } finally {
                            setModalState(() => isSubmitting = false);
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          l10n?.disputeSubmitBtn ?? 'Transmettre la contestation',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

  @override
  Widget build(BuildContext context) {
    ref.watch(localeProvider);
    final blacklistAsync = ref.watch(blacklistControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            l10n?.activityTitle ?? 'Activité Téléphonique',
            style: const TextStyle(fontWeight: FontWeight.bold),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            height: 44,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF131824) : const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: borderColor,
                width: 0.5,
              ),
            ),
            child: TabBar(
              controller: _tabController,
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              padding: const EdgeInsets.all(2),
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              indicator: BoxDecoration(
                color: AppTheme.primaryColor,
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primaryColor.withValues(alpha: 0.35),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              labelColor: Colors.white,
              unselectedLabelColor: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              tabs: [
                Tab(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.history_rounded, size: 16),
                          const SizedBox(width: 5),
                          Text(
                            l10n?.tabRecentCalls ?? 'Appels Récents',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Tab(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.shield_outlined, size: 16),
                          const SizedBox(width: 5),
                          Text(
                            l10n?.tabBlockedNumbers ?? 'Numéros Bloqués',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // TAB 1: HISTORIQUE DES APPELS
          _buildCallsTab(blacklistAsync.value ?? [], cardBg, borderColor, isDark, l10n),

          // TAB 2: NUMÉROS BLOQUÉS
          _buildBlockedListTab(blacklistAsync, cardBg, borderColor, isDark, l10n),
        ],
      ),
    );
  }

  Color _getCategoryColor(String category) {
    switch (category.toLowerCase()) {
      case 'fraud':
      case 'arnaque':
        return AppTheme.accentRed;
      case 'telemarketing':
      case 'démarchage':
        return AppTheme.accentOrange;
      case 'phishing':
        return const Color(0xFFDC2626);
      case 'robocall':
      case 'automate':
        return AppTheme.primaryDarkColor;
      default:
        return AppTheme.primaryColor;
    }
  }

  String _formatCategory(String category, bool isEn) {
    final cat = category.toLowerCase().trim();
    if (isEn) {
      if (cat.contains('fraud') || cat.contains('arnaque')) return 'FRAUD / SCAM';
      if (cat.contains('telemarketing') || cat.contains('démarchage') || cat.contains('demarchage')) return 'TELEMARKETING';
      if (cat.contains('phishing') || cat.contains('hameçonnage')) return 'PHISHING';
      if (cat.contains('robocall') || cat.contains('automate') || cat.contains('silence')) return 'ROBOCALL';
      if (cat.contains('wangiri')) return 'CALL-BACK SCAM';
      if (cat.contains('spoof')) return 'SPOOFED NUMBER';
      if (cat.contains('survey')) return 'SURVEY';
      return 'SUSPICIOUS CALL';
    } else {
      if (cat.contains('fraud') || cat.contains('arnaque')) return 'ARNAQUE';
      if (cat.contains('telemarketing') || cat.contains('démarchage') || cat.contains('demarchage')) return 'DÉMARCHAGE ABUSIF';
      if (cat.contains('phishing') || cat.contains('hameçonnage')) return 'HAMEÇONNAGE';
      if (cat.contains('robocall') || cat.contains('automate') || cat.contains('silence')) return 'APPEL ROBOTISÉ';
      if (cat.contains('wangiri')) return 'RAPPEL SURTAXÉ';
      if (cat.contains('spoof')) return 'NUMÉRO USURPÉ';
      if (cat.contains('survey')) return 'SONDAGE';
      return 'APPEL SUSPECT';
    }
  }

  Future<void> _quickUnblockAndAuthorize(BuildContext context, String rawNum, String hash, bool isEn) async {
    HapticFeedback.mediumImpact();
    final blacklistController = ref.read(blacklistControllerProvider.notifier);
    final emergencyWhitelist = ref.read(emergencyWhitelistProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      if (hash.isNotEmpty) {
        await blacklistController.unblockNumber(hash);
      }
      if (rawNum.isNotEmpty) {
        await emergencyWhitelist.addContact(
              rawNumber: rawNum,
              label: isEn ? 'Authorized Caller' : 'Correspondant Autorisé',
            );
      }
      await blacklistController.loadBlacklist();
      if (context.mounted) {
        messenger?.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isEn
                        ? '${CryptoUtils.maskPhoneNumber(rawNum)} is now authorized and protected.'
                        : '${CryptoUtils.maskPhoneNumber(rawNum)} est maintenant autorisé et protégé.',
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
      }
    } catch (_) {}
  }

  Widget _buildCallsTab(List<BlacklistedEntry> blockedList, Color cardBg, Color borderColor, bool isDark, AppLocalizations? l10n) {
    if (_isLoadingCalls) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_recentCalls.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.phone_paused_rounded, size: 48, color: AppTheme.primaryColor),
              ),
              const SizedBox(height: 18),
              Text(
                l10n?.noRecentCalls ?? 'Aucun appel récent',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                l10n?.noRecentCallsDesc ?? 'Les appels récents s\'afficheront ici avec leur état de sécurité.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary(isDark), fontSize: 13, height: 1.4),
              ),
            ],
          ),
        ),
      );
    }

    final blockedHashes = blockedList.map((b) => b.phoneHash).toSet();
    final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');

    final auditHeader = Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.security_update_good_rounded, color: AppTheme.primaryColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n?.auditHeaderTitle ?? (isEn ? 'Check Recent Calls' : 'Vérifier mes appels récents'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  l10n?.auditHeaderDesc ?? (isEn ? 'Scans your last 50 calls to detect potential spam' : 'Analyse vos 50 derniers appels pour détecter d\'éventuels spams'),
                  style: TextStyle(color: AppTheme.textSecondary(isDark), fontSize: 11),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: TextButton(
              onPressed: _isAuditingCalls ? null : _auditRecentCalls,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: _isAuditingCalls
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      l10n?.auditHeaderBtn ?? (isEn ? 'Check' : 'Vérifier'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
            ),
          ),
        ],
      ),
    );

    return RefreshIndicator(
      onRefresh: () async {
        final blacklistController = ref.read(blacklistControllerProvider.notifier);
        CallLogHelper.invalidateCache();
        await _loadCallHistory(requestPermission: true);
        await blacklistController.loadBlacklist();
        if (mounted) {
          ref.invalidate(citizenImpactProvider);
        }
      },
      child: ListView.separated(
        padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 110),
        itemCount: _recentCalls.length + 1,
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (ctx, index) {
          if (index == 0) {
            return auditHeader;
          }
          final call = _recentCalls[index - 1];
          final rawNum = call.number ?? '';
          final hash = rawNum.isNotEmpty ? CryptoUtils.hashPhoneNumber(rawNum) : '';
          final isBlocked = blockedHashes.contains(hash);
          final dateStr = _formatRelativeTime(call.timestamp, l10n);
          final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');

          IconData callIcon;
          Color callColor;
          String statusDesc;

          if (isBlocked || call.callType == call_log.CallType.blocked || call.callType == call_log.CallType.rejected) {
            callIcon = Icons.call_end_rounded;
            callColor = AppTheme.accentRed;
            statusDesc = l10n?.spamBlocked ?? (isEn ? 'Blocked spam' : 'Spam bloqué');
          } else if (call.callType == call_log.CallType.outgoing) {
            callIcon = Icons.call_made_rounded;
            callColor = AppTheme.primaryColor;
            statusDesc = isEn ? 'Outgoing call' : 'Appel sortant';
          } else if (call.callType == call_log.CallType.missed) {
            callIcon = Icons.call_missed_rounded;
            callColor = AppTheme.accentOrange;
            statusDesc = isEn ? 'Missed call' : 'Appel manqué';
          } else {
            callIcon = Icons.call_received_rounded;
            callColor = AppTheme.accentGreen;
            statusDesc = l10n?.incomingCall ?? (isEn ? 'Incoming call' : 'Appel entrant');
          }

          final defaultUnknown = l10n?.unknownCaller ?? 'Inconnu';
          final titleText = call.name?.isNotEmpty == true ? call.name! : (rawNum.isNotEmpty ? CryptoUtils.maskPhoneNumber(rawNum) : defaultUnknown);

          final itemWidget = ShieldCard(
            customBg: cardBg,
            child: ListTile(
              onTap: rawNum.isNotEmpty ? () => _showCallActionSheet(context, call, isBlocked, hash) : null,
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: callColor.withValues(alpha: isDark ? 0.15 : 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: callColor.withValues(alpha: isDark ? 0.25 : 0.15),
                    width: 1,
                  ),
                ),
                child: Icon(
                  callIcon,
                  color: callColor,
                  size: 20,
                ),
              ),
              title: Text(
                titleText,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  letterSpacing: -0.2,
                  color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '$dateStr • $statusDesc',
                style: TextStyle(
                  fontSize: 12,
                  color: isBlocked ? AppTheme.accentRed : (isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: isBlocked
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ShieldBadge(
                          label: l10n?.badgeBlocked ?? 'Bloqué',
                          variant: ShieldBadgeVariant.danger,
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(Icons.lock_open_rounded, color: AppTheme.accentGreen, size: 20),
                          tooltip: isEn ? 'Unblock and authorize' : 'Débloquer et autoriser',
                          onPressed: rawNum.isNotEmpty
                              ? () => _quickUnblockAndAuthorize(context, rawNum, hash, isEn)
                              : null,
                        ),
                      ],
                    )
                  : IconButton(
                      icon: const Icon(Icons.shield_outlined, color: AppTheme.accentRed, size: 20),
                      tooltip: l10n?.btnBlockThisNumber ?? 'Bloquer ce numéro',
                      onPressed: rawNum.isNotEmpty
                          ? () {
                              HapticFeedback.lightImpact();
                              _showOneTapReportModal(context, rawNum);
                            }
                          : null,
                    ),
            ),
          );

          if (rawNum.isEmpty) {
            return itemWidget;
          }

          return Dismissible(
            key: ValueKey('call_${call.timestamp}_$index'),
            direction: isBlocked ? DismissDirection.startToEnd : DismissDirection.horizontal,
            background: Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: AppTheme.accentGreen,
                borderRadius: BorderRadius.circular(16),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_user_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      isEn ? 'Authorize (Safe)' : 'Autoriser (Sûr)',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
            secondaryBackground: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: AppTheme.accentRed,
                borderRadius: BorderRadius.circular(16),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.shield_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      l10n?.blockAndReport ?? 'Bloquer & Signaler',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
            confirmDismiss: (direction) async {
              HapticFeedback.mediumImpact();
              if (direction == DismissDirection.startToEnd) {
                await _quickUnblockAndAuthorize(context, rawNum, hash, isEn);
              } else {
                _showOneTapReportModal(context, rawNum);
              }
              return false;
            },
            child: itemWidget,
          );
        },
      ),
    );
  }

  Widget _buildBlockedListTab(AsyncValue<List<BlacklistedEntry>> blacklistAsync, Color cardBg, Color borderColor, bool isDark, AppLocalizations? l10n) {
    final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');
    final publicThreatCount = ref.watch(publicThreatIntelCountProvider).value ?? 250;

    return blacklistAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text(isEn ? 'Error: $err' : 'Erreur: $err')),
      data: (entries) {
        // Règle stricte de confidentialité et d'ergonomie :
        // Seuls les numéros explicitement bloqués par l'utilisateur apparaissent ici.
        // Les menaces publiques de la base de données restent filtrées silencieusement en arrière-plan.
        final userEntries = entries.where((e) => e.isUserReported).toList();
        final filtered = userEntries.where((e) {
          if (_searchFilter.isEmpty) return true;
          return e.maskedNumber.toLowerCase().contains(_searchFilter) ||
              e.category.toLowerCase().contains(_searchFilter);
        }).toList();

        // 1. Bannière d'information sur la protection active en arrière-plan
        final bannerWidget = Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppTheme.primaryColor.withValues(alpha: 0.10),
                AppTheme.accentGreen.withValues(alpha: 0.08),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppTheme.primaryColor.withValues(alpha: 0.2),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.shield_outlined, color: AppTheme.primaryColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l10n?.publicThreatsBannerTitle ?? (isEn ? 'Automatic Protection Active' : 'Protection automatique active'),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.accentGreen.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '$publicThreatCount ${isEn ? "blocked" : "numéros bloqués"}',
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.accentGreen),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n?.publicThreatsBannerDesc(publicThreatCount) ??
                          (isEn
                              ? '$publicThreatCount known scams are automatically blocked in the background. Your personal blocklist is shown below.'
                              : '$publicThreatCount arnaques connues sont automatiquement bloquées pour vous protéger. Vos blocages personnels sont listés ci-dessous.'),
                      style: TextStyle(color: AppTheme.textSecondary(isDark), fontSize: 11, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

        return Column(
          children: [
            bannerWidget,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      onChanged: (val) => setState(() => _searchFilter = val.trim().toLowerCase()),
                      decoration: InputDecoration(
                        hintText: l10n?.searchBlockedPlaceholder ?? 'Rechercher un numéro bloqué...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: AppTheme.accentRed,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 22),
                    tooltip: l10n?.blockManualBtn ?? 'Bloquer un numéro',
                    onPressed: () => _showManualBlockModal(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  final blacklistController = ref.read(blacklistControllerProvider.notifier);
                  try {
                    await blacklistController.syncWithServer();
                  } catch (_) {}
                  if (mounted) {
                    ref.invalidate(bloomFilterProvider);
                    ref.invalidate(citizenImpactProvider);
                    ref.invalidate(publicThreatIntelCountProvider);
                  }
                },
                child: filtered.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 110),
                        children: [
                          SizedBox(height: MediaQuery.of(context).size.height * 0.10),
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(20),
                                    decoration: BoxDecoration(
                                      color: AppTheme.accentGreen.withValues(alpha: 0.1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.verified_user_rounded, size: 48, color: AppTheme.accentGreen),
                                  ),
                                  const SizedBox(height: 18),
                                  Text(
                                    _searchFilter.isEmpty
                                        ? (l10n?.noBlockedNumbers ?? (isEn ? 'No personally blocked numbers' : 'Aucun numéro bloqué par vous'))
                                        : (l10n?.noResultsFound ?? 'Aucun résultat trouvé'),
                                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _searchFilter.isEmpty
                                        ? (l10n?.noBlockedNumbersDesc ?? (isEn ? 'The numbers you block yourself will appear here. General scams are filtered automatically.' : 'Les numéros que vous décidez de bloquer s\'afficheront ici. Les arnaques connues sont déjà bloquées automatiquement.'))
                                        : (l10n?.tryAnotherSearch ?? 'Essayez avec un autre terme de recherche.'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: AppTheme.textSecondary(isDark), fontSize: 13, height: 1.4),
                                  ),
                                  if (_searchFilter.isEmpty) ...[
                                    const SizedBox(height: 20),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppTheme.accentRed,
                                        side: const BorderSide(color: AppTheme.accentRed),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                                      ),
                                      icon: const Icon(Icons.shield_outlined, size: 18),
                                      label: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          l10n?.blockManualBtn ?? 'Bloquer un numéro',
                                          style: const TextStyle(fontWeight: FontWeight.bold),
                                          maxLines: 1,
                                        ),
                                      ),
                                      onPressed: () => _showManualBlockModal(context),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(left: 16, right: 16, top: 8, bottom: 110),
                        itemCount: filtered.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 8),
                        itemBuilder: (ctx, index) {
                          final item = filtered[index];
                          final catColor = _getCategoryColor(item.category);

                          final tileWidget = ShieldCard(
                            customBg: cardBg,
                            customBorderColor: borderColor,
                            child: ListTile(
                              onTap: () => _showBlockedDetailsModal(context, item),
                              leading: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: catColor.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.block_rounded, color: catColor, size: 18),
                              ),
                              title: Text(
                                item.maskedNumber.isNotEmpty ? item.maskedNumber : (l10n?.maskedNumberDefault ?? 'Numéro masqué'),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: ShieldBadge(
                                      label: _formatCategory(item.category, isEn),
                                      customColor: catColor,
                                    ),
                                  ),
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: ShieldBadge(
                                      label: '${item.riskScore}% ${l10n?.riskWord ?? "risque"}',
                                      variant: ShieldBadgeVariant.danger,
                                    ),
                                  ),
                                  IconButton(
                                    padding: const EdgeInsets.all(6),
                                    constraints: const BoxConstraints(),
                                    icon: Icon(Icons.lock_open_rounded, size: 18, color: AppTheme.textSecondary(isDark)),
                                    tooltip: l10n?.unblockActionBtn ?? (isEn ? 'Unblock' : 'Débloquer'),
                                    onPressed: () async {
                                      HapticFeedback.lightImpact();
                                      final messenger = ScaffoldMessenger.maybeOf(context);
                                      final blacklistController = ref.read(blacklistControllerProvider.notifier);
                                      await blacklistController.unblockNumber(item.phoneHash);
                                      messenger?.showSnackBar(
                                        SnackBar(
                                          content: Text(l10n?.unblockSuccessToast ?? (isEn ? 'Number unblocked successfully.' : 'Numéro débloqué avec succès.')),
                                          backgroundColor: AppTheme.accentGreen,
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );

                          return Dismissible(
                            key: ValueKey('blocked_${item.phoneHash}'),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              decoration: BoxDecoration(
                                color: AppTheme.accentGreen,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.lock_open_rounded, color: Colors.white, size: 20),
                                    const SizedBox(width: 8),
                                    Text(
                                      l10n?.unblockActionBtn ?? (isEn ? 'Unblock' : 'Débloquer'),
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            confirmDismiss: (direction) async {
                              HapticFeedback.mediumImpact();
                              final messenger = ScaffoldMessenger.maybeOf(context);
                              final blacklistController = ref.read(blacklistControllerProvider.notifier);
                              await blacklistController.unblockNumber(item.phoneHash);
                              messenger?.showSnackBar(
                                SnackBar(
                                  content: Text(l10n?.unblockSuccessToast ?? (isEn ? 'Number unblocked successfully.' : 'Numéro débloqué avec succès.')),
                                  backgroundColor: AppTheme.accentGreen,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                              return true;
                            },
                            child: tileWidget,
                          );
                        },
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

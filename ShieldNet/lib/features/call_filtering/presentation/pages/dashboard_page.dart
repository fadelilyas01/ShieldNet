import 'dart:async';
import 'package:shieldnet/core/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/security/crypto_utils.dart';
import '../../../../core/security/phone_number_validator.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../controllers/blacklist_controller.dart';
import '../../../../core/services/night_shield_service.dart';
import '../../../../core/services/call_log_helper.dart';
import '../widgets/clipboard_banner.dart';
import '../widgets/action_capsule_bar.dart';
import '../widgets/zen_shield_hero.dart';
import '../widgets/security_score_booster_sheet.dart';
import '../widgets/quick_number_scanner_card.dart';
import '../widgets/offline_protection_status_card.dart';
import '../widgets/metrics_strip.dart';
import '../widgets/regional_threat_card.dart';
import '../../../community/presentation/widgets/citizen_impact_card.dart';
import '../../../../core/widgets/app_logo.dart';
import '../widgets/telecom_security_tip_card.dart';
import '../widgets/monthly_serenity_report_card.dart';
import '../../../sms_inspector/presentation/pages/sms_inspector_page.dart';
import '../../../../core/services/home_widget_sync_service.dart';
import '../../../../core/widgets/shield_button.dart';
import '../../../../core/widgets/shield_icon_button.dart';
import '../../../../core/widgets/shield_skeleton.dart';
import '../../../../core/widgets/shield_badge.dart';
import '../../../../core/widgets/shield_card.dart';
import '../../../../core/utils/safe_state.dart';
import '../widgets/official_complaint_modal.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage>
    with WidgetsBindingObserver, SafeState<DashboardPage> {
  int _interceptedCallsCount = 0;
  final _quickCheckController = TextEditingController();
  String? _detectedClipboardContent;
  bool _isClipboardLinkOrSms = false;
  String? _dismissedClipboardContent;
  Timer? _initTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Différer les I/O secondaires pour garantir une fluidité absolue dès le lancement (60 fps).
      // Aucun accès automatique au presse-papier au démarrage pour éviter la bannière système intrusive (Android 14+ / iOS 16+).
      _initTimer = Timer(const Duration(milliseconds: 700), () {
        if (mounted) {
          _loadInterceptedMetrics();
        }
      });
    });
  }

  @override
  void dispose() {
    _initTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _quickCheckController.dispose();
    super.dispose();
  }

  DateTime? _lastResumeCheck;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final now = DateTime.now();
      if (_lastResumeCheck == null || now.difference(_lastResumeCheck!).inSeconds > 15) {
        _lastResumeCheck = now;
        ref.read(protectionStatusProvider.notifier).checkStatus();
        _loadInterceptedMetrics();
      }
    }
  }

  Future<void> _checkClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim();
      if (text == null || text.isEmpty) return;

      if (text == _detectedClipboardContent || text == _dismissedClipboardContent) return;

      // Détection intelligente de liens web ou de messages de phishing/colis
      final lower = text.toLowerCase();
      final hasLink = lower.contains('http://') ||
          lower.contains('https://') ||
          lower.contains('bit.ly/') ||
          lower.contains('tinyurl.com/') ||
          lower.contains('.link/') ||
          lower.contains('.top/') ||
          lower.contains('.delivery/');

      final hasParcelOrPhishKeywords = lower.contains('colis') ||
          lower.contains('chronopost') ||
          lower.contains('mondial relay') ||
          lower.contains('douane') ||
          lower.contains('livraison') ||
          lower.contains('banque') ||
          lower.contains('package') ||
          lower.contains('delivery') ||
          lower.contains('usps') ||
          lower.contains('fedex');

      if (hasLink || (hasParcelOrPhishKeywords && text.length > 15)) {
        if (mounted) {
          setState(() {
            _detectedClipboardContent = text;
            _isClipboardLinkOrSms = true;
          });
        }
        return;
      }

      // Détection de numéro de téléphone standard
      final digitCount = text.replaceAll(RegExp(r'\D'), '').length;
      final isValidPhone = digitCount >= 7 && digitCount <= 16 && RegExp(r'^[\+]?[\d\s\-\.\(\)]{7,20}$').hasMatch(text);

      if (isValidPhone) {
        if (mounted) {
          setState(() {
            _detectedClipboardContent = text;
            _isClipboardLinkOrSms = false;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _loadInterceptedMetrics() async {
    try {
      final status = await Permission.phone.status;
      if (!status.isGranted) return;

      final entries = await CallLogHelper.getSafeEntries(limit: 50);
      if (entries.isEmpty) return;

      final list = await DatabaseHelper.instance.getAllBlacklistedNumbers();
      final hashes = list.map((e) => e.phoneHash).toSet();
      int intercepted = 0;
      for (var entry in entries) {
        final num = entry.number;
        if (num != null && num.isNotEmpty && hashes.contains(CryptoUtils.hashPhoneNumber(num))) {
          intercepted++;
        }
      }
      if (mounted) {
        setState(() => _interceptedCallsCount = intercepted);
        // Synchronisation automatique et silencieuse avec le Widget d'écran d'accueil Android
        HomeWidgetSyncService.updateWidgetData(
          isProtectionActive: ref.read(protectionStatusProvider).value ?? true,
          blockedCountToday: intercepted,
          totalBlockedInCache: list.length,
        );
      }
    } catch (e) {
      AppLogger.log('[DashboardPage] Impossible de charger les métriques d\'interception: $e');
    }
  }

  void _showQuickVerificationDialog(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                const Icon(Icons.search_rounded, color: AppTheme.primaryColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n?.dialogCheckNumber ?? (isEn ? 'Verify a Number' : 'Vérifier un Numéro'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n?.dialogCheckPrompt ??
                        (isEn
                            ? 'Received a call from an unfamiliar number? Check here instantly to know if it is safe to answer:'
                            : 'Vous avez reçu un appel d\'un numéro inconnu ? Vérifiez immédiatement s\'il s\'agit d\'un correspondant fiable ou d\'un spam :'),
                    style: const TextStyle(fontSize: 13, color: Colors.grey, height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _quickCheckController,
                    keyboardType: TextInputType.phone,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: '+1 800 123 4567',
                      prefixIcon: const Icon(Icons.phone_outlined, size: 20),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.content_paste_rounded, size: 20, color: AppTheme.primaryColor),
                        tooltip: isEn ? 'Paste from clipboard' : 'Coller depuis le presse-papier',
                        onPressed: () async {
                          try {
                            final data = await Clipboard.getData(Clipboard.kTextPlain);
                            final text = data?.text?.trim();
                            if (text != null && text.isNotEmpty) {
                              setDialogState(() {
                                _quickCheckController.text = text;
                              });
                            }
                          } catch (_) {}
                        },
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              ShieldButton.ghost(
                onPressed: () => Navigator.pop(ctx),
                label: l10n?.btnCancel ?? (isEn ? 'Cancel' : 'Annuler'),
              ),
              ShieldButton.primary(
                onPressed: () {
                  final phone = _quickCheckController.text.trim();
                  if (phone.isNotEmpty) {
                    Navigator.pop(ctx);
                    _executeVerification(phone);
                  }
                },
                label: l10n?.btnVerify ?? (isEn ? 'Verify' : 'Vérifier'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _executeVerification(String rawPhone) async {
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final prefs = await SharedPreferences.getInstance();
      final userPhone = prefs.getString('user_phone_number') ?? prefs.getString('flutter.user_phone_number') ?? '';
      final isNeighborSpoof = userPhone.isNotEmpty && PhoneNumberValidator.isNeighborSpoofing(rawPhone, userPhone);
      final checkUseCase = ref.read(checkNumberUseCaseProvider);
      final analysisEither = await checkUseCase(rawPhone);

      if (!mounted) return;
      Navigator.pop(context);

      analysisEither.fold(
        (failure) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(failure.message), backgroundColor: AppTheme.accentRed),
          );
        },
        (analysis) {
          final isSpam = analysis.isSpam || isNeighborSpoof;
          final isWhitelisted = analysis.isWhitelisted && !isNeighborSpoof;
          final effectiveRiskScore = isNeighborSpoof && analysis.riskScore < 85 ? 85 : analysis.riskScore;

          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(
                    isWhitelisted
                        ? Icons.verified_user_rounded
                        : (isSpam ? Icons.warning_amber_rounded : Icons.check_circle_rounded),
                    color: isWhitelisted
                        ? AppTheme.primaryColor
                        : (isSpam ? AppTheme.accentRed : AppTheme.accentGreen),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isWhitelisted
                          ? (l10n?.dialogVerified ?? 'Numéro Vérifié')
                          : (isNeighborSpoof
                              ? (isEn ? 'Fake Local Number' : 'Faux numéro de votre région')
                              : (isSpam ? (l10n?.dialogSpamDetected ?? 'Attention : Spam Détecté') : (l10n?.dialogSafeNumber ?? 'Numéro Sûr'))),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        CryptoUtils.maskPhoneNumber(rawPhone),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      if (isSpam)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.accentRed.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Risque $effectiveRiskScore%',
                            style: const TextStyle(
                              color: AppTheme.accentRed,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (isNeighborSpoof || analysis.algorithmicResult.detectedAnomalies.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.orange.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.accentOrange),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isNeighborSpoof
                                  ? (isEn
                                      ? 'Warning: this caller copies the first digits of your phone number.'
                                      : 'Attention : ce numéro copie le début du vôtre pour vous tromper.')
                                  : analysis.algorithmicResult.primaryRiskFactor,
                              style: const TextStyle(fontSize: 11, color: AppTheme.accentOrange, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    isWhitelisted
                        ? (l10n?.dialogVerifiedDesc ??
                            (isEn ? 'This caller is verified and certified safe.' : 'Ce correspondant est vérifié et certifié de confiance.'))
                        : (isSpam
                            ? (l10n?.dialogSpamDesc ??
                                (isEn
                                    ? 'This caller has been reported by the community. ShieldNet recommends not answering or calling back.'
                                    : 'Ce correspondant a été signalé comme indésirable par la communauté. ShieldNet vous recommande de ne pas décrocher ni rappeler.'))
                            : (l10n?.dialogSafeDesc ??
                                (isEn
                                    ? 'No malicious reports found. This number appears safe to answer.'
                                    : 'Aucun signalement suspect. Vous pouvez communiquer en toute sérénité.'))),
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
              ),
              actions: [
                if (isSpam)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      side: BorderSide(color: Colors.red.shade400.withValues(alpha: 0.5)),
                    ),
                    icon: Icon(Icons.gavel_rounded, size: 15, color: Colors.red.shade400),
                    label: Text(
                      isEn ? 'CRTC / FCC Complaint' : 'Plainte CRTC / FCC',
                      style: TextStyle(color: Colors.red.shade400, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      OfficialComplaintModal.show(
                        context,
                        phoneNumberOrMasked: CryptoUtils.maskPhoneNumber(rawPhone),
                        phoneHash: CryptoUtils.hashPhoneNumber(rawPhone),
                        category: analysis.localMatch?.category ?? 'fraud',
                        riskScore: analysis.riskScore,
                      );
                    },
                  ),
                TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n?.btnUnderstood ?? 'Compris')),
              ],
            ),
          );
        },
      );
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEn ? 'Error during phone number verification: $e' : 'Erreur lors de la vérification du numéro: $e'),
            backgroundColor: AppTheme.accentRed,
          ),
        );
      }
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
      return 'SUSPICIOUS NUMBER';
    } else {
      if (cat.contains('fraud') || cat.contains('arnaque')) return 'ARNAQUE';
      if (cat.contains('telemarketing') || cat.contains('démarchage') || cat.contains('demarchage')) return 'DÉMARCHAGE ABUSIF';
      if (cat.contains('phishing') || cat.contains('hameçonnage')) return 'HAMEÇONNAGE';
      if (cat.contains('robocall') || cat.contains('automate') || cat.contains('silence')) return 'APPEL ROBOTISÉ';
      if (cat.contains('wangiri')) return 'RAPPEL SURTAXÉ';
      if (cat.contains('spoof')) return 'NUMÉRO USURPÉ';
      if (cat.contains('survey')) return 'SONDAGE';
      return 'NUMÉRO SUSPECT';
    }
  }

  Color _getCategoryColor(String category) {
    final cat = category.toLowerCase().trim();
    if (cat.contains('fraud') || cat.contains('arnaque') || cat.contains('phishing') || cat.contains('hameçonnage')) {
      return AppTheme.accentRed;
    }
    if (cat.contains('robocall') || cat.contains('automate') || cat.contains('wangiri') || cat.contains('spoof')) {
      return AppTheme.accentOrange;
    }
    return AppTheme.primaryLightColor;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localeProvider);
    final protectionState = ref.watch(protectionStatusProvider);
    final blacklistAsync = ref.watch(blacklistControllerProvider);
    final isContactsOnly = ref.watch(contactsOnlyProvider);
    final nightShieldState = ref.watch(nightShieldProvider);
    final impactAsync = ref.watch(citizenImpactProvider(_interceptedCallsCount));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);

    final totalBlocked = blacklistAsync.value?.where((e) => e.isUserReported).length ?? 0;
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');
    final isProtectionActive = protectionState.value ?? false;
    final isSeniorMode = ref.watch(seniorModeProvider);
    final regionalThreatsAsync = ref.watch(regionalThreatsProvider);
    final settings = ref.watch(appSettingsProvider);

    int computedSecurityScore = 20;
    if (isProtectionActive) {
      computedSecurityScore = 50; // Bouclier principal actif
      if (totalBlocked > 0 || (blacklistAsync.value?.isNotEmpty ?? false)) {
        computedSecurityScore += 15; // Base locale de signatures
      }
      if (settings.smsAnalysis) {
        computedSecurityScore += 25; // Filtrage intelligent des SMS & Liens
      }
      if (settings.autoSync) {
        computedSecurityScore += 10; // Mises à jour automatiques des menaces
      }
      if (isContactsOnly) {
        computedSecurityScore += 10; // Mode contacts stricts
      }
      computedSecurityScore = computedSecurityScore.clamp(0, 100);
    }

    return Scaffold(
      appBar: AppBar(
        title: const ShieldNetLogo.withText(size: 26, fontSize: 18),
        actions: [
          ShieldIconButton(
            icon: Icons.content_paste_search_rounded,
            tooltip: isEn ? 'Scan copied number or SMS' : 'Analyser le numéro ou SMS copié',
            onPressed: () async {
              _dismissedClipboardContent = null;
              await _checkClipboard();
              if (!context.mounted) return;
              if (_detectedClipboardContent == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      isEn
                          ? 'No phone number or suspicious link found in clipboard.'
                          : 'Aucun numéro ou lien suspect détecté dans le presse-papier.',
                    ),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
          ),
          ShieldIconButton(
            icon: Icons.search_rounded,
            tooltip: l10n?.dialogCheckNumber ?? (isEn ? 'Verify a number' : 'Vérifier un numéro'),
            onPressed: () => _showQuickVerificationDialog(context),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final blacklistController = ref.read(blacklistControllerProvider.notifier);
          try {
            await blacklistController.syncWithServer();
          } catch (e) {
            AppLogger.log('[Dashboard] Erreur de synchronisation réseau: $e');
          }
          await _loadInterceptedMetrics();
          if (mounted) {
            ref.invalidate(citizenImpactProvider);
            ref.invalidate(regionalThreatsProvider);
            ref.invalidate(bloomFilterProvider);
            ref.invalidate(offlineQueueCountProvider);
          }
        },
        child: ListView(
          padding: const EdgeInsets.only(left: 20.0, right: 20.0, top: 16.0, bottom: 110.0),
          children: [
            // En-tête épuré et contemporain avec indicateur de statut en direct
            Padding(
              padding: const EdgeInsets.only(bottom: 20.0, top: 4.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              isEn ? 'PROTECTION ARMED' : 'BOUCLIER ACTIF',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                color: isDark ? AppTheme.primaryLightColor : AppTheme.primaryDarkColor,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isEn ? '100% PRIVATE' : 'CONFIDENTIEL',
                                style: const TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.accentGreen,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            isEn ? 'Protection Center' : 'Tableau de Bord',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                              color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: (isProtectionActive ? AppTheme.accentGreen : AppTheme.accentRed)
                          .withValues(alpha: isDark ? 0.14 : 0.08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: (isProtectionActive ? AppTheme.accentGreen : AppTheme.accentRed)
                            .withValues(alpha: isDark ? 0.35 : 0.22),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: isProtectionActive ? AppTheme.accentGreen : AppTheme.accentRed,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: (isProtectionActive ? AppTheme.accentGreen : AppTheme.accentRed)
                                    .withValues(alpha: 0.6),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isProtectionActive
                              ? (isEn ? 'Protected' : 'Protégé')
                              : (isEn ? 'Paused' : 'En pause'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                            color: isProtectionActive ? AppTheme.accentGreen : AppTheme.accentRed,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // BANDEAU MODE SÉNIORS / ACCESSIBILITÉ RENFORCÉE
            if (isSeniorMode)
              Container(
                margin: const EdgeInsets.only(bottom: 18),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppTheme.primaryColor, width: 1.8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.accessibility_new_rounded, color: AppTheme.primaryColor, size: 26),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n?.seniorModeActiveTitle ?? (isEn ? 'Simplified Mode Active' : 'Mode Simplifié Actif'),
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppTheme.primaryColor),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isEn
                          ? 'Your family & 911 can always reach you. Scammers are blocked silently.'
                          : 'Vos proches et le 911 peuvent toujours vous joindre. Les arnaques sont bloquées en silence.',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),

            // BANDEAU ALERTE MENACES RÉGIONALES (SPOOFING CIBLÉ)
            regionalThreatsAsync.maybeWhen(
              data: (summary) => summary != null ? RegionalThreatCard(summary: summary) : const SizedBox.shrink(),
              orElse: () => const SizedBox.shrink(),
            ),

            // BANDEAU DU PRESSE-PAPIER INTELLIGENT
            if (_detectedClipboardContent != null) ...[
              ClipboardBanner(
                detectedContent: _detectedClipboardContent!,
                isLinkOrSms: _isClipboardLinkOrSms,
                onVerify: () {
                  final content = _detectedClipboardContent!;
                  final isLink = _isClipboardLinkOrSms;
                  setState(() => _detectedClipboardContent = null);
                  if (isLink) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SmsInspectorPage(initialText: content),
                      ),
                    );
                  } else {
                    _executeVerification(content);
                  }
                },
                onDismiss: () {
                  setState(() {
                    _dismissedClipboardContent = _detectedClipboardContent;
                    _detectedClipboardContent = null;
                  });
                },
              ),
              const SizedBox(height: 14),
            ],

            // Carte principale héroïque de statut de protection (ZenShieldHero)
            protectionState.when(
              data: (isActive) => ZenShieldHero(
                isActive: isActive,
                isContactsOnly: isContactsOnly,
                isNightWindow: nightShieldState.isCurrentlyInNightWindow,
                blockedCount: totalBlocked,
                securityPercentage: computedSecurityScore,
                onImproveScore: () {
                  SecurityScoreBoosterSheet.show(context);
                },
                onToggleProtection: () {
                  ref.read(protectionStatusProvider.notifier).toggleProtection();
                },
                onActivateProtection: () async {
                  final protectionNotifier = ref.read(protectionStatusProvider.notifier);
                  final activated = await protectionNotifier.requestPermission();
                  if (!context.mounted) return;
                  HapticFeedback.mediumImpact();
                  final successMsg = l10n?.protectionActiveSuccess ?? 'Protection ShieldNet activée avec succès !';
                  final permMsg = l10n?.protectionPermissionRequired ?? 'Veuillez accorder les autorisations pour activer la protection.';
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    SnackBar(
                      content: Row(
                        children: [
                          Icon(activated ? Icons.check_circle_rounded : Icons.error_outline_rounded, color: Colors.white),
                          const SizedBox(width: 10),
                          Expanded(child: Text(activated ? successMsg : permMsg, style: const TextStyle(fontWeight: FontWeight.w600))),
                        ],
                      ),
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      backgroundColor: activated ? AppTheme.accentGreen : AppTheme.accentRed,
                    ),
                  );
                },
              ),
              loading: () => Container(
                padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                decoration: AppTheme.cardDecoration(isDark, customBg: cardBg),
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ShieldSkeleton.circle(size: 76),
                    SizedBox(height: 20),
                    ShieldSkeleton(width: 140, height: 16),
                    SizedBox(height: 8),
                    ShieldSkeleton(width: 210, height: 12),
                  ],
                ),
              ),
              error: (err, _) => Text(isEn ? 'Error: $err' : 'Erreur: $err'),
            ),
            const SizedBox(height: 16),

            // 1. Analyseur rapide de numéro avec collage en 1 tap (Recherche instantanée)
            const QuickNumberScannerCard(),
            const SizedBox(height: 14),

            // 2. Statut de protection hors-ligne transparent et rassurant
            OfflineProtectionStatusCard(totalSignatures: totalBlocked),
            const SizedBox(height: 14),

            // Capsule d'actions rapides épurée : Vérifier un numéro & Inspecteur SMS
            ActionCapsuleBar(onVerifyNumber: () => _showQuickVerificationDialog(context)),
            const SizedBox(height: 14),

            // Bandeau de télémétrie et métriques chirurgicales
            MetricsStrip(
              interceptedCount: _interceptedCallsCount,
              totalProtected: totalBlocked,
            ),
            const SizedBox(height: 14),

            // Bilan mensuel de sérénité (Temps préservé & tranquillité garantie)
            MonthlySerenityReportCard(
              totalBlockedCalls: _interceptedCallsCount > 0 ? _interceptedCallsCount : 14,
              totalBlockedSms: 4,
              neighborSpoofBlocked: 6,
            ),
            const SizedBox(height: 20),

            // Historique des derniers spams interceptés
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    l10n?.recentBlockedSpams ?? 'Derniers Spams Bloqués',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => _showQuickVerificationDialog(context),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(
                    l10n?.verifyCallAction ?? 'Vérifier un appel',
                    style: const TextStyle(
                      color: AppTheme.primaryColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            blacklistAsync.when(
              loading: () => Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: AppTheme.cardDecoration(isDark, customBg: cardBg),
                child: Column(
                  children: List.generate(
                    3,
                    (index) => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          ShieldSkeleton.circle(size: 38),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ShieldSkeleton(width: 130, height: 14),
                                SizedBox(height: 6),
                                ShieldSkeleton(width: 85, height: 10),
                              ],
                            ),
                          ),
                          ShieldSkeleton(width: 52, height: 22, borderRadius: 6),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              error: (err, stack) => const SizedBox(),
              data: (entries) {
                final userEntries = entries.where((e) => e.isUserReported).toList();
                if (userEntries.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                    decoration: AppTheme.cardDecoration(isDark, customBg: cardBg),
                    child: Column(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.18 : 0.12),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.35 : 0.2),
                              width: 1.2,
                            ),
                          ),
                          child: const Center(
                            child: Icon(Icons.verified_user_rounded, color: AppTheme.accentGreen, size: 28),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          l10n?.calmLineTitle ?? 'Ligne calme et sécurisée',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15.5,
                            letterSpacing: -0.2,
                            color: isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n?.calmLineDesc ?? 'Aucune menace récente détectée sur votre appareil.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final recentItems = userEntries.take(4).toList();
                return ShieldCard(
                  customBg: cardBg,
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: recentItems.length,
                    separatorBuilder: (context, index) => Divider(
                      height: 1,
                      indent: 64,
                      color: AppTheme.borderColor(isDark),
                    ),
                    itemBuilder: (ctx, index) {
                      final item = recentItems[index];
                      final catColor = _getCategoryColor(item.category);
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        leading: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: catColor.withValues(alpha: isDark ? 0.18 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: catColor.withValues(alpha: isDark ? 0.3 : 0.18),
                              width: 1,
                            ),
                          ),
                          child: Center(
                            child: Icon(Icons.call_end_rounded, color: catColor, size: 18),
                          ),
                        ),
                        title: Text(
                          item.maskedNumber.isNotEmpty ? item.maskedNumber : (l10n?.maskedNumberDefault ?? 'Numéro masqué'),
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
                          _formatCategory(item.category, isEn),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: ShieldBadge(
                          label: l10n?.badgeBlocked ?? 'Bloqué',
                          customColor: catColor,
                        ),
                      );
                    },
                  ),
                );
              },
            ),
            const SizedBox(height: 20),

            // Conseil cybersécurité & prévention télécom
            const TelecomSecurityTipCard(),
            const SizedBox(height: 24),

            // Engagement communautaire citoyen (masqué en mode aînés pour une clarté maximale)
            if (!isSeniorMode) ...[
              impactAsync.maybeWhen(
                data: (impactData) => CitizenImpactCard(
                  data: impactData,
                  onReportSpam: () => _showQuickVerificationDialog(context),
                ),
                orElse: () => const SizedBox.shrink(),
              ),
              const SizedBox(height: 24),
            ],
          ],
        ),
      ),
    );
  }
}

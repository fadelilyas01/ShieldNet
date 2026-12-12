import 'dart:ui' show FontFeature;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:shieldnet/core/network/api_client.dart';
import 'package:shieldnet/core/services/app_haptics.dart';
import 'package:shieldnet/core/theme/app_theme.dart';
import 'package:shieldnet/core/widgets/shield_skeleton.dart';

class _SupportTier {
  const _SupportTier({
    required this.id,
    required this.amountCad,
    required this.labelFr,
    required this.labelEn,
    required this.impactFr,
    required this.impactEn,
    required this.url,
    required this.highlighted,
  });

  final String id;
  final int amountCad;
  final String labelFr;
  final String labelEn;
  final String impactFr;
  final String impactEn;
  final String url;
  final bool highlighted;
}

class _SupportTransparencyData {
  const _SupportTransparencyData({
    required this.monthlyGoalCad,
    required this.monthlyRaisedCad,
    required this.fundingPct,
    required this.blockedNumbersCount,
    required this.supportPageUrl,
    required this.shareUrl,
    required this.tiers,
  });

  final int monthlyGoalCad;
  final int monthlyRaisedCad;
  final int fundingPct;
  final int blockedNumbersCount;
  final String supportPageUrl;
  final String shareUrl;
  final List<_SupportTier> tiers;

  static const _SupportTransparencyData fallback = _SupportTransparencyData(
    monthlyGoalCad: 60,
    monthlyRaisedCad: 0,
    fundingPct: 0,
    blockedNumbersCount: 0,
    supportPageUrl: 'https://shieldnet.app/soutenir/',
    shareUrl: 'https://shieldnet.app/',
    tiers: [
      _SupportTier(
        id: 'coffee',
        amountCad: 3,
        labelFr: "Un café pour l'équipe",
        labelEn: 'Buy the team a coffee',
        impactFr: "Couvre ~1 jour de filtrage collaboratif et d'hébergement.",
        impactEn: 'Covers ~1 day of collaborative filtering and hosting.',
        url: '',
        highlighted: false,
      ),
      _SupportTier(
        id: 'shield',
        amountCad: 7,
        labelFr: 'Bouclier Communautaire',
        labelEn: 'Community Shield',
        impactFr: "Finance les mises à jour anti-fraude et protège nos aînés.",
        impactEn: 'Funds anti-fraud updates and protects families & seniors.',
        url: '',
        highlighted: true,
      ),
      _SupportTier(
        id: 'server',
        amountCad: 15,
        labelFr: 'Parrain Serveur (1 mois)',
        labelEn: 'Server Sponsor (1 month)',
        impactFr: 'Finance un quart des coûts mensuels serveurs et base chiffrée.',
        impactEn: 'Funds a quarter of monthly cloud server and encrypted DB costs.',
        url: '',
        highlighted: false,
      ),
    ],
  );
}

/// Écran de soutien volontaire et de transparence financière ShieldNet.
/// Garantit une application 100 % gratuite, sans publicité ni paywall.
class SupportMissionPage extends StatefulWidget {
  const SupportMissionPage({super.key});

  @override
  State<SupportMissionPage> createState() => _SupportMissionPageState();
}

class _SupportMissionPageState extends State<SupportMissionPage> {
  static const String _supporterBadgePrefKey = 'shieldnet_community_supporter_badge';

  final CancelToken _cancelToken = CancelToken();
  bool _isLoading = true;
  bool _hasNetworkError = false;
  String? _launchingTierId;
  bool _hasSupporterBadge = false;
  _SupportTransparencyData _data = _SupportTransparencyData.fallback;

  @override
  void initState() {
    super.initState();
    _loadSupporterBadge();
    _fetchTransparency();
  }

  @override
  void dispose() {
    _cancelToken.cancel('Page closed');
    super.dispose();
  }

  Future<void> _loadSupporterBadge() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _hasSupporterBadge = prefs.getBool(_supporterBadgePrefKey) ?? false;
    });
  }

  Future<void> _toggleSupporterBadge(bool value) async {
    AppHaptics.selection();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_supporterBadgePrefKey, value);
    if (!mounted) return;
    setState(() => _hasSupporterBadge = value);
  }

  Future<void> _fetchTransparency() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _hasNetworkError = false;
    });

    try {
      final baseUrl = ApiClient.initialBaseUrl;
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          headers: const {'Accept': 'application/json'},
        ),
      );
      final response = await dio.get<Map<String, dynamic>>(
        'support/transparency/',
        cancelToken: _cancelToken,
      );
      final json = response.data;
      if (json != null && mounted) {
        final rawTiers = (json['tiers'] as List<dynamic>? ?? const []);
        final parsedTiers = rawTiers
            .whereType<Map<String, dynamic>>()
            .map(
              (t) => _SupportTier(
                id: (t['id'] ?? '').toString(),
                amountCad: (t['amount_cad'] as num?)?.toInt() ?? 5,
                labelFr: (t['label_fr'] ?? '').toString(),
                labelEn: (t['label_en'] ?? '').toString(),
                impactFr: (t['impact_fr'] ?? '').toString(),
                impactEn: (t['impact_en'] ?? '').toString(),
                url: (t['url'] ?? '').toString(),
                highlighted: t['highlighted'] == true,
              ),
            )
            .toList(growable: false);

        setState(() {
          _data = _SupportTransparencyData(
            monthlyGoalCad: (json['monthly_goal_cad'] as num?)?.toInt() ?? 60,
            monthlyRaisedCad: (json['monthly_raised_cad'] as num?)?.toInt() ?? 0,
            fundingPct: ((json['funding_pct'] as num?)?.toInt() ?? 0).clamp(0, 100),
            blockedNumbersCount: (json['blocked_numbers_count'] as num?)?.toInt() ?? 0,
            supportPageUrl: _safeHttpsUrl(json['support_page_url']?.toString()) ??
                _SupportTransparencyData.fallback.supportPageUrl,
            shareUrl: _safeHttpsUrl(json['share_url']?.toString()) ??
                _SupportTransparencyData.fallback.shareUrl,
            tiers: parsedTiers.isNotEmpty ? parsedTiers : _SupportTransparencyData.fallback.tiers,
          );
          _isLoading = false;
        });
        return;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasNetworkError = true;
        _isLoading = false;
      });
      return;
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  String? _safeHttpsUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri.toString();
  }

  Future<void> _startExpressCheckout(_SupportTier tier, bool isEn) async {
    if (_launchingTierId != null) return;
    AppHaptics.selection();
    setState(() => _launchingTierId = tier.id);

    String? targetUrl;
    try {
      final dio = Dio(
        BaseOptions(
          baseUrl: ApiClient.initialBaseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Idempotency-Key': 'sn-${tier.id}-${DateTime.now().millisecondsSinceEpoch}',
          },
        ),
      );
      final response = await dio.post<Map<String, dynamic>>(
        'support/checkout/',
        data: {'tier_id': tier.id},
        cancelToken: _cancelToken,
      );
      final checkoutUrl = response.data?['checkout_url']?.toString();
      targetUrl = _safeHttpsUrl(checkoutUrl);
    } catch (_) {
      targetUrl = null;
    }

    targetUrl ??= _safeHttpsUrl(tier.url) ?? _data.supportPageUrl;

    try {
      final uri = Uri.parse(targetUrl);
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Unable to open the payment page right now. Please try again later.'
                  : "Impossible d'ouvrir la page de paiement pour le moment. Réessayez plus tard.",
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _launchingTierId = null);
    }
  }

  Future<void> _shareShieldNet(bool isEn) async {
    AppHaptics.success();
    final msg = isEn
        ? 'I protect my phone for free against scam calls and phishing SMS with ShieldNet: ${_data.shareUrl}'
        : 'Je protège mon téléphone gratuitement contre les appels frauduleux et SMS malveillants avec ShieldNet : ${_data.shareUrl}';
    await Clipboard.setData(ClipboardData(text: msg));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isEn
              ? 'Invitation message copied! Paste it to share ShieldNet with loved ones.'
              : "Message d'invitation copié ! Collez-le pour partager ShieldNet avec vos proches.",
        ),
        backgroundColor: AppTheme.accentGreen,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final bgColor = isDark ? AppTheme.backgroundDark : AppTheme.backgroundLight;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          isEn ? 'Support ShieldNet' : 'Soutenir ShieldNet',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 17,
            color: AppTheme.textPrimary(isDark),
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _fetchTransparency,
          color: AppTheme.primaryColor,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              _buildMissionHeroCard(isDark, isEn),
              const SizedBox(height: 12),
              _buildPaymentMethodsStrip(context, isDark, isEn),
              const SizedBox(height: 16),
              if (_hasNetworkError) ...[
                _buildOfflineNotice(isDark, isEn),
                const SizedBox(height: 16),
              ],
              if (_isLoading)
                _buildLoadingSkeleton(isDark)
              else
                _buildTransparencyCard(isDark, isEn),
              const SizedBox(height: 20),
              _buildSectionTitle(
                isEn ? 'VOLUNTARY SUPPORT TIERS' : 'PALIERS DE SOUTIEN VOLONTAIRE',
                isDark,
              ),
              const SizedBox(height: 10),
              ..._data.tiers.map(
                (tier) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildTierCard(tier, isDark, isEn),
                ),
              ),
              const SizedBox(height: 8),
              _buildShareAlternativeCard(isDark, isEn),
              const SizedBox(height: 16),
              _buildSupporterBadgeCard(isDark, isEn),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMissionHeroCard(bool isDark, bool isEn) {
    return Container(
      decoration: AppTheme.cardDecoration(isDark),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.volunteer_activism_rounded,
                  color: AppTheme.accentGreen,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn ? '100% Free & Independent' : '100 % Gratuit & Indépendant',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary(isDark),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isEn ? 'Zero ads • Zero data selling' : 'Zéro publicité • Zéro vente de données',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.accentGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            isEn
                ? 'ShieldNet protects everyone against scam calls and phishing SMS without paywalls. Voluntary community support keeps our encrypted servers running 24/7.'
                : 'ShieldNet protège gratuitement les familles et les aînés contre les appels frauduleux et SMS piégés. Votre soutien volontaire finance directement nos serveurs sécurisés 24/7.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: AppTheme.textSecondary(isDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineNotice(bool isDark, bool isEn) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.14 : 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.accentOrange.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, color: AppTheme.accentOrange, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isEn
                  ? 'Live figures are temporarily unavailable. Showing standard mission details.'
                  : 'Les chiffres en direct sont momentanément indisponibles. Affichage hors-ligne actif.',
              style: TextStyle(fontSize: 12.5, color: AppTheme.textPrimary(isDark)),
            ),
          ),
          TextButton(
            onPressed: _fetchTransparency,
            child: Text(isEn ? 'Retry' : 'Réessayer'),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingSkeleton(bool isDark) {
    return Container(
      decoration: AppTheme.cardDecoration(isDark),
      padding: const EdgeInsets.all(20),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShieldSkeleton(width: 180, height: 16, borderRadius: 6),
          SizedBox(height: 12),
          ShieldSkeleton(width: double.infinity, height: 10, borderRadius: 6),
          SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: ShieldSkeleton(width: double.infinity, height: 48, borderRadius: 10)),
              SizedBox(width: 12),
              Expanded(child: ShieldSkeleton(width: double.infinity, height: 48, borderRadius: 10)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTransparencyCard(bool isDark, bool isEn) {
    return Container(
      decoration: AppTheme.cardDecoration(isDark),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEn ? 'Monthly Server Transparency' : "Transparence mensuelle de l'infrastructure",
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary(isDark),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${_data.monthlyRaisedCad} \$ CAD',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: AppTheme.textPrimary(isDark),
                ),
              ),
              Text(
                isEn
                    ? 'Goal: ${_data.monthlyGoalCad} \$ CAD (${_data.fundingPct}%)'
                    : 'Objectif : ${_data.monthlyGoalCad} \$ CAD (${_data.fundingPct} %)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: AppTheme.textSecondary(isDark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: _data.fundingPct / 100.0,
              minHeight: 8,
              backgroundColor: AppTheme.borderColor(isDark),
              valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accentGreen),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildMiniStat(
                  isDark: isDark,
                  label: isEn ? 'Servers & Anti-Spam DB' : 'Serveurs & Base Anti-Spam',
                  value: '55 %',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMiniStat(
                  isDark: isDark,
                  label: isEn ? 'Security & Updates' : 'Sécurité & Mises à jour',
                  value: '45 %',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat({required bool isDark, required String label, required String value}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.cardSubtleBg(isDark),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(isDark)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: AppTheme.textPrimary(isDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTierCard(_SupportTier tier, bool isDark, bool isEn) {
    final border = tier.highlighted
        ? AppTheme.primaryColor.withValues(alpha: 0.55)
        : AppTheme.borderColor(isDark);

    return Container(
      decoration: AppTheme.cardDecoration(isDark, customBorderColor: border),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tier.highlighted) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isEn ? 'COMMUNITY PICK' : 'CHOIX COMMUNAUTAIRE',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryLightColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  isEn ? tier.labelEn : tier.labelFr,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isEn ? tier.impactEn : tier.impactFr,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSecondary(isDark),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: _launchingTierId != null ? null : () => _startExpressCheckout(tier, isEn),
              style: ElevatedButton.styleFrom(
                backgroundColor: tier.highlighted ? AppTheme.primaryColor : AppTheme.cardSubtleBg(isDark),
                foregroundColor: tier.highlighted ? Colors.white : AppTheme.textPrimary(isDark),
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _launchingTierId == tier.id
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      '${tier.amountCad} \$',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShareAlternativeCard(bool isDark, bool isEn) {
    return Container(
      decoration: AppTheme.cardDecoration(isDark),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEn ? "Can't donate? Help for free!" : 'Vous ne pouvez pas donner ? Aidez gratuitement !',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary(isDark),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isEn
                ? 'Share ShieldNet with 3 friends or family members to strengthen the community shield against scams.'
                : 'Partagez ShieldNet à 3 proches ou parents : chaque nouvel utilisateur renforce la protection collective.',
            style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(isDark)),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () => _shareShieldNet(isEn),
              icon: const Icon(Icons.share_rounded, size: 18),
              label: Text(
                isEn ? 'Copy invitation link' : "Copier le lien d'invitation",
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.primaryLightColor,
                side: BorderSide(color: AppTheme.primaryColor.withValues(alpha: 0.4)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSupporterBadgeCard(bool isDark, bool isEn) {
    return Container(
      decoration: AppTheme.cardDecoration(isDark),
      child: SwitchListTile.adaptive(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        secondary: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.18 : 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.verified_rounded, color: AppTheme.accentGreen, size: 20),
        ),
        title: Text(
          isEn ? 'Community Supporter Badge' : 'Badge Soutien Communautaire',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary(isDark),
          ),
        ),
        subtitle: Text(
          isEn
              ? 'Display a discreet supporter badge on your device (optional)'
              : 'Afficher un badge discret de soutien sur votre appareil (optionnel)',
          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
        ),
        value: _hasSupporterBadge,
        activeTrackColor: AppTheme.accentGreen,
        onChanged: _toggleSupporterBadge,
      ),
    );
  }

  Widget _buildPaymentMethodsStrip(BuildContext context, bool isDark, bool isEn) {
    final isIos = Theme.of(context).platform == TargetPlatform.iOS;
    final methods = isIos
        ? [
            (Icons.apple_rounded, 'Apple Pay'),
            (Icons.g_mobiledata_rounded, 'Google Pay'),
            (Icons.credit_card_rounded, isEn ? 'Card' : 'Carte'),
          ]
        : [
            (Icons.g_mobiledata_rounded, 'Google Pay'),
            (Icons.apple_rounded, 'Apple Pay'),
            (Icons.credit_card_rounded, isEn ? 'Card' : 'Carte'),
          ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: AppTheme.cardDecoration(isDark),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: methods
            .map(
              (m) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(m.$1, size: 18, color: AppTheme.textPrimary(isDark)),
                  const SizedBox(width: 5),
                  Text(
                    m.$2,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary(isDark),
                    ),
                  ),
                ],
              ),
            )
            .toList(growable: false),
      ),
    );
  }

  Widget _buildSectionTitle(String title, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: AppTheme.textSecondary(isDark),
        ),
      ),
    );
  }
}

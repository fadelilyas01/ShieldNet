import 'dart:ui' show FontFeature;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:shieldnet/core/network/api_client.dart';
import 'package:shieldnet/core/services/app_haptics.dart';
import 'package:shieldnet/core/theme/app_theme.dart';
import 'package:shieldnet/core/widgets/shield_skeleton.dart';

/// Onglet mobile d'arbitrage IA (Human-in-the-Loop) + actions rapides SOC (Déblocage WAF & Révocation sessions).
class AdminAIProposalsTab extends StatefulWidget {
  const AdminAIProposalsTab({
    super.key,
    required this.isSuperAdmin,
  });

  final bool isSuperAdmin;

  @override
  State<AdminAIProposalsTab> createState() => _AdminAIProposalsTabState();
}

class _AdminAIProposalsTabState extends State<AdminAIProposalsTab> {
  static const _storage = FlutterSecureStorage();
  final CancelToken _cancelToken = CancelToken();

  bool _isLoading = true;
  bool _hasError = false;
  String? _busyProposalId;
  List<Map<String, dynamic>> _proposals = [];

  @override
  void initState() {
    super.initState();
    _loadProposals();
  }

  @override
  void dispose() {
    _cancelToken.cancel('Tab disposed');
    super.dispose();
  }

  Future<Dio> _buildAuthDio() async {
    final token = await _storage.read(key: 'access_token') ?? '';
    return Dio(
      BaseOptions(
        baseUrl: ApiClient.initialBaseUrl,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          if (token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ),
    );
  }

  Future<void> _loadProposals() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      final dio = await _buildAuthDio();
      final resp = await dio.get<Map<String, dynamic>>(
        'admin/ai-proposals/',
        queryParameters: {'status': 'PENDING', 'limit': 30},
        cancelToken: _cancelToken,
      );
      final list = (resp.data?['proposals'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      if (mounted) {
        setState(() {
          _proposals = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _decide(String proposalId, String action, bool isEn) async {
    if (_busyProposalId != null) return;
    AppHaptics.selection();
    setState(() => _busyProposalId = proposalId);
    try {
      final dio = await _buildAuthDio();
      await dio.post<Map<String, dynamic>>(
        'admin/ai-proposals/',
        data: {'proposal_id': proposalId, 'action': action},
        cancelToken: _cancelToken,
      );
      AppHaptics.success();
      if (mounted) {
        setState(() {
          _proposals.removeWhere((p) => p['id']?.toString() == proposalId);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              action == 'approve'
                  ? (isEn ? 'AI recommendation approved.' : 'Recommandation IA approuvée.')
                  : (isEn ? 'AI recommendation rejected.' : 'Recommandation IA rejetée.'),
            ),
            backgroundColor: AppTheme.accentGreen,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Action could not be completed. Please retry.'
                  : "L'opération n'a pas abouti. Veuillez réessayer.",
            ),
            backgroundColor: AppTheme.accentRed,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyProposalId = null);
    }
  }

  Future<void> _showWafUnjailDialog(bool isEn) async {
    final controller = TextEditingController();
    final ip = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isEn ? 'Unjail IP from WAF' : 'Débloquer une IP du WAF'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: isEn ? 'IP address (IPv4/IPv6)' : 'Adresse IP (IPv4/IPv6)',
            hintText: '203.0.113.10',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(isEn ? 'Cancel' : 'Annuler')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(isEn ? 'Unjail' : 'Débloquer'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (ip == null || ip.isEmpty) return;

    try {
      final dio = await _buildAuthDio();
      final res = await dio.post<Map<String, dynamic>>('admin/waf/unjail/', data: {'ip_address': ip});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(res.data?['message']?.toString() ?? 'IP traitée.'),
            backgroundColor: AppTheme.accentGreen,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEn ? 'Invalid IP or permission denied.' : 'Adresse IP invalide ou accès refusé.'),
            backgroundColor: AppTheme.accentRed,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    return RefreshIndicator(
      onRefresh: _loadProposals,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          if (widget.isSuperAdmin) ...[
            Container(
              decoration: AppTheme.cardDecoration(isDark),
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.security_rounded, color: AppTheme.accentOrange, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEn ? 'WAF IP Quarantine Control' : 'Contrôle Quarantaine IP (WAF)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: AppTheme.textPrimary(isDark)),
                    ),
                  ),
                  SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      onPressed: () => _showWafUnjailDialog(isEn),
                      child: Text(isEn ? 'Unjail IP' : 'Débloquer IP'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (_isLoading)
            const Column(
              children: [
                ShieldSkeleton(width: double.infinity, height: 110, borderRadius: 16),
                SizedBox(height: 12),
                ShieldSkeleton(width: double.infinity, height: 110, borderRadius: 16),
              ],
            )
          else if (_hasError)
            Container(
              decoration: AppTheme.cardDecoration(isDark),
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Icon(Icons.error_outline_rounded, color: AppTheme.accentRed, size: 32),
                  const SizedBox(height: 8),
                  Text(
                    isEn ? 'Unable to load AI proposals.' : 'Impossible de charger les recommandations IA.',
                    style: TextStyle(color: AppTheme.textPrimary(isDark), fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(onPressed: _loadProposals, child: Text(isEn ? 'Retry' : 'Réessayer')),
                ],
              ),
            )
          else if (_proposals.isEmpty)
            Container(
              decoration: AppTheme.cardDecoration(isDark),
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(Icons.verified_rounded, color: AppTheme.accentGreen, size: 36),
                  const SizedBox(height: 10),
                  Text(
                    isEn ? 'All AI proposals have been reviewed!' : 'Toutes les décisions IA ont été arbitrées !',
                    style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textPrimary(isDark)),
                  ),
                ],
              ),
            )
          else
            ..._proposals.map((p) {
              final id = p['id']?.toString() ?? '';
              final conf = (((p['confidence_score'] as num?) ?? 0.0) * 100).round();
              final masked = p['masked_number']?.toString() ?? (p['phone_hash']?.toString().substring(0, 12) ?? '-');
              final reasoning = p['reasoning_fr']?.toString() ?? '';
              final actionLabel = p['proposed_action']?.toString() ?? 'BLOCK';
              final isBusy = _busyProposalId == id;

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Container(
                  decoration: AppTheme.cardDecoration(isDark),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            masked,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: AppTheme.textPrimary(isDark),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '$actionLabel • $conf%',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                                color: AppTheme.primaryLightColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (reasoning.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          reasoning,
                          style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(isDark)),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 44,
                              child: ElevatedButton(
                                onPressed: _busyProposalId != null ? null : () => _decide(id, 'approve', isEn),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.accentGreen,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                ),
                                child: Text(isBusy ? '...' : (isEn ? 'Approve' : 'Approuver')),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 44,
                              child: OutlinedButton(
                                onPressed: _busyProposalId != null ? null : () => _decide(id, 'reject', isEn),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.accentRed,
                                  side: BorderSide(color: AppTheme.accentRed.withValues(alpha: 0.4)),
                                ),
                                child: Text(isEn ? 'Reject' : 'Rejeter'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

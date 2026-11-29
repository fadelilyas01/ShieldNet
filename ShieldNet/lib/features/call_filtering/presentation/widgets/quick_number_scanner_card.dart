import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/security/crypto_utils.dart';
import '../../../../core/security/phone_number_validator.dart';
import '../../../../core/widgets/shield_card.dart';
import '../controllers/blacklist_controller.dart';
import '../../../../core/services/emergency_whitelist_service.dart';
import '../../../settings/presentation/pages/emergency_whitelist_page.dart';
import '../../domain/usecases/check_number_usecase.dart';
import 'official_complaint_modal.dart';

/// Carte tactile d'analyse rapide de numéro (1-Tap Check & Paste) intégrée au Dashboard.
/// Permet à l'utilisateur de vérifier instantanément un numéro inconnu sans ouvrir de menu.
class QuickNumberScannerCard extends ConsumerStatefulWidget {
  const QuickNumberScannerCard({super.key});

  @override
  ConsumerState<QuickNumberScannerCard> createState() => _QuickNumberScannerCardState();
}

class _QuickNumberScannerCardState extends ConsumerState<QuickNumberScannerCard> {
  final _phoneController = TextEditingController();
  bool _isAnalyzing = false;
  NumberAnalysisResult? _analysisResult;
  String? _analyzedPhone;
  bool _isNeighborSpoof = false;

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim();
      if (text != null && text.isNotEmpty) {
        setState(() {
          _phoneController.text = text;
        });
        HapticFeedback.lightImpact();
      }
    } catch (_) {}
  }

  Future<void> _analyzeNumber() async {
    final phone = _phoneController.text.trim();
    if (phone.isEmpty) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isAnalyzing = true;
      _analysisResult = null;
      _analyzedPhone = phone;
    });

    try {
      final isNeighbor = PhoneNumberValidator.isNeighborSpoofing(phone, '');
      final checkUseCase = ref.read(checkNumberUseCaseProvider);
      final resultEither = await checkUseCase(phone);

      if (!mounted) return;

      resultEither.fold(
        (failure) {
          setState(() {
            _isAnalyzing = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(failure.message),
              backgroundColor: AppTheme.accentRed,
              behavior: SnackBarBehavior.floating,
            ),
          );
        },
        (analysis) {
          setState(() {
            _isAnalyzing = false;
            _analysisResult = analysis;
            _isNeighborSpoof = isNeighbor;
          });
          HapticFeedback.mediumImpact();
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isAnalyzing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);

    return ShieldCard(
      customBg: cardBg,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // En-tête de la carte
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.saved_search_rounded,
                      color: AppTheme.primaryColor, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEn ? 'Instant Number Check' : 'Vérificateur Rapide de Numéro',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      Text(
                        isEn
                            ? 'Test an unknown caller before calling back'
                            : 'Testez un appel inconnu avant de rappeler',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const EmergencyWhitelistPage()),
                    );
                  },
                  child: Text(
                    isEn ? 'Trusted' : 'Numéros sûrs',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.accentGreen,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Champ de saisie avec bouton coller en 1 tap
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: isEn ? 'Paste or type a number...' : 'Collez ou écrivez un numéro...',
                      hintStyle: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? Colors.white38 : Colors.black38,
                      ),
                      prefixIcon: const Icon(Icons.phone_outlined, size: 18),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_phoneController.text.isNotEmpty)
                            IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              onPressed: () {
                                setState(() {
                                  _phoneController.clear();
                                  _analysisResult = null;
                                });
                              },
                            ),
                          IconButton(
                            icon: const Icon(Icons.content_paste_rounded, size: 18, color: AppTheme.primaryColor),
                            tooltip: isEn ? 'Paste' : 'Coller',
                            onPressed: _pasteFromClipboard,
                          ),
                        ],
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: borderColor),
                      ),
                    ),
                    onSubmitted: (_) => _analyzeNumber(),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    onPressed: _isAnalyzing ? null : _analyzeNumber,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: _isAnalyzing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(
                            isEn ? 'Verify' : 'Vérifier',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                  ),
                ),
              ],
            ),

            // Résultat d'analyse en direct si disponible
            if (_analysisResult != null && _analyzedPhone != null) ...[
              const SizedBox(height: 14),
              _buildAnalysisVerdictCard(context, isDark, isEn),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAnalysisVerdictCard(BuildContext context, bool isDark, bool isEn) {
    final analysis = _analysisResult!;
    final rawPhone = _analyzedPhone!;
    final isSpam = analysis.isSpam || _isNeighborSpoof;
    final isWhitelisted = analysis.isWhitelisted && !_isNeighborSpoof;

    Color verdictColor;
    IconData verdictIcon;
    String verdictTitle;
    String verdictDesc;

    if (isWhitelisted) {
      verdictColor = AppTheme.accentGreen;
      verdictIcon = Icons.verified_user_rounded;
      verdictTitle = isEn ? 'Certified Safe Number' : 'Numéro Certifié de Confiance';
      verdictDesc = isEn
          ? 'This caller is on your trusted whitelist. Calls are never filtered.'
          : 'Ce numéro figure dans vos contacts de confiance. Vos appels ne sont jamais filtrés.';
    } else if (isSpam) {
      verdictColor = AppTheme.accentRed;
      verdictIcon = Icons.warning_amber_rounded;
      verdictTitle = _isNeighborSpoof
          ? (isEn ? 'Warning: Spoofed Regional Number' : 'Attention : Usurpation d\'indicatif local')
          : (isEn ? 'Flagged Malicious Caller' : 'Correspondant Malveillant Identifié');
      verdictDesc = analysis.localMatch?.category != null
          ? (isEn
              ? 'Reported for: ${analysis.localMatch!.category}. Do not answer or provide private information.'
              : 'Signalé comme : ${analysis.localMatch!.category}. Ne décrochez pas et ne rappelez pas.')
          : (isEn
              ? 'Identified as persistent unwanted robocall by community telemetry.'
              : 'Identifié comme robocall indésirable par les signalements de la communauté.');
    } else {
      verdictColor = AppTheme.accentGreen;
      verdictIcon = Icons.check_circle_outline_rounded;
      verdictTitle = isEn ? 'No Threat Detected' : 'Aucune Menace Détectée';
      verdictDesc = isEn
          ? 'No malicious reports found on this caller in local or regional databases.'
          : 'Aucun signalement suspect répertorié sur ce numéro dans nos registres sécurisés.';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: verdictColor.withValues(alpha: isDark ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: verdictColor.withValues(alpha: isDark ? 0.35 : 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(verdictIcon, color: verdictColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  verdictTitle,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: verdictColor,
                  ),
                ),
              ),
              if (isSpam)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.accentRed.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Risque ${analysis.riskScore}%',
                    style: const TextStyle(
                      color: AppTheme.accentRed,
                      fontWeight: FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${CryptoUtils.maskPhoneNumber(rawPhone)} — $verdictDesc',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: isDark ? AppTheme.textSecondaryDark : AppTheme.textSecondaryLight,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (!isWhitelisted)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.add_task_rounded, size: 14, color: AppTheme.accentGreen),
                  label: Text(
                    isEn ? 'Authorize' : 'Autoriser',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accentGreen,
                    ),
                  ),
                  onPressed: () async {
                    await ref.read(emergencyWhitelistProvider.notifier).addContact(
                          rawNumber: rawPhone,
                          label: isEn ? 'Verified Contact' : 'Contact Vérifié',
                        );
                    HapticFeedback.lightImpact();
                    setState(() {
                      _analysisResult = null;
                      _phoneController.clear();
                    });
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(isEn ? 'Added to trusted whitelist' : 'Ajouté aux numéros autorisés'),
                          backgroundColor: AppTheme.accentGreen,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
              if (!isSpam)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.block_rounded, size: 14, color: AppTheme.accentRed),
                  label: Text(
                    isEn ? 'Block' : 'Bloquer',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accentRed,
                    ),
                  ),
                  onPressed: () async {
                    await ref.read(blacklistProvider.notifier).reportSpam(
                      rawPhoneNumber: rawPhone,
                      category: 'fraud',
                    );
                    final isRoleActive = await ref.read(callScreeningServiceProvider).isCallScreeningActive();
                    if (!isRoleActive) {
                      await ref.read(protectionStatusProvider.notifier).requestPermission();
                    }
                    HapticFeedback.lightImpact();
                    setState(() {
                      _analysisResult = null;
                      _phoneController.clear();
                    });
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(isEn ? 'Number blocked locally' : 'Numéro bloqué localement'),
                          backgroundColor: AppTheme.accentRed,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
              if (isSpam)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.gavel_rounded, size: 14, color: AppTheme.accentOrange),
                  label: Text(
                    isEn ? 'File Complaint' : 'Plainte CRTC/FCC',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accentOrange,
                    ),
                  ),
                  onPressed: () {
                    OfficialComplaintModal.show(
                      context,
                      phoneNumberOrMasked: CryptoUtils.maskPhoneNumber(rawPhone),
                      phoneHash: CryptoUtils.hashPhoneNumber(rawPhone),
                      category: analysis.localMatch?.category ?? 'fraud',
                      riskScore: analysis.riskScore,
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

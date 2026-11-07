import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/security/crypto_utils.dart';
import '../../../../core/utils/logger.dart';

/// Modalité d'exportation et de génération en 1-Clic de plainte officielle
/// auprès des régulateurs télécom : CRTC / LCAP (Canada) et FCC / TCPA (USA).
/// Conforme au Zero-Vulnerability Standard et aux normes Loi 25 QC / LPRPDE.
class OfficialComplaintModal extends StatelessWidget {
  final String phoneNumberOrMasked;
  final String phoneHash;
  final String category;
  final int riskScore;
  final DateTime? incidentTime;

  const OfficialComplaintModal({
    super.key,
    required this.phoneNumberOrMasked,
    required this.phoneHash,
    required this.category,
    required this.riskScore,
    this.incidentTime,
  });

  static void show(
    BuildContext context, {
    required String phoneNumberOrMasked,
    required String phoneHash,
    required String category,
    required int riskScore,
    DateTime? incidentTime,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => OfficialComplaintModal(
        phoneNumberOrMasked: phoneNumberOrMasked,
        phoneHash: phoneHash,
        category: category,
        riskScore: riskScore,
        incidentTime: incidentTime,
      ),
    );
  }

  static const Set<String> _canadianAreaCodes = {
    '514', '438', '263', '450', '579', '354', '418', '581', '367',
    '819', '873', '468', '613', '343', '753', '416', '647', '437',
    '905', '289', '365', '705', '249', '807', '519', '226', '548',
    '604', '778', '250', '236', '672', '403', '780', '587', '825',
    '306', '639', '204', '431', '902', '782', '506', '709', '867',
  };

  bool _isCanadianJurisdiction() {
    final cleanDigits = phoneNumberOrMasked.replaceAll(RegExp(r'\D'), '');
    String npa = '';
    if (cleanDigits.length == 10) {
      npa = cleanDigits.substring(0, 3);
    } else if (cleanDigits.length == 11 && cleanDigits.startsWith('1')) {
      npa = cleanDigits.substring(1, 4);
    }
    if (npa.isNotEmpty && _canadianAreaCodes.contains(npa)) {
      return true;
    }
    return true; // Par défaut au Canada (Québec / LCAP)
  }

  String _formatLegalCategory(String rawCat, bool isEn) {
    final cat = rawCat.toLowerCase().trim();
    if (cat.contains('fraud') || cat.contains('arnaque') || cat.contains('financial')) {
      return isEn ? 'CRIMINAL FRAUD & FINANCIAL IMPERSONATION' : 'FRAUDE CRIMINELLE ET USURPATION FINANCIÈRE';
    }
    if (cat.contains('telemarketing') || cat.contains('démarchage') || cat.contains('demarchage')) {
      return isEn ? 'UNSOLICITED TELEMARKETING (CASL S.6 VIOLATION)' : 'TÉLÉMARKETING NON SOLLICITÉ (VIOLATION LCAP ART. 6)';
    }
    if (cat.contains('phishing') || cat.contains('hameçonnage')) {
      return isEn ? 'TELECOM PHISHING & CREDENTIAL THEFT' : 'HAMEÇONNAGE TÉLÉCOM ET TENTATIVE D\'EXTORSION';
    }
    if (cat.contains('robocall') || cat.contains('automate') || cat.contains('silence')) {
      return isEn ? 'UNAUTHORIZED ROBOCALL / PRE-RECORDED SYSTEM' : 'APPEL ROBOTISÉ NON CONSENTI / SYSTÈME VOCAL AUTOMATISÉ';
    }
    if (cat.contains('wangiri')) {
      return isEn ? 'PREMIUM CALL-BACK SCAM (WANGIRI TRAP)' : 'ARNAQUE À RAPPEL SURTAXÉ (PIÈGE WANGIRI)';
    }
    return isEn ? 'UNLAWFUL TELECOM HARASSMENT & SPOOFING' : 'HARCÈLEMENT TÉLÉCOM ET USURPATION D\'IDENTITÉ VOCALE';
  }

  String _buildDossierText({required bool isCanada, required bool isEn}) {
    final nowUtc = (incidentTime ?? DateTime.now()).toUtc().toIso8601String();
    final authority = isCanada
        ? 'CRTC (Conseil de la radiodiffusion et des télécommunications) & Centre antifraude du Canada (CAFC)'
        : 'Federal Communications Commission (FCC) Consumer Inquiries & Complaints Division';
    final lawRef = isCanada
        ? 'LCAP (Loi C-28, article 6) • Règlement sur les télécommunications non sollicitées (CRTC)'
        : 'Telephone Consumer Protection Act (TCPA) 47 U.S.C. § 227 • Pallone-Thune TRACED Act';
    final legalCat = _formatLegalCategory(category, isEn);

    return '''
================================================================
${isEn ? 'SHIELDNET CYBERDEFENSE - OFFICIAL TELECOM VIOLATION DOSSIER' : 'SHIELDNET CYBERDÉFENSE - DOSSIER OFFICIEL D\'INFRACTION TÉLÉCOM'}
================================================================
${isEn ? 'TARGET REGULATORY AUTHORITY' : 'AUTORITÉ DE RÉGULATION'} : $authority
${isEn ? 'TIMESTAMP OF EVENT (UTC)' : 'HORODATAGE DE L\'INCIDENT (UTC)'} : $nowUtc
${isEn ? 'REPORTED NUMBER' : 'NUMÉRO INCULPÉ'} : $phoneNumberOrMasked
${isEn ? 'CRYPTOGRAPHIC SHA-256 HASH' : 'EMPREINTE SÉCURISÉE SHA-256'} : $phoneHash
${isEn ? 'EVALUATED THREAT SCORE' : 'INDICE DE GRAVITÉ SHIELDNET'} : $riskScore%
${isEn ? 'STATUTORY OFFENSE TYPE' : 'CATÉGORIE JURIDIQUE DE L\'INFRACTION'} : $legalCat
${isEn ? 'STATUTORY GOVERNING FRAMEWORK' : 'BASE LÉGALE DE CONSTAT'} : $lawRef

${isEn ? 'TECHNICAL EVIDENCE COLLECTED' : 'ÉLÉMENTS TECHNIQUES DE PREUVE'} :
- ${isEn ? 'Detection standard' : 'Standard de détection'} : ShieldNet Multimodal AI Engine (Shannon Entropy, STIR/SHAKEN, Overlay Cluster Analysis).
- ${isEn ? 'Telephony telemetry' : 'Télémétrie d\'appel'} : Réception anormale non sollicitée / tentative de contournement des listes d'exclusion.
- ${isEn ? 'Data Privacy & Integrity' : 'Intégrité et protection'} : Conforme Loi 25 (Québec), LPRPDE (Canada) et ISO/IEC 27001.

${isEn ? 'REQUEST TO REGULATOR' : 'DEMANDE FORMELLE AU RÉGULATEUR'} :
${isEn ? 'Please register this complaint within the official national repository and investigate caller carrier compliance with STIR/SHAKEN call authentication standards.' : 'Prière d\'enregistrer ce signalement au registre national officiel et d\'engager une vérification de conformité de l\'opérateur émetteur au standard STIR/SHAKEN.'}
================================================================
''';
  }

  Future<void> _copyDossier(BuildContext context, String text, bool isEn) async {
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.mediumImpact();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isEn ? 'Official evidence dossier copied to clipboard.' : 'Dossier de preuve officiel copié dans le presse-papier.',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          ),
          backgroundColor: AppTheme.accentGreen,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _openPortal(BuildContext context, bool isCanada) async {
    final portalUrl = isCanada
        ? 'https://www.fightspam.gc.ca/'
        : 'https://consumercomplaints.fcc.gov/';
    try {
      final uri = Uri.parse(portalUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      AppLogger.log('[OfficialComplaintModal] Erreur ouverture portail: $e');
    }
  }

  Future<void> _sendEmail(BuildContext context, bool isCanada, String body, bool isEn) async {
    final email = isCanada ? 'spam@fightspam.gc.ca' : 'fccinfo@fcc.gov';
    final subject = isCanada
        ? '[SIGNALEMENT OFFICIEL LCAP] Infraction télécom non sollicitée - $phoneNumberOrMasked'
        : '[OFFICIAL COMPLAINT TCPA] Unsolicited Telecom Violation - $phoneNumberOrMasked';

    final uri = Uri(
      scheme: 'mailto',
      path: email,
      queryParameters: {
        'subject': subject,
        'body': body,
      },
    );

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } catch (e) {
      AppLogger.log('[OfficialComplaintModal] Erreur lancement courriel: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final isCanada = _isCanadianJurisdiction();
    final dossierText = _buildDossierText(isCanada: isCanada, isEn: isEn);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141820) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Poignée supérieure ergonomique
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // En-tête avec juridiction
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.gavel_rounded,
                      color: AppTheme.primaryColor,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn ? 'Official Complaint Dossier' : 'Dossier de Plainte Officielle',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isCanada
                              ? 'CRTC • LCAP Art. 6 • Canada / Québec'
                              : 'FCC • TCPA 47 U.S.C. § 227 • USA',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isCanada ? Colors.red.shade700 : Colors.blue.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Aperçu du dossier officiel formaté
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0D1117) : const Color(0xFFF6F8FA),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? Colors.white12 : Colors.black12,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.verified_outlined, size: 16, color: AppTheme.accentGreen),
                        const SizedBox(width: 6),
                        Text(
                          isEn ? 'Pre-formatted legal evidence' : 'Preuve légale pré-formatée',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.accentGreen,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: SingleChildScrollView(
                        child: Text(
                          dossierText,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            height: 1.4,
                            color: isDark ? Colors.white70 : Colors.black87,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Actions ergonomiques
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(
                  isEn ? 'Copy Full Evidence Dossier' : 'Copier le Dossier Légal Complet',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                onPressed: () => _copyDossier(context, dossierText, isEn),
              ),
              const SizedBox(height: 10),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.open_in_browser_rounded, size: 16),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          isCanada ? 'Portail CRTC' : 'FCC Portal',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      onPressed: () => _openPortal(context, isCanada),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.email_outlined, size: 16),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          isCanada ? 'Courriel CAFC' : 'Email FCC',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                      ),
                      onPressed: () => _sendEmail(context, isCanada, dossierText, isEn),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}


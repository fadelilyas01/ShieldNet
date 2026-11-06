import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/citizen_impact_service.dart';
import '../../../../core/utils/safe_state.dart';
import '../../../../core/error/user_friendly_error.dart';
import '../../../../core/widgets/shield_button.dart';
import '../../../../l10n/app_localizations.dart';
import '../controllers/blacklist_controller.dart';

class ReportPage extends ConsumerStatefulWidget {
  const ReportPage({super.key});

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> with SafeState<ReportPage> {
  final _phoneController = TextEditingController();
  final _commentController = TextEditingController();
  String _selectedCategory = 'fraud';
  bool _isSubmitting = false;

  @override
  void dispose() {
    _phoneController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _submitReport() async {
    final l10n = AppLocalizations.of(context);
    final isEn = mounted ? Localizations.localeOf(context).languageCode == 'en' : false;
    final rawPhone = _phoneController.text.trim();
    final digitsOnly = rawPhone.replaceAll(RegExp(r'\D'), '');

    if (digitsOnly.length < 7) {
      safeShowSnackBar(
        SnackBar(
          content: Text(
            l10n?.reportInvalidPhone ??
                (isEn
                    ? 'Please enter a valid phone number (at least 7 digits).'
                    : 'Veuillez saisir un numéro de téléphone valide (au moins 7 chiffres).'),
          ),
          backgroundColor: AppTheme.accentOrange,
        ),
      );
      return;
    }

    safeSetState(() => _isSubmitting = true);

    try {
      final result = await ref.read(blacklistProvider.notifier).reportSpam(
        rawPhoneNumber: rawPhone,
        category: _selectedCategory,
        comment: _commentController.text.trim(),
      );

      if (mounted) {
        result.fold(
          (failure) {
            safeShowSnackBar(
              SnackBar(
                content: Text(failure.message),
                backgroundColor: AppTheme.accentRed,
              ),
            );
          },
          (_) async {
            _phoneController.clear();
            _commentController.clear();
            await CitizenImpactService.incrementReportsCount();
            ref.read(blacklistControllerProvider.notifier).loadBlacklist();

            if (mounted) {
              safeShowSnackBar(
                SnackBar(
                  content: Text(
                    l10n?.reportSuccessToast ??
                        (isEn
                            ? 'Thank you! Your report was registered to protect the community.'
                            : 'Merci ! Votre signalement a été enregistré pour protéger la communauté.'),
                  ),
                  backgroundColor: AppTheme.accentGreen,
                ),
              );
            }
          },
        );
      }
    } catch (e) {
      if (mounted) {
        final friendly = UserFriendlyError.from(e, isEn: isEn);
        safeShowSnackBar(
          SnackBar(
            content: Text(friendly.toToastString()),
            backgroundColor: AppTheme.accentRed,
          ),
        );
      }
    } finally {
      safeSetState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isEn = (l10n?.localeName == 'en') || (Localizations.localeOf(context).languageCode == 'en');
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n?.reportPageTitle ?? (isEn ? 'Report a Number' : 'Signaler un Numéro'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(left: 24.0, right: 24.0, top: 24.0, bottom: 110.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n?.reportHelpCommunity ?? (isEn ? 'Protect the community' : 'Aidez la communauté'),
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: AppTheme.textPrimary(isDark)),
            ),
            const SizedBox(height: 8),
            Text(
              l10n?.reportHelpCommunityDesc ??
                  (isEn
                      ? 'Report a suspicious number to block it and warn other ShieldNet users.'
                      : 'Signalez un numéro suspect pour le bloquer et avertir les autres utilisateurs de ShieldNet.'),
              style: TextStyle(color: AppTheme.textSecondary(isDark), fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: l10n?.reportPhoneLabel ?? (isEn ? 'Suspicious phone number' : 'Numéro de téléphone suspect'),
                hintText: '+1 819 123 4567',
                prefixIcon: const Icon(Icons.phone_rounded),
              ),
            ),
            const SizedBox(height: 24),
            DropdownButtonFormField<String>(
              initialValue: _selectedCategory,
              decoration: InputDecoration(
                labelText: l10n?.reportCategoryLabel ?? (isEn ? 'Nuisance category' : 'Nature de la nuisance'),
                prefixIcon: const Icon(Icons.category_rounded),
              ),
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              items: [
                DropdownMenuItem(value: 'fraud', child: Text(l10n?.reportCatFraud ?? (isEn ? 'Fraud / Scam' : 'Fraude / Arnaque'))),
                DropdownMenuItem(value: 'telemarketing', child: Text(l10n?.reportCatTelemarketing ?? (isEn ? 'Telemarketing' : 'Démarchage Commercial'))),
                DropdownMenuItem(value: 'financial_scam', child: Text(l10n?.reportCatFinancialScam ?? (isEn ? 'Financial Scam' : 'Arnaque Financière'))),
                DropdownMenuItem(value: 'phishing', child: Text(l10n?.reportCatPhishing ?? (isEn ? 'Phishing / Fake SMS' : 'Faux SMS / Hameçonnage'))),
                DropdownMenuItem(value: 'robocall', child: Text(l10n?.reportCatRobocall ?? (isEn ? 'Robocall / Silent' : 'Appel automatisé (robot)'))),
              ],
              onChanged: (val) {
                if (val != null) safeSetState(() => _selectedCategory = val);
              },
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _commentController,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n?.reportCommentLabel ?? (isEn ? 'Comment (Optional)' : 'Commentaire (Optionnel)'),
                hintText: l10n?.reportCommentHint ?? (isEn ? 'Provide context on the call...' : 'Précisez le contexte de l\'appel...'),
                prefixIcon: const Padding(
                  padding: EdgeInsets.only(bottom: 40.0),
                  child: Icon(Icons.chat_bubble_outline_rounded),
                ),
              ),
            ),
            const SizedBox(height: 40),
            ShieldButton.destructive(
              onPressed: _isSubmitting ? null : _submitReport,
              isLoading: _isSubmitting,
              loadingLabel: isEn ? 'Submitting report...' : 'Envoi sécurisé du signalement...',
              icon: const Icon(Icons.send_rounded, size: 20),
              label: l10n?.reportSubmitButton ?? (isEn ? 'Submit Report' : 'Transmettre le Signalement'),
              fullWidth: true,
              size: ShieldButtonSize.large,
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.lock_outline_rounded, size: 14, color: AppTheme.textSecondary(isDark)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isEn
                        ? '100% private: your personal identity is never disclosed.'
                        : '100% confidentiel : votre identité n\'est jamais communiquée.',
                    style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(isDark)),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

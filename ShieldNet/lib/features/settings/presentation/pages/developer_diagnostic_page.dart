import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/theme/app_theme.dart';
import 'observability_page.dart';

/// Console de Diagnostic Technique & Outils Avancés (Standard Senior Engineer / DevTools)
class DeveloperDiagnosticPage extends ConsumerStatefulWidget {
  const DeveloperDiagnosticPage({super.key});

  @override
  ConsumerState<DeveloperDiagnosticPage> createState() => _DeveloperDiagnosticPageState();
}

class _DeveloperDiagnosticPageState extends ConsumerState<DeveloperDiagnosticPage> {
  bool _isTestingBridge = false;
  Map<String, dynamic>? _bridgeDiagnostic;
  final TextEditingController _testPhoneController = TextEditingController();
  bool? _testPhoneBlockedResult;
  bool _isTestingPhone = false;
  String? _apiTestResult;
  bool _isTestingApi = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = ref.read(authNotifierProvider);
      if (user != null && user.canModerate) {
        _runBridgeDiagnostic(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _testPhoneController.dispose();
    super.dispose();
  }

  Future<void> _runBridgeDiagnostic({bool silent = false}) async {
    if (!silent) {
      HapticFeedback.selectionClick();
      setState(() => _isTestingBridge = true);
    }
    final screeningService = ref.read(callScreeningServiceProvider);
    final diag = await screeningService.testDatabaseBridge();

    if (mounted) {
      setState(() {
        _bridgeDiagnostic = diag;
        _isTestingBridge = false;
      });

      if (!silent) {
        final isEn = ref.read(localeProvider).languageCode == 'en';
        final isOk = diag['connected'] == true;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(
                  isOk ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    diag['message']?.toString() ??
                        (isOk
                            ? (isEn ? 'Native bridge active' : 'Pont natif opérationnel')
                            : (isEn ? 'Native bridge error' : 'Erreur de liaison pont natif')),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            backgroundColor: isOk ? AppTheme.accentGreen : AppTheme.accentRed,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    }
  }

  Future<void> _testNumberWithNative() async {
    final number = _testPhoneController.text.trim();
    if (number.isEmpty) return;

    HapticFeedback.selectionClick();
    setState(() {
      _isTestingPhone = true;
      _testPhoneBlockedResult = null;
    });

    final screeningService = ref.read(callScreeningServiceProvider);
    final isBlocked = await screeningService.checkNumberWithNative(number);

    if (mounted) {
      setState(() {
        _testPhoneBlockedResult = isBlocked;
        _isTestingPhone = false;
      });
    }
  }

  Future<void> _forceWALCheckpoint() async {
    HapticFeedback.mediumImpact();
    await DatabaseHelper.instance.checkpointWAL();
    await _runBridgeDiagnostic(silent: true);
    if (mounted) {
      final isEn = ref.read(localeProvider).languageCode == 'en';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.storage_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isEn
                      ? 'SQLite WAL checkpoint committed to physical storage.'
                      : 'Checkpoint SQLite WAL validé sur le stockage physique.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          backgroundColor: AppTheme.accentGreen,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  Future<void> _testApiConnection() async {
    HapticFeedback.selectionClick();
    setState(() {
      _isTestingApi = true;
      _apiTestResult = null;
    });

    try {
      final api = ref.read(apiServiceProvider);
      final stopwatch = Stopwatch()..start();
      await api.checkNumberOnBackend('+10000000000');
      stopwatch.stop();

      if (mounted) {
        final isEn = ref.read(localeProvider).languageCode == 'en';
        setState(() {
          _isTestingApi = false;
          _apiTestResult = isEn
              ? 'Connected (${stopwatch.elapsedMilliseconds} ms)'
              : 'Connecté (${stopwatch.elapsedMilliseconds} ms)';
        });
      }
    } catch (e) {
      if (mounted) {
        final isEn = ref.read(localeProvider).languageCode == 'en';
        setState(() {
          _isTestingApi = false;
          _apiTestResult = isEn ? 'Error: $e' : 'Erreur: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(localeProvider);
    final isEn = ref.watch(localeProvider).languageCode == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);

    final user = ref.watch(authNotifierProvider);
    if (user == null || !user.canModerate) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            isEn ? 'Access Restricted' : 'Accès Réservé',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.accentRed.withValues(alpha: isDark ? 0.2 : 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lock_rounded, color: AppTheme.accentRed, size: 48),
                ),
                const SizedBox(height: 16),
                Text(
                  isEn ? 'Staff Privileges Required' : 'Droits Techniques Requis',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppTheme.textPrimary(isDark)),
                ),
                const SizedBox(height: 8),
                Text(
                  isEn
                      ? 'This diagnostic console contains internal engine diagnostics reserved for authorized personnel.'
                      : 'Cette console contient des diagnostics moteur internes réservés aux administrateurs.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppTheme.textSecondary(isDark)),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(isEn ? 'Go Back' : 'Retour'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isBridgeOk = _bridgeDiagnostic?['connected'] == true;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.shield_rounded, size: 18, color: AppTheme.primaryLightColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isEn ? 'Protection Self-Test' : 'Diagnostic du Bloqueur',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                  color: AppTheme.textPrimary(isDark),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 40),
        children: [
          // 1. État du Bloqueur d'Appels
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (isBridgeOk ? AppTheme.accentGreen : AppTheme.accentRed)
                        .withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (isBridgeOk ? AppTheme.accentGreen : AppTheme.accentRed)
                          .withValues(alpha: isDark ? 0.35 : 0.2),
                    ),
                  ),
                  child: Icon(
                    Icons.security_rounded,
                    color: isBridgeOk ? AppTheme.accentGreen : AppTheme.accentRed,
                    size: 22,
                  ),
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        isEn ? 'Call Protection Engine' : 'Moteur de blocage d\'appels',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                          color: AppTheme.textPrimary(isDark),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: (isBridgeOk ? AppTheme.accentGreen : AppTheme.accentRed)
                            .withValues(alpha: isDark ? 0.18 : 0.1),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: (isBridgeOk ? AppTheme.accentGreen : AppTheme.accentRed)
                              .withValues(alpha: isDark ? 0.35 : 0.2),
                        ),
                      ),
                      child: Text(
                        isBridgeOk ? (isEn ? 'ACTIVE' : 'ACTIF') : (isEn ? 'WAITING' : 'EN PAUSE'),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: isBridgeOk ? AppTheme.accentGreen : AppTheme.accentRed,
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    isBridgeOk
                        ? (isEn
                            ? '${_bridgeDiagnostic?['count'] ?? 0} security rules armed directly on your phone'
                            : '${_bridgeDiagnostic?['count'] ?? 0} numéros suspects enregistrés sur votre téléphone')
                        : (isEn ? 'Call blocker waiting for permissions' : 'Protection en attente des autorisations'),
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary(isDark),
                    ),
                  ),
                ),
              ),
              Divider(height: 1, indent: 16, endIndent: 16, color: borderColor),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        isEn ? 'Check Protection Status' : 'Vérifier la protection',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPrimary(isDark),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: _isTestingBridge ? null : () => _runBridgeDiagnostic(silent: false),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryColor,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: _isTestingBridge
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(
                        isEn ? 'Test Now' : 'Tester',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. Tester un numéro de téléphone
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.phone_android_rounded, size: 20, color: AppTheme.primaryLightColor),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEn ? 'Simulate an Incoming Call' : 'Tester la réaction sur un numéro',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: AppTheme.textPrimary(isDark),
                                ),
                              ),
                              Text(
                                isEn ? 'Checks if a number would be blocked or allowed' : 'Vérifie si ce numéro sonnera ou sera bloqué',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary(isDark),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _testPhoneController,
                            keyboardType: TextInputType.phone,
                            decoration: InputDecoration(
                              hintText: '+1 800 555 0199',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              prefixIcon: const Icon(Icons.dialpad_rounded, size: 18),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          onPressed: _isTestingPhone ? null : _testNumberWithNative,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryColor,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: _isTestingPhone
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : Text(isEn ? 'Check' : 'Tester', style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    if (_testPhoneBlockedResult != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (_testPhoneBlockedResult == true ? AppTheme.accentRed : AppTheme.accentGreen)
                              .withValues(alpha: isDark ? 0.15 : 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: (_testPhoneBlockedResult == true ? AppTheme.accentRed : AppTheme.accentGreen)
                                .withValues(alpha: isDark ? 0.35 : 0.2),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _testPhoneBlockedResult == true ? Icons.block_rounded : Icons.check_circle_rounded,
                              color: _testPhoneBlockedResult == true ? AppTheme.accentRed : AppTheme.accentGreen,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _testPhoneBlockedResult == true
                                    ? (isEn ? 'VERDICT: THIS NUMBER WILL BE BLOCKED SILENTLY' : 'RÉSULTAT : CE NUMÉRO SERA BLOQUÉ SANS SONNERIE')
                                    : (isEn ? 'VERDICT: THIS CALL WILL RING NORMALLY' : 'RÉSULTAT : CE NUMÉRO POURRA VOUS JOINDRE NORMALEMENT'),
                                style: TextStyle(
                                  color: _testPhoneBlockedResult == true ? AppTheme.accentRed : AppTheme.accentGreen,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 3. Sauvegarde locale des protections
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.storage_rounded, color: AppTheme.accentOrange, size: 22),
                ),
                title: Text(
                  isEn ? 'Save Rules to Phone' : 'Sauvegarder les règles de blocage',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn ? 'Ensures all blocked numbers are saved permanently on your device' : 'Garantit que tous les numéros bloqués sont enregistrés dans l\'appareil',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSecondary(isDark),
                  ),
                ),
                trailing: OutlinedButton(
                  onPressed: _forceWALCheckpoint,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppTheme.accentOrange),
                    foregroundColor: AppTheme.accentOrange,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  child: Text(isEn ? 'Save' : 'Sauvegarder', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 4. Test de connexion au serveur de sécurité
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.accentGreen.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.cloud_done_rounded, color: AppTheme.accentGreen, size: 22),
                ),
                title: Text(
                  isEn ? 'Security Server Connection' : 'Connexion au serveur de sécurité',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn ? 'Verify cloud threat updates are reachable' : 'Vérifie que les mises à jour de protection peuvent être reçues',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSecondary(isDark),
                  ),
                ),
                trailing: ElevatedButton(
                  onPressed: _isTestingApi ? null : _testApiConnection,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentGreen,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  child: _isTestingApi
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(isEn ? 'Test' : 'Tester', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
              if (_apiTestResult != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Row(
                    children: [
                      Icon(
                        (_apiTestResult!.startsWith('Connecté') || _apiTestResult!.startsWith('Connected'))
                            ? Icons.check_circle_rounded
                            : Icons.warning_rounded,
                        size: 16,
                        color: (_apiTestResult!.startsWith('Connecté') || _apiTestResult!.startsWith('Connected'))
                            ? AppTheme.accentGreen
                            : AppTheme.accentRed,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _apiTestResult!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: (_apiTestResult!.startsWith('Connecté') || _apiTestResult!.startsWith('Connected'))
                                ? AppTheme.accentGreen
                                : AppTheme.accentRed,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),

          // 5. Activité & Statistiques du Bouclier
          _buildCard(
            cardBg: cardBg,
            borderColor: borderColor,
            isDark: isDark,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.insights_rounded, color: Color(0xFFA78BFA), size: 22),
                ),
                title: Text(
                  isEn ? 'Protection Activity & Logs' : 'Rapport d\'Activité du Bouclier',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: AppTheme.textPrimary(isDark),
                  ),
                ),
                subtitle: Text(
                  isEn
                      ? 'Detailed breakdown of blocked calls and shield efficiency'
                      : 'Consultez les appels indésirables évités et l\'efficacité du bouclier',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSecondary(isDark),
                  ),
                ),
                trailing: Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.textSecondary(isDark)),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ObservabilityPage()),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCard({
    required Color cardBg,
    required Color borderColor,
    required bool isDark,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

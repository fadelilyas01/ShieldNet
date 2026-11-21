import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shieldnet/core/providers/auth_provider.dart';
import 'package:shieldnet/core/services/auth_service.dart';
import 'package:shieldnet/core/database/database_helper.dart';
import 'package:shieldnet/core/services/emergency_whitelist_service.dart';
import 'package:shieldnet/features/call_filtering/presentation/widgets/quick_number_scanner_card.dart';
import 'package:shieldnet/features/call_filtering/presentation/widgets/offline_protection_status_card.dart';
import 'package:shieldnet/features/settings/presentation/pages/emergency_whitelist_page.dart';
import 'package:shieldnet/l10n/app_localizations.dart';

class FakeAuthNotifier extends StateNotifier<UserModel?> implements AuthNotifier {
  FakeAuthNotifier(super.initialState);

  @override
  Future<void> checkCurrentUser() async {}

  @override
  Future<void> validateSession() async {}

  @override
  Future<void> logout() async {
    state = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeEmergencyWhitelistNotifier extends StateNotifier<EmergencyWhitelistState>
    implements EmergencyWhitelistNotifier {
  FakeEmergencyWhitelistNotifier()
      : super(EmergencyWhitelistState(
          isLoading: false,
          contacts: [
            EmergencyContact(
              phoneHash: 'hash911',
              rawNumber: '911',
              label: '911 (Urgences)',
              isSystemCritical: true,
              createdAt: DateTime.now().toIso8601String(),
            ),
          ],
        ));

  @override
  Future<void> loadContacts() async {}

  @override
  Future<bool> addContact({required String rawNumber, required String label}) async => true;

  @override
  Future<bool> removeContact(String phoneHash) async => true;

  @override
  Future<bool> isWhitelisted(String rawNumber) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Améliorations UI/UX Utilitaires & Serviables (ShieldNet)', () {
    Widget buildTestHarness(Widget child) {
      return ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith((ref) => FakeAuthNotifier(null)),
          emergencyWhitelistProvider.overrideWith((ref) => FakeEmergencyWhitelistNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('fr'),
          supportedLocales: const [Locale('fr'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SingleChildScrollView(child: child),
          ),
        ),
      );
    }

    testWidgets('1. QuickNumberScannerCard : Présence du champ de test rapide, bouton coller et vérifier', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestHarness(const QuickNumberScannerCard()));
      await tester.pumpAndSettle();

      // Vérification des libellés et éléments interactifs
      expect(find.text('Vérificateur Rapide de Numéro'), findsOneWidget);
      expect(find.text('Testez un appel inconnu avant de rappeler'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Vérifier'), findsOneWidget);
      expect(find.byIcon(Icons.content_paste_rounded), findsOneWidget);
      expect(find.text('Numéros sûrs'), findsOneWidget);
    });

    testWidgets('2. OfflineProtectionStatusCard : Affichage clair du statut hors-ligne et bouton d\'actualisation', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestHarness(const OfflineProtectionStatusCard(totalSignatures: 14250)));
      await tester.pumpAndSettle();

      // Vérification des indicateurs de sérénité hors-ligne
      expect(find.text('Protection 100% Hors-Ligne'), findsOneWidget);
      expect(find.text('ZÉRO INTERNET REQUIS'), findsOneWidget);
      expect(find.byIcon(Icons.offline_bolt_rounded), findsOneWidget);
      expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
      expect(find.textContaining('14250 signatures locales'), findsOneWidget);
    });

    testWidgets('3. EmergencyWhitelistPage : Accès à la gestion des numéros autorisés et immunité prioritaire', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authNotifierProvider.overrideWith((ref) => FakeAuthNotifier(null)),
            emergencyWhitelistProvider.overrideWith((ref) => FakeEmergencyWhitelistNotifier()),
          ],
          child: const MaterialApp(
            locale: Locale('fr'),
            supportedLocales: [Locale('fr'), Locale('en')],
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: EmergencyWhitelistPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Numéros d\'Urgence & Immunité'), findsOneWidget);
      expect(find.text('Garantie Zéro Faux-Positif'), findsOneWidget);
      expect(find.text('911 (Urgences)'), findsOneWidget);
    });
  });
}

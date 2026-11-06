import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shieldnet/core/providers/auth_provider.dart';
import 'package:shieldnet/core/services/auth_service.dart';
import 'package:shieldnet/features/settings/presentation/pages/settings_page.dart';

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

void main() {
  group('SettingsPage — Cloisonnement Strict des Rôles & Permissions (Citoyen vs Gestionnaire vs Admin)', () {
    Widget buildTestHarness({UserModel? user}) {
      return ProviderScope(
        overrides: [
          if (user != null)
            authNotifierProvider.overrideWith((ref) => FakeAuthNotifier(user))
          else
            authNotifierProvider.overrideWith((ref) => FakeAuthNotifier(null)),
        ],
        child: const MaterialApp(
          home: SettingsPage(),
        ),
      );
    }

    testWidgets('1. Profil Citoyen : Interface apaisée sans jargon ni outils techniques', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestHarness(user: null));
      await tester.pumpAndSettle();

      // Vérification des 4 piliers citoyen
      expect(find.text('SÉCURITÉ & BOUCLIER'), findsOneWidget);
      expect(find.text('EXPÉRIENCE & CONFIDENTIALITÉ'), findsOneWidget);
      expect(find.text('BOUCLIER & SYNCHRONISATION'), findsOneWidget);
      expect(find.text('ASSISTANCE'), findsOneWidget);

      // Vérification du badge invité / citoyen
      expect(find.text('Protection Locale Active'), findsOneWidget);

      // INTERDIT POUR LE CITOYEN : Zéro outil technique, zéro console
      expect(find.text('Outils & Diagnostics'), findsNothing);
      expect(find.text('Outils d\'Investigation Télécom'), findsNothing);
      expect(find.text('Diagnostics & Observabilité Système'), findsNothing);
      expect(find.text('ESPACE GESTIONNAIRE TÉLÉCOM'), findsNothing);
      expect(find.text('CONTRÔLE ADMINISTRATEUR SOC'), findsNothing);
    });

    testWidgets('2. Profil Gestionnaire : Accès à l\'Espace Modération Télécom uniquement', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final managerUser = UserModel(
        id: 42,
        email: 'moderateur@shieldnet.app',
        name: 'Alexandre Modérateur',
        role: 'MANAGER',
        isStaff: true,
        isSuperuser: false,
      );

      await tester.pumpWidget(buildTestHarness(user: managerUser));
      await tester.pumpAndSettle();

      // Badge Gestionnaire affiché
      expect(find.text('GESTIONNAIRE'), findsOneWidget);

      // Espace Gestionnaire présent
      expect(find.text('ESPACE GESTIONNAIRE TÉLÉCOM'), findsOneWidget);
      expect(find.text('Console de Modération Télécom'), findsOneWidget);
      expect(find.text('Outils d\'Investigation Télécom'), findsOneWidget);

      // INTERDIT POUR LE GESTIONNAIRE : Pas de contrôle administrateur total
      expect(find.text('CONTRÔLE ADMINISTRATEUR SOC'), findsNothing);
      expect(find.text('Console d\'Administration Complète'), findsNothing);
      expect(find.text('Diagnostics & Observabilité Système'), findsNothing);
    });

    testWidgets('3. Profil Super-Administrateur : Accès au Contrôle Administrateur SOC', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final adminUser = UserModel(
        id: 1,
        email: 'admin@shieldnet.app',
        name: 'Sarah Admin SOC',
        role: 'ADMIN',
        isStaff: true,
        isSuperuser: true,
      );

      await tester.pumpWidget(buildTestHarness(user: adminUser));
      await tester.pumpAndSettle();

      // Badge Admin affiché
      expect(find.text('ADMIN'), findsOneWidget);

      // Espace Administration présent
      expect(find.text('CONTRÔLE ADMINISTRATEUR SOC'), findsOneWidget);
      expect(find.text('Console d\'Administration Complète'), findsOneWidget);
      expect(find.text('Diagnostics & Observabilité Système'), findsOneWidget);

      // Ne pas afficher la section modérateur simple pour ne pas encombrer l'admin
      expect(find.text('ESPACE GESTIONNAIRE TÉLÉCOM'), findsNothing);
    });
  });
}

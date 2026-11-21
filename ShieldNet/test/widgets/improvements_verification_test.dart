import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shieldnet/core/providers/auth_provider.dart';
import 'package:shieldnet/core/services/auth_service.dart';
import 'package:shieldnet/core/widgets/session_lock_screen.dart';
import 'package:shieldnet/core/widgets/google_sign_in_button.dart';
import 'package:shieldnet/features/settings/presentation/pages/settings_page.dart';
import 'package:shieldnet/features/settings/presentation/pages/security_settings_page.dart';
import 'package:shieldnet/l10n/app_localizations.dart';

class MockAuthNotifier extends StateNotifier<UserModel?> implements AuthNotifier {
  MockAuthNotifier(super.initialState);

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
  Widget buildAppWrapper({required Widget child, UserModel? user}) {
    return ProviderScope(
      overrides: [
        authNotifierProvider.overrideWith((ref) => MockAuthNotifier(user)),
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
        home: child,
      ),
    );
  }

  group('Vérification Approfondie des Améliorations Appliquées', () {
    testWidgets('1. SessionLockScreen : Déverrouillage SSO 1-Clic & Option Mot de passe de secours pour utilisateur Google', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final googleUser = UserModel(
        id: 10,
        email: 'citoyen.google@gmail.com',
        name: 'Citoyen Google',
        authProvider: 'google',
        isPasswordSet: false,
      );

      await tester.pumpWidget(
        buildAppWrapper(
          child: SessionLockScreen(
            user: googleUser,
            onUnlocked: () {},
          ),
          user: googleUser,
        ),
      );
      await tester.pumpAndSettle();

      // Vérifie la présence du bouton de déverrouillage direct Google
      expect(find.byType(GoogleSignInButton), findsOneWidget);
      expect(find.text('Déverrouiller avec Google'), findsOneWidget);

      // Vérifie l'encadré d'information pour compte SSO sans mot de passe
      expect(find.text('Compte SSO sans mot de passe'), findsOneWidget);
      expect(find.text('Définir un mot de passe de secours'), findsOneWidget);

      // Vérifie l'absence du champ TextField de mot de passe ordinaire (pour ne pas bloquer l'utilisateur)
      expect(find.text('Mot de passe du compte'), findsNothing);
    });

    testWidgets('2. SessionLockScreen : Déverrouillage par mot de passe disponible pour utilisateur avec mot de passe configuré', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final standardUser = UserModel(
        id: 11,
        email: 'citoyen.classique@shieldnet.app',
        name: 'Citoyen Classique',
        authProvider: 'email',
        isPasswordSet: true,
      );

      await tester.pumpWidget(
        buildAppWrapper(
          child: SessionLockScreen(
            user: standardUser,
            onUnlocked: () {},
          ),
          user: standardUser,
        ),
      );
      await tester.pumpAndSettle();

      // Vérifie le champ mot de passe et le bouton de déverrouillage
      expect(find.text('Mot de passe du compte'), findsOneWidget);
      expect(find.text('Déverrouiller avec le mot de passe'), findsOneWidget);
      expect(find.text('Mot de passe oublié ?'), findsOneWidget);
    });

    testWidgets('3. SettingsPage : Badge et action "Créer un mot de passe de secours" pour compte Google sans mot de passe', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final googleUserNoPwd = UserModel(
        id: 12,
        email: 'utilisateur.google@gmail.com',
        name: 'Utilisateur Google',
        authProvider: 'google',
        isPasswordSet: false,
      );

      await tester.pumpWidget(
        buildAppWrapper(
          child: const SettingsPage(),
          user: googleUserNoPwd,
        ),
      );
      await tester.pumpAndSettle();

      // Vérifie la tuile "Créer un mot de passe de secours"
      expect(find.text('Créer un mot de passe de secours'), findsOneWidget);
      expect(find.text('Permet de vous connecter sans compte tiers'), findsOneWidget);

      // Vérifie le sous-titre explicite du Filtrage d'appels & SMS intelligents
      expect(find.text('Filtrage d\'appels & SMS intelligents, mode strict'), findsOneWidget);
    });

    testWidgets('4. SecuritySettingsPage : Libellé clair "Filtrage Intelligent des SMS & Liens"', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        buildAppWrapper(
          child: const SecuritySettingsPage(),
          user: null,
        ),
      );
      await tester.pumpAndSettle();

      // Vérifie le titre du switch SMS & Liens
      expect(find.text('Filtrage Intelligent des SMS & Liens'), findsOneWidget);
      expect(find.text('Analyse et neutralise les SMS frauduleux, faux colis et liens piégés'), findsOneWidget);
    });
  });
}

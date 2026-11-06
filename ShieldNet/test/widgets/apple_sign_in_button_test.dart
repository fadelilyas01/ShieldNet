import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/widgets/apple_logo.dart';
import 'package:shieldnet/core/widgets/apple_sign_in_button.dart';

void main() {
  group('AppleSignInButton — Tests de Conformité Apple HIG et Résilience', () {
    testWidgets('Affiche le libellé par défaut et l\'icône Apple', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppleSignInButton(
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.byType(AppleLogo), findsOneWidget);
      expect(find.text('Continue with Apple'), findsOneWidget);
    });

    testWidgets('Affiche un libellé personnalisé lorsqu\'il est fourni', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppleSignInButton(
              text: 'Continuer avec Apple',
              onPressed: () {},
            ),
          ),
        ),
      );

      expect(find.text('Continuer avec Apple'), findsOneWidget);
    });

    testWidgets('Déclenche l\'action au tap et applique le debounce anti-spam', (tester) async {
      int tapCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppleSignInButton(
              onPressed: () {
                tapCount++;
              },
            ),
          ),
        ),
      );

      // Premier clic
      await tester.tap(find.byType(AppleSignInButton));
      await tester.pump();
      expect(tapCount, 1);

      // Clics immédiats dans la fenêtre de debounce
      await tester.tap(find.byType(AppleSignInButton));
      await tester.tap(find.byType(AppleSignInButton));
      await tester.pump();
      expect(tapCount, 1);

      // Après expiration du délai de debounce (700ms)
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(find.byType(AppleSignInButton));
      await tester.pump();
      expect(tapCount, 2);
    });

    testWidgets('Affiche l\'indicateur de chargement circulaire quand isLoading est true', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AppleSignInButton(
              onPressed: null,
              isLoading: true,
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(AppleLogo), findsNothing);
    });
  });
}

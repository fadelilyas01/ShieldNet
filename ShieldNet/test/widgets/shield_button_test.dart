import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/widgets/shield_button.dart';
import 'package:shieldnet/core/widgets/shield_icon_button.dart';

void main() {
  group('ShieldButton & ShieldIconButton — Tests de Robustesse et Résilience (Zero-Crash)', () {
    testWidgets('ShieldButton nominal déclenche le callback au clic', (tester) async {
      int tapCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShieldButton.primary(
              label: 'Valider',
              onPressed: () {
                tapCount++;
              },
            ),
          ),
        ),
      );

      expect(find.text('Valider'), findsOneWidget);
      await tester.tap(find.text('Valider'));
      await tester.pump();

      expect(tapCount, 1);
    });

    testWidgets('ShieldButton Anti-Double Tap (Debounce) ignore les clics multiples consécutifs', (tester) async {
      int tapCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShieldButton.primary(
              label: 'Payer Sécurisé',
              debounceDuration: const Duration(milliseconds: 500),
              onPressed: () {
                tapCount++;
              },
            ),
          ),
        ),
      );

      // Trois clics rapides consécutifs (spam tap)
      await tester.tap(find.text('Payer Sécurisé'));
      await tester.tap(find.text('Payer Sécurisé'));
      await tester.tap(find.text('Payer Sécurisé'));
      await tester.pump();

      // Seul le premier clic doit avoir été pris en compte
      expect(tapCount, 1);

      // Après expiration de la période de debounce
      await tester.pump(const Duration(milliseconds: 550));
      await tester.tap(find.text('Payer Sécurisé'));
      await tester.pump();

      expect(tapCount, 2);
    });

    testWidgets('ShieldButton gère automatiquement le chargement asynchrone et se déverrouille ensuite', (tester) async {
      final completer = Completer<void>();
      int executionCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShieldButton.primary(
              label: 'Soumettre',
              loadingLabel: 'Traitement en cours...',
              onPressed: () async {
                executionCount++;
                await completer.future;
              },
            ),
          ),
        ),
      );

      expect(find.text('Soumettre'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Déclenchement de l'action asynchrone
      await tester.tap(find.text('Soumettre'));
      await tester.pump();

      // Le bouton doit être en cours de chargement avec son libellé rassurant
      expect(find.text('Traitement en cours...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Toute tentative de clic pendant le chargement est bloquée
      await tester.tap(find.byType(ShieldButton));
      await tester.pump();
      expect(executionCount, 1);

      // Fin de l'opération asynchrone
      completer.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      // Le bouton revient à son état nominal au repos
      expect(find.text('Soumettre'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('ShieldButton intercepte les exceptions dans onPressed sans crasher l\'interface', (tester) async {
      dynamic interceptedError;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShieldButton.destructive(
              label: 'Supprimer Risqué',
              onError: (err) {
                interceptedError = err;
              },
              onPressed: () async {
                throw StateError('Erreur simulée dans onPressed');
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('Supprimer Risqué'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(interceptedError, isNotNull);
      expect(interceptedError is StateError, isTrue);

      // L'arbre de widgets est intact et le bouton reste réactif
      expect(find.text('Supprimer Risqué'), findsOneWidget);
    });

    testWidgets('ShieldButton garantit une zone tactile ergonomique (>= 48 dp)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ShieldButton.primary(
                label: 'Test Fitts',
                size: ShieldButtonSize.medium,
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      final Size buttonSize = tester.getSize(find.byType(ShieldButton));
      expect(buttonSize.height >= 48.0, isTrue);
      expect(buttonSize.width >= 48.0, isTrue);
    });

    testWidgets('ShieldIconButton intègre tooltip, zone tactile 48x48 et protection anti-double tap', (tester) async {
      int iconTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShieldIconButton(
              icon: Icons.shield,
              tooltip: 'Vérifier la sécurité',
              debounceDuration: const Duration(milliseconds: 400),
              onPressed: () {
                iconTaps++;
              },
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.shield), findsOneWidget);
      final Size iconButtonSize = tester.getSize(find.byType(ShieldIconButton));
      expect(iconButtonSize.height >= 48.0, isTrue);
      expect(iconButtonSize.width >= 48.0, isTrue);

      // Taps multiples rapides
      await tester.tap(find.byType(ShieldIconButton));
      await tester.tap(find.byType(ShieldIconButton));
      await tester.pump();

      expect(iconTaps, 1);

      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.byType(ShieldIconButton));
      await tester.pump();

      expect(iconTaps, 2);
    });
  });
}

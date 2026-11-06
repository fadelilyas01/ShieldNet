import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shieldnet/features/settings/presentation/pages/settings_page.dart';
import 'package:shieldnet/features/settings/presentation/pages/system_tools_page.dart';

void main() {
  group('SettingsPage — Architecture 4 Piliers Épurée & Non-Rembourrée', () {
    Widget buildTestHarness() {
      return const ProviderScope(
        child: MaterialApp(
          home: SettingsPage(),
        ),
      );
    }

    testWidgets('Affiche les 4 piliers d\'architecture aérés sans débordement', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestHarness());
      await tester.pumpAndSettle();

      // Vérification des 4 sections majeures
      expect(find.text('SÉCURITÉ & BOUCLIER'), findsOneWidget);
      expect(find.text('EXPÉRIENCE & CONFIDENTIALITÉ'), findsOneWidget);
      expect(find.text('SYSTÈME & OUTILS AVANCÉS'), findsOneWidget);
      expect(find.text('ASSISTANCE'), findsOneWidget);

      // Vérification du bloc profil / protection locale
      expect(find.text('Protection Locale Active'), findsOneWidget);
    });

    testWidgets('Navigation vers la sous-page Outils & Diagnostics', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestHarness());
      await tester.pumpAndSettle();

      final toolsFinder = find.text('Outils & Diagnostics');
      expect(toolsFinder, findsOneWidget);

      await tester.ensureVisible(toolsFinder);
      await tester.pumpAndSettle();
      await tester.tap(toolsFinder);
      await tester.pumpAndSettle();

      // On doit se retrouver sur la SystemToolsPage
      expect(find.byType(SystemToolsPage), findsOneWidget);
      expect(find.text('Vérificateur de SMS & Liens'), findsOneWidget);
      expect(find.text('Diagnostic du Bloqueur d\'Appels'), findsOneWidget);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shieldnet/l10n/app_localizations.dart';
import 'package:shieldnet/features/call_filtering/presentation/widgets/security_score_booster_sheet.dart';

void main() {
  group('SecurityScoreBoosterSheet — Optimisation 1-Tap & Score Pur (Sans Bouclier Nocturne)', () {
    testWidgets('Affiche les 4 piliers de cyberdéfense et le filtrage intelligent des SMS & liens', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            locale: Locale('fr'),
            supportedLocales: [Locale('fr'), Locale('en')],
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: SecurityScoreBoosterSheet(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Vérifie l'en-tête et les libellés clairs
      expect(find.text('Optimiser mon Score de Sécurité'), findsOneWidget);
      expect(find.text('Filtrage Intelligent des SMS & Liens'), findsOneWidget);
      expect(find.text('Mises à Jour Automatiques des Menaces'), findsOneWidget);
      expect(find.text('Base Locale de Signatures (SQLite WAL)'), findsOneWidget);
      expect(find.text('Moteur de Filtrage d\'Appels'), findsOneWidget);

      // Vérifie l'absence absolue de référence au sommeil ou bouclier nocturne dans le score
      expect(find.textContaining('nocturne'), findsNothing);
      expect(find.textContaining('sommeil'), findsNothing);
      expect(find.textContaining('nuit'), findsNothing);
    });
  });
}

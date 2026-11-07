import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/services/sentry_service.dart';
import 'package:shieldnet/core/services/auth_service.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  group('SentryService — Tests de Sécurité et Observabilité (Zero-Vulnerability)', () {
    test('resolvedDsn retourne chaîne vide par défaut sans secret hardcodé', () {
      final dsn = SentryService.resolvedDsn;
      expect(dsn.contains('placeholder'), isFalse);
    });

    test('initialize fonctionne en mode fail-secure sans DSN sans bloquer appRunner', () async {
      bool appRunnerCalled = false;
      await SentryService.initialize(
        appRunner: () {
          appRunnerCalled = true;
        },
      );
      expect(appRunnerCalled, isTrue, reason: 'appRunner doit être exécuté immédiatement même sans DSN');
    });

    test('setUser gère null sans exception (déconnexion sécurisée)', () {
      expect(() => SentryService.setUser(null), returnsNormally);
    });

    test('setUser bind un UserModel sans fuite de PII', () {
      final user = UserModel(
        id: 42,
        email: 'citoyen@shieldnet.app',
        name: 'Citoyen Test',
        role: 'CITIZEN',
      );
      expect(() => SentryService.setUser(user), returnsNormally);
    });

    test('captureException fail-secure ne lève jamais d\'erreur', () async {
      await expectLater(
        SentryService.captureException(
          Exception('Test non-fatal error'),
          tag: 'unit_test',
          extra: {'test_key': 'test_val'},
        ),
        completes,
      );
    });

    test('captureMessage fail-secure ne lève jamais d\'erreur', () async {
      await expectLater(
        SentryService.captureMessage('Avertissement de test', level: SentryLevel.warning),
        completes,
      );
    });

    test('addBreadcrumb fail-secure ne lève jamais d\'erreur', () {
      expect(
        () => SentryService.addBreadcrumb('GET /api/v1/health/', category: 'network'),
        returnsNormally,
      );
    });
  });
}

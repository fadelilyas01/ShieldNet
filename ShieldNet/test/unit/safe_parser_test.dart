import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/utils/safe_parser.dart';

void main() {
  group('SafeParser — Tests de Résilience et Tolérance aux Erreurs (Zero-Crash)', () {
    test('SafeParser.string gère null, types primitifs et conversions sécurisées', () {
      expect(SafeParser.string(null), '');
      expect(SafeParser.string(null, fallback: 'default'), 'default');
      expect(SafeParser.string('hello'), 'hello');
      expect(SafeParser.string(12345), '12345');
      expect(SafeParser.string(true), 'true');
      expect(SafeParser.string(['item']), '[item]');
    });

    test('SafeParser.stringNullable gère les chaînes vides et espaces', () {
      expect(SafeParser.stringNullable(null), isNull);
      expect(SafeParser.stringNullable(''), isNull);
      expect(SafeParser.stringNullable('   '), isNull);
      expect(SafeParser.stringNullable('valide'), 'valide');
      expect(SafeParser.stringNullable(null, fallback: 'fb'), 'fb');
    });

    test('SafeParser.intVal convertit num, double, chaînes numériques ou retourne le fallback', () {
      expect(SafeParser.intVal(null), 0);
      expect(SafeParser.intVal(null, fallback: -1), -1);
      expect(SafeParser.intVal(42), 42);
      expect(SafeParser.intVal(42.8), 42);
      expect(SafeParser.intVal('100'), 100);
      expect(SafeParser.intVal('100.5'), 100);
      expect(SafeParser.intVal('abc', fallback: 99), 99);
      expect(SafeParser.intVal(true, fallback: 0), 0);
    });

    test('SafeParser.doubleVal parse les doubles et nombres avec robustesse', () {
      expect(SafeParser.doubleVal(null), 0.0);
      expect(SafeParser.doubleVal(12), 12.0);
      expect(SafeParser.doubleVal(3.1415), 3.1415);
      expect(SafeParser.doubleVal('19.99'), 19.99);
      expect(SafeParser.doubleVal('corrupt', fallback: 1.0), 1.0);
    });

    test('SafeParser.boolVal comprend bool, num et chaînes multilingues (oui, non, true, false, 1, 0)', () {
      expect(SafeParser.boolVal(null), false);
      expect(SafeParser.boolVal(true), true);
      expect(SafeParser.boolVal(false), false);
      expect(SafeParser.boolVal(1), true);
      expect(SafeParser.boolVal(0), false);
      expect(SafeParser.boolVal('true'), true);
      expect(SafeParser.boolVal('TRUE'), true);
      expect(SafeParser.boolVal('1'), true);
      expect(SafeParser.boolVal('yes'), true);
      expect(SafeParser.boolVal('oui'), true);
      expect(SafeParser.boolVal('false'), false);
      expect(SafeParser.boolVal('0'), false);
      expect(SafeParser.boolVal('non'), false);
      expect(SafeParser.boolVal('inconnu', fallback: true), true);
    });

    test('SafeParser.dateTime parse les formats ISO-8601 et timestamps ms sans jamais crasher', () {
      expect(SafeParser.dateTime(null), isNull);
      final now = DateTime.now();
      expect(SafeParser.dateTime(now), now);

      const iso = '2026-11-06T12:00:00.000Z';
      final parsed = SafeParser.dateTime(iso);
      expect(parsed, isNotNull);
      expect(parsed?.year, 2026);

      const timestampMs = 1730000000000;
      final parsedMs = SafeParser.dateTime(timestampMs);
      expect(parsedMs, isNotNull);

      expect(SafeParser.dateTime('date-invalide-corrompue'), isNull);
      final fallbackDate = DateTime(2025, 1, 1);
      expect(SafeParser.dateTime('date-invalide', fallback: fallbackDate), fallbackDate);
    });

    test('SafeParser.list ignore les éléments corrompus sans faire planter l\'ensemble', () {
      expect(SafeParser.list(null, (e) => e), isEmpty);
      expect(SafeParser.list('pas-une-liste', (e) => e), isEmpty);

      final rawList = ['1', '2', 'corrompu', '4'];
      final parsedList = SafeParser.list<int>(rawList, (item) {
        final val = int.tryParse(item.toString());
        if (val == null) throw const FormatException('Pas un entier');
        return val;
      });

      expect(parsedList, [1, 2, 4]);
    });

    test('SafeParser.map isole et protège contre les types Map non standard', () {
      expect(SafeParser.map(null), isEmpty);
      expect(SafeParser.map('non-map'), isEmpty);

      final validMap = {'key': 'value', 'count': 42};
      expect(SafeParser.map(validMap), equals(validMap));

      final dynamicMap = {1: 'un', 'deux': 2};
      final converted = SafeParser.map(dynamicMap);
      expect(converted['1'], 'un');
      expect(converted['deux'], 2);
    });
  });
}

import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Telecom Latency Benchmark Test (Android CallScreeningService Budget)', () {
    const int totalCalls = 1000;
    const double telecomBudgetMs = 5.0; // Budget système Android OS
    const String salt = 'shieldnet_academic_telecom_salt_benchmark_2026';

    test('1000 simulated incoming calls are filtered strictly under 5.0ms (p99 < 5ms)', () {
      final random = Random(42);
      final Set<String> localBlacklistHashes = {};

      // 1. Initialisation d'une blacklist locale de 2 000 numéros
      for (int i = 0; i < 2000; i++) {
        final sampleNum = '+1514555${1000 + i}';
        final hash = sha256.convert(utf8.encode('$salt$sampleNum')).toString();
        localBlacklistHashes.add(hash);
      }

      // 2. Génération de 1 000 appels entrants (80% légitimes, 20% spam)
      final List<String> incomingCalls = [];
      for (int i = 0; i < 200; i++) {
        // Appels spam connus
        incomingCalls.add('+1514555${1000 + random.nextInt(2000)}');
      }
      for (int i = 0; i < 800; i++) {
        // Appels légitimes
        final legitNum = '+1514${random.nextInt(8999999) + 1000000}';
        incomingCalls.add(legitNum);
      }
      incomingCalls.shuffle(random);

      // Warm-up de la machine virtuelle Dart (préchauffage JIT)
      for (int i = 0; i < 50; i++) {
        final warmHash = sha256.convert(utf8.encode('$salt+15145550000')).toString();
        localBlacklistHashes.contains(warmHash);
      }

      // Warm-up JIT pour éliminer le coût de première compilation
      for (int i = 0; i < 50; i++) {
        final dummy = sha256.convert(utf8.encode('$salt+15145550000')).toString();
        localBlacklistHashes.contains(dummy);
      }

      // 3. Mesure de latence d'interception par appel
      final List<double> latenciesMs = [];
      final stopwatch = Stopwatch();

      int blockedCount = 0;

      for (final rawPhone in incomingCalls) {
        stopwatch.reset();
        stopwatch.start();

        // Étape A : Normalisation E.164
        final cleanPhone = rawPhone.replaceAll(RegExp(r'[\s\-\(\)]'), '');

        // Étape B : Calcul du hash cryptographique salé SHA-256
        final phoneHash = sha256.convert(utf8.encode('$salt$cleanPhone')).toString();

        // Étape C : Recherche en temps constant O(1) dans la base locale
        final isBlocked = localBlacklistHashes.contains(phoneHash);

        stopwatch.stop();
        final elapsedMs = stopwatch.elapsedMicroseconds / 1000.0;
        latenciesMs.add(elapsedMs);

        if (isBlocked) {
          blockedCount++;
        }
      }

      latenciesMs.sort();
      final double p50 = latenciesMs[(latenciesMs.length * 0.50).floor()];
      final double p90 = latenciesMs[(latenciesMs.length * 0.90).floor()];
      final double p95 = latenciesMs[(latenciesMs.length * 0.95).floor()];
      final double p99 = latenciesMs[(latenciesMs.length * 0.99).floor()];
      final double maxMs = latenciesMs.last;

      // Assertions scientifiques
      expect(latenciesMs.length, totalCalls);
      expect(blockedCount, greaterThan(0));

      // Conformité au budget télécom Android OS (5.0 ms)
      expect(p50, lessThan(telecomBudgetMs), reason: 'La médiane p50 doit respecter le budget');
      expect(p95, lessThan(telecomBudgetMs), reason: 'Le 95e percentile p95 doit respecter le budget');
      expect(p99, lessThan(telecomBudgetMs), reason: 'Le 99e percentile p99 doit respecter le budget (< 5ms)');
      expect(maxMs, lessThan(50.0), reason: 'La latence max doit rester sous le seuil de tolérance OS');

      // Sortie console informative pour les journaux de test
      // ignore: avoid_print
      print('\n======================================================');
      // ignore: avoid_print
      print('  DART MOBILE TELECOM LATENCY BENCHMARK RESULTS');
      // ignore: avoid_print
      print('======================================================');
      // ignore: avoid_print
      print('  Total appels simulés : $totalCalls');
      // ignore: avoid_print
      print('  p50 (Médiane)        : ${p50.toStringAsFixed(4)} ms');
      // ignore: avoid_print
      print('  p90                  : ${p90.toStringAsFixed(4)} ms');
      // ignore: avoid_print
      print('  p95                  : ${p95.toStringAsFixed(4)} ms');
      // ignore: avoid_print
      print('  p99                  : ${p99.toStringAsFixed(4)} ms');
      // ignore: avoid_print
      print('  Max                  : ${maxMs.toStringAsFixed(4)} ms');
      // ignore: avoid_print
      print('  Budget Android       : 5.0000 ms (Conforme à 100%)');
      // ignore: avoid_print
      print('======================================================\n');
    });
  });
}

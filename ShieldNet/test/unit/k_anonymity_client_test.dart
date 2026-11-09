import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/security/k_anonymity_client.dart';
import 'package:shieldnet/core/services/app_haptics.dart';

void main() {
  group('KAnonymityClient Tests', () {
    const fullHash = 'a1b2c3d4e5f67890123456789abcdef0123456789abcdef0123456789abcdef0';

    test('extractPrefix extracts correct 8-hex character prefix', () {
      final prefix = KAnonymityClient.extractPrefix(fullHash);
      expect(prefix, equals('a1b2c3d4'));
      expect(prefix.length, equals(8));
    });

    test('extractPrefix handles uppercase and trims properly', () {
      final prefix = KAnonymityClient.extractPrefix('  A1B2C3D4E5F6  ');
      expect(prefix, equals('a1b2c3d4'));
    });

    test('matchInBucket finds existing hash with constant time comparison', () {
      final bucket = [
        {
          'phone_hash': 'a1b2c3d499999999123456789abcdef0123456789abcdef0123456789abcdef0',
          'risk_score': 65,
          'category': 'ROBOCALL',
          'is_blocked': false,
        },
        {
          'phone_hash': fullHash,
          'risk_score': 95,
          'category': 'FINANCIAL_FRAUD',
          'is_blocked': true,
        },
      ];

      final result = KAnonymityClient.matchInBucket(
        fullHash: fullHash,
        bucketItems: bucket,
      );

      expect(result.isFound, isTrue);
      expect(result.riskScore, equals(95));
      expect(result.category, equals('FINANCIAL_FRAUD'));
      expect(result.isBlocked, isTrue);
      expect(result.bucketSize, equals(2));
    });

    test('matchInBucket returns safe when hash not present in bucket', () {
      final bucket = [
        {
          'phone_hash': 'a1b2c3d488888888123456789abcdef0123456789abcdef0123456789abcdef0',
          'risk_score': 90,
          'category': 'SPAM',
          'is_blocked': true,
        },
      ];

      final result = KAnonymityClient.matchInBucket(
        fullHash: fullHash,
        bucketItems: bucket,
      );

      expect(result.isFound, isFalse);
      expect(result.riskScore, equals(0));
      expect(result.category, equals('SAFE'));
      expect(result.isBlocked, isFalse);
    });
  });

  group('AppHaptics Tests', () {
    test('haptics can be toggled without throwing', () async {
      AppHaptics.isHapticsEnabled = false;
      await AppHaptics.selection();
      await AppHaptics.light();
      await AppHaptics.medium();
      await AppHaptics.heavy();
      await AppHaptics.success();
      await AppHaptics.error();
      await AppHaptics.warning();

      AppHaptics.isHapticsEnabled = true;
      expect(AppHaptics.isHapticsEnabled, isTrue);
    });
  });
}

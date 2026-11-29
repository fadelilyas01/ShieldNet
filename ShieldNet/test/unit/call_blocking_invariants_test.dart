import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/database/database_helper.dart';
import 'package:shieldnet/core/security/crypto_utils.dart';
import 'package:shieldnet/core/services/call_screening_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Invariants de normalisation VoLTE / 5G IMS & HMAC-SHA256', () {
    const testSalt = 'unit-test-shieldnet-invariant-salt-64chars-00000000000000000000';

    test('Tous les formats opérateurs (VoLTE, SIP, IMS, E.164, 10/11 chiffres) produisent le même E.164 et le même hash', () {
      const variants = [
        '+18198097469',
        '18198097469',
        '8198097469',
        '(819) 809-7469',
        '819-809-7469',
        'tel:+18198097469',
        'tel:+18198097469;phone-context=+1',
        'sip:18198097469@ims.mnc490.mcc302.3gppnetwork.org',
        '+18198097469;isub=12345',
        '8198097469@ims.bell.ca',
      ];

      final expectedNormalized = CryptoUtils.normalizePhoneNumber('+18198097469');
      final expectedHash = CryptoUtils.hashPhoneNumber('+18198097469', salt: testSalt);

      expect(expectedNormalized, '+18198097469');
      expect(expectedHash.length, 64);

      for (final variant in variants) {
        expect(
          CryptoUtils.normalizePhoneNumber(variant),
          expectedNormalized,
          reason: 'Normalisation divergente pour "$variant"',
        );
        expect(
          CryptoUtils.hashPhoneNumber(variant, salt: testSalt),
          expectedHash,
          reason: 'Hash HMAC-SHA256 divergent pour "$variant"',
        );
      }
    });

    test('Les numéros d urgence nord-américains sont préservés sans corruption par suffixes réseau', () {
      expect(CryptoUtils.normalizePhoneNumber('tel:911;phone-context=+1'), '+911');
      expect(CryptoUtils.normalizePhoneNumber('811'), '+811');
      expect(CryptoUtils.normalizePhoneNumber('988'), '+988');
    });

    test('Le modèle BlacklistedNumber sérialise correctement is_user_reported = 1 pour protéger contre la purge serveur', () {
      final entry = BlacklistedNumber(
        phoneHash: CryptoUtils.hashPhoneNumber('+18198097469', salt: testSalt),
        maskedNumber: CryptoUtils.maskPhoneNumber('+18198097469'),
        category: 'robocall',
        riskScore: 85,
        reportsCount: 1,
        updatedAt: '2026-11-29T00:00:00Z',
        isUserReported: true,
      );

      final map = entry.toMap();
      expect(map['is_user_reported'], 1);
      expect(map['risk_score'], greaterThanOrEqualTo(85));

      final restored = BlacklistedNumber.fromMap(map);
      expect(restored.isUserReported, isTrue);
      expect(restored.phoneHash, entry.phoneHash);
    });
  });

  group('Invariants du pont natif CallScreeningService (blocage & déblocage atomiques)', () {
    const channel = MethodChannel('com.shieldnet.shieldnet/call_screening');
    final service = CallScreeningService();
    final List<MethodCall> calls = [];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call);
        if (call.method == 'testDatabaseBridge') {
          return {
            'connected': true,
            'count': 12,
            'lastDecision': 'BLOCKED',
            'lastReason': 'USER_BLACKLIST',
            'nativeBlockedCount': 3,
          };
        }
        return true;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('syncSingleBlockedNumber transmet à la fois phoneHash et rawNumber pour génération des variantes chiffrées', () async {
      final hash = CryptoUtils.hashPhoneNumber('+18198097469', salt: 'test-salt');
      final ok = await service.syncSingleBlockedNumber(
        phoneHash: hash,
        rawNumber: '+18198097469',
      );
      expect(ok, isTrue);
      expect(calls.single.method, 'syncSingleBlockedNumber');
      final args = calls.single.arguments as Map;
      expect(args['phoneHash'], hash);
      expect(args['rawNumber'], '+18198097469');
    });

    test('removeSingleBlockedNumber transmet phoneHash pour purger hash et variantes liées', () async {
      final hash = CryptoUtils.hashPhoneNumber('+18198097469', salt: 'test-salt');
      final ok = await service.removeSingleBlockedNumber(hash);
      expect(ok, isTrue);
      expect(calls.single.method, 'removeSingleBlockedNumber');
      expect((calls.single.arguments as Map)['phoneHash'], hash);
    });

    test('testDatabaseBridge expose la télémétrie anonymisée de la dernière décision de filtrage', () async {
      final diag = await service.testDatabaseBridge();
      expect(diag['connected'], isTrue);
      expect(diag['lastDecision'], 'BLOCKED');
      expect(diag['lastReason'], 'USER_BLACKLIST');
      expect(diag['nativeBlockedCount'], 3);
    });
  });
}

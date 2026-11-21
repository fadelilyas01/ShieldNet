import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/security/device_integrity_service.dart';

void main() {
  group('DeviceIntegrityService Tests', () {
    test('checkIntegrity returns non-null status and caches it', () async {
      final status1 = await DeviceIntegrityService.checkIntegrity(forceRefresh: true);
      expect(status1, isNotNull);
      expect(status1.checkTimestamp, isNotNull);
      expect(status1.detectedFlags, isA<List<String>>());

      final status2 = await DeviceIntegrityService.checkIntegrity();
      // Le statut en cache doit être réutilisé
      expect(status2.checkTimestamp, equals(status1.checkTimestamp));
    });

    test('DeviceIntegrityStatus.secure constructs clean status', () {
      final status = DeviceIntegrityStatus.secure();
      expect(status.isCompromised, isFalse);
      expect(status.isRootedOrJailbroken, isFalse);
      expect(status.isEmulator, isFalse);
      expect(status.detectedFlags, isEmpty);
    });
  });
}

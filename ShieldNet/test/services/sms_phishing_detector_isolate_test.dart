import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/services/sms_phishing_detector.dart';

void main() {
  group('SmsPhishingDetector Async Isolate Tests', () {
    test('analyzeAsync correctly classifies legitimate OTP in background isolate', () async {
      const otpMessage = 'Votre code de confirmation de securite Desjardins est 482910. Ne le partagez jamais.';
      final result = await SmsPhishingDetector.analyzeAsync(otpMessage, languageCode: 'fr');

      expect(result.riskScore, equals(0));
      expect(result.level, equals(PhishingRiskLevel.safe));
      expect(result.extractedUrls, isEmpty);
    });

    test('analyzeAsync detects suspicious package scam link', () async {
      const scamMessage = 'Colis en attente de livraison: frais de douane impayes sur https://bit.ly/3x8FakeTrap';
      final result = await SmsPhishingDetector.analyzeAsync(scamMessage, languageCode: 'fr');

      expect(result.riskScore, greaterThanOrEqualTo(50));
      expect(result.level, equals(PhishingRiskLevel.dangerous));
      expect(result.extractedUrls, contains('https://bit.ly/3x8FakeTrap'));
      expect(result.detectedRedFlags, isNotEmpty);
    });

    test('analyze detects English unpaid highway toll scam', () {
      const tollScam = '407 ETR: You have an unpaid toll invoice of \$12.50. Avoid penalty within 24 hours: https://toll-pay-portal.xyz';
      final result = SmsPhishingDetector.analyze(tollScam, languageCode: 'en');

      expect(result.level, equals(PhishingRiskLevel.dangerous));
      expect(result.riskScore, greaterThanOrEqualTo(65));
      expect(result.detectedRedFlags.any((f) => f.contains('toll') || f.contains('407 etr')), isTrue);
    });

    test('analyze detects e-transfer banking scam with urgency', () {
      const bankingScam = 'INTERAC e-Transfer: You received \$250.00. Account restricted, deposit available now: https://desjardins-secure-login.top';
      final result = SmsPhishingDetector.analyze(bankingScam, languageCode: 'en');

      expect(result.level, equals(PhishingRiskLevel.dangerous));
      expect(result.riskScore, greaterThanOrEqualTo(65));
      expect(result.detectedRedFlags.any((f) => f.contains('e-transfer') || f.contains('interac')), isTrue);
    });

    test('analyze detects English package reschedule delivery trap', () {
      const packageScam = 'USPS: Your parcel is on hold due to incorrect address. Reschedule redelivery immediately: https://track-parcel-fee.site';
      final result = SmsPhishingDetector.analyze(packageScam, languageCode: 'en');

      expect(result.level, equals(PhishingRiskLevel.dangerous));
      expect(result.riskScore, greaterThanOrEqualTo(65));
      expect(result.detectedRedFlags.any((f) => f.contains('parcel') || f.contains('package')), isTrue);
    });
  });
}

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
  });
}

import '../../../../core/services/sms_phishing_detector.dart';

// Détection heuristique de phishing SMS
// L'analyse s'exécute entièrement en local sans transmission réseau
class AnalyzeSmsUseCase {
  /// Analyse le contenu d'un SMS et retourne le résultat de détection de phishing (synchrone).
  PhishingAnalysisResult call(String smsContent, {String languageCode = 'fr'}) {
    return SmsPhishingDetector.analyze(smsContent, languageCode: languageCode);
  }

  /// Analyse asynchrone déchargée sur un Isolate dédié (zéro blocage UI).
  Future<PhishingAnalysisResult> callAsync(String smsContent, {String languageCode = 'fr'}) {
    return SmsPhishingDetector.analyzeAsync(smsContent, languageCode: languageCode);
  }
}

import '../utils/logger.dart';
import 'crypto_utils.dart';

/// Résultat d'une vérification de réputation avec K-Anonymat (Zero-Knowledge Privacy)
class KAnonymityCheckResult {
  final bool isFound;
  final String? matchedHash;
  final int riskScore;
  final String category;
  final bool isBlocked;
  final int bucketSize;

  const KAnonymityCheckResult({
    required this.isFound,
    this.matchedHash,
    this.riskScore = 0,
    this.category = 'UNKNOWN',
    this.isBlocked = false,
    this.bucketSize = 0,
  });

  static const KAnonymityCheckResult clean = KAnonymityCheckResult(
    isFound: false,
    riskScore: 0,
    category: 'CLEAN',
    isBlocked: false,
    bucketSize: 0,
  );
}

/// Client de vérification de réputation par K-Anonymat (Norme Zero-Trust & Confidentialité Mathématique).
///
/// Principe :
/// 1. Le téléphone calcule l'empreinte HMAC-SHA256 canonique du numéro.
/// 2. Seul un préfixe court de 8 caractères hexadécimaux (32 bits) quitte le téléphone.
/// 3. Le serveur renvoie le seau (*bucket*) de tous les numéros malveillants partageant ce préfixe.
/// 4. Le téléphone vérifie localement la présence de son empreinte complète dans le seau.
///
/// Garanties :
/// - Le serveur et les intermédiaires réseau ignorent totalement quel numéro précis est vérifié.
/// - Élimination définitive des risques de surveillance de masse, d'écoute et de profilage d'appels.
class KAnonymityClient {
  KAnonymityClient._();

  /// Longueur du préfixe K-Anonyme en caractères hexadécimaux (8 hex = 32 bits d'entropie)
  static const int prefixHexLength = 8;

  /// Extrait le préfixe K-anonyme d'une empreinte complète
  static String extractPrefix(String fullHash) {
    final clean = fullHash.trim().toLowerCase();
    if (clean.length < prefixHexLength) return clean;
    return clean.substring(0, prefixHexLength);
  }

  /// Vérifie localement si une empreinte complète figure dans un seau K-anonyme reçu du serveur
  static KAnonymityCheckResult matchInBucket({
    required String fullHash,
    required List<Map<String, dynamic>> bucketItems,
  }) {
    final targetHash = fullHash.trim().toLowerCase();

    for (final item in bucketItems) {
      final itemHash = (item['phone_hash'] as String? ?? '').trim().toLowerCase();
      // Comparaison en temps constant pour prévenir les timing attacks
      if (CryptoUtils.constantTimeCompare(targetHash, itemHash)) {
        return KAnonymityCheckResult(
          isFound: true,
          matchedHash: targetHash,
          riskScore: (item['risk_score'] as num?)?.toInt() ?? 80,
          category: item['category'] as String? ?? 'SPAM',
          isBlocked: item['is_blocked'] as bool? ?? true,
          bucketSize: bucketItems.length,
        );
      }
    }

    AppLogger.log('[KAnonymity] Empreinte non trouvée dans le seau (${bucketItems.length} candidats analysés localement).');
    return KAnonymityCheckResult(
      isFound: false,
      riskScore: 0,
      category: 'SAFE',
      isBlocked: false,
      bucketSize: bucketItems.length,
    );
  }
}

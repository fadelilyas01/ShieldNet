import 'crypto_utils.dart';

/// Service de validation et de détection des numéros d'Amérique du Nord (Canada / É-U)
/// et des numéros générés/usurpés (Spoofed / Invalid).
class PhoneNumberValidator {
  /// Motif des indicatifs régionaux valides en Amérique du Nord (+1)
  /// En NANP, le numéro national se compose de 10 chiffres débutant par un indicatif régional [2-9]XX
  static final RegExp _nanpRegex = RegExp(r'^\+1[2-9]\d{9}$');

  /// Vérifie si un numéro provient du Canada ou des États-Unis (Code pays +1)
  static bool isNorthAmericanNumber(String rawPhoneNumber) {
    final normalized = CryptoUtils.normalizePhoneNumber(rawPhoneNumber);
    return _nanpRegex.hasMatch(normalized);
  }

  /// Détecte si un numéro est généré, fictif, usurpé (Spoofed) ou mathématiquement invalide.
  static bool isGeneratedOrSpoofedNumber(String rawPhoneNumber) {
    final normalized = CryptoUtils.normalizePhoneNumber(rawPhoneNumber);
    
    // Si le numéro n'a pas les 11 chiffres (+1 + 10 chiffres)
    final digitsOnly = normalized.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly.length != 11 || !digitsOnly.startsWith('1')) {
      return true; // Mauvais format -> considéré comme suspect/généré
    }

    final nationalNumber = digitsOnly.substring(1); // 10 chiffres sans le +1

    // Chiffres consécutifs identiques (ex: 8190000000 ou spoofing VoIP à motif répétitif)
    if (RegExp(r'(\d)\1{6,}').hasMatch(nationalNumber)) {
      return true;
    }

    // Séquences triviales souvent injectées par des numéroteurs automatiques
    if (nationalNumber == '1234567890' || nationalNumber == '0123456789' || nationalNumber == '9876543210') {
      return true;
    }

    // Préfixe central N11 impossible dans le plan NANP (usurpation avérée)
    final nxx = nationalNumber.substring(3, 6);
    const n11Codes = {'211', '311', '411', '511', '611', '711', '811', '911'};
    if (n11Codes.contains(nxx)) {
      return true;
    }

    // Préfixe central 555 (plage réservée fiction et tests télécoms nord-américains)
    if (nxx == '555') {
      return true;
    }

    // Indicatifs de services surtaxés premium (900, 976)
    final areaCode = nationalNumber.substring(0, 3);
    if (areaCode == '900' || areaCode == '976') {
      return true;
    }

    return false;
  }

  /// Préfixes téléphoniques internationaux à très haut risque de fraude Wangiri (rappel surtaxé)
  static const Set<String> wangiriHighRiskPrefixes = {
    '247', // Île de l'Ascension
    '290', // Sainte-Hélène
    '881', '882', '883', // Réseaux satellites et internationaux
    '870', // Inmarsat maritime
    '676', // Tonga
    '685', // Samoa
    '674', // Nauru
    '688', // Tuvalu
    '682', // Îles Cook
    '232', // Sierra Leone
    '252', // Somalie
    '220', // Gambie
    '235', // Tchad
    '245', // Guinée-Bissau
    '269', // Comores
    '387', // Bosnie (numéros spéciaux surtaxés)
    '371', // Lettonie (numéros spéciaux surtaxés)
  };

  /// Vérifie si un numéro appelant utilise un préfixe d'arnaque Wangiri
  static bool isWangiriPrefix(String rawPhoneNumber) {
    final trimmed = rawPhoneNumber.trim();
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (trimmed.startsWith('+') && !trimmed.startsWith('+1')) {
      for (final prefix in wangiriHighRiskPrefixes) {
        if (digits.startsWith(prefix)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Clusters régionaux d'indicatifs canadiens superposés (Overlays)
  static const List<Set<String>> regionalOverlayClusters = [
    {'514', '438', '263'}, // Montréal
    {'418', '581', '367'}, // Québec
    {'450', '579', '354'}, // Laval / Montérégie
    {'819', '873', '468'}, // Gatineau / Sherbrooke / Mauricie
    {'416', '647', '437'}, // Toronto Central
    {'905', '289', '365'}, // GTA Couronne
    {'613', '343', '753'}, // Ottawa / Est ontarien
    {'604', '778', '236', '672'}, // Vancouver
    {'403', '587', '825'}, // Calgary
    {'780', '587', '825'}, // Edmonton
  ];

  /// Vérifie si deux indicatifs régionaux appartiennent au même cluster géographique superposé
  static bool isSameOverlayCluster(String npa1, String npa2) {
    if (npa1 == npa2) return true;
    for (final cluster in regionalOverlayClusters) {
      if (cluster.contains(npa1) && cluster.contains(npa2)) {
        return true;
      }
    }
    return false;
  }

  /// Détecte l'usurpation de voisinage ("Neighbor Spoofing" / "Cluster Spoofing").
  /// Retourne `true` si le numéro entrant partage le même préfixe local à 6 chiffres (NPA-NXX)
  /// ou le même préfixe central (NXX) au sein d'un cluster d'indicatifs superposés avec le numéro de l'utilisateur.
  static bool isNeighborSpoofing(String incomingNumber, String userNumber) {
    final incDigits = incomingNumber.replaceAll(RegExp(r'\D'), '');
    final usrDigits = userNumber.replaceAll(RegExp(r'\D'), '');

    final inc10 = (incDigits.length == 11 && incDigits.startsWith('1')) ? incDigits.substring(1) : incDigits;
    final usr10 = (usrDigits.length == 11 && usrDigits.startsWith('1')) ? usrDigits.substring(1) : usrDigits;

    if (inc10.length != 10 || usr10.length != 10 || inc10 == usr10) {
      return false;
    }

    // 1. Usurpation directe des 6 premiers chiffres (NPA + NXX identiques)
    if (inc10.substring(0, 6) == usr10.substring(0, 6)) {
      return true;
    }

    // 2. Usurpation par grappe régionale superposée (Overlay Cluster + même central NXX)
    final incNpa = inc10.substring(0, 3);
    final usrNpa = usr10.substring(0, 3);
    final incNxx = inc10.substring(3, 6);
    final usrNxx = usr10.substring(3, 6);

    if (incNxx == usrNxx && isSameOverlayCluster(incNpa, usrNpa)) {
      return true;
    }

    return false;
  }

  /// Détermine si un numéro doit être BLOQUÉ PAR DÉFAUT
  /// (Si hors Canada/USA, arnaque Wangiri OU s'il est généré/usurpé)
  static bool shouldBlockByDefault(String rawPhoneNumber) {
    // Règle 0: Piège Wangiri international
    if (isWangiriPrefix(rawPhoneNumber)) {
      return true;
    }

    final normalized = CryptoUtils.normalizePhoneNumber(rawPhoneNumber);

    // Règle 1: Bloquer tout numéro qui ne provient PAS du Canada/États-Unis (+1)
    if (!normalized.startsWith('+1')) {
      return true;
    }

    // Règle 2: Bloquer tout numéro généré ou usurpé
    if (isGeneratedOrSpoofedNumber(rawPhoneNumber)) {
      return true;
    }

    return false;
  }
}

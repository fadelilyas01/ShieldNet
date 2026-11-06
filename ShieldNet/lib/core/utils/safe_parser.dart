import 'package:shieldnet/core/utils/logger.dart';

/// Utilitaire de désérialisation défensive et de conversion de types à tolérance de panne (Zero-Crash).
/// Éradique définitivement les exceptions Dart de type `TypeError: Null is not a subtype of...`
/// et garantit l'intégrité des flux de données SQLite, REST API, SharedPreferences et Platform Channels.
class SafeParser {
  SafeParser._();

  /// Parse une chaîne de caractères en toute sécurité
  static String string(dynamic value, {String fallback = ''}) {
    if (value == null) return fallback;
    if (value is String) return value;
    return value.toString();
  }

  /// Parse une chaîne nullable en toute sécurité
  static String? stringNullable(dynamic value, {String? fallback}) {
    if (value == null) return fallback;
    if (value is String) return value.trim().isEmpty ? fallback : value;
    final str = value.toString().trim();
    return str.isEmpty ? fallback : str;
  }

  /// Parse un entier en toute sécurité sans risque de crash
  static int intVal(dynamic value, {int fallback = 0}) {
    if (value == null) return fallback;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = int.tryParse(value.trim());
      if (parsed != null) return parsed;
      final doubleParsed = double.tryParse(value.trim());
      if (doubleParsed != null) return doubleParsed.toInt();
    }
    return fallback;
  }

  /// Parse un double / nombre à virgule en toute sécurité
  static double doubleVal(dynamic value, {double fallback = 0.0}) {
    if (value == null) return fallback;
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
    return fallback;
  }

  /// Parse un booléen en toute sécurité
  static bool boolVal(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if (normalized == 'true' || normalized == '1' || normalized == 'yes' || normalized == 'oui') {
        return true;
      }
      if (normalized == 'false' || normalized == '0' || normalized == 'no' || normalized == 'non') {
        return false;
      }
    }
    return fallback;
  }

  /// Parse une date ISO-8601 en toute sécurité
  static DateTime? dateTime(dynamic value, {DateTime? fallback}) {
    if (value == null) return fallback;
    if (value is DateTime) return value;
    if (value is int) {
      try {
        return DateTime.fromMillisecondsSinceEpoch(value);
      } catch (e) {
        AppLogger.log('[SafeParser] Erreur conversion timestamp ms: $e');
        return fallback;
      }
    }
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return fallback;
      try {
        return DateTime.parse(trimmed);
      } catch (_) {
        final asInt = int.tryParse(trimmed);
        if (asInt != null) {
          try {
            return DateTime.fromMillisecondsSinceEpoch(asInt);
          } catch (_) {}
        }
      }
    }
    return fallback;
  }

  /// Parse une liste d'éléments avec mapper sécurisé
  static List<T> list<T>(dynamic value, T Function(dynamic item) mapper, {List<T> fallback = const []}) {
    if (value == null || value is! Iterable) return fallback;
    final List<T> result = [];
    for (final item in value) {
      try {
        result.add(mapper(item));
      } catch (e) {
        AppLogger.log('[SafeParser] Élément de liste ignoré en raison d\'une erreur de parsing: $e');
      }
    }
    return result;
  }

  /// Parse une Map sécurisée
  static Map<String, dynamic> map(dynamic value, {Map<String, dynamic> fallback = const {}}) {
    if (value == null || value is! Map) return fallback;
    try {
      return Map<String, dynamic>.from(value);
    } catch (_) {
      final Map<String, dynamic> converted = {};
      value.forEach((key, val) {
        if (key != null) {
          converted[key.toString()] = val;
        }
      });
      return converted;
    }
  }
}

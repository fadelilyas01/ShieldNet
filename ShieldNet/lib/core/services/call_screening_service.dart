import 'package:shieldnet/core/utils/logger.dart';
import 'package:flutter/services.dart';

/// Service Dart communiquant avec la couche native (Android / iOS)
class CallScreeningService {
  static const MethodChannel _channel = MethodChannel('com.shieldnet.shieldnet/call_screening');

  /// Demande à l'utilisateur de définir ShieldNet comme application de filtrage par défaut
  Future<bool> requestCallScreeningRole() async {
    try {
      final bool active = await _channel.invokeMethod('requestCallScreeningRole');
      return active;
    } on PlatformException catch (e) {
      AppLogger.log("Erreur demande rôle CallScreening: ${e.message}");
      return false;
    }
  }

  /// Vérifie si le rôle de filtrage est actif
  Future<bool> isCallScreeningActive() async {
    try {
      final bool active = await _channel.invokeMethod('isCallScreeningActive');
      return active;
    } on PlatformException catch (e) {
      AppLogger.log("Erreur statut CallScreening: ${e.message}");
      return false;
    }
  }

  /// Teste le pont natif (SQLite <-> Kotlin sous Android, CallKit <-> Swift sous iOS)
  Future<Map<String, dynamic>> testDatabaseBridge() async {
    try {
      final result = await _channel.invokeMethod('testDatabaseBridge');
      if (result is Map) {
        return Map<String, dynamic>.from(result);
      }
      return {
        'connected': false,
        'message': 'Format de réponse invalide',
      };
    } on PlatformException catch (e) {
      return {
        'connected': false,
        'message': 'Erreur plateforme: ${e.message}',
      };
    } catch (e) {
      return {
        'connected': false,
        'message': 'Erreur inattendue: $e',
      };
    }
  }

  /// Demande à la couche native de tester si un numéro est bloqué
  Future<bool> checkNumberWithNative(String phoneNumber) async {
    try {
      final bool? isBlocked = await _channel.invokeMethod<bool>(
        'checkNumber',
        {'number': phoneNumber},
      );
      return isBlocked ?? false;
    } catch (e) {
      AppLogger.log("Erreur vérification numéro via pont natif: $e");
      return false;
    }
  }

  /// Active ou désactive le mode Contacts Uniquement dans la couche native
  Future<bool> setContactsOnlyMode(bool enabled) async {
    try {
      final bool? success = await _channel.invokeMethod<bool>(
        'setContactsOnlyMode',
        {'enabled': enabled},
      );
      return success ?? false;
    } catch (e) {
      AppLogger.log("Erreur activation mode contacts uniquement: $e");
      return false;
    }
  }

  /// Vérifie si le mode Contacts Uniquement est actif côté natif
  Future<bool> isContactsOnlyMode() async {
    try {
      final bool? active = await _channel.invokeMethod<bool>('isContactsOnlyMode');
      return active ?? false;
    } catch (e) {
      AppLogger.log("Erreur statut mode contacts uniquement: $e");
      return false;
    }
  }

  /// Synchronise les numéros et hashs bloqués vers l'extension native iOS CallKit / Android
  Future<bool> syncBlockedNumbersToNative(List<dynamic> numbersOrHashes) async {
    try {
      final bool? success = await _channel.invokeMethod<bool>(
        'syncBlockedNumbersToExtension',
        {'numbers': numbersOrHashes},
      );
      return success ?? false;
    } catch (e) {
      AppLogger.log("Erreur synchronisation numéros natifs: $e");
      return false;
    }
  }

  /// Synchronise immédiatement un unique numéro bloqué (hash + chiffres) dans la mémoire partagée native
  Future<bool> syncSingleBlockedNumber({
    required String phoneHash,
    String? rawNumber,
  }) async {
    try {
      final bool? success = await _channel.invokeMethod<bool>(
        'syncSingleBlockedNumber',
        {
          'phoneHash': phoneHash,
          'rawNumber': rawNumber,
        },
      );
      return success ?? false;
    } catch (e) {
      AppLogger.log("Erreur synchronisation numéro unique vers couche native: $e");
      return false;
    }
  }

  /// Retire immédiatement un numéro débloqué de la mémoire partagée native
  Future<bool> removeSingleBlockedNumber(String phoneHash) async {
    try {
      final bool? success = await _channel.invokeMethod<bool>(
        'removeSingleBlockedNumber',
        {'phoneHash': phoneHash},
      );
      return success ?? false;
    } catch (e) {
      AppLogger.log("Erreur déblocage numéro couche native: $e");
      return false;
    }
  }

  /// Demande le rechargement forcé de l'extension native Call Directory iOS
  Future<bool> reloadCallDirectoryExtension() async {
    try {
      final bool? success = await _channel.invokeMethod<bool>('reloadCallDirectoryExtension');
      return success ?? false;
    } catch (e) {
      AppLogger.log("Erreur rechargement extension CallKit: $e");
      return false;
    }
  }
}
